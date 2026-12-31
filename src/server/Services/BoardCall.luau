--!strict
-- BoardCall.luau: runs one operation on a stored board: tries, back-off, deadline, and what is certain at the end.
-- Knows nothing about matchmaking except which refusals prove that an earlier, unanswered write can no longer matter.

local BoardMetrics = require(script.Parent.BoardMetrics)
local State = require(script.Parent.RaidBoardState)

export type Storage = {
	-- As MemoryStoreHashMap.UpdateAsync: returns what the transform returned last, and may run it many times.
	update: (key: string, transform: (unknown) -> unknown, expiration: number) -> unknown,
	read: (key: string) -> unknown,
}

export type Deps = {
	storage: Storage,
	now: () -> number, -- UTC seconds, compared between servers
	clock: () -> number, -- never goes back. Only for measuring
	delay: (number, () -> ()) -> (),
	random: () -> number, -- 0 to 1
}

export type Cause =
	"Throttled"
	| "Conflict" -- the service gave up after its own retries
	| "Memory" -- the experience has used up its memory quota
	| "Rejected" -- the same request can never succeed
	| "Unavailable"
	| "TimedOut"
	| "Stopping"

export type Result =
	-- The board's own answer. `recovered`: an earlier try may have done the work, so details such as `revoked` can be missing.
	{ kind: "Answered", outcome: State.Outcome, recovered: boolean }
	-- Nothing was written, and nothing from this call can still arrive.
	| { kind: "Unavailable", cause: Cause }
	-- It may have been written, or may still be. `outcome` is a later refusal that does not settle the question.
	| { kind: "Unknown", cause: Cause, outcome: State.Outcome? }
	-- A bug or a value the service will not take. Never retried.
	| { kind: "Fault", message: string, uncertain: boolean }

export type Step = (value: unknown, now: number) -> (State.Board?, State.Outcome)

export type Call = {
	key: string,
	seconds: number,
	readOnly: boolean,
	isNew: boolean, -- takes seats, so it is not started or written once the server is stopping
	stopped: () -> boolean,
	metrics: BoardMetrics.Metrics,
}

type Try = {
	ended: boolean, -- nobody is waiting for it any more
	offered: boolean, -- the service was given a board to write
	transforms: number,
	written: State.Board?,
	outcome: State.Outcome?,
	fault: string?,
	answer: unknown,
	problem: string?,
}

-- Names from the status codes in Roblox's memory store documentation. Anything else counts as a passing failure.
local CAUSES: { { text: string, cause: Cause } } = {
	{ text = "Throttled", cause = "Throttled" },
	{ text = "RequestsOverLimit", cause = "Throttled" },
	{ text = "UpdateConflict", cause = "Conflict" },
	{ text = "MemoryOverLimit", cause = "Memory" },
	{ text = "ValueSizeTooLarge", cause = "Rejected" },
	{ text = "InvalidRequest", cause = "Rejected" },
	{ text = "InvalidExpirationTime", cause = "Rejected" },
	{ text = "InvalidClientAccess", cause = "Rejected" },
	{ text = "UnpublishedPlace", cause = "Rejected" },
	{ text = "AccessDenied", cause = "Rejected" },
	{ text = "TransformCallbackFailed", cause = "Rejected" },
}

local RETRIED: { [Cause]: boolean } = { Throttled = true, Conflict = true, Unavailable = true }

-- Given after an unanswered write, these mean that time has ended it, or that the board has changed since it was read, so
-- the service will not accept it any more. Other refusals can come from the very board that write is still based on.
local CONCLUSIVE: { [State.RefuseReason]: boolean } =
	{ Spent = true, Expired = true, AlreadyReserved = true, NoRaid = true, NotOwner = true }

local BoardCall = {}

-- Renewed by every write. Nothing on a board is valid for longer than 45s after the write that put it there, so only a
-- board without any valid reservation or lease can disappear.
BoardCall.STORAGE_SECONDS = 120
BoardCall.MAX_TRIES = 3
BoardCall.BACKOFF_SECONDS = 0.5 -- doubles, and is shortened at random by up to half
BoardCall.DEFAULT_SECONDS = 3
BoardCall.MAX_SECONDS = 15

function BoardCall.cause(message: string): Cause
	for _, entry in CAUSES do
		if string.find(message, entry.text, 1, true) then
			return entry.cause
		end
	end
	return "Unavailable"
end

-- Whether this answer ends the doubt left by an earlier Unknown for the same request. Anything else leaves it as it was.
function BoardCall.settles(result: Result): boolean
	return result.kind == "Answered" and (result.outcome.kind ~= "Refuse" or CONCLUSIVE[result.outcome.reason] == true)
end

local function sleep(deps: Deps, seconds: number)
	local thread = coroutine.running()
	deps.delay(seconds, function()
		task.spawn(thread)
	end)
	coroutine.yield()
end

-- Returns whether `action` finished in time. A service call cannot be cancelled, so a late one just runs on.
local function finishes(deps: Deps, seconds: number, action: () -> ()): boolean
	local thread = coroutine.running()
	local finished, waiting = false, false
	local function resume()
		if waiting then
			waiting = false
			task.spawn(thread)
		end
	end
	task.spawn(function()
		action()
		finished = true
		resume()
	end)
	if not finished then
		waiting = true
		deps.delay(seconds, resume)
		coroutine.yield()
	end
	return finished
end

local function send(deps: Deps, call: Call, step: Step, try: Try)
	-- Everything from an earlier run is forgotten first: only the last run can be the one that was written.
	local function transform(value: unknown): unknown
		try.written, try.outcome, try.fault = nil, nil, nil
		try.transforms += 1
		BoardMetrics.add(call.metrics, "transforms")
		if try.ended or (call.isNew and call.stopped()) then
			return nil
		end
		local ok, written, outcome = pcall(step, value, deps.now())
		if not ok then
			try.fault = tostring(written)
			return nil
		end
		try.written, try.outcome = written, outcome
		try.offered = try.offered or written ~= nil
		return written
	end
	local ok, answer = pcall(function(): unknown
		if call.readOnly then
			return transform(deps.storage.read(call.key))
		end
		return deps.storage.update(call.key, transform, BoardCall.STORAGE_SECONDS)
	end)
	if try.ended then
		BoardMetrics.add(call.metrics, "late")
	elseif ok then
		try.answer = answer
	else
		try.problem = tostring(answer)
	end
end

local function causeOf(call: Call, try: Try, finished: boolean): Cause
	if not finished then
		return "TimedOut"
	elseif try.problem then
		return BoardCall.cause(try.problem)
	end
	return if call.isNew and call.stopped() then "Stopping" else "Unavailable"
end

function BoardCall.run(deps: Deps, call: Call, step: Step): Result
	local deadline = deps.clock() + math.min(call.seconds, BoardCall.MAX_SECONDS)
	local uncertain = false
	local cause: Cause = "TimedOut"
	for number = 1, BoardCall.MAX_TRIES do
		if call.isNew and call.stopped() then
			cause = "Stopping"
			break
		end
		local remaining = deadline - deps.clock()
		if remaining <= 0 then
			break
		end
		BoardMetrics.add(call.metrics, if number == 1 then "requests" else "retries")
		local try: Try = { ended = false, offered = false, transforms = 0 }
		local finished = finishes(deps, remaining, function()
			send(deps, call, step, try)
		end)
		try.ended = true
		call.metrics.transformsMax = math.max(call.metrics.transformsMax, try.transforms)
		if finished and try.fault then
			return { kind = "Fault", message = try.fault, uncertain = uncertain or (try.problem ~= nil and try.offered) }
		end
		-- A normal return settles this try: every earlier run in it lost to another write.
		local outcome = try.outcome
		if finished and not try.problem and outcome and (not try.written or try.answer ~= nil) then
			if try.written then
				BoardMetrics.size(call.metrics, State.cost(try.written))
			end
			local answered: Result = { kind = "Answered", outcome = outcome, recovered = uncertain }
			if uncertain and not BoardCall.settles(answered) then
				return { kind = "Unknown", cause = cause, outcome = outcome }
			end
			return answered
		end
		if not finished or try.problem or try.written then
			uncertain = uncertain or try.offered
		end
		cause = causeOf(call, try, finished)
		BoardMetrics.add(call.metrics, `cause.{cause}`)
		if cause == "Rejected" then
			return { kind = "Fault", message = try.problem or "", uncertain = uncertain }
		end
		local pause = BoardCall.BACKOFF_SECONDS * 2 ^ (number - 1) * (1 - deps.random() / 2)
		if not RETRIED[cause] or number == BoardCall.MAX_TRIES or call.stopped() or deps.clock() + pause >= deadline then
			break
		end
		sleep(deps, pause)
		if call.stopped() then
			break
		end
	end
	return if uncertain then { kind = "Unknown", cause = cause } else { kind = "Unavailable", cause = cause }
end

return BoardCall
