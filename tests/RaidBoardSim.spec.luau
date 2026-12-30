--!strict
-- RaidBoardSim.spec.luau: whole populations played through BoardSim, with the figures printed. ARCHITECTURE.md holds the full
-- table. These runs are the part of it that is quick enough for every test run.

local BoardSim = require(script.Parent.BoardSim)
local BoardSimStats = require(script.Parent.BoardSimStats)

local function check(players: number, burst: boolean, seconds: number, eager: boolean?): BoardSimStats.Stats
	local stats = BoardSim.run({ seed = players, players = players, seconds = seconds, burst = burst, eager = eager })
	print(BoardSimStats.describe(`{players} players {if burst then "at once" else "staggered"}{if eager then ", eager" else ""}`, stats))
	assert(BoardSimStats.total(stats.broken) == 0, `broken rule: {next(stats.broken)}`)
	assert(stats.unnecessary == 0 and stats.splits == 0 and stats.reentries == 0)
	for reason in stats.refused do
		assert(reason == "BoardFull", `refused with {reason}`)
	end
	assert(stats.started > 0 and stats.largest <= 24 * 1024)
	return stats
end

local cases = {}

function cases.onePlayer()
	assert(next(check(1, false, 900).refused) == nil)
end

function cases.lowPopulation()
	assert(next(check(8, false, 1800).refused) == nil)
	assert(next(check(8, true, 1800).refused) == nil)
end

function cases.mediumPopulation()
	assert(next(check(60, true, 900).refused) == nil)
end

function cases.highPopulation()
	local stats = check(400, false, 600)
	assert(next(stats.refused) == nil)
	assert(stats.arrived / stats.started > 8, "raids fill up when there are enough players")
end

-- More players at once than one key can serve. They are refused openly, and nobody loses a seat.
function cases.overloadIsRefusedOpenly()
	local stats = check(1500, true, 90)
	assert((stats.refused.BoardFull or 0) > 0 and stats.rejectedCost > 24 * 1024)
end

return cases
