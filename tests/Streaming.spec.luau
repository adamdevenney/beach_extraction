--!strict
-- Streaming.spec.luau: a slow, failed or abandoned streaming request must never cost equipment, a place or a raid.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local function start()
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	server.characters.stream = server.stream
	local load = server.characters.load
	server.characters.load = function(player)
		server.loads += 1
		return load(player)
	end
	return store, server
end

-- Joins with a personal knife selected, so losing the reservation would show.
local function join(server: FakeServer.Server, request: (FakeServer.Player, Vector3, number) -> ()): FakeServer.Player
	local player = server.join("A")
	player.RequestStreamAroundAsync = function(_, position, seconds)
		player.requests = (player.requests or 0) + 1
		player.streamed = position
		request(player, position, seconds)
	end
	return player
end

local function hang()
	coroutine.yield()
end

local function restored(server: FakeServer.Server, player: FakeServer.Player)
	assert(server.state(player).phase == "Yacht", server.state(player).phase)
	assert(assert(server.profiles.get(player)).holdings.raid == nil, "the reservation was kept")
	assert(server.cycle.snapshot().participants == 0, "the place in the raid was not given back")
	assert(assert(server.profiles.get(player)).raidsStarted == 0, "a failed deployment counted as a raid")
end

return {
	["the destination is requested before the character loads"] = function()
		local store, server = start()
		local loadsAtRequest
		local player = join(server, function()
			loadsAtRequest = server.loads
		end)
		assert(server.raids.deploy(player))
		store.advance(1)
		assert(server.state(player).phase == "Looting" and loadsAtRequest == 0)
		assert(player.streamed == player.Position and player.requests == 1)
	end,
	["a request that never answers delays the deployment by a bounded time"] = function()
		local store, server = start()
		local player = join(server, hang)
		assert(server.raids.deploy(player))
		store.advance(4)
		assert(server.state(player).phase == "Deploying" and server.loads == 0)
		store.advance(2)
		assert(server.state(player).phase == "Looting" and server.loads == 1)
		store.advance(30)
		assert(server.loads == 1 and server.state(player).phase == "Looting", "the old timeout ended a raid")
	end,
	["a request that errors does not stop the deployment"] = function()
		local store, server = start()
		local player = join(server, function()
			error("simulated streaming failure")
		end)
		assert(server.raids.deploy(player))
		store.advance(1)
		assert(server.state(player).phase == "Looting" and server.loads == 1)
	end,
	["repeated requests while streaming start nothing else"] = function()
		local store, server = start()
		local player = join(server, hang)
		assert(server.raids.deploy(player))
		local raidId = server.state(player).raidId
		for _ = 1, 5 do
			store.advance(1)
			local ok = server.raids.deploy(player)
			assert(not ok, "a second deployment started")
		end
		store.advance(2)
		assert(server.state(player).raidId == raidId and server.loads == 1 and player.requests == 1)
		assert(assert(server.profiles.get(player)).raidsStarted == 1)
	end,
	["leaving while streaming loads no character and frees everything"] = function()
		local store, server = start()
		local player = join(server, hang)
		assert(server.raids.deploy(player))
		store.advance(1)
		server.leave(player)
		store.advance(30)
		assert(server.loads == 0 and server.cycle.snapshot().participants == 0)
		assert(server.spawns.reserve({ userId = -1, enemies = {}, beginner = false }) ~= nil)
	end,
	["streaming never pushes a deployment past its timeout"] = function()
		local store, server = start()
		for _, spot in server.spots do
			spot.clear = false
		end
		local player = join(server, hang)
		assert(server.raids.deploy(player))
		store.advance(11.5)
		server.spots[1].clear = true
		store.advance(7)
		assert(server.state(player).phase == "Looting", "a late start left no time to load the character")
	end,
	["a character that never loads still returns everything"] = function()
		local store, server = start()
		local gate: thread?
		server.characters.load = function()
			gate = coroutine.running()
			coroutine.yield()
			return true, nil
		end
		local removed = 0
		server.characters.remove = function()
			removed += 1
		end
		local player = join(server, hang)
		assert(server.raids.deploy(player))
		store.advance(21)
		restored(server, player)
		local before = removed
		task.spawn(assert(gate))
		assert(removed == before + 1, "a late character was left on the yacht")
		restored(server, player)
	end,
	["a slow arrival cannot outlive the raid or reopen admission"] = function()
		local store, server = start()
		local first = server.startRaid("First")
		store.advance(85)
		local player = join(server, hang)
		assert(server.raids.deploy(player), "admitted before the window closed")
		store.advance(6)
		assert(server.state(player).phase == "Looting", "admitted players may arrive just after the window")
		assert(server.cycle.endsAt(server.state(player).cycleId) == server.cycle.endsAt(server.state(first).cycleId))
		local late = server.join("Late")
		local ok, reason = server.raids.deploy(late)
		assert(not ok and reason == "RaidClosed")
	end,
}
