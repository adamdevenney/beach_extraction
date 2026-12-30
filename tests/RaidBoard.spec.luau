--!strict
-- RaidBoard.spec.luau: reserving and giving back seats: capacity, parties, repeated tickets, cancellation and expiry.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local RaidBoard = require(Services.RaidBoard)

local request, allocate, cancel, expect = BoardHelpers.request, BoardHelpers.allocate, BoardHelpers.cancel, BoardHelpers.expect
local report, findRaid = BoardHelpers.report, BoardHelpers.raid

local T = 1798675200

-- Fills one Starting raid with solo players 1..count and returns its id.
local function fill(pool: any, count: number): string
	local raidId = ""
	for index = 1, count do
		raidId = expect(allocate(pool, request(index, { index }, T), T), "Reserved").raidId
	end
	return raidId
end

local cases = {}

function cases.emptyBoardCreatesAStartingRaid()
	local pool = BoardHelpers.pool()
	local first = request(1, { 10, 11 }, T)
	local outcome = expect(allocate(pool, first, T), "Reserved")
	local raid = findRaid(pool, first.newRaidId)
	assert(outcome.created and outcome.raidId == first.newRaidId and #outcome.users == 2 and outcome.arriveBy == T + 45)
	assert(raid.createdAt == T and raid.startedAt == nil and raid.leaseUntil == T + 45)
end

-- Every lobby read the empty board first. UpdateAsync runs the losers again on the winner's board.
function cases.simultaneousCreatorsShareOneRaid()
	local pool = BoardHelpers.pool()
	for index = 1, 4 do
		local stale = RaidBoard.allocate(nil, pool.name, request(index, { index }, T), T)
		assert(stale and #stale.raids == 1)
	end
	fill(pool, 4)
	assert(#pool.value.raids == 1 and #pool.value.raids[1].tickets == 4)
end

function cases.transformFollowsTheNewerBoard()
	local pool = BoardHelpers.pool()
	local mine = request(50, { 50 }, T)
	fill(pool, 11)
	local _, before = RaidBoard.allocate(pool.value, pool.name, mine, T)
	expect(allocate(pool, request(12, { 12 }, T), T), "Reserved")
	local _, after = RaidBoard.allocate(pool.value, pool.name, mine, T)
	assert(before.kind == "Reserved" and not before.created and after.kind == "Reserved" and after.created)
end

function cases.capacityIsExact()
	local pool = BoardHelpers.pool()
	local first = fill(pool, 10)
	local trio = expect(allocate(pool, request(20, { 20, 21, 22 }, T), T), "Reserved")
	assert(trio.created and trio.raidId ~= first, "a trio must not take two places or be split")
	local duo = expect(allocate(pool, request(30, { 30, 31 }, T, nil, { { raidId = trio.raidId, expiresAt = T + 9 } }), T), "Reserved")
	assert(duo.raidId == first, "a duo fits exactly")
	assert(expect(allocate(pool, request(40, { 40 }, T), T), "Reserved").raidId ~= first)
end

function cases.partySizesOneToThree()
	for size = 1, 3 do
		local pool, users = BoardHelpers.pool(), {}
		for index = 1, size do
			table.insert(users, index)
		end
		assert(#expect(allocate(pool, request(1, users, T), T), "Reserved").users == size)
		assert(#pool.value.raids[1].tickets == 1)
	end
end

function cases.malformedRequestsAreRefused()
	local pool = BoardHelpers.pool()
	local bad = {
		request(1, {}, T),
		request(1, { 1, 2, 3, 4 }, T),
		request(1, { 1, 1 }, T),
		request(1, { 0 }, T),
		request(1, { 1.5 }, T),
		request(1, { 0 / 0 }, T),
		request(1, { "1" } :: any, T),
		request(1, { 1 }, T + 1),
		request(1, { 1 }, T, { ticket = "" }),
		request(1, { 1 }, T, { ticket = string.rep("a", 37) }),
		request(1, { 1 }, T, { ticket = 'a"b' }),
		request(1, { 1 }, T, { newRaidId = 5 }),
		request(1, { 1 }, T, { members = { { userId = 1 } } }),
		request(1, { 1 }, T, nil, { { raidId = "x" } }),
	}
	for index, entry in bad do
		local outcome = allocate(pool, entry, T)
		assert(outcome.reason == "BadRequest" and pool.value == nil, `request {index} gave {outcome.reason or outcome.kind}`)
	end
end

function cases.repeatedTicketReservesOnce()
	local pool = BoardHelpers.pool()
	local first = request(1, { 1, 2 }, T)
	expect(allocate(pool, first, T), "Reserved")
	local again = expect(allocate(pool, request(1, { 2, 1 }, T, { newRaidId = "another" }), T + 5), "Reserved")
	assert(again.repeated and not again.created and again.raidId == first.newRaidId and #pool.value.raids[1].tickets == 1)
end

function cases.contradictoryTicketIsRefused()
	local pool = BoardHelpers.pool()
	expect(allocate(pool, request(1, { 1, 2 }, T), T), "Reserved")
	expect(allocate(pool, request(1, { 1 }, T), T), "Contradictory")
	expect(allocate(pool, request(1, { 1, 3 }, T), T), "Contradictory")
	expect(allocate(pool, request(1, { 1, 2, 3 }, T), T), "Contradictory")
	expect(allocate(pool, request(1, { 1, 2 }, T + 1), T + 1), "Contradictory")
	expect(cancel(pool, request(1, { 1, 2 }, T + 1), T + 1), "Contradictory")
end

function cases.onePlayerHoldsOneReservation()
	local pool = BoardHelpers.pool()
	expect(allocate(pool, request(1, { 1, 2 }, T), T), "Reserved")
	expect(allocate(pool, request(2, { 1 }, T), T), "AlreadyReserved")
	expect(allocate(pool, request(3, { 3, 4, 2 }, T), T), "AlreadyReserved")
	assert(#pool.value.raids == 1)
	expect(allocate(pool, request(2, { 1 }, T + 45), T + 45), "Reserved")
end

function cases.oneMemberCanLeaveAParty()
	local pool = BoardHelpers.pool()
	local trio = request(1, { 1, 2, 3 }, T)
	expect(allocate(pool, trio, T), "Reserved")
	assert(expect(cancel(pool, trio, T, { 2 }), "Cancelled").released == 1)
	expect(cancel(pool, trio, T, { 2 }), "Unchanged")
	expect(cancel(pool, trio, T, { 9 }), "WrongPlayer")
	local again = expect(allocate(pool, trio, T), "Reserved")
	assert(again.repeated and #again.users == 2 and not table.find(again.users, 2))
	expect(allocate(pool, request(2, { 2 }, T), T), "Reserved")
end

function cases.cancellingEveryoneRemovesAnEmptyStartingRaid()
	local pool = BoardHelpers.pool()
	local duo = request(1, { 1, 2 }, T)
	expect(allocate(pool, duo, T), "Reserved")
	assert(not expect(cancel(pool, duo, T, { 1 }), "Cancelled").raidRemoved)
	assert(expect(cancel(pool, duo, T, { 2 }), "Cancelled").raidRemoved and #pool.value.raids == 0)
	expect(cancel(pool, duo, T), "Unchanged")
	expect(allocate(pool, duo, T + 1), "Spent")
	expect(allocate(pool, duo, T + 45), "Expired")
end

function cases.cancellingKeepsARaidOthersNeed()
	local pool = BoardHelpers.pool()
	local first = request(1, { 1 }, T)
	expect(allocate(pool, first, T), "Reserved")
	expect(allocate(pool, request(2, { 2 }, T), T), "Reserved")
	assert(not expect(cancel(pool, first, T), "Cancelled").raidRemoved and findRaid(pool, first.newRaidId))
	expect(report(pool, first.newRaidId, 1, T + 1, { startedAt = T + 1 }), "Reported")
	assert(not expect(cancel(pool, request(2, { 2 }, T), T + 2), "Cancelled").raidRemoved, "an Open raid belongs to its server")
end

function cases.staleCancellationLeavesTheNewerReservation()
	local pool = BoardHelpers.pool()
	local old, new = request(1, { 1 }, T), request(2, { 1 }, T + 3)
	expect(allocate(pool, old, T), "Reserved")
	expect(cancel(pool, old, T + 2), "Cancelled")
	expect(allocate(pool, new, T + 3), "Reserved")
	expect(cancel(pool, old, T + 4), "Unchanged")
	expect(cancel(pool, old, T + 4, { 1 }), "Unchanged")
	assert(#findRaid(pool, new.newRaidId).tickets == 1)
end

-- The answer to a reservation was lost, so the lobby cancels. The reservation must not land afterwards.
function cases.cancellationCanOvertakeItsReservation()
	local pool = BoardHelpers.pool()
	local lost = request(1, { 1 }, T)
	expect(cancel(pool, lost, T, { 1 }), "NoTicket")
	assert(expect(cancel(pool, lost, T), "Cancelled").released == 0)
	expect(allocate(pool, lost, T + 1), "Spent")
	expect(allocate(pool, request(2, { 1 }, T + 1), T + 1), "Reserved")
end

function cases.seatsExpireAtTheExactTime()
	local pool = BoardHelpers.pool()
	local raidId = fill(pool, 12)
	expect(report(pool, raidId, 1, T + 30), "Reported")
	local late = request(20, { 20 }, T + 40)
	assert(expect(allocate(pool, late, T + 44.999), "Reserved").created, "still full")
	expect(cancel(pool, late, T + 44.999), "Cancelled")
	local after = expect(allocate(pool, request(21, { 20 }, T + 45), T + 45), "Reserved")
	assert(after.raidId == raidId and #pool.value.raids[1].tickets == 1)
end

function cases.startingLeaseEndsAtTheExactTime()
	local pool = BoardHelpers.pool()
	local first, second = request(1, { 1 }, T), request(2, { 2 }, T + 44)
	expect(allocate(pool, first, T), "Reserved")
	assert(expect(allocate(pool, second, T + 44.999), "Reserved").raidId == first.newRaidId)
	assert(expect(allocate(pool, request(3, { 3 }, T + 45), T + 45), "Reserved").created)
	local again = expect(allocate(pool, second, T + 45), "Reserved")
	assert(again.raidId == first.newRaidId and not again.live, "still reserved, but its server never answered")
end

function cases.listingEndsAtTheExactTime()
	local pool = BoardHelpers.pool()
	local raidId = fill(pool, 1)
	expect(report(pool, raidId, 1, T + 10, { startedAt = T + 10 }), "Reported")
	expect(report(pool, raidId, 2, T + 50, { startedAt = T + 10 }), "NoRaid")
	pool = BoardHelpers.pool()
	raidId = fill(pool, 1)
	expect(report(pool, raidId, 1, T + 10, { startedAt = T + 10 }), "Reported")
	expect(report(pool, raidId, 2, T + 49, { startedAt = T + 10 }), "Reported")
	assert(expect(allocate(pool, request(2, { 2 }, T + 84), T + 84.999), "Reserved").raidId == raidId)
	assert(expect(allocate(pool, request(3, { 3 }, T + 85), T + 85), "Reserved").created)
end

-- Returns how many times `step` worked before the board was full, and checks that nothing was lost to make room.
local function untilFull(pool: any, step: (number) -> any): number
	for index = 1, 1000 do
		local before = HttpService:JSONEncode(pool.value or {})
		local outcome = step(index)
		if outcome.kind == "Refuse" then
			expect(outcome, "BoardFull")
			assert(HttpService:JSONEncode(pool.value) == before)
			return index - 1
		end
	end
	error("the board never filled up")
end

function cases.fullBoardRefusesInsteadOfEvicting()
	local pool = BoardHelpers.pool()
	local trios = untilFull(pool, function(index)
		return allocate(pool, request(index, { index * 10, index * 10 + 1, index * 10 + 2 }, T), T)
	end)
	assert(trios > 80 and #pool.value.raids == math.ceil(trios / 4), `only {trios} parties fitted`)
	local cancelled = BoardHelpers.pool()
	assert(untilFull(cancelled, function(index)
		return cancel(cancelled, request(index, { index }, T), T)
	end) > 300)
	expect(allocate(cancelled, request(2000, { 1 }, T), T), "BoardFull")
	expect(allocate(cancelled, request(2001, { 1 }, T + 45), T + 45), "Reserved")
end

function cases.raidIdsAreNotReused()
	local pool = BoardHelpers.pool()
	local raidId = fill(pool, 12)
	expect(allocate(pool, request(20, { 20 }, T, { newRaidId = raidId }), T), "RaidIdInUse")
	local played = { { raidId = "gone", expiresAt = T + 5 } }
	expect(allocate(BoardHelpers.pool(), request(21, { 21 }, T, { newRaidId = "gone" }, played), T), "RaidIdInUse")
end

function cases.expireIsSafeToRepeat()
	local pool = BoardHelpers.pool()
	fill(pool, 3)
	local function expire(now: number): any
		return BoardHelpers.apply(pool, now, function(value)
			return RaidBoard.expire(value, pool.name, now)
		end)
	end
	expect(expire(T + 44.999), "Unchanged")
	expect(expire(T + 45), "Expired")
	expect(expire(T + 45), "Unchanged")
	assert(#pool.value.raids == 0 and next(pool.value.spent) == nil)
end

return cases
