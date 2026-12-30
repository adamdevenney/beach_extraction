--!strict
-- RaidBoardLate.spec.luau: reservations that outlive the raid's listing, its standard admission or its server's lease.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local RaidBoardReport = require(Services.RaidBoardReport)
local RaidHistory = require(Services.RaidHistory)

local request, allocate, cancel, expect = BoardHelpers.request, BoardHelpers.allocate, BoardHelpers.cancel, BoardHelpers.expect
local report, verify, findRaid = BoardHelpers.report, BoardHelpers.verify, BoardHelpers.raid

local T = 1798675200 -- the raid starts here

-- An Open raid whose server has reported until `T + 70`, and a duo whose ticket was issued at `T + 74`.
local function travelling(): (any, string, any)
	local pool = BoardHelpers.pool()
	local raidId = expect(allocate(pool, request(1, { 1 }, T), T), "Reserved").raidId
	for revision = 1, 3 do
		expect(report(pool, raidId, revision, T + revision * 35 - 35, { startedAt = T, mix = { 1, 0, 0 } }), "Reported")
	end
	local late = request(2, { 2, 3 }, T + 74)
	local outcome = expect(allocate(pool, late, T + 74), "Reserved")
	assert(outcome.raidId == raidId and outcome.arriveBy == T + 119)
	return pool, raidId, late
end

local cases = {}

function cases.reservationFrom74IsGoodUntil119()
	local pool, raidId, late = travelling()
	expect(allocate(pool, request(3, { 9 }, T + 75, nil, nil), T + 75), "Reserved")
	assert(findRaid(pool, raidId) and #pool.value.raids == 2, "nobody new is sent there")
	assert(not expect(verify(pool, raidId, late.ticket, 2, T + 89.999), "Admissible").late)
	assert(expect(verify(pool, raidId, late.ticket, 2, T + 90), "Admissible").late)
	expect(report(pool, raidId, 4, T + 92, { startedAt = T, mix = { 1, 0, 0 } }), "Reported")
	assert(expect(verify(pool, raidId, late.ticket, 2, T + 94), "Admissible").arriveBy == T + 119)
	expect(verify(pool, raidId, late.ticket, 3, T + 118.999), "Admissible")
	expect(verify(pool, raidId, late.ticket, 3, T + 119), "Expired")
	expect(verify(pool, raidId, late.ticket, 3, T + 119.001), "Expired")
end

function cases.lateArrivalKeepsThePartysOtherSeat()
	local pool, raidId, late = travelling()
	local settled = { { ticket = late.ticket, userId = 2 } }
	local outcome = expect(report(pool, raidId, 4, T + 94, { startedAt = T, mix = { 1, 1, 0 }, settled = settled }), "Reported")
	assert(outcome.phase == "Unlisted" and #outcome.revoked == 0)
	expect(verify(pool, raidId, late.ticket, 2, T + 95), "Spent")
	expect(verify(pool, raidId, late.ticket, 3, T + 95), "Admissible")
	table.insert(settled, { ticket = late.ticket, userId = 3 })
	expect(report(pool, raidId, 5, T + 96, { startedAt = T, mix = { 1, 2, 0 }, settled = settled }), "Retired")
	assert(findRaid(pool, raidId) == nil, "kept only while someone was expected")
	expect(verify(pool, raidId, late.ticket, 3, T + 97), "Spent")
end

function cases.unusedLateReservationLetsTheRaidGo()
	local pool, raidId = travelling()
	expect(report(pool, raidId, 4, T + 100, { startedAt = T }), "Reported")
	expect(report(pool, raidId, 5, T + 118.999, { startedAt = T }), "Reported")
	expect(report(pool, raidId, 6, T + 119, { startedAt = T }), "NoRaid")
end

function cases.nothingElseGetsPastVerification()
	local pool, raidId, late = travelling()
	expect(verify(pool, raidId, late.ticket, 2, T + 94, "other"), "NotOwner")
	expect(verify(pool, "elsewhere", late.ticket, 2, T + 94), "WrongRaid")
	expect(verify(pool, raidId, late.ticket, 9, T + 94), "WrongPlayer")
	expect(verify(pool, raidId, "invented", 2, T + 94), "NoTicket")
	expect(verify(pool, raidId, "", 2, T + 94), "BadRequest")
	assert(
		RaidBoardReport.verify("damaged", pool.name, { raidId = raidId, jobId = "job", ticket = late.ticket, userId = 2 }, T).kind
			== "Refuse"
	)
	expect(cancel(pool, late, T + 94, { 2 }), "Cancelled")
	expect(verify(pool, raidId, late.ticket, 2, T + 94), "Spent")
	expect(verify(pool, raidId, late.ticket, 3, T + 94), "Admissible")
	assert(expect(cancel(pool, late, T + 95), "Cancelled").raidRemoved, "that was the last one expected")
	expect(verify(pool, raidId, late.ticket, 3, T + 95), "Spent")
end

function cases.closedServerAdmitsNobody()
	local pool, raidId, late = travelling()
	BoardHelpers.apply(pool, T + 94, function(value)
		return RaidBoardReport.close(value, pool.name, raidId, "job", T + 94)
	end)
	expect(verify(pool, raidId, late.ticket, 2, T + 95), "Spent")
	expect(allocate(pool, late, T + 95), "Spent")
end

-- The board could not be reached for 40s. The server is still there, and so are the people travelling to it.
function cases.lapsedLeaseEndsTheListingButNotReservations()
	local pool = BoardHelpers.pool()
	local first = request(1, { 1 }, T)
	local raidId = expect(allocate(pool, first, T), "Reserved").raidId
	expect(report(pool, raidId, 1, T + 1, { startedAt = T + 1 }), "Reported")
	local second = request(2, { 2 }, T + 40)
	assert(expect(allocate(pool, second, T + 40.999), "Reserved").live)
	assert(expect(allocate(pool, request(3, { 3 }, T + 41), T + 41), "Reserved").created)
	assert(not expect(allocate(pool, second, T + 41), "Reserved").live)
	expect(verify(pool, raidId, second.ticket, 2, T + 50), "Admissible")
	local back = expect(report(pool, raidId, 2, T + 50, { startedAt = T + 1, mix = { 1, 0, 0 } }), "Reported")
	assert(back.phase == "Unlisted" and findRaid(pool, raidId).leaseUntil == T + 41, "it settles seats but is never offered again")
	expect(verify(pool, raidId, second.ticket, 2, T + 84.999), "Admissible")
	local settled = { { ticket = second.ticket, userId = 2 } }
	expect(report(pool, raidId, 3, T + 84.999, { startedAt = T + 1, mix = { 2, 0, 0 }, settled = settled }), "Retired")
end

-- The first server crashed. Roblox starts another one under the same reserved server id.
function cases.restartedServerCannotTakeOverReservations()
	local pool, raidId, late = travelling()
	expect(report(pool, raidId, 1, T + 80, { jobId = "restarted", startedAt = T + 80 }), "NotOwner")
	expect(verify(pool, raidId, late.ticket, 2, T + 80, "restarted"), "NotOwner")
end

-- With the history the raid is never chosen again. Without it the listing would end 30s before the history does.
function cases.historyOutlastsTheListing()
	local history = assert(RaidHistory.record({}, "4a1d0000-0000-4000-8000-000000000001", T, T + 20))
	for _, after in { 20, 74.999, 75, 90, 104.999, 105, 119 } do
		local pool = BoardHelpers.pool()
		local raidId = expect(allocate(pool, request(1, { 1 }, T), T), "Reserved").raidId
		assert(raidId == history[1].raidId)
		for revision = 1, 4 do
			local at = (revision - 1) * 35
			if at <= after then
				report(pool, raidId, revision, T + at, { startedAt = T })
			end
		end
		local now = T + after
		local mine = expect(allocate(pool, request(2, { 2 }, now, nil, history), now), "Reserved")
		assert(mine.raidId ~= raidId, `sent back after {after}s`)
		expect(cancel(pool, request(2, { 2 }, now), now), "Cancelled")
		local stranger = expect(allocate(pool, request(3, { 3 }, now, nil, nil), now), "Reserved")
		assert((stranger.raidId == raidId) == (after < 75), `offered to others after {after}s`)
	end
	assert(#assert(RaidHistory.record({}, "late", T, T + 105)) == 0, "arriving this late needs no entry")
end

-- Killed at once, sixteen times in a row, with a new raid every 7s. Nothing blocks them and no raid comes twice.
function cases.rapidRedeploymentIsNeverBlocked()
	local pool = BoardHelpers.pool()
	local history: any, seen = {}, {}
	for attempt = 1, 40 do
		local now = T + attempt * 7
		local ask = request(attempt, { 1 }, now, nil, history)
		local raidId = expect(allocate(pool, ask, now), "Reserved").raidId
		assert(not seen[raidId], "sent back")
		seen[raidId] = true
		local settled = { { ticket = ask.ticket, userId = 1 } }
		expect(report(pool, raidId, 1, now, { startedAt = now, settled = settled }), "Reported")
		history = assert(RaidHistory.record(history, raidId, now, now))
	end
end

return cases
