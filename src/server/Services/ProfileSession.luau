--!strict
-- ProfileSession.luau: exclusive ownership of one saved profile. Every write checks its claim and revision inside
-- UpdateAsync, so a session that lost the profile cannot write, and repeating an uncertain write is harmless.

local HttpService = game:GetService("HttpService")
local Inventory = require(script.Parent.Inventory)
local Profile = require(script.Parent.Profile)
local ProfileSchema = require(script.Parent.ProfileSchema)
local ProfileUpdate = require(script.Parent.ProfileUpdate)
local RaidHistory = require(script.Parent.RaidHistory)
local TransferRules = require(script.Parent.TransferRules)

export type Storage = ProfileUpdate.Storage
export type Deps = ProfileUpdate.Deps

export type Session = {
	id: string,
	claim: string, -- new for every claim and saved with it, so two sessions with one id are told apart
	key: string,
	claimant: TransferRules.Claimant,
	profile: Profile.Profile,
	status: "Open" | "Closed" | "Lost" | "Invalid", -- only Open can change or save
	revision: number,
	confirmed: ProfileSchema.Data, -- what the store last confirmed
	busy: boolean,
	waiting: { thread },
	offered: string?, -- the transfer that closed this session
	history: RaidHistory.History, -- kept in the record and not in its data, so that no save can change it
}

-- The functions below run inside UpdateAsync, possibly several times, so they must not yield or keep state.
export type Change = {
	closes: boolean,
	seals: boolean?, -- forbids changes to the profile from here on, until it is certain that this has not landed
	prepare: ((Profile.Profile) -> string?)?, -- runs once, just before the profile is copied. A reason stops the write
	amend: ((record: any, new: any) -> string?)?, -- changes the new record. A reason stops the write
	proof: ((record: any) -> boolean)?, -- recognises this change once it has landed, even if others have written since
}

local ProfileSession = {}

-- Must outlast several failed autosaves, but it is also how long a player waits after a server crash.
ProfileSession.LOCK_EXPIRY_SECONDS = 150

local newestClaims: { [string]: string } = {} -- session id -> the claim still being made with it

-- Applies what the rules allow to the loaded profile and the new record. Returns a reason to write nothing.
local function takeOver(decision: TransferRules.Decision, claimant: TransferRules.Claimant, profile: Profile.Profile, new: any): string?
	if decision.kind == "Accept" and claimant.role == "Raid" then
		local transfer = new.transfer
		new.transfer = nil
		new.admission = {
			id = transfer.id,
			userId = transfer.userId,
			placeId = transfer.placeId,
			raidId = transfer.raidId,
			cycleId = transfer.cycleId,
			jobId = claimant.jobId,
			entered = false,
		}
		Inventory.resumeRaid(profile.holdings)
	elseif decision.kind == "Owned" and claimant.role == "Raid" then
		if new.admission.entered then
			return "StaleOperation" -- a session is already playing this raid, with finds that only it knows about
		end
		Inventory.resumeRaid(profile.holdings)
	elseif decision.kind == "Cancel" then
		Profile.recover(profile, decision.outcome)
		new.transfer, new.cancelled = nil, decision.transferId
	elseif decision.kind == "Recover" then
		Profile.recover(profile, decision.outcome)
		new.admission = nil
	else
		Profile.recover(profile)
	end
	return nil
end

local function snapshot(profile: Profile.Profile): (any, string?)
	local data = ProfileSchema.encode(profile)
	return data, ProfileSchema.validate(data)
end

-- Claims the lock, migrates the data and accepts, cancels or recovers a raid in one write, as TransferRules allows.
-- Reuse a session id only to retry a claim that returned no session, so one that succeeded without an answer is recognised.
-- Every call makes its own `claim`. The latest call with an id wins, and any session from an earlier one is Lost.
-- Returns a reason on failure: "Locked" (another live session) or a description. The last value is true when the saved
-- data itself was refused, so retrying cannot help. A refusal writes nothing.
function ProfileSession.claim(deps: Deps, key: string, claimant: TransferRules.Claimant): (Session?, string?, boolean)
	local id, claim = claimant.sessionId, HttpService:GenerateGUID(false)
	local profile: Profile.Profile? = nil
	local revision = 0
	local confirmed: ProfileSchema.Data = {}
	local refusal: string? = nil
	local history = RaidHistory.read(nil, 0)
	newestClaims[id] = claim
	local result = ProfileUpdate.run(deps, key, function(record: any): any?
		profile, revision, refusal = nil, 1, nil
		if newestClaims[id] ~= claim then
			refusal = "StaleOperation"
			return nil
		end
		local decision = TransferRules.decide(record, claimant, deps.now(), ProfileSession.LOCK_EXPIRY_SECONDS)
		if decision.kind == "Locked" then
			refusal = "Locked"
			return nil
		elseif decision.kind == "Refuse" then
			refusal = decision.reason
			return nil
		end
		local loaded: Profile.Profile? = nil
		if record == nil then
			loaded = Profile.new()
		else
			loaded, refusal = ProfileSchema.decode(record.data)
			revision = record.revision + 1
		end
		if not loaded then
			return nil
		end
		local new = if record then table.clone(record) else {}
		history = RaidHistory.read(new.played, deps.now())
		refusal = takeOver(decision, claimant, loaded, new)
		if refusal then
			return nil
		end
		confirmed, refusal = snapshot(loaded)
		new.data, new.revision, new.writer, new.claim = confirmed, revision, id, claim
		new.lock = { id = id, renewedAt = deps.now() }
		refusal = refusal or TransferRules.problem(new)
		if refusal then
			return nil
		end
		profile = loaded
		return new
	end)
	if newestClaims[id] == claim then
		newestClaims[id] = nil
	end
	if result.outcome ~= "Done" then
		return nil, result.message, result.outcome == "Broken"
	elseif not profile then
		return nil, refusal, refusal ~= "Locked"
	end
	return {
		id = id,
		claim = claim,
		key = key,
		claimant = claimant,
		profile = profile,
		status = "Open",
		revision = revision,
		confirmed = confirmed,
		busy = false,
		waiting = {},
		offered = nil,
		history = history,
	},
		nil,
		false
end

-- Loads a profile on the yacht. An unclaimed transfer is cancelled and an interrupted raid recovered.
function ProfileSession.open(deps: Deps, key: string, id: string, userId: number): (Session?, string?, boolean)
	local session, reason, refused =
		ProfileSession.claim(deps, key, { role = "Lobby", userId = userId, sessionId = id, startedAt = deps.now() })
	if reason == "StaleClaim" then
		return nil, "Locked", false -- another server has just offered it, so ask again with a new start time
	end
	return session, reason, refused
end

-- Everything else in the record is carried over, so a save cannot drop a transfer or admission it does not know about.
local function rebuild(deps: Deps, session: Session, change: Change, record: any, data: any, revision: number): (any, string?)
	local new = table.clone(record)
	new.data, new.revision = data, revision
	new.lock = if change.closes then nil else { id = session.id, renewedAt = deps.now() }
	if new.admission and not (data.raid and data.raid.raidId == new.admission.raidId) then
		new.admission = nil -- that raid has been settled
	end
	return new, (if change.amend then change.amend(record, new) else nil) or TransferRules.problem(new)
end

-- The record this write would leave, "Landed" if it is already there, or why it must not be written.
-- Nobody else ever writes this claim and revision, so finding both proves that this very write landed.
local function propose(deps: Deps, session: Session, change: Change, record: any, data: any, revision: number): (any, string?)
	local isMine = type(record) == "table" and record.claim == session.claim
	if TransferRules.problem(record) then
		return nil, if isMine then "Invalid" else "Lost"
	elseif (change.proof and change.proof(record)) or (isMine and record.revision == revision) then
		return nil, "Landed"
	elseif not isMine or record.revision > revision then
		return nil, "Lost"
	elseif record.transfer then
		return nil, "HandedOff" -- an offer without an answer had landed
	end
	return rebuild(deps, session, change, record, data, revision)
end

local function write(deps: Deps, session: Session, change: Change): (boolean, string?)
	if session.status ~= "Open" then
		return false, session.status
	end
	local unready = if change.prepare then change.prepare(session.profile) else nil
	if unready then
		return false, unready
	end
	local encoded, data, problem = pcall(snapshot, session.profile)
	if not encoded or problem then
		session.status = "Invalid"
		return false, `Invalid: {if encoded then problem else data}`
	end
	session.revision += 1
	local revision = session.revision
	local holdings = session.profile.holdings
	local sealsNow = change.seals == true and not holdings.sealed
	holdings.sealed = holdings.sealed or sealsNow
	local refusal: string? = nil
	local result = ProfileUpdate.run(deps, session.key, function(record: any): any?
		local new
		new, refusal = propose(deps, session, change, record, data, revision)
		return if refusal then nil else new
	end)
	if result.outcome == "Broken" then
		session.status = "Invalid"
		return false, `Invalid: {result.message}`
	elseif result.outcome == "Failed" then
		refusal = result.message or "Failed" -- not what an earlier attempt saw
		local proof = change.proof
		if proof then
			pcall(deps.storage.update, session.key, function(record: any): any?
				if TransferRules.problem(record) == nil and proof(record) then
					refusal = "Landed"
				end
				return nil
			end)
		end
	elseif refusal == "Lost" or refusal == "Invalid" then
		session.status = refusal
	elseif refusal == "HandedOff" then
		session.status = "Closed"
	end
	if refusal and refusal ~= "Landed" then
		if sealsNow and session.status == "Open" and not result.inDoubt then
			holdings.sealed = false
		end
		return false, refusal
	end
	session.confirmed = data
	if change.closes then
		session.status = "Closed"
	else
		holdings.sealed = false -- a newer revision has landed, so an offer still in doubt never can
	end
	return true, nil
end

-- Yields until the profile as it is when this write starts is confirmed. Writes run one at a time, in call order.
-- False means not confirmed: it may still have been written. While the session is Open, trying again is safe.
function ProfileSession.apply(deps: Deps, session: Session, change: Change): (boolean, string?)
	if session.busy then
		table.insert(session.waiting, coroutine.running())
		coroutine.yield()
	end
	session.busy = true
	local ran, ok, reason = pcall(write, deps, session, change)
	local nextWriter = table.remove(session.waiting, 1)
	if nextWriter then
		task.spawn(nextWriter) -- busy stays true, so nobody can jump the queue
	else
		session.busy = false
	end
	if not ran then
		return false, `unexpected error: {ok}`
	end
	return ok, reason
end

function ProfileSession.save(deps: Deps, session: Session, closing: boolean?): (boolean, string?)
	return ProfileSession.apply(deps, session, { closes = closing == true })
end

-- Drops this id's lock and leaves the saved data as it was. For sessions that have nothing valid to save,
-- including a claim that may have landed without an answer. Any session still open with this id is Lost.
function ProfileSession.unlock(deps: Deps, key: string, id: string): (boolean, string?)
	local result = ProfileUpdate.run(deps, key, function(record: any): any?
		if TransferRules.problem(record) or not record.lock or record.lock.id ~= id then
			return nil
		end
		local new = table.clone(record)
		new.revision, new.lock, new.claim = record.revision + 1, nil, nil
		return new
	end)
	return result.outcome == "Done", result.message
end

return ProfileSession
