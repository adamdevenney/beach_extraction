--!strict
-- BoardStoreFailure.spec.luau: lost answers, late writes, outages, time limits and shutdown.
-- What counts is the difference between "nothing was written", "it was written" and "nobody can say".

local BoardCall = require(game:GetService("ServerScriptService").Server.Services.BoardCall)
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)

local request, POOL = BoardHelpers.request, BoardHelpers.POOL

local answer, unsure, whole, tickets = FakeMemory.answer, FakeMemory.unsure, FakeMemory.whole, FakeMemory.tickets

local cases = {}

function cases.lostAnswerIsRecovered()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	fake.fail("lost")
	local ask = request(1, { 1, 2 }, fake.now())
	local result: any = fake.settle(fake.start(function()
		return lobby.allocate(ask)
	end))
	local outcome = answer(result, "Reserved")
	assert(result.recovered and outcome.repeated and outcome.arriveBy == ask.issuedAt + 45)
	assert(fake.state.commits == 1 and tickets(fake) == 1 and lobby.metrics.counts.retries == 1)
end

function cases.failuresBeforeAnyWriteAreCertain()
	for fault, cause in { refuse = "Unavailable", throttle = "Throttled", memory = "Memory" } :: { [string]: string } do
		local fake = FakeMemory.new()
		fake.state.fault = function(): FakeMemory.Fault?
			return fault :: any
		end
		local lobby = fake.server()
		local startedAt = fake.time.now()
		local finishedAt = 0
		local result = fake.settle(fake.start(function()
			local value = lobby.allocate(request(1, { 1 }, fake.now()), 15)
			finishedAt = fake.time.now()
			return value
		end))
		unsure(result, "Unavailable", cause)
		assert(fake.state.requests == if fault == "memory" then 1 else 3, "tries are limited")
		assert(finishedAt - startedAt == if fault == "memory" then 0 else 1.5, "0.5s, then 1s")
		assert(fake.read(POOL) == nil and fake.state.commits == 0)
	end
end

-- The write is still on its way when every try has failed. Verifying sees nothing, which proves nothing.
function cases.missingTicketIsNoProof()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	fake.fail("dropped", "refuse", "refuse")
	local ask = request(1, { 1 }, fake.now())
	local result = fake.settle(
		fake.start(function()
			return lobby.allocate(ask)
		end),
		3
	)
	unsure(result, "Unknown", "Unavailable")
	local seat = { raidId = ask.newRaidId, jobId = "job", ticket = ask.ticket, userId = 1 }
	local look = lobby.verify(seat)
	answer(look, "NoTicket")
	assert(not BoardCall.settles(look))
	assert(fake.land() and tickets(fake) == 1, "it was on its way after all")
	assert(answer(lobby.allocate(ask), "Reserved").repeated)
end

function cases.cancellationStopsALateWrite()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	fake.fail("dropped", "refuse", "refuse")
	local ask = request(1, { 1 }, fake.now())
	unsure(
		fake.settle(
			fake.start(function()
				return lobby.allocate(ask)
			end),
			3
		),
		"Unknown",
		"Unavailable"
	)
	local cancelled = lobby.cancel(whole(ask))
	answer(cancelled, "Cancelled")
	assert(BoardCall.settles(cancelled))
	assert(not fake.land() and tickets(fake) == 0, "the late write landed")
	answer(lobby.allocate(ask), "Spent")
	answer(lobby.allocate(request(2, { 1 }, fake.now())), "Reserved")
end

function cases.laterTryBeatsAnEarlierLateWrite()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	fake.fail("dropped")
	local ask = request(1, { 1, 2 }, fake.now())
	local result: any = fake.settle(fake.start(function()
		return lobby.allocate(ask)
	end))
	assert(not answer(result, "Reserved").repeated and result.recovered)
	assert(not fake.land() and tickets(fake) == 1)
end

function cases.cancellationWithALostAnswer()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	local ask = request(1, { 1 }, fake.now())
	answer(lobby.allocate(ask), "Reserved")
	fake.fail("lost")
	answer(
		fake.settle(fake.start(function()
			return lobby.cancel(whole(ask))
		end)),
		"Unchanged"
	)
	assert(tickets(fake) == 0)
end

function cases.cancellationRacesAllocation()
	for _, first in { "allocate", "cancel" } do
		local fake = FakeMemory.new()
		local lobby, other = fake.server(), fake.server()
		local ask = request(1, { 1 }, fake.now())
		fake.fail("contend")
		fake.state.intervene = function()
			if first == "cancel" then
				answer(other.cancel(whole(ask)), "Cancelled")
			else
				answer(other.allocate(ask), "Reserved")
			end
		end
		if first == "cancel" then
			answer(lobby.allocate(ask), "Spent")
		else
			assert(answer(lobby.cancel(whole(ask)), "Cancelled").released == 1)
		end
		assert(tickets(fake) == 0)
		answer(lobby.allocate(ask), "Spent")
	end
end

-- The refusal comes from a board that the first write could still replace.
function cases.refusalAfterADoubtfulWriteIsNoAnswer()
	local fake = FakeMemory.new()
	local deps = fake.deps()
	local offers = 0
	local metrics = { counts = {}, elapsedTotal = 0, elapsedMax = 0, bytes = 0, bytesMax = 0, transformsMax = 0 }
	for reason, kind in { BoardFull = "Unknown", Stale = "Unknown", Spent = "Answered", NoRaid = "Answered" } :: { [string]: string } do
		offers = 0
		fake.fail("dropped")
		local result: any = fake.settle(fake.start(function()
			return BoardCall.run(deps, {
				key = POOL,
				seconds = 3,
				readOnly = false,
				isNew = true,
				stopped = function()
					return false
				end,
				metrics = metrics,
			}, function(): (any, any)
				offers += 1
				if offers == 1 then
					return { pool = POOL, raids = {}, spent = {} }, { kind = "Expired" }
				end
				return nil, { kind = "Refuse", reason = reason :: any }
			end)
		end))
		assert(result.kind == kind and result.outcome.reason == reason, `{reason} gave {result.kind}`)
		assert(BoardCall.settles(result) == (kind == "Answered"))
	end
end

function cases.expiresDuringBackOff()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	local ask = request(1, { 1 }, fake.now())
	fake.time.advance(44.75)
	fake.fail("refuse")
	answer(
		fake.settle(fake.start(function()
			return lobby.allocate(ask)
		end)),
		"Expired"
	)
	assert(fake.state.commits == 0)
end

function cases.lateReportsChangeNothing()
	local fake = FakeMemory.new()
	local lobby, raid = fake.server(), fake.server()
	local raidId = answer(lobby.allocate(request(1, { 1 }, fake.now())), "Reserved").raidId
	local function send(revision: number, solo: number): any
		return fake.settle(
			fake.start(function()
				return raid.report({
					raidId = raidId,
					jobId = "job",
					revision = revision,
					sentAt = fake.now(),
					startedAt = 1798675200,
					mix = { solo, 0, 0 },
					settled = {},
				})
			end),
			3
		)
	end
	fake.fail("dropped", "refuse", "refuse")
	unsure(send(1, 1), "Unknown", "Unavailable")
	answer(send(2, 2), "Reported")
	assert(not fake.land() and fake.read(POOL).raids[1].mix[1] == 2)
	fake.fail("lost")
	local again: any = send(3, 3)
	answer(again, "Duplicate")
	assert(again.recovered, "the caller has to know that `revoked` may be missing")
	answer(send(1, 1), "Stale")
	assert(fake.read(POOL).raids[1].mix[1] == 3)
	fake.fail("dropped", "refuse", "refuse")
	unsure(send(4, 4), "Unknown", "Unavailable")
	answer(raid.close(raidId, "job"), "Closed")
	assert(not fake.land() and #fake.read(POOL).raids == 0, "a closed raid came back")
end

return cases
