--!strict
-- RaidBoardRetry.spec.luau: lost answers, repeats and new attempts. One wish to deploy never holds two reservations.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local MatchConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MatchConfig)
local State = require(Services.RaidBoardState)

local request, allocate, cancel, expect = BoardHelpers.request, BoardHelpers.allocate, BoardHelpers.cancel, BoardHelpers.expect
local report, verify, findRaid = BoardHelpers.report, BoardHelpers.verify, BoardHelpers.raid

local T = 1798675200

-- Adds solo travellers until the next one is refused.
local function fillBoard(pool: any, now: number): any
	for number = 1000, 3000 do
		local outcome = allocate(pool, request(number, { number }, now), now)
		if outcome.kind == "Refuse" then
			return expect(outcome, "BoardFull")
		end
	end
	error("the board never filled up")
end

local cases = {}

function cases.lostAnswerIsFoundAgain()
	local pool = BoardHelpers.pool()
	local ask = request(1, { 1, 2 }, T)
	local lost = expect(allocate(pool, ask, T), "Reserved")
	local stored = HttpService:JSONEncode(pool.value)
	for seconds = 1, 44 do
		local again = expect(allocate(pool, ask, T + seconds), "Reserved")
		assert(again.repeated and again.raidId == lost.raidId and again.arriveBy == lost.arriveBy)
	end
	assert(HttpService:JSONEncode(pool.value) == stored)
end

function cases.repeatsStopWhenTheTicketExpires()
	local pool = BoardHelpers.pool()
	local ask = request(1, { 1 }, T)
	expect(allocate(pool, ask, T), "Reserved")
	expect(allocate(pool, ask, T + 44.999), "Reserved")
	expect(allocate(pool, ask, T + 45), "Expired")
	assert(expect(allocate(pool, request(2, { 1 }, T + 45), T + 45), "Reserved").created)
	expect(allocate(pool, ask, T + 46), "Expired")
	expect(cancel(pool, ask, T + 46), "Unchanged")
	assert(#pool.value.raids == 1)
end

-- The answer is lost and the lobby gives up on it: cancel, then start again with a new ticket.
function cases.unresolvedRequestBecomesANewAttempt()
	for _, landed in { true, false } do
		local pool = BoardHelpers.pool()
		local old, new = request(1, { 1, 2 }, T), request(2, { 1, 2 }, T + 5)
		if landed then
			expect(allocate(pool, old, T), "Reserved")
			expect(allocate(pool, new, T + 5), "AlreadyReserved")
		end
		expect(cancel(pool, old, T + 5), "Cancelled")
		local mine = expect(allocate(pool, new, T + 5), "Reserved")
		expect(allocate(pool, old, T + 6), "Spent")
		expect(cancel(pool, old, T + 6), "Unchanged")
		assert(#pool.value.raids == 1 and #findRaid(pool, mine.raidId).tickets == 1)
	end
end

-- Without room for this, the late reservation could still land after the player has moved on.
function cases.fullBoardStillAcceptsCancellations()
	local pool = BoardHelpers.pool()
	local refused = fillBoard(pool, T)
	assert(refused.cost > MatchConfig.MAX_BOARD_BYTES and State.cost(pool.value) <= MatchConfig.MAX_BOARD_BYTES)
	for number = 1, 20 do
		expect(cancel(pool, request(number, { number }, T), T), "Cancelled")
	end
	assert(State.cost(pool.value) > MatchConfig.MAX_BOARD_BYTES, "past the limit for reservations")
	expect(allocate(pool, request(1, { 1 }, T), T), "Spent")
	expect(allocate(pool, request(5000, { 5000 }, T), T), "BoardFull")
end

function cases.fullBoardStillSettles()
	local pool = BoardHelpers.pool()
	fillBoard(pool, T)
	local raid = pool.value.raids[1]
	local settled = {}
	for _, ticket in raid.tickets do
		table.insert(settled, { ticket = ticket.id, userId = ticket.users[1] })
	end
	local cost = State.cost(pool.value)
	local changes = { jobId = BoardHelpers.id("10b", 1), startedAt = T + 0.1234567, mix = { 12, 0, 0 }, settled = settled }
	local outcome = expect(report(pool, raid.id, 2 ^ 53 - 1, T + 1, changes), "Reported")
	assert(#outcome.revoked == 0 and State.cost(pool.value) < cost)
	expect(cancel(pool, request(1012, { 1012 }, T), T + 1), "Cancelled")
	expect(allocate(pool, request(5000, { 5000 }, T + 1), T + 1), "Reserved")
end

-- The write that revoked them landed, but the server never saw the answer. Its repeat says only "Duplicate".
function cases.lostRevocationCanBeLookedUp()
	local pool = BoardHelpers.pool()
	local duo = request(1, { 1, 2 }, T)
	local raidId = expect(allocate(pool, duo, T), "Reserved").raidId
	local changes = { startedAt = T, mix = { 10, 1, 0 }, settled = { { ticket = duo.ticket, userId = 1 } } }
	expect(report(pool, raidId, 1, T, changes), "Reported")
	expect(verify(pool, raidId, duo.ticket, 2, T), "Admissible")
	changes.mix = { 11, 1, 0 }
	assert(expect(report(pool, raidId, 2, T + 1, changes), "Reported").revoked[1].users[1] == 2)
	expect(report(pool, raidId, 2, T + 2, changes), "Duplicate")
	expect(verify(pool, raidId, duo.ticket, 2, T + 2), "Spent")
	expect(allocate(pool, duo, T + 2), "Spent")
	expect(allocate(pool, request(2, { 2 }, T + 2), T + 2), "Reserved")
end

-- The report still names the player's first ticket. They have cancelled it since and hold another for the same raid.
function cases.delayedReportLeavesANewerReservation()
	local pool = BoardHelpers.pool()
	local old, new = request(1, { 1 }, T), request(2, { 1 }, T + 3)
	expect(allocate(pool, request(9, { 9 }, T), T), "Reserved")
	local raidId = expect(allocate(pool, old, T), "Reserved").raidId
	expect(cancel(pool, old, T + 2), "Cancelled")
	assert(expect(allocate(pool, new, T + 3), "Reserved").raidId == raidId)
	expect(report(pool, raidId, 1, T + 9, { sentAt = T + 1, settled = { { ticket = old.ticket, userId = 1 } } }), "Reported")
	expect(verify(pool, raidId, new.ticket, 1, T + 9), "Admissible")
	expect(report(pool, raidId, 2, T + 41.5, { sentAt = T + 1.5 }), "Stale")
end

return cases
