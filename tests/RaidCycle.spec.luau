--!strict
-- RaidCycle.spec.luau: the shared raid clock, admission, capacity and cleanup, played through the real services.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local RaidConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.RaidConfig)

local function start()
	local store = FakeStore.new()
	return store, FakeServer.new(store)
end

local function rejects(reason: string, ok: boolean, actual: string?)
	assert(not ok and actual == reason, `expected {reason}, got {ok} {actual}`)
end

-- Records shared timeline events in the order they fire.
local function record(server: FakeServer.Server): { string }
	local fired = {}
	for _, event in RaidConfig.EVENTS do
		server.cycle.on(event.id, function()
			table.insert(fired, event.id)
		end)
	end
	return fired
end

local ALL_EVENTS = {}
for _, event in RaidConfig.EVENTS do
	table.insert(ALL_EVENTS, event.id)
end

return {
	["the first arrival starts one raid and everyone shares its deadline"] = function()
		local store, server = start()
		assert(server.cycle.snapshot().phase == "Waiting")
		local first = server.startRaid("A")
		local snapshot = server.cycle.snapshot()
		assert(snapshot.phase == "Open" and snapshot.endsAt == store.now() + 480)
		store.advance(60)
		local second = server.startRaid("B")
		local a, b = server.state(first), server.state(second)
		assert(a.cycleId == b.cycleId and a.raidId ~= b.raidId, "raid identities are mixed up")
		assert(assert(b.cycle).id == snapshot.id and assert(b.cycle).endsAt == snapshot.endsAt, "joining moved the deadline")
		server.leave(second)
		store.advance(5)
		assert(server.cycle.snapshot().endsAt == snapshot.endsAt, "leaving moved the deadline")
	end,
	["the clock waits for the first arrival, not the first request"] = function()
		local store, server = start()
		local player = server.join("A")
		store.state.hold = true
		assert(server.raids.deploy(player))
		store.advance(10)
		assert(server.cycle.snapshot().startedAt == nil)
		store.resume()
		assert(server.cycle.snapshot().startedAt == store.now())
	end,
	["admission closes 90 seconds in"] = function()
		local store, server = start()
		server.startRaid("A")
		local early, late = server.join("B"), server.join("C")
		store.advance(89.9)
		assert(server.raids.deploy(early))
		store.advance(0.1)
		assert(server.state(early).phase == "Looting")
		rejects("RaidClosed", server.raids.deploy(late))
		assert(server.state(late).phase == "Yacht" and server.state(late).deployBlock == "RaidClosed")
	end,
	["someone admitted in time may arrive after deployment closes"] = function()
		local store, server = start()
		server.startRaid("A")
		local slow = server.join("B")
		store.advance(85)
		store.state.hold = true
		assert(server.raids.deploy(slow))
		store.advance(10)
		store.resume()
		assert(server.state(slow).phase == "Looting")
	end,
	["simultaneous requests never exceed capacity"] = function()
		local store, server = start()
		local players = {}
		for i = 1, RaidConfig.MAX_PARTICIPANTS + 2 do
			players[i] = server.join(`P{i}`)
		end
		local admitted = 0
		for _, player in players do
			local ok, reason = server.raids.deploy(player)
			admitted += if ok then 1 else 0
			assert(ok or reason == "RaidFull", reason)
		end
		assert(admitted == 12 and server.cycle.snapshot().participants == 12)
		store.advance(1)
		assert(server.cycle.snapshot().participants == 12)
		rejects("RaidFull", server.raids.deploy(players[13]))
		server.leave(players[1])
		assert(server.raids.deploy(players[13]), "a place that opened up was not offered")
		rejects("RaidFull", server.raids.deploy(players[14]))
	end,
	["failed and slow deployments give back their place and equipment"] = function()
		local store, server = start()
		server.startRaid("A")
		local load = server.characters.load
		server.characters.load = function()
			return false, "simulated failure"
		end
		local failed = server.join("B")
		assert(server.raids.deploy(failed))
		assert(server.cycle.snapshot().participants == 2)
		store.advance(0)
		assert(server.state(failed).phase == "Yacht" and server.cycle.snapshot().participants == 1)
		server.characters.load = load

		store.state.hold = true
		assert(server.raids.deploy(failed), "a failed deployment used up the player's entry")
		store.advance(20)
		assert(server.cycle.snapshot().participants == 1, "a timed out deployment kept its place")
		store.resume()
		store.advance(1)
		assert(server.state(failed).phase == "Yacht" and assert(server.profiles.get(failed)).holdings.raid == nil)
		assert(server.raids.deploy(failed))
	end,
	["nobody enters the same raid twice, even after rejoining"] = function()
		local store, server = start()
		server.startRaid("A")
		local extracted, dead = server.startRaid("B"), server.startRaid("C")
		dead.alive = false
		dead.Died.fire()
		server.extract(extracted)
		store.advance(1)
		for _, player in { extracted, dead } do
			assert(server.raids.returnToYacht(player))
			assert(server.state(player).deployBlock == "AlreadyPlayed")
			rejects("AlreadyPlayed", server.raids.deploy(player))
		end
		server.leave(dead)
		store.advance(5)
		local again = FakeServer.player("C")
		again.UserId = dead.UserId
		task.spawn(server.raids.join, again)
		rejects("AlreadyPlayed", server.raids.deploy(again))
	end,
	["extraction, death and disconnects leave the others in play"] = function()
		local _, server = start()
		local stays = server.startRaid("A")
		local endsAt = server.cycle.snapshot().endsAt
		local extracted, dead, gone = server.startRaid("B"), server.startRaid("C"), server.startRaid("D")
		dead.alive = false
		dead.Died.fire()
		server.leave(gone)
		server.extract(extracted)
		assert(assert(extracted.result).outcome == "Extracted" and assert(dead.result).outcome == "Died")
		assert(server.state(stays).phase == "Looting" and stays.result == nil)
		assert(server.cycle.snapshot().endsAt == endsAt and server.cycle.snapshot().participants == 1)
	end,
	["events fire in order at their times"] = function()
		local store, server = start()
		local fired = record(server)
		local player = server.startRaid("A")
		assert(#fired == 1)
		local elapsed = 0
		for i, event in RaidConfig.EVENTS do
			local due = RaidConfig.DURATION - event.remaining
			store.advance(math.max(due - 0.1 - elapsed, 0))
			assert(#fired == math.max(i - 1, 1), `{event.id} fired early`)
			store.advance(due - store.now() + 1000)
			elapsed = due
			assert(#fired == i and fired[i] == event.id, `{event.id} did not fire on time`)
		end
		local sent = {}
		for _, event in server.events do
			assert(event.player == player)
			table.insert(sent, event.id)
		end
		assert(table.concat(sent, ",") == table.concat(ALL_EVENTS, ",", 1, #ALL_EVENTS - 1), table.concat(sent, ","))
	end,
	["a late update fires every skipped event once"] = function()
		local store, server = start()
		local fired = record(server)
		server.startRaid("A")
		store.state.clock += 425
		store.advance(0)
		assert(table.concat(fired, ",") == table.concat(ALL_EVENTS, ",", 1, 5), table.concat(fired, ","))
		store.state.clock += 1000
		store.advance(100)
		assert(table.concat(fired, ",") == table.concat(ALL_EVENTS, ","), table.concat(fired, ","))
	end,
	["an empty raid ends early and a fresh one can start"] = function()
		local store, server = start()
		local player = server.startRaid("A")
		local watcher = server.join("B")
		local old = server.cycle.snapshot()
		store.advance(100)
		store.advance(0)
		assert(server.state(watcher).deployBlock == "RaidClosed")
		server.extract(player)
		assert(server.cycle.snapshot().phase == "Waiting" and server.cycle.snapshot().id ~= old.id)
		assert(server.state(watcher).deployBlock == nil, "the lobby was not told")
		store.advance(5)
		assert(server.raids.deploy(watcher))
		store.advance(0)
		assert(server.cycle.snapshot().endsAt == store.now() + 480)
	end,
	["a raid stays open for someone still deploying"] = function()
		local store, server = start()
		local first = server.startRaid("A")
		local id = server.cycle.snapshot().id
		local slow = server.join("B")
		store.state.hold = true
		assert(server.raids.deploy(slow))
		first.alive = false
		first.Died.fire()
		store.advance(0)
		assert(server.cycle.snapshot().id == id)
		store.resume()
		assert(server.state(slow).phase == "Looting" and server.cycle.snapshot().id == id)
	end,
	["a new raid resets shared loot"] = function()
		local store, server = start()
		local resets = 0
		local reset = server.loot.resetWorld
		server.loot.resetWorld = function()
			resets += 1
			reset()
		end
		local a, b = server.startRaid("A"), server.startRaid("B")
		server.extract(a)
		assert(resets == 0)
		assert(server.board(b))
		store.advance(12)
		assert(resets == 1)
	end,
	["callbacks from an earlier raid do nothing"] = function()
		local store, server = start()
		local player = server.startRaid("A")
		local old = server.state(player)
		player.alive = false
		player.Died.fire()
		store.advance(1)
		local fired = record(server)
		assert(server.raids.returnToYacht(player) and server.raids.deploy(player))
		store.advance(0)
		local fresh = server.cycle.snapshot()
		assert(old.cycleId ~= fresh.id)
		server.cycle.leave(player.UserId, old.cycleId)
		assert(not server.cycle.enter(player.UserId, assert(old.cycleId)) and server.cycle.endsAt(old.cycleId) == nil)
		server.exit.finish(player, old, "Died")
		store.advance(479)
		assert(server.state(player).phase == "Looting" and server.cycle.snapshot().endsAt == fresh.endsAt)
		assert(#fired == #ALL_EVENTS - 1, `the old timer also fired: {table.concat(fired, ",")}`)
	end,
}
