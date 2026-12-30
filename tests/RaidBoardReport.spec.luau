--!strict
-- RaidBoardReport.spec.luau: what a raid server may change on the board: ownership, order, occupants and closing.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local RaidBoardReport = require(Services.RaidBoardReport)

local request, allocate, cancel, expect = BoardHelpers.request, BoardHelpers.allocate, BoardHelpers.cancel, BoardHelpers.expect
local report, findRaid = BoardHelpers.report, BoardHelpers.raid

local T = 1798675200

-- One raid created by a duo (1, 2) and joined by solo players from 3 up to `players`.
local function started(players: number): (any, string, any)
	local pool = BoardHelpers.pool()
	local duo = request(1, { 1, 2 }, T)
	local raidId = expect(allocate(pool, duo, T), "Reserved").raidId
	for userId = 3, players do
		assert(expect(allocate(pool, request(userId, { userId }, T), T), "Reserved").raidId == raidId)
	end
	return pool, raidId, duo
end

local function close(pool: any, raidId: string, jobId: string, now: number): any
	return BoardHelpers.apply(pool, now, function(value)
		return RaidBoardReport.close(value, pool.name, raidId, jobId, now)
	end)
end

local cases = {}

function cases.seatBecomesAnOccupantInOneStep()
	local pool, raidId, duo = started(12)
	local arrival = { startedAt = T + 5, mix = { 0, 1, 0 }, settled = { { ticket = duo.ticket, userId = 1 } } }
	assert(#expect(report(pool, raidId, 1, T + 5, arrival), "Reported").revoked == 0, "nobody was counted twice")
	assert(expect(allocate(pool, request(20, { 20 }, T + 5), T + 5), "Reserved").created, "no place was freed")
	expect(report(pool, raidId, 1, T + 6, arrival), "Duplicate")
	local both =
		{ startedAt = T + 5, mix = { 0, 2, 0 }, settled = { { ticket = duo.ticket, userId = 1 }, { ticket = duo.ticket, userId = 2 } } }
	assert(#expect(report(pool, raidId, 2, T + 7, both), "Reported").revoked == 0)
	expect(allocate(pool, duo, T + 8), "Spent")
	assert(findRaid(pool, raidId).mix[2] == 2 and #findRaid(pool, raidId).tickets == 10)
end

function cases.departureFreesAPlace()
	local pool, raidId, duo = started(12)
	local settled = { { ticket = duo.ticket, userId = 1 }, { ticket = duo.ticket, userId = 2 } }
	expect(report(pool, raidId, 1, T + 5, { startedAt = T + 5, mix = { 0, 2, 0 }, settled = settled }), "Reported")
	expect(report(pool, raidId, 2, T + 9, { startedAt = T + 5, mix = { 0, 1, 0 }, settled = settled }), "Reported")
	assert(expect(allocate(pool, request(20, { 20 }, T + 9), T + 9), "Reserved").raidId == raidId)
end

-- The player was turned away or never spawned, so the seat goes and nobody is added.
function cases.turnedAwaySeatIsGivenBack()
	local pool, raidId, duo = started(2)
	expect(
		report(pool, raidId, 1, T + 5, { settled = { { ticket = duo.ticket, userId = 2 }, { ticket = "other", userId = 1 } } }),
		"Reported"
	)
	local ticket = findRaid(pool, raidId).tickets[1]
	assert(#ticket.users == 2 and #ticket.gone == 1 and ticket.gone[1] == 2)
end

function cases.onlyTheFirstServerIsHeard()
	local pool, raidId = started(2)
	expect(report(pool, raidId, 1, T + 5), "Reported")
	expect(report(pool, raidId, 2, T + 6, { jobId = "impostor", mix = { 12, 0, 0 } }), "NotOwner")
	expect(close(pool, raidId, "impostor", T + 6), "NotOwner")
	assert(findRaid(pool, raidId).jobId == "job" and findRaid(pool, raidId).mix[1] == 0)
end

function cases.aServerCannotSettleSeatsOfAnotherRaid()
	local pool, raidId, duo = started(2)
	local played = { { raidId = raidId, expiresAt = T + 90 } }
	local other = expect(allocate(pool, request(9, { 9 }, T, nil, played), T), "Reserved")
	assert(other.raidId ~= raidId)
	expect(report(pool, other.raidId, 1, T + 5, { settled = { { ticket = duo.ticket, userId = 1 } } }), "Reported")
	assert(findRaid(pool, raidId).tickets[1].gone == nil)
end

function cases.outOfOrderReportsAreIgnored()
	local pool, raidId = started(2)
	expect(report(pool, raidId, 3, T + 9, { startedAt = T + 5, mix = { 0, 2, 0 } }), "Reported")
	expect(report(pool, raidId, 2, T + 10, { startedAt = T + 5, mix = { 0, 1, 0 } }), "Stale")
	expect(report(pool, raidId, 3, T + 10, { startedAt = T + 5, mix = { 0, 0, 0 } }), "Duplicate")
	local raid = findRaid(pool, raidId)
	assert(raid.mix[2] == 2 and raid.leaseUntil == T + 49, "repeats must not extend the lease")
end

function cases.leaseRunsFromTheTimeItWasSent()
	local pool, raidId = started(2)
	expect(report(pool, raidId, 1, T + 30, { sentAt = T + 10 }), "Reported")
	assert(findRaid(pool, raidId).leaseUntil == T + 50)
	expect(report(pool, raidId, 2, T + 49.999, { sentAt = T + 9.999 }), "Stale")
	expect(report(pool, raidId, 2, T + 49.999, { sentAt = T + 10.5 }), "Reported")
	expect(report(pool, raidId, 3, T + 50.5), "NoRaid")
end

function cases.lateReportCannotReviveARaid()
	local pool, raidId = started(2)
	expect(report(pool, raidId, 1, T + 45), "NoRaid")
	expect(report(pool, "never-existed", 1, T), "NoRaid")
	local replacement = expect(allocate(pool, request(9, { 1 }, T + 45), T + 45), "Reserved")
	expect(report(pool, raidId, 2, T + 46), "NoRaid")
	assert(#pool.value.raids == 1 and pool.value.raids[1].id == replacement.raidId)
	assert(pool.value.raids[1].jobId == nil)
end

function cases.creationAndStartAreSeparateTimes()
	local pool, raidId = started(2)
	expect(report(pool, raidId, 1, T + 20), "Reported")
	assert(findRaid(pool, raidId).startedAt == nil, "a server without players has not started its raid")
	expect(report(pool, raidId, 2, T + 40, { startedAt = T + 38 }), "Reported")
	local raid = findRaid(pool, raidId)
	assert(raid.createdAt == T and raid.startedAt == T + 38)
	expect(report(pool, raidId, 3, T + 41, { startedAt = T + 39 }), "Contradictory")
	expect(report(pool, raidId, 3, T + 41), "Contradictory")
end

-- The server let in more people than the board had places for. It is right, so the newest whole party gives way.
function cases.overfullServerRevokesTheNewestParty()
	local pool, raidId, duo = started(11)
	local trimmed = request(12, { 12 }, T + 1)
	expect(allocate(pool, trimmed, T + 1), "Reserved")
	local settled = { { ticket = duo.ticket, userId = 1 } }
	local outcome = expect(report(pool, raidId, 1, T + 5, { startedAt = T + 5, mix = { 1, 1, 0 }, settled = settled }), "Reported")
	assert(#outcome.revoked == 1 and outcome.revoked[1].ticket == trimmed.ticket and outcome.revoked[1].users[1] == 12)
	expect(allocate(pool, trimmed, T + 6), "Spent")
	outcome = expect(report(pool, raidId, 2, T + 7, { startedAt = T + 5, mix = { 11, 1, 0 }, settled = settled }), "Reported")
	assert(#outcome.revoked == 10 and outcome.revoked[10].ticket == duo.ticket, "a party that has begun to arrive goes last")
	local parted = outcome.revoked[10]
	assert(#parted.users == 1 and parted.users[1] == 2 and #parted.party == 2, "the server can see who was separated from whom")
end

function cases.closingRevokesOpenSeats()
	local pool, raidId, duo = started(3)
	expect(close(pool, raidId, "job", T + 1), "NotOwner")
	expect(report(pool, raidId, 1, T + 2), "Reported")
	assert(#expect(close(pool, raidId, "job", T + 3), "Closed").revoked == 2)
	expect(close(pool, raidId, "job", T + 3), "Unchanged")
	expect(report(pool, raidId, 2, T + 4), "NoRaid")
	expect(allocate(pool, duo, T + 4), "Spent")
	expect(allocate(pool, request(9, { 1, 2 }, T + 4), T + 4), "Reserved")
end

function cases.raidRetiresOnceNobodyIsExpected()
	local pool, raidId = started(2)
	expect(report(pool, raidId, 1, T + 40), "Reported")
	expect(report(pool, raidId, 2, T + 75), "Reported")
	expect(report(pool, raidId, 3, T + 95, { startedAt = T + 20 }), "Retired")
	assert(#pool.value.raids == 0)
end

function cases.cancelledRaidIsGoneForItsServer()
	local pool, raidId, duo = started(2)
	expect(report(pool, raidId, 1, T + 5), "Reported")
	assert(expect(cancel(pool, duo, T + 6), "Cancelled").raidRemoved)
	expect(report(pool, raidId, 2, T + 7), "NoRaid")
end

function cases.malformedReportsAreRefused()
	local pool, raidId = started(2)
	for index, changes in
		{
			{ revision = 0 },
			{ revision = 1.5 },
			{ jobId = "" },
			{ sentAt = T + 6 },
			{ startedAt = T + 6 },
			{ mix = { 13, 0, 0 } },
			{ mix = { 5, 5, 5 } },
			{ mix = { -1, 0, 0 } },
			{ mix = { 1, 1 } },
			{ settled = { { ticket = 1, userId = 1 } } },
		} :: { any }
	do
		local outcome = report(pool, raidId, 1, T + 5, changes)
		assert(outcome.reason == "BadRequest", `report {index} gave {outcome.reason or outcome.kind}`)
	end
end

return cases
