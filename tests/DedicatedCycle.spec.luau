--!strict
-- DedicatedCycle.spec.luau: RaidCycle running one raid with an id from outside, entered by reservation and never repeated.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local ID = "0a1d0000-0000-4000-8000-000000000001"

local function start()
	local store = FakeStore.new()
	local server = FakeServer.new(store, true)
	server.cycle.startDedicated(ID)
	return store, server.cycle
end

local function rejects(expected: string, id: string?, reason: string?)
	assert(not id and reason == expected, `expected {expected}, got {id} {reason}`)
end

local function enter(cycle: any, now: number, userId: number)
	assert(cycle.admitReserved(userId, now + 45))
	assert(cycle.planStart(userId, ID))
	assert(cycle.enter(userId, ID))
end

return {
	["nothing is admitted before a server has a raid"] = function()
		local store = FakeStore.new()
		local cycle = FakeServer.new(store, true).cycle
		rejects("NotReady", cycle.admit(1))
		rejects("NotReady", cycle.admitReserved(1, store.now() + 45))
		assert(not cycle.enter(1, "") and cycle.snapshot().id == "")
	end,
	["the id comes from the board and only reservations get in"] = function()
		local store, cycle = start()
		assert(cycle.snapshot().id == ID and cycle.snapshot().phase == "Waiting")
		rejects("ReservationRequired", cycle.admit(1))
		assert(cycle.admitReserved(1, store.now() + 45) == ID)
	end,
	["a repeating cycle takes no reservations"] = function()
		local store = FakeStore.new()
		local cycle = FakeServer.new(store).cycle
		rejects("NotReady", cycle.admitReserved(1, store.now() + 45))
		cycle.retire(cycle.snapshot().id)
		assert(cycle.admit(1), "a repeating raid was retired")
	end,
	["the clock starts at the planned moment, once an entry is confirmed"] = function()
		local store, cycle = start()
		local first = store.now()
		assert(cycle.admitReserved(1, first + 45) and cycle.admitReserved(2, first + 45))
		assert(not cycle.enter(1, ID), "entered without fixing the start")
		local plan = assert(cycle.planStart(1, ID))
		store.advance(3)
		assert(assert(cycle.planStart(2, ID)).utc == plan.utc, "two players entering at once disagree about the start")
		assert(cycle.snapshot().startedAt == nil)
		assert(cycle.enter(2, ID))
		assert(cycle.snapshot().startedAt == first and cycle.startedUtc() == first and cycle.snapshot().endsAt == first + 480)
		assert(cycle.enter(1, ID) and cycle.snapshot().endsAt == first + 480)
	end,
	["a start planned by someone who never got in is dropped"] = function()
		local store, cycle = start()
		assert(cycle.admitReserved(1, store.now() + 45) and cycle.admitReserved(2, store.now() + 45))
		assert(cycle.planStart(1, ID))
		store.advance(10)
		cycle.leave(1, ID)
		assert(assert(cycle.planStart(2, ID)).utc == store.now())
	end,
	["a reservation from second 74 works at 94 and ends at exactly 119"] = function()
		local store, cycle = start()
		local began = store.now()
		enter(cycle, began, 1)
		local arriveBy = began + 74 + 45
		store.advance(94)
		assert(cycle.snapshot().phase == "Closed")
		assert(cycle.admitReserved(2, arriveBy) == ID)
		store.advance(24.9)
		assert(cycle.admitReserved(3, arriveBy) == ID)
		store.advance(0.1)
		rejects("ReservationExpired", cycle.admitReserved(4, arriveBy))
	end,
	["twelve places, and finished players keep none"] = function()
		local store, cycle = start()
		local arriveBy = store.now() + 45
		for userId = 1, 12 do
			assert(cycle.admitReserved(userId, arriveBy))
		end
		rejects("RaidFull", cycle.admitReserved(13, arriveBy))
		assert(cycle.planStart(1, ID) and cycle.enter(1, ID))
		cycle.leave(1, ID)
		assert(cycle.admitReserved(13, arriveBy))
		rejects("AlreadyPlayed", cycle.admitReserved(1, arriveBy))
		assert(cycle.hasPlace(13) and not cycle.hasPlace(1))
	end,
	["an empty raid stays the same raid and a retired one stays over"] = function()
		local store, cycle = start()
		local ended, fired = 0, 0
		cycle.on("RaidEnded", function()
			ended += 1
		end)
		cycle.on("DeploymentClosed", function()
			fired += 1
		end)
		enter(cycle, store.now(), 1)
		cycle.leave(1, ID)
		assert(cycle.snapshot().id == ID and cycle.snapshot().startedAt and ended == 0, "leaving ended the raid")
		cycle.retire(ID)
		cycle.retire(ID)
		store.advance(1000)
		assert(ended == 1 and fired == 0, "a retired raid is still running its timeline")
		assert(cycle.snapshot().id == ID and cycle.snapshot().phase == "Expired")
		rejects("RaidClosed", cycle.admitReserved(2, store.now() + 45))
		assert(fired == 0, "asking to enter woke up the timeline")
		assert(not pcall(cycle.startRepeating))
	end,
	["entering after retirement fails"] = function()
		local store, cycle = start()
		assert(cycle.admitReserved(1, store.now() + 45) and cycle.planStart(1, ID))
		cycle.retire(ID)
		assert(not cycle.enter(1, ID) and not cycle.planStart(1, ID) and not cycle.isActive(1, ID))
	end,
}
