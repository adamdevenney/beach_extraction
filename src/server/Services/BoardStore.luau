--!strict
-- BoardStore.luau: one matchmaking pool as every server sees it. Runs the RaidBoard rules on the board they share.
-- Yields. Never makes ids: the caller repeats a request with the ids and times it had at first. Nothing in the game uses it yet.

local BoardCall = require(script.Parent.BoardCall)
local BoardMetrics = require(script.Parent.BoardMetrics)
local RaidBoard = require(script.Parent.RaidBoard)
local RaidBoardReport = require(script.Parent.RaidBoardReport)
local Schema = require(script.Parent.RaidBoardSchema)

export type Result = BoardCall.Result

-- `seconds` is how long the caller will wait, retries included.
export type BoardStore = {
	pool: string,
	metrics: BoardMetrics.Metrics,
	allocate: (request: RaidBoard.Request, seconds: number?) -> Result,
	cancel: (request: RaidBoard.Cancellation, seconds: number?) -> Result,
	report: (report: RaidBoardReport.Report, seconds: number?) -> Result, -- register, heartbeat, arrival, departure
	close: (raidId: string, jobId: string, seconds: number?) -> Result,
	verify: (seat: RaidBoardReport.Seat, seconds: number?) -> Result, -- only reads, so it is never Unknown
	expire: (seconds: number?) -> Result,
	stop: () -> (), -- the server is closing: no new seats and no retries. Everything else still gets one try
}

local MAX_KEY_LENGTH = 128

local BoardStore = {}

-- Nil when that destination cannot be played.
function BoardStore.new(deps: BoardCall.Deps, destinationId: string, protocolVersion: number, matchmakingType: string): BoardStore?
	local found = RaidBoard.pool(destinationId, protocolVersion, matchmakingType)
	if not found or #found > MAX_KEY_LENGTH then
		return nil
	end
	local pool: string = found
	local metrics = BoardMetrics.new()
	local stopping = false

	local function stopped(): boolean
		return stopping
	end

	local function perform(name: string, seconds: number?, step: BoardCall.Step): Result
		local startedAt = deps.clock()
		BoardMetrics.add(metrics, `operation.{name}`)
		local result = BoardCall.run(deps, {
			key = pool,
			seconds = seconds or BoardCall.DEFAULT_SECONDS,
			readOnly = name == "verify",
			isNew = name == "allocate",
			stopped = stopped,
			metrics = metrics,
		}, step)
		BoardMetrics.elapsed(metrics, deps.clock() - startedAt)
		BoardMetrics.add(metrics, `result.{result.kind}`)
		if result.kind == "Answered" then
			local outcome = result.outcome
			BoardMetrics.add(metrics, if outcome.kind == "Refuse" then `refuse.{outcome.reason}` else `outcome.{outcome.kind}`)
		end
		return result
	end

	-- Each request is copied, so that every try sends the same one whatever the caller does meanwhile.
	return {
		pool = pool,
		metrics = metrics,
		allocate = function(request, seconds)
			local asked: RaidBoard.Request = Schema.copy(request)
			return perform("allocate", seconds, function(value, now)
				return RaidBoard.allocate(value, pool, asked, now)
			end)
		end,
		cancel = function(request, seconds)
			local asked: RaidBoard.Cancellation = Schema.copy(request)
			return perform("cancel", seconds, function(value, now)
				return RaidBoard.cancel(value, pool, asked, now)
			end)
		end,
		report = function(report, seconds)
			local sent: RaidBoardReport.Report = Schema.copy(report)
			return perform("report", seconds, function(value, now)
				return RaidBoardReport.report(value, pool, sent, now)
			end)
		end,
		close = function(raidId, jobId, seconds)
			return perform("close", seconds, function(value, now)
				return RaidBoardReport.close(value, pool, raidId, jobId, now)
			end)
		end,
		verify = function(seat, seconds)
			local asked: RaidBoardReport.Seat = Schema.copy(seat)
			return perform("verify", seconds, function(value, now)
				return nil, RaidBoardReport.verify(value, pool, asked, now)
			end)
		end,
		expire = function(seconds)
			return perform("expire", seconds, function(value, now)
				return RaidBoard.expire(value, pool, now)
			end)
		end,
		stop = function()
			stopping = true
		end,
	}
end

return BoardStore
