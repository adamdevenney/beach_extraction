--!strict
-- MatchRelease.luau: gives seats back, and repeats that until it is certain or the seats are over by themselves.
-- Seats are named by their ticket, so a late cancellation cannot touch a newer reservation of the same players.

local BoardCall = require(script.Parent.BoardCall)
local BoardMetrics = require(script.Parent.BoardMetrics)
local BoardStore = require(script.Parent.BoardStore)
local MatchPolicy = require(script.Parent.MatchPolicy)
local MatchSearch = require(script.Parent.MatchSearch)
local RaidBoard = require(script.Parent.RaidBoard)

-- Left: the server is closing, and the seats end by themselves within RELEASE_SECONDS.
export type Ending = "Settled" | "Expired" | "Left"

export type Release = {
	metrics: BoardMetrics.Metrics, -- its times are of whole releases, not of single calls
	start: (store: BoardStore.BoardStore, seats: RaidBoard.Cancellation, done: (Ending) -> ()) -> (),
	count: () -> number,
	close: (deadline: number) -> (), -- on the measuring clock. One more try for each release, now
}

local MatchRelease = {}

function MatchRelease.new(deps: MatchSearch.Deps): Release
	local metrics = BoardMetrics.new()
	local count = 0
	local closeBy: number? = nil
	local sleeping: { [thread]: () -> () } = {}

	local function pause(seconds: number)
		local thread = coroutine.running()
		local function wake()
			if sleeping[thread] == wake then
				sleeping[thread] = nil
				task.spawn(thread)
			end
		end
		sleeping[thread] = wake
		deps.delay(seconds, wake)
		coroutine.yield()
	end

	local function work(store: BoardStore.BoardStore, seats: RaidBoard.Cancellation): Ending
		local overAt = seats.issuedAt + MatchPolicy.RELEASE_SECONDS
		local tries = 0
		while deps.now() < overAt do
			local closing = closeBy
			local seconds = math.min(MatchPolicy.OPERATION_SECONDS, overAt - deps.now())
			if closing then
				seconds = math.min(seconds, closing - deps.clock())
			end
			if seconds <= 0 then
				return "Left"
			end
			tries += 1
			BoardMetrics.add(metrics, "tries")
			if BoardCall.settles(store.cancel(seats, seconds)) then
				return "Settled"
			elseif closing then
				return "Left"
			elseif not closeBy then
				pause(math.min(MatchPolicy.repeatAfter(tries, deps.random()), math.max(overAt - deps.now(), 0)))
			end
		end
		return "Expired"
	end

	return {
		metrics = metrics,
		start = function(store, seats, done)
			count += 1
			BoardMetrics.add(metrics, "releases")
			task.spawn(function()
				local startedAt = deps.clock()
				local ran, ending = pcall(work, store, seats)
				count -= 1
				BoardMetrics.elapsed(metrics, deps.clock() - startedAt)
				BoardMetrics.add(metrics, if ran then `ending.{ending}` else "ending.Broken")
				done(if ran then ending else "Left")
			end)
		end,
		count = function()
			return count
		end,
		close = function(deadline)
			closeBy = deadline
			for _, wake in table.clone(sleeping) do
				wake()
			end
		end,
	}
end

return MatchRelease
