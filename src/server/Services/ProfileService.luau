--!strict
-- ProfileService.luau: loads, autosaves and releases each player's profile.
-- A profile is available only while this server owns it. A failed load never falls back to an empty profile.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Clock = require(script.Parent.Clock)
local Profile = require(script.Parent.Profile)
local ProfileSchema = require(script.Parent.ProfileSchema)
local ProfileSession = require(script.Parent.ProfileSession)
local ProfileStorage = require(script.Parent.ProfileStorage)
local ProfileTransfer = require(script.Parent.ProfileTransfer)
local RaidHistory = require(script.Parent.RaidHistory)

type Entry = {
	id: string,
	status: Types.ProfileStatus,
	deps: ProfileSession.Deps,
	key: string,
	session: ProfileSession.Session?,
	loading: boolean,
	released: boolean, -- the player has left; only the final save or unlock remains
}

export type StorageProvider = (Player) -> (ProfileSession.Storage, string)

local AUTOSAVE_MIN_SECONDS = 30
local AUTOSAVE_MAX_SECONDS = 45
local LOCK_POLL_SECONDS = 5
local LOCK_WAIT_SECONDS = ProfileSession.LOCK_EXPIRY_SECONDS + 30
local RELEASE_SECONDS = 300
local RELEASE_BACKOFF_SECONDS = 2
local RELEASE_BACKOFF_CAP_SECONDS = 30
local SHUTDOWN_BACKOFF_CAP_SECONDS = 1

local KICK_MESSAGES: { [string]: string } = {
	Lost = "Your data was opened on another server. Rejoin to continue.",
	Invalid = "Your latest progress couldn't be saved safely. Rejoin to load your last save.",
}

local ProfileService = {}

local entries: { [Player]: Entry } = {}
local storageFor: StorageProvider = ProfileStorage.forPlayer
local shutdownDeadline: number? = nil

-- For tests, on their own copy of the services.
function ProfileService.useStorage(provider: StorageProvider)
	assert(next(entries) == nil, "storage cannot change while profiles are loaded")
	storageFor = provider
end

-- Ends early when shutdown starts, so that no retry sleeps through it.
local function pause(seconds: number)
	local wakeAt = Clock.time() + seconds
	local before = shutdownDeadline
	while Clock.time() < wakeAt and shutdownDeadline == before do
		Clock.wait(math.min(0.5, wakeAt - Clock.time()))
	end
end

local function newEntry(player: Player): Entry
	local storage, key = storageFor(player)
	return {
		id = HttpService:GenerateGUID(false),
		status = "Loading",
		deps = {
			storage = storage,
			now = Clock.utc,
			sleep = function(seconds)
				pause(if shutdownDeadline then math.min(seconds, SHUTDOWN_BACKOFF_CAP_SECONDS) else seconds)
			end,
			random = function(): number
				return Clock.between(0, 1)
			end,
		},
		key = key,
		session = nil,
		loading = false,
		released = false,
	}
end

local function save(player: Player, entry: Entry, closing: boolean): boolean
	local session = entry.session
	if not session then
		return false
	end
	local ok, reason = ProfileSession.save(entry.deps, session, closing)
	if ok then
		return true
	end
	-- The session id is also the saved record's `writer`, so the record can be found without logging who it belongs to.
	warn(`[ProfileService] save not confirmed, session {entry.id}, revision {session.revision}: {reason}`)
	local message = KICK_MESSAGES[session.status]
	if message and player.Parent and not entry.released then
		player:Kick(message)
	end
	return false
end

-- Saves and unlocks, retrying until it is confirmed, the profile belongs to another server or time runs out.
local function finalise(player: Player, entry: Entry)
	local deadline = Clock.time() + RELEASE_SECONDS
	local backoff = RELEASE_BACKOFF_SECONDS
	while true do
		local session = entry.session
		local done = false
		if session and session.status == "Open" then
			done = save(player, entry, true)
		end
		if session and (session.status == "Lost" or session.status == "Closed") then
			done = true
		elseif not session or session.status == "Invalid" then
			done = ProfileSession.unlock(entry.deps, entry.key, entry.id)
		end
		if done then
			break
		elseif Clock.time() >= math.min(deadline, shutdownDeadline or math.huge) then
			warn(`[ProfileService] gave up releasing session {entry.id}. Its last confirmed save stands.`)
			break
		end
		local cap = if shutdownDeadline then SHUTDOWN_BACKOFF_CAP_SECONDS else RELEASE_BACKOFF_CAP_SECONDS
		pause(math.min(backoff, cap) * Clock.between(0.5, 1.5))
		backoff *= 2
	end
	entries[player] = nil
end

local function autosave(player: Player, entry: Entry, session: ProfileSession.Session)
	while true do
		Clock.wait(Clock.between(AUTOSAVE_MIN_SECONDS, AUTOSAVE_MAX_SECONDS))
		if entry.released or session.status ~= "Open" then
			return
		elseif not session.busy then
			save(player, entry, false)
		end
	end
end

-- A quick rejoin must not overtake the final save still held here from the last visit.
local function isReleasing(key: string): boolean
	for _, entry in entries do
		if entry.key == key and entry.released then
			return true
		end
	end
	return false
end

-- Yields until the profile is ready, the load fails or the player leaves. Safe to call again after a failure.
function ProfileService.load(player: Player, onStatus: () -> ())
	local entry = entries[player]
	if entry and entry.status ~= "Failed" then
		return
	end
	local current = entry or newEntry(player) -- a retry keeps its id, so it recognises its own lock
	entries[player] = current
	current.loading = true
	local function setStatus(status: Types.ProfileStatus)
		if current.status ~= status then
			current.status = status
			onStatus()
		end
	end
	setStatus("Loading")

	local deadline = Clock.time() + LOCK_WAIT_SECONDS
	local session: ProfileSession.Session?, reason: string?, refused = nil, nil, false
	while not current.released do
		if isReleasing(current.key) then
			reason = "Locked"
		else
			session, reason, refused = ProfileSession.open(current.deps, current.key, current.id, player.UserId)
		end
		if session or reason ~= "Locked" or Clock.time() > deadline then
			break
		end
		setStatus("Waiting")
		pause(LOCK_POLL_SECONDS)
	end
	current.session = session
	current.loading = false
	if current.released then
		finalise(player, current)
	elseif session then
		setStatus("Ready")
		if RunService:IsStudio() then
			local profile = session.profile
			print(
				`[ProfileService] loaded {current.key}: {#profile.holdings.stash} stash items, {profile.raidsStarted} raids, {profile.successfulExtracts} extracts`
			)
		end
		task.spawn(autosave, player, current, session)
	else
		warn(`[ProfileService] load failed, session {current.id}: {reason}`)
		setStatus(if refused then "Invalid" else "Failed")
	end
end

function ProfileService.status(player: Player): Types.ProfileStatus
	local entry = entries[player]
	return if entry then entry.status else "Loading"
end

-- Nil until the profile is loaded, and again once it is released, lost to another server or found invalid. Also nil while
-- it is being offered to another server.
function ProfileService.get(player: Player): Profile.Profile?
	local entry = entries[player]
	local session = if entry and not entry.released then entry.session else nil
	local owned = session ~= nil and session.status == "Open" and not session.profile.holdings.sealed
	return if session and owned then session.profile else nil
end

-- What the store last confirmed, which may be older than `get`. Read only.
function ProfileService.confirmed(player: Player): ProfileSchema.Data?
	local entry = entries[player]
	local session = if entry and not entry.released then entry.session else nil
	return if session and session.status == "Open" then session.confirmed else nil
end

-- The raids this player entered recently, for matchmaking. Nil when that is not known, or whenever `get` gives nil.
function ProfileService.played(player: Player): { RaidHistory.Played }?
	local entry = entries[player]
	local session = if ProfileService.get(player) and entry then entry.session else nil
	return if session then RaidHistory.known(session.history, Clock.utc()) else nil
end

-- Yields. True only when the store has confirmed the profile as it is now.
function ProfileService.commit(player: Player): boolean
	local entry = entries[player]
	return entry ~= nil and not entry.released and save(player, entry, false)
end

-- Yields. Hands the profile to a raid server. Once it succeeds this server can no longer read or save the profile.
-- After a failure `commit` settles whether it had landed. If `get` then returns the profile, the raid can be settled.
function ProfileService.offer(player: Player, offer: ProfileTransfer.Offer): (boolean, string?)
	local entry = entries[player]
	local session = if entry and not entry.released then entry.session else nil
	if not session then
		return false, "NotOwned"
	end
	return ProfileTransfer.offer(entry.deps, session, offer)
end

-- Yields. The profile stays in memory until its final save is settled one way or the other.
function ProfileService.release(player: Player)
	local entry = entries[player]
	if not entry or entry.released then
		return
	end
	entry.released = true
	if not entry.loading then
		finalise(player, entry) -- otherwise load does this as soon as it sees `released`
	end
end

-- Every release, including those already retrying, now shares this deadline.
function ProfileService.beginShutdown(deadline: number)
	shutdownDeadline = deadline
end

function ProfileService.isIdle(): boolean
	return next(entries) == nil
end

return ProfileService
