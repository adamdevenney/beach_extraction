--!strict
-- RaidRanking.spec.luau: which raid a party is sent to, and which it must not return to.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local MatchConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MatchConfig)
local RaidHistory = require(Services.RaidHistory)
local RaidRanking = require(Services.RaidRanking)

local request, allocate, expect = BoardHelpers.request, BoardHelpers.allocate, BoardHelpers.expect

local T = 1798675200

local function raid(id: string, mix: { number }, changes: { [string]: any }?): any
	local result: any = { id = id, createdAt = T, startedAt = T, leaseUntil = T + 40, jobId = "job", revision = 1, mix = mix, tickets = {} }
	for key, value in changes or {} do
		result[key] = value
	end
	return result
end

-- Stored in every rotation, because the order must not matter.
local function expectChoice(raids: { any }, partySize: number, id: string?, played: { [string]: boolean }?)
	for _ = 1, #raids do
		table.insert(raids, table.remove(raids, 1))
		local chosen = RaidRanking.choose(raids, partySize, played or {}, T + 1)
		local actual = if chosen then chosen.id else nil
		assert(actual == id, `party of {partySize}: expected {id}, got {actual}`)
	end
end

local cases = {}

function cases.similarPartiesComeFirst()
	local raids = { raid("solos", { 4, 0, 0 }), raid("duos", { 0, 6, 0 }), raid("trios", { 0, 0, 9 }) }
	expectChoice(raids, 1, "solos")
	expectChoice(raids, 2, "duos")
	expectChoice(raids, 3, "trios")
end

function cases.reservedSeatsCountTowardsTheMix()
	local travelling = { { id = "t", expiresAt = T + 40, users = { 1, 2, 3 }, gone = { 1 } } }
	expectChoice({ raid("a", { 0, 0, 0 }, { tickets = travelling }), raid("b", { 2, 0, 0 }) }, 3, "a")
	expectChoice({ raid("a", { 0, 0, 0 }, { tickets = travelling }), raid("b", { 2, 0, 0 }) }, 1, "b")
end

function cases.fullerRaidWinsAmongSimilarOnes()
	expectChoice({ raid("a", { 3, 0, 0 }), raid("b", { 8, 0, 0 }), raid("c", { 5, 0, 0 }) }, 1, "b")
	expectChoice({ raid("pure", { 1, 0, 0 }), raid("mostly", { 8, 0, 3 }) }, 1, "pure")
	expectChoice({ raid("pure", { 1, 0, 0 }), raid("mostly", { 9, 2, 0 }) }, 1, "mostly")
end

function cases.mixedRaidsAreUsedWhenThereIsNothingCloser()
	expectChoice({ raid("trios", { 0, 0, 9 }) }, 1, "trios")
	expectChoice({ raid("solos", { 9, 0, 0 }) }, 3, "solos")
	local pool = BoardHelpers.pool()
	local first = expect(allocate(pool, request(1, { 1, 2, 3 }, T), T), "Reserved")
	for index = 2, 5 do
		assert(expect(allocate(pool, request(index, { index * 10 }, T), T), "Reserved").raidId == first.raidId)
	end
end

function cases.anEmptyRaidIsTheLastChoice()
	expectChoice({ raid("empty", { 0, 0, 0 }), raid("trios", { 0, 0, 9 }) }, 1, "trios")
	expectChoice({ raid("empty", { 0, 0, 0 }) }, 1, "empty")
end

function cases.tiesAreBrokenTheSameWayEveryTime()
	expectChoice({ raid("a", { 2, 0, 0 }, { startedAt = T - 9 }), raid("b", { 2, 0, 0 }, { startedAt = T - 3 }) }, 1, "b")
	local starting = raid("c", { 2, 0, 0 })
	starting.startedAt = nil
	expectChoice({ starting, raid("b", { 2, 0, 0 }) }, 1, "c")
	expectChoice({ raid("a", { 2, 0, 0 }), raid("b", { 2, 0, 0 }, { createdAt = T - 1 }) }, 1, "b")
	expectChoice({ raid("c", { 2, 0, 0 }), raid("a", { 2, 0, 0 }), raid("b", { 2, 0, 0 }) }, 1, "a")
end

function cases.ineligibleRaidsAreNeverChosen()
	expectChoice({ raid("full", { 12, 0, 0 }) }, 1, nil)
	expectChoice({ raid("tight", { 10, 0, 0 }) }, 3, nil)
	expectChoice({ raid("lapsed", { 1, 0, 0 }, { leaseUntil = T + 1 }) }, 1, nil)
	expectChoice({ raid("closing", { 1, 0, 0 }, { startedAt = T - 74 }) }, 1, nil)
	expectChoice({ raid("last", { 1, 0, 0 }, { startedAt = T - 73.999 }) }, 1, "last")
	expectChoice({ raid("played", { 1, 0, 0 }) }, 1, nil, { played = true })
end

-- The player was in A, then in B. Remembering only the last raid would send them back to A.
function cases.neverBackIntoEitherOfTwoRecentRaids()
	local pool = BoardHelpers.pool()
	local a = expect(allocate(pool, request(1, { 91 }, T), T), "Reserved").raidId
	local playedA = { { raidId = a, expiresAt = T + 40 } }
	local b = expect(allocate(pool, request(2, { 92 }, T, nil, playedA), T), "Reserved").raidId
	assert(a ~= b)
	local history: any = RaidHistory.record(assert(RaidHistory.record({}, a, T, T)), b, T, T)
	local third = expect(allocate(pool, request(3, { 7 }, T, nil, history), T), "Reserved")
	assert(third.created and third.raidId ~= a and third.raidId ~= b)
end

function cases.oneMembersHistoryKeepsTheWholePartyOut()
	local pool = BoardHelpers.pool()
	local a = expect(allocate(pool, request(1, { 91 }, T), T), "Reserved").raidId
	local trio = request(2, { 5, 6, 7 }, T)
	trio.members[3].played = { { raidId = a, expiresAt = T + 10 } }
	local outcome = expect(allocate(pool, trio, T), "Reserved")
	assert(outcome.created and #outcome.users == 3)
	local later = request(3, { 8 }, T + 10, nil, { { raidId = a, expiresAt = T + 10 }, { raidId = outcome.raidId, expiresAt = T + 11 } })
	assert(expect(allocate(pool, later, T + 10), "Reserved").raidId == a, "an exclusion ends at its exact expiry")
end

-- Nothing was recorded, because the player never entered the raid.
function cases.failedDeploymentIsNotParticipation()
	local pool = BoardHelpers.pool()
	local a = expect(allocate(pool, request(1, { 91 }, T), T), "Reserved").raidId
	local failed = request(2, { 5 }, T)
	assert(expect(allocate(pool, failed, T), "Reserved").raidId == a)
	expect(BoardHelpers.cancel(pool, failed, T + 5), "Cancelled")
	assert(expect(allocate(pool, request(3, { 5 }, T + 6), T + 6), "Reserved").raidId == a)
end

function cases.historyIsBoundedAndExpires()
	local history: any = {}
	for index = 1, MatchConfig.MAX_PLAYED do
		history = assert(RaidHistory.record(history, `raid{index}`, T + index, T + index))
	end
	assert(RaidHistory.record(history, "extra", T + 20, T + 20) == nil, "a live entry must never be dropped")
	assert(#assert(RaidHistory.record(history, "raid1", T + 20, T + 20)) == MatchConfig.MAX_PLAYED)
	expect(allocate(BoardHelpers.pool(), request(1, { 1 }, T + 20, nil, history), T + 20), "TooManyRecentRaids")
	local freed = T + 1 + MatchConfig.PLAYED_SECONDS
	assert(#RaidHistory.live(history, freed - 0.001) == MatchConfig.MAX_PLAYED)
	assert(#assert(RaidHistory.record(history, "extra", freed, freed)) == MatchConfig.MAX_PLAYED)
	expect(allocate(BoardHelpers.pool(), request(1, { 1 }, freed, nil, history), freed), "Reserved")
end

function cases.repeatingAHistoryEntryNeverShortensIt()
	local history: any = assert(RaidHistory.record({}, "a", T + 10, T + 10))
	history = assert(RaidHistory.record(history, "a", T, T + 10))
	assert(#history == 1 and history[1].expiresAt == T + 10 + MatchConfig.PLAYED_SECONDS)
	assert(#assert(RaidHistory.record({}, "old", T - 500, T)) == 0)
end

return cases
