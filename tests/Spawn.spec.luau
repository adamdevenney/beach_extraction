--!strict
-- Spawn.spec.luau: where players arrive. The simulated map is a line of points 100 studs apart unless a test moves them.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local function start(xs: { number }?)
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	if xs then
		table.clear(server.spots)
		for i, x in xs do
			table.insert(server.spots, { id = `Spot{i}`, area = "Test", cframe = CFrame.new(x, 0, 0), clear = true })
		end
	end
	return store, server
end

local function reserve(server: FakeServer.Server, userId: number, enemies: { Vector3 }?, beginner: boolean?): string?
	local spot = server.spawns.reserve({ userId = userId, enemies = enemies or {}, beginner = beginner == true })
	return if spot then spot.id else nil
end

return {
	["farther from opponents is better"] = function()
		local _, server = start({ 300, 600 })
		assert(reserve(server, 1, { Vector3.new(230, 0, 0) }) == "Spot2")
		assert(reserve(server, 2, { Vector3.new(700, 0, 0) }) == "Spot1")
	end,
	["nearer to loot is better when all else is equal"] = function()
		local _, server = start({ 400, -400 })
		server.containers[1].position = Vector3.new(-410, 0, 0)
		local loot = { Vector3.new(-410, 0, 0) }
		assert(assert(server.spawns.score(server.spots[2], {}, loot)) > assert(server.spawns.score(server.spots[1], {}, loot)))
	end,
	["blocked, crowded and near-extraction places are never used"] = function()
		local _, server = start({ 300, 100, 500 })
		server.spots[1].clear = false
		assert(reserve(server, 1, { Vector3.new(540, 0, 0) }) == nil, "used an unsafe place")
		assert(reserve(server, 1, { Vector3.new(560, 0, 0) }) == "Spot3")
	end,
	["a nearby opponent with a clear view rules a place out, a distant one only counts against it"] = function()
		local _, server = start({ 300, 600 })
		local seen = { [300] = true }
		server.spawnWorld.canSee = function(_, to: Vector3)
			return seen[to.X] == true
		end
		local loot = {}
		local score = server.spawns.score
		assert(score(server.spots[1], { Vector3.new(300, 0, 60) }, loot) == nil)
		assert(score(server.spots[2], { Vector3.new(600, 0, 60) }, loot) ~= nil, "an opponent behind a wall ruled it out")
		local visible, hidden = { Vector3.new(300, 0, 300) }, { Vector3.new(600, 0, 300) }
		assert(assert(score(server.spots[1], visible, loot)) < assert(score(server.spots[2], hidden, loot)))
	end,
	["cover is preferred, but never over safety"] = function()
		local _, server = start({ 400, -400 })
		server.spots[2].cover = 1
		local loot = {}
		assert(assert(server.spawns.score(server.spots[2], {}, loot)) > assert(server.spawns.score(server.spots[1], {}, loot)))
		assert(reserve(server, 1, { Vector3.new(-380, 0, 0) }) == "Spot1", "cover outweighed a nearby opponent")
	end,
	["the nearest of several extractions keeps arrivals away"] = function()
		local _, server = start({ 300 })
		local extracts = { Vector3.zero, Vector3.new(350, 0, 0) }
		server.extraction.positions = function()
			return extracts
		end
		assert(reserve(server, 1) == nil, "arrived beside the second extraction")
		table.remove(extracts)
		assert(reserve(server, 1) == "Spot1")
	end,
	["simultaneous reservations never share a place"] = function()
		local _, server = start({ 300, 400, 500 })
		local taken = {}
		for userId = 1, 3 do
			local id = reserve(server, userId)
			assert(id and not taken[id], "two players were given one place")
			taken[id] = true
		end
		assert(reserve(server, 4) == nil)
		server.spawns.release(2)
		assert(reserve(server, 4) ~= nil, "a released place stayed taken")
	end,
	["places near a reservation are taken too"] = function()
		local _, server = start({ 300, 330 })
		assert(reserve(server, 1) and reserve(server, 2) == nil)
	end,
	["a place is rested after use"] = function()
		local store, server = start({ 300 })
		assert(reserve(server, 1))
		server.spawns.arrived(1)
		assert(reserve(server, 2) == nil)
		store.advance(10)
		assert(reserve(server, 2) == "Spot1")
	end,
	["a held place is kept while safe and replaced when it is not"] = function()
		local _, server = start({ 300, 600 })
		local held = reserve(server, 1)
		for _ = 1, 5 do
			assert(reserve(server, 1) == held)
		end
		local x = if held == "Spot1" then 300 else 600
		assert(reserve(server, 1, { Vector3.new(x, 0, 10) }) ~= held)
		assert(reserve(server, 2) == held, "the old place was not given back")
	end,
	["beginners arrive on the beach, or near their suitcase when it is unsafe"] = function()
		local _, server = start({ 300, -200, 600 })
		table.insert(server.spots, { id = "Beach", area = "Beach", cframe = CFrame.new(900, 0, 0), clear = true })
		assert(reserve(server, 1, {}, true) == "Beach")
		assert(reserve(server, 2, {}, true) == "Spot2")
		server.spawns.release(1)
		assert(reserve(server, 1, { Vector3.new(900, 0, 20) }, true) ~= "Beach", "a beginner was sent into danger")
	end,
	["only a first raid counts as a beginner"] = function()
		local store, server = start({ 300, 600 })
		table.insert(server.spots, { id = "Beach", area = "Beach", cframe = CFrame.new(-130, 0, 0), clear = true })
		local player = server.startRaid("A")
		assert(player.Position.X == -130)
		player.alive = false
		player.Died.fire()
		store.advance(100)
		assert(server.raids.returnToYacht(player) and server.raids.deploy(player))
		store.advance(0)
		assert(player.Position.X ~= -130, "a returning player was treated as a beginner")
	end,
	["with nowhere safe, deployment waits, then returns everything"] = function()
		local store, server = start({ 300 })
		local a = server.startRaid("A")
		a.Position = Vector3.new(320, 0, 0)
		local b = server.join("B")
		assert(server.raids.deploy(b))
		store.advance(11)
		assert(server.state(b).phase == "Deploying")
		store.advance(2)
		assert(server.state(b).phase == "Yacht" and assert(server.profiles.get(b)).holdings.raid == nil)
		assert(server.cycle.snapshot().participants == 1, "the place in the raid was not given back")

		assert(server.raids.deploy(b))
		store.advance(3)
		a.Position = Vector3.new(900, 0, 0)
		store.advance(1)
		assert(server.state(b).phase == "Looting" and b.Position.X == 300, "the wait did not notice a safe place")
	end,
	["leaving while deploying frees the place"] = function()
		local store, server = start({ 300 })
		local gate: thread?
		server.characters.load = function()
			gate = coroutine.running()
			coroutine.yield()
			return true, nil
		end
		local player = server.join("A")
		assert(server.raids.deploy(player))
		store.advance(0)
		assert(reserve(server, -1) == nil)
		server.leave(player)
		assert(reserve(server, -1) == "Spot1")
		task.spawn(assert(gate))
		assert(reserve(server, -2) == nil, "the departed player's deployment took the place back")
	end,
	["an opponent who arrives while the character loads moves the arrival"] = function()
		local store, server = start({ 300, 600 })
		local a = server.startRaid("A")
		local first = a.Position.X
		a.Position = Vector3.new(0, 0, 5000)
		store.advance(20)
		local other = if first == 300 then 600 else 300
		server.characters.load = function(player)
			if player.key == "B" then
				a.Position = Vector3.new(other, 0, 0) -- walks onto the place being held
			end
			return true, nil
		end
		local b = server.startRaid("B")
		assert(b.Position.X == first, `arrived at {b.Position.X}, next to an opponent`)
	end,
}
