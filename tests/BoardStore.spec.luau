--!strict
-- BoardStore.spec.luau: several simulated servers sharing one stored board, when the service works.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardCall = require(Services.BoardCall)
local BoardHelpers = require(script.Parent.BoardHelpers)
local BoardStore = require(Services.BoardStore)
local FakeMemory = require(script.Parent.FakeMemory)
local MatchConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MatchConfig)
local State = require(Services.RaidBoardState)

local request, POOL = BoardHelpers.request, BoardHelpers.POOL

local answer, report = FakeMemory.answer, FakeMemory.report

local cases = {}

function cases.firstAllocationCreatesTheBoard()
	local fake = FakeMemory.new()
	local lobby, other = fake.server(), fake.server()
	assert(fake.read(POOL) == nil)
	local first = answer(lobby.allocate(request(1, { 1, 2 }, fake.now())), "Reserved")
	assert(first.created and #first.users == 2 and first.arriveBy == fake.now() + 45)
	local second = answer(other.allocate(request(2, { 3 }, fake.now())), "Reserved")
	assert(not second.created and second.raidId == first.raidId)
	assert(#fake.read(POOL).raids == 1 and fake.state.commits == 2)
end

function cases.repeatsWriteNothing()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	local ask = request(1, { 1 }, fake.now())
	local first = answer(lobby.allocate(ask), "Reserved")
	for _ = 1, 5 do
		fake.time.advance(5)
		local again = answer(lobby.allocate(ask), "Reserved")
		assert(again.repeated and again.raidId == first.raidId and again.arriveBy == first.arriveBy, "the reservation moved")
	end
	assert(fake.state.commits == 1)
	local forged = request(1, { 9 }, ask.issuedAt)
	answer(lobby.allocate(forged), "Contradictory")
	answer(lobby.allocate(request(1, { 1 }, fake.now())), "Contradictory")
	fake.time.advance(20)
	answer(lobby.allocate(ask), "Expired")
	assert(fake.state.commits == 1)
end

function cases.competingCreatorsShareOneRaid()
	local fake = FakeMemory.new()
	fake.state.latency = function()
		return 0.1
	end
	local boxes = {}
	for number = 1, 6 do
		local lobby = fake.server()
		table.insert(
			boxes,
			fake.start(function()
				return lobby.allocate(request(number, { number }, fake.now()))
			end)
		)
	end
	fake.time.advance(5)
	local raids, created = {}, 0
	for _, box in boxes do
		local outcome = answer(fake.settle(box), "Reserved")
		raids[outcome.raidId] = true
		created += if outcome.created then 1 else 0
	end
	assert(next(raids) and next(raids, (next(raids))) == nil and created == 1, "more than one raid was created")
	assert(fake.state.conflicts >= 5 and State.reserved(fake.read(POOL).raids[1]) == 6)
end

function cases.finalSeatsGoToOneParty()
	local fake = FakeMemory.new()
	for number = 1, 3 do
		answer(fake.server().allocate(request(number, { number * 10, number * 10 + 1, number * 10 + 2 }, fake.now())), "Reserved")
	end
	local full = fake.read(POOL).raids[1].id
	fake.state.latency = function()
		return 0.1
	end
	local a, b = fake.server(), fake.server()
	local boxA = fake.start(function()
		return a.allocate(request(4, { 41, 42, 43 }, fake.now()))
	end)
	local boxB = fake.start(function()
		return b.allocate(request(5, { 51, 52, 53 }, fake.now()))
	end)
	fake.time.advance(5)
	local one, two = answer(fake.settle(boxA), "Reserved"), answer(fake.settle(boxB), "Reserved")
	assert((one.raidId == full) ~= (two.raidId == full), "both parties, or neither, got the last three seats")
	assert(#one.users == 3 and #two.users == 3)
	for _, raid in fake.read(POOL).raids do
		assert(State.taken(raid) <= 12)
	end
end

-- The first run finds a seat. By the second, another lobby has seated the same player.
function cases.discardedSuccessIsNotReported()
	local fake = FakeMemory.new()
	local lobby, other = fake.server(), fake.server()
	fake.fail("contend")
	fake.state.intervene = function()
		answer(other.allocate(request(2, { 1 }, fake.now())), "Reserved")
	end
	answer(lobby.allocate(request(1, { 1 }, fake.now())), "AlreadyReserved")
	assert(lobby.metrics.transformsMax == 2 and #fake.read(POOL).raids[1].tickets == 1)
end

function cases.discardedRaidIsNotReported()
	local fake = FakeMemory.new()
	local lobby, other = fake.server(), fake.server()
	local theirs: any = nil
	fake.fail("contend")
	fake.state.intervene = function()
		theirs = answer(other.allocate(request(2, { 2 }, fake.now())), "Reserved")
	end
	local mine = answer(lobby.allocate(request(1, { 1 }, fake.now())), "Reserved")
	assert(not mine.created and mine.raidId == theirs.raidId)
end

-- Every run reads the clock again.
function cases.contentionCanOutliveTheTicket()
	local fake = FakeMemory.new()
	local lobby, other = fake.server(), fake.server()
	fake.fail("contend")
	fake.state.intervene = function()
		fake.time.state.clock += 45
		answer(other.allocate(request(2, { 2 }, fake.now())), "Reserved")
	end
	answer(lobby.allocate(request(1, { 1 }, fake.now())), "Expired")
	assert(fake.state.commits == 1)
end

function cases.callerCannotChangeARequestInFlight()
	local fake = FakeMemory.new()
	local lobby = fake.server()
	local ask = request(1, { 1, 2 }, fake.now())
	fake.fail("contend")
	fake.state.intervene = function()
		ask.ticket = BoardHelpers.id("other", 1)
		ask.members[2].userId = 99
		answer(fake.server().allocate(request(2, { 7 }, fake.now())), "Reserved")
	end
	local outcome = answer(lobby.allocate(ask), "Reserved")
	assert(outcome.users[2] == 2)
	assert(fake.read(POOL).raids[1].tickets[2].id == request(1, { 1 }, 0).ticket)
end

function cases.poolsStayApart()
	local fake = FakeMemory.new()
	local default, console = fake.server(nil, "Default"), fake.server(nil, "PlayStation")
	local one = answer(default.allocate(request(1, { 1 }, fake.now())), "Reserved")
	local two = answer(console.allocate(request(2, { 2 }, fake.now())), "Reserved")
	assert(two.created and one.raidId ~= two.raidId and default.pool ~= console.pool)
	answer(console.cancel({ ticket = request(1, {}, 0).ticket, issuedAt = fake.now(), users = { 1 } }), "NoTicket")
	local deps = fake.deps()
	assert(not BoardStore.new(deps, "Elsewhere", 1, "Default") and not BoardStore.new(deps, "SunBleachedResort", 0, "Default"))
	assert(not BoardStore.new(deps, "SunBleachedResort", 1, "a:b"))
	assert(not BoardStore.new(deps, "SunBleachedResort", 1, string.rep("a", 128)), "longer than a key may be")
	assert((BoardStore.new(deps, "SunBleachedResort", 2, "Default") :: any).pool ~= default.pool)
end

function cases.unsoundBoardsAreLeftAlone()
	for _, value in
		{ "text", 5, {}, { pool = "Other:1:Default", raids = {}, spent = {} }, { pool = POOL, raids = 1, spent = {} } } :: { any }
	do
		local fake = FakeMemory.new()
		local server = fake.server()
		fake.write(POOL, value)
		local before = HttpService:JSONEncode(fake.read(POOL))
		local ask = request(1, { 1 }, fake.now())
		answer(server.allocate(ask), "Malformed")
		answer(server.cancel({ ticket = ask.ticket, issuedAt = ask.issuedAt }), "Malformed")
		answer(server.report(report(ask.newRaidId, 1, fake.now())), "Malformed")
		answer(server.close(ask.newRaidId, "job"), "Malformed")
		answer(server.verify({ raidId = ask.newRaidId, jobId = "job", ticket = ask.ticket, userId = 1 }), "Malformed")
		answer(server.expire(), "Malformed")
		assert(fake.state.commits == 0 and HttpService:JSONEncode(fake.read(POOL)) == before)
		fake.time.advance(120)
		answer(server.allocate(request(2, { 1 }, fake.now())), "Reserved")
	end
end

function cases.raidRunsThroughTheStore()
	local fake = FakeMemory.new()
	local lobby, raid, impostor = fake.server(), fake.server(1), fake.server()
	local ask = request(1, { 1, 2 }, fake.now())
	local raidId = answer(lobby.allocate(ask), "Reserved").raidId
	local seat = { raidId = raidId, jobId = "job", ticket = ask.ticket, userId = 1 }
	answer(raid.verify(seat), "NotOwner")
	answer(raid.report(report(raidId, 1, fake.now())), "Reported")
	answer(impostor.report(report(raidId, 1, fake.now(), { jobId = "other" })), "NotOwner")
	local reads = fake.state.commits
	answer(raid.verify(seat), "Admissible")
	assert(fake.state.commits == reads)
	local arrival = report(raidId, 2, fake.now(), {
		startedAt = fake.now(),
		mix = { 0, 1, 0 },
		settled = { { ticket = ask.ticket, userId = 1 } },
	})
	answer(raid.report(arrival), "Reported")
	answer(raid.report(arrival), "Duplicate")
	answer(raid.report(report(raidId, 1, fake.now())), "Stale")
	answer(raid.verify(seat), "Spent")
	answer(raid.close(raidId, "other"), "NotOwner")
	local closed = answer(raid.close(raidId, "job"), "Closed")
	assert(#closed.revoked == 1 and closed.revoked[1].users[1] == 2)
	answer(raid.close(raidId, "job"), "Unchanged")
	answer(raid.report(report(raidId, 3, fake.now(), { startedAt = arrival.startedAt })), "NoRaid")
	answer(lobby.allocate(ask), "Spent")
end

-- Everything valid must be gone long before the storage drops a board nobody writes to.
function cases.storageOutlivesEveryPromise()
	local longest = math.max(MatchConfig.SEAT_SECONDS, MatchConfig.STARTING_LEASE_SECONDS, MatchConfig.HEARTBEAT_LEASE_SECONDS)
	assert(BoardCall.STORAGE_SECONDS >= longest + 60, "no room for clocks that disagree")
	local fake = FakeMemory.new()
	local server = fake.server()
	local ask = request(1, { 1 }, fake.now())
	local raidId = answer(server.allocate(ask), "Reserved").raidId
	fake.time.advance(44)
	answer(server.allocate(ask), "Reserved")
	fake.time.advance(1)
	answer(server.expire(), "Expired")
	assert(#fake.read(POOL).raids == 0, "an empty board stays, so that a late write still finds that it changed")
	fake.time.advance(119)
	assert(fake.read(POOL))
	answer(server.expire(), "Unchanged")
	fake.time.advance(1)
	assert(fake.read(POOL) == nil)
	answer(server.allocate(request(2, { 1 }, fake.now())), "Reserved")
	answer(server.allocate(ask), "Expired")
	answer(server.cancel({ ticket = ask.ticket, issuedAt = ask.issuedAt }), "Unchanged")
	answer(server.report(report(raidId, 1, fake.now())), "NoRaid")
	answer(server.close(raidId, "job"), "Unchanged")
	assert(#fake.read(POOL).raids == 1)
end

return cases
