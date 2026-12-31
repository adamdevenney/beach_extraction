--!strict
-- BoardStoreLimits.spec.luau: time limits, retry limits, shutdown, a full board and the figures kept about them.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardCall = require(Services.BoardCall)
local BoardHelpers = require(script.Parent.BoardHelpers)
local BoardLive = require(script.Parent.BoardLive)
local BoardStorage = require(Services.BoardStorage)
local BoardStore = require(Services.BoardStore)
local FakeMemory = require(script.Parent.FakeMemory)
local MatchConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MatchConfig)
local State = require(Services.RaidBoardState)

local request, POOL = BoardHelpers.request, BoardHelpers.POOL
local answer, unsure, whole, tickets = FakeMemory.answer, FakeMemory.unsure, FakeMemory.whole, FakeMemory.tickets
local report = FakeMemory.report

local cases = {}

function cases.deadlineEndsTheWait()
	for fault, expected in { early = "Unavailable", middle = "Unknown", answered = "Unknown" } :: { [string]: string } do
		local fake = FakeMemory.new()
		local lobby = fake.server()
		fake.fail(fault :: any)
		local ask = request(1, { 1 }, fake.now())
		local box = fake.start(function()
			return lobby.allocate(ask, 2)
		end)
		fake.time.advance(1.9)
		assert(not box.done)
		fake.time.advance(0.1)
		local result = unsure(fake.settle(box), expected, "TimedOut")
		assert(fake.state.requests == 1, "a second request would overlap the first")
		fake.release()
		assert(box.value == result and lobby.metrics.counts.late == 1)
		assert(tickets(fake) == if fault == "early" then 0 else 1, "an abandoned request started a write")
		if fault ~= "early" then
			answer(lobby.cancel(whole(ask)), "Cancelled")
			assert(tickets(fake) == 0)
		end
	end
end

function cases.noTimeMeansNoRequest()
	local fake = FakeMemory.new()
	unsure(fake.server().allocate(request(1, { 1 }, fake.now()), 0), "Unavailable", "TimedOut")
	assert(fake.state.requests == 0)
	fake.fail("refuse")
	local box = fake.start(function()
		return fake.server().allocate(request(1, { 1 }, fake.now()), 0.5)
	end)
	unsure(fake.settle(box, 0), "Unavailable", "Unavailable")
	assert(fake.state.requests == 1, "no point in waiting for a try there is no time for")
end

function cases.conflictsAreLimited()
	local fake = FakeMemory.new()
	fake.fail("conflict", "conflict", "conflict")
	local lobby = fake.server()
	unsure(
		fake.settle(fake.start(function()
			return lobby.allocate(request(1, { 1 }, fake.now()))
		end)),
		"Unknown",
		"Conflict"
	)
	assert(fake.state.requests == 3 and lobby.metrics.counts["cause.Conflict"] == 3)
end

function cases.shutdownTakesNothingNew()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	local held, waiting = request(1, { 1 }, fake.now()), request(2, { 2 }, fake.now())
	answer(lobby.allocate(held), "Reserved")
	fake.fail("early", "refuse")
	local early = fake.start(function()
		return lobby.allocate(waiting)
	end)
	local backingOff = fake.start(function()
		return lobby.allocate(request(3, { 3 }, fake.now()))
	end)
	lobby.stop()
	fake.release()
	unsure(fake.settle(early, 0), "Unavailable", "Stopping")
	unsure(fake.settle(backingOff, 1), "Unavailable", "Unavailable")
	local requests = fake.state.requests
	unsure(lobby.allocate(request(4, { 4 }, fake.now())), "Unavailable", "Stopping")
	assert(fake.state.requests == requests and tickets(fake) == 1)
	fake.fail("refuse")
	unsure(lobby.cancel(whole(held)), "Unavailable", "Unavailable")
	assert(fake.state.requests == requests + 1, "retried while closing")
	answer(lobby.cancel(whole(held)), "Cancelled")
end

function cases.bugsAreNotRetried()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	local result: any = lobby.allocate(nil :: any)
	assert(result.kind == "Fault" and not result.uncertain and fake.state.requests == 1)
	result = lobby.report({ raidId = "a" } :: any)
	assert(result.kind == "Answered" and result.outcome.reason == "BadRequest" and fake.state.requests == 2)
	assert(fake.state.commits == 0)
end

-- A full board refuses seats, but still cancels, settles, closes and expires. Nothing valid is evicted.
function cases.fullBoardStillWorks()
	local fake = FakeMemory.new()
	local server = fake.server()
	local count = 0
	while true do
		local result: any = server.allocate(request(1000 + count, { 1000 + count }, fake.now()))
		if result.outcome.kind == "Refuse" then
			answer(result, "BoardFull")
			break
		end
		count += 1
	end
	local seats = 0
	for _, raid in fake.read(POOL).raids do
		seats += State.reserved(raid)
	end
	assert(seats == count and count > 100)
	assert(server.metrics.bytesMax <= MatchConfig.MAX_BOARD_BYTES)
	for number = 1, 20 do
		answer(server.cancel({ ticket = request(number, {}, 0).ticket, issuedAt = fake.now() }), "Cancelled")
	end
	assert(server.metrics.bytesMax > MatchConfig.MAX_BOARD_BYTES and server.metrics.bytesMax <= MatchConfig.MAX_CANCEL_BYTES)
	assert(#HttpService:JSONEncode(fake.read(POOL)) <= server.metrics.bytes, "the estimate is too low")
	local raid = fake.read(POOL).raids[1]
	local settled = {}
	for _, ticket in raid.tickets do
		table.insert(settled, { ticket = ticket.id, userId = ticket.users[1] })
	end
	local changes = { startedAt = fake.now(), mix = { 12, 0, 0 }, settled = settled }
	answer(server.report(report(raid.id, 1, fake.now(), changes)), "Reported")
	answer(server.close(raid.id, "job"), "Closed")
	answer(server.cancel({ ticket = request(1012, {}, 0).ticket, issuedAt = fake.now() }), "Cancelled")
	fake.time.advance(45)
	answer(server.expire(), "Expired")
	assert(#fake.read(POOL).raids == 0 and next(fake.read(POOL).spent) == nil)
end

function cases.metricsNameNobody()
	local fake = FakeMemory.new()
	local server = fake.server()
	for number = 1, 30 do
		server.allocate(request(number, { number }, fake.now()))
		server.allocate(request(number, { number + 500 }, fake.now()))
	end
	local counts = server.metrics.counts
	assert(counts["operation.allocate"] == 60 and counts["outcome.Reserved"] == 30 and counts["refuse.Contradictory"] == 30)
	assert(counts.requests == 60 and counts.transforms == 60 and not counts.retries)
	local names = 0
	for name in counts do
		assert(string.match(name, "^[%a%.%d]+$") and #name < 30)
		names += 1
	end
	assert(names < 10)
end

function cases.storageIsNamedForStudio()
	assert(BoardStorage.forExperience() ~= nil, "the development experience is configured")
	assert(BoardCall.cause("RequestThrottled: x") == "Throttled" and BoardCall.cause("PartitionRequestsOverLimit") == "Throttled")
	assert(BoardCall.cause("DataUpdateConflict") == "Conflict" and BoardCall.cause("UpdateConflict: x") == "Conflict")
	assert(BoardCall.cause("ItemValueSizeTooLarge") == "Rejected" and BoardCall.cause("InternalError") == "Unavailable")
	assert(BoardCall.cause("DataStructureMemoryOverLimit") == "Memory" and BoardCall.cause("HTTP 500") == "Unavailable")
end

-- The first run had a seat to offer, but lost to another write. Then the server began to close.
function cases.stoppingDuringContentionLeavesNothing()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	fake.fail("contend")
	fake.state.intervene = function()
		answer(fake.server().allocate(request(2, { 2 }, fake.now())), "Reserved")
		lobby.stop()
	end
	unsure(lobby.allocate(request(1, { 1 }, fake.now())), "Unavailable", "Stopping")
	assert(tickets(fake) == 1)
end

-- Written according to the transform, not according to the service.
function cases.contradictoryServiceIsNotBelieved()
	local fake = FakeMemory.new()
	local deps = fake.deps()
	deps.storage = {
		read = fake.storage.read,
		update = function(key, transform, seconds)
			fake.storage.update(key, transform, seconds)
			return nil
		end,
	}
	local store = assert(BoardStore.new(deps, "SunBleachedResort", 1, "Default"))
	local ask = request(1, { 1 }, fake.now())
	local result: any = fake.settle(fake.start(function()
		return store.allocate(ask)
	end))
	assert(answer(result, "Reserved").repeated and result.recovered and fake.state.requests == 2)
end

-- The last run refused, but the call failed or never came back, so nobody knows what became of the first one.
function cases.failureAfterARefusalIsNoAnswer()
	for _, cause in { "Unavailable", "TimedOut" } do
		local fake = FakeMemory.new()
		local deps = fake.deps()
		deps.storage = {
			read = fake.storage.read,
			update = function(_, transform: (unknown) -> unknown): unknown
				transform(nil)
				transform("not a board")
				if cause == "TimedOut" then
					coroutine.yield()
				end
				error("InternalError: Internal Error.")
			end,
		}
		local store = assert(BoardStore.new(deps, "SunBleachedResort", 1, "Default"))
		local result = fake.settle(fake.start(function()
			return store.allocate(request(1, { 1 }, fake.now()))
		end))
		unsure(result, "Unknown", cause)
	end
end

function cases.rejectedValuesAreNotRetried()
	local fake = FakeMemory.new()
	local deps = fake.deps()
	local tries = 0
	deps.storage = {
		read = fake.storage.read,
		update = function(_, transform): unknown
			tries += 1
			transform(nil)
			error("ItemValueSizeTooLarge: Value size exceeds limit.")
		end,
	}
	local store = assert(BoardStore.new(deps, "SunBleachedResort", 1, "Default"))
	local result: any = fake.settle(fake.start(function()
		return store.allocate(request(1, { 1 }, fake.now()))
	end))
	assert(result.kind == "Fault" and result.uncertain and tries == 1)
end

-- BoardLive runs by hand on the real service. This keeps it working, and compares the simulation with what it expects.
function cases.liveCheckPassesOnTheSimulation()
	local fake = FakeMemory.new()
	fake.state.latency = function()
		return 0.05
	end
	local lines: { string } = fake.settle(
		fake.start(function()
			return BoardLive.check(fake.deps())
		end),
		60
	)
	local passed = 0
	for _, line in lines do
		assert(not string.find(line, "FAIL", 1, true), line)
		passed += if string.find(line, "PASS", 1, true) then 1 else 0
	end
	assert(passed == 4)
end

return cases
