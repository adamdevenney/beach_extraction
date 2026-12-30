--!strict
-- ProfileSession.luau: exclusive ownership of one saved profile. Every write checks the lock and a revision inside
-- UpdateAsync, so a server that lost the lock cannot write, and repeating an uncertain write is harmless.

local Profile = require(script.Parent.Profile)
local ProfileSchema = require(script.Parent.ProfileSchema)

-- `update` behaves like UpdateAsync: it yields, may call transform again, and errors when the result is unknown.
export type Storage = {
	update: (key: string, transform: (any) -> any?) -> (),
}

export type Deps = {
	storage: Storage,
	now: () -> number, -- UTC seconds, comparable between servers
	sleep: (number) -> (),
	random: () -> number, -- 0 to 1
}

export type Session = {
	id: string,
	key: string,
	profile: Profile.Profile,
	status: "Open" | "Closed" | "Lost" | "Invalid", -- only Open can change or save
	revision: number,
	confirmed: ProfileSchema.Data, -- what the store last confirmed
	busy: boolean,
	waiting: { thread },
}

local WRITE_ATTEMPTS = 5
local BACKOFF_SECONDS = 0.5
local BACKOFF_CAP_SECONDS = 4

local ProfileSession = {}

-- Must outlast several failed autosaves, but it is also how long a player waits after a server crash.
ProfileSession.LOCK_EXPIRY_SECONDS = 150

local function retry(deps: Deps, action: () -> ()): (boolean, string?)
	local message: string? = nil
	for attempt = 1, WRITE_ATTEMPTS do
		local ok, err = pcall(action)
		if ok then
			return true, nil
		end
		message = tostring(err)
		if attempt < WRITE_ATTEMPTS then
			local delaySeconds = math.min(BACKOFF_SECONDS * 2 ^ (attempt - 1), BACKOFF_CAP_SECONDS)
			deps.sleep(delaySeconds * (0.5 + deps.random()))
		end
	end
	return false, message
end

-- Claims the lock, migrates the data and recovers an interrupted raid in one write.
-- Reuse the same id when retrying, so a claim that succeeded without an answer is recognised.
-- Returns a reason on failure: "Locked" (another live session) or a description. The last value is true when the saved
-- data itself was refused, so retrying cannot help. A refusal writes nothing.
function ProfileSession.open(deps: Deps, key: string, id: string): (Session?, string?, boolean)
	local profile: Profile.Profile? = nil
	local revision = 0
	local refusal: string? = nil
	local ok, err = retry(deps, function()
		deps.storage.update(key, function(record: any): any?
			profile, revision, refusal = nil, 1, nil
			if record == nil then
				profile = Profile.new()
			elseif type(record) ~= "table" or type(record.revision) ~= "number" then
				refusal = "malformed record"
				return nil
			else
				local lock = record.lock
				if lock and lock.id ~= id and deps.now() - lock.renewedAt < ProfileSession.LOCK_EXPIRY_SECONDS then
					refusal = "Locked"
					return nil
				end
				profile, refusal = ProfileSchema.decode(record.data)
				revision = record.revision + 1
			end
			if not profile then
				return nil
			end
			Profile.recover(profile)
			return {
				data = ProfileSchema.encode(profile),
				revision = revision,
				writer = id,
				lock = { id = id, renewedAt = deps.now() },
			}
		end)
	end)
	if not ok then
		return nil, err, false
	elseif not profile then
		return nil, refusal, refusal ~= "Locked"
	end
	return {
		id = id,
		key = key,
		profile = profile,
		status = "Open",
		revision = revision,
		confirmed = ProfileSchema.encode(profile),
		busy = false,
		waiting = {},
	},
		nil,
		false
end

local function snapshot(profile: Profile.Profile): (any, string?)
	local data = ProfileSchema.encode(profile)
	return data, ProfileSchema.validate(data)
end

local function write(deps: Deps, session: Session, closing: boolean): (boolean, string?)
	if session.status ~= "Open" then
		return false, session.status
	end
	local encoded, data, problem = pcall(snapshot, session.profile)
	if not encoded or problem then
		session.status = "Invalid"
		return false, `Invalid: {if encoded then problem else data}`
	end
	session.revision += 1
	local revision = session.revision
	local owned = false
	local ok, err = retry(deps, function()
		deps.storage.update(session.key, function(record: any): any?
			owned = type(record) == "table" and record.writer == session.id
			if not owned or record.revision >= revision then
				return nil -- lost to another session, or an earlier attempt already landed
			end
			return {
				data = data,
				revision = revision,
				writer = session.id,
				lock = if closing then nil else { id = session.id, renewedAt = deps.now() },
			}
		end)
	end)
	if not ok then
		return false, err
	elseif not owned then
		session.status = "Lost"
		return false, "Lost"
	end
	session.confirmed = data
	if closing then
		session.status = "Closed"
	end
	return true, nil
end

-- Yields until the profile as it is when this write starts is confirmed. Writes run one at a time, in call order.
-- False means not confirmed: it may still have been written. While the session is Open, saving again is safe.
function ProfileSession.save(deps: Deps, session: Session, closing: boolean?): (boolean, string?)
	if session.busy then
		table.insert(session.waiting, coroutine.running())
		coroutine.yield()
	end
	session.busy = true
	local ran, ok, reason = pcall(write, deps, session, closing == true)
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

-- Drops this id's lock and leaves the saved data as it was. For sessions that have nothing valid to save,
-- including a claim that may have landed without an answer.
function ProfileSession.unlock(deps: Deps, key: string, id: string): (boolean, string?)
	return retry(deps, function()
		deps.storage.update(key, function(record: any): any?
			if type(record) ~= "table" or not record.lock or record.lock.id ~= id then
				return nil
			end
			return { data = record.data, revision = record.revision + 1, writer = id, lock = nil }
		end)
	end)
end

return ProfileSession
