--!strict
-- ProfileUpdate.luau: one atomic change to one saved record, retried a bounded number of times.
-- Tells apart a change that finished, one the store could not confirm, and one that failed because of a bug.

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

export type Result = {
	outcome: "Done" | "Failed" | "Broken", -- Broken: the transform itself threw, so repeating it cannot help
	message: string?,
	inDoubt: boolean, -- a failed attempt had sent a new record, which may have landed or may land yet
}

local WRITE_ATTEMPTS = 5
local BACKOFF_SECONDS = 0.5
local BACKOFF_CAP_SECONDS = 4

local ProfileUpdate = {}

-- Yields. Done means the store answered: the last record `transform` returned was saved, or it returned nil.
function ProfileUpdate.run(deps: Deps, key: string, transform: (any) -> any?): Result
	local result: Result = { outcome = "Failed", message = nil, inDoubt = false }
	for attempt = 1, WRITE_ATTEMPTS do
		local bug: string? = nil
		local sent = false
		local ok, err = pcall(deps.storage.update, key, function(record: any): any?
			bug, sent = nil, false
			local ran, new = pcall(transform, record)
			if not ran then
				bug = tostring(new)
				return nil
			end
			sent = new ~= nil
			return new
		end)
		if bug then
			result.outcome, result.message = "Broken", bug
			return result
		elseif ok then
			result.outcome, result.message = "Done", nil
			return result
		end
		result.message = tostring(err)
		result.inDoubt = result.inDoubt or sent
		if attempt < WRITE_ATTEMPTS then
			local delaySeconds = math.min(BACKOFF_SECONDS * 2 ^ (attempt - 1), BACKOFF_CAP_SECONDS)
			deps.sleep(delaySeconds * (0.5 + deps.random()))
		end
	end
	return result
end

return ProfileUpdate
