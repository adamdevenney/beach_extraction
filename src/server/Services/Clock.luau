--!strict
-- Clock.luau: time, scheduling and random spread for the raid and profile services.
-- Exists so tests can replace these functions and simulate minutes of outages and timeouts instantly.

local rng = Random.new()

local Clock = {}

-- UTC seconds, comparable between servers.
function Clock.utc(): number
	return os.time()
end

-- The clock clients can read too, so deadlines mean the same on both sides.
function Clock.synced(): number
	return workspace:GetServerTimeNow()
end

function Clock.time(): number
	return os.clock()
end

function Clock.wait(seconds: number)
	task.wait(seconds)
end

function Clock.delay(seconds: number, action: (...any) -> ...any, ...: any)
	task.delay(seconds, action, ...)
end

function Clock.defer(action: (...any) -> ...any, ...: any)
	task.defer(action, ...)
end

function Clock.between(low: number, high: number): number
	return rng:NextNumber(low, high)
end

return Clock
