--!strict
-- RaidServerPlay.spec.luau: the real loot, boarding, death and settlement services on a dedicated raid. The test gateway
-- loads its profiles directly, because the raid-side load does not exist yet.

local RaidHelpers = require(script.Parent.RaidHelpers)

local function start(size: number): (RaidHelpers.World, RaidHelpers.Party)
	local world = RaidHelpers.new()
	local server = world.server
	local profiles = server.profiles :: any
	local RaidStates = require(server.modules.RaidStates) :: any
	local Inventory = require(server.modules.Inventory) :: any
	local RaidExit = server.exit :: any
	world.gateway.accept = function(player, arrival)
		profiles.load(player, function() end)
		return (Inventory.beginRaid(profiles.get(player).holdings, arrival.raidId))
	end
	world.gateway.enter = function(player)
		return profiles.commit(player)
	end
	world.gateway.play = function(player, arrival)
		local state = RaidStates.new("Looting")
		state.raidId, state.cycleId = arrival.raidId, arrival.cycleId
		state.raidStartedAt = world.fake.time.now()
		RaidStates.byPlayer[player] = state
		RaidExit.watch(player, state, (server :: any).query.humanoid(player))
		return true
	end
	local party = world.reserve(size)
	world.start(party.raidId)
	world.enter(party)
	return world, party
end

return {
	["loot and extraction work and are saved under the player's own raid id"] = function()
		local world, party = start(1)
		local server, player = world.server, party.players[1]
		world.advance(0)
		assert(server.open(player, "Beach"))
		world.advance(10)
		assert(server.board(player))
		world.advance(12)
		assert(assert(player.result).outcome == "Extracted" and assert(player.result).saved)
		local data = world.fake.time.read(player.key).data
		assert(#data.stash == 1 and data.raid == nil)
		assert(data.settledRaids[1] == world.evidence[player].raidId and data.settledRaids[1] ~= party.raidId)
		assert(world.phase() == "Active", "the raid ended while it could still be offered")
	end,
	["a death leaves the others in the same raid"] = function()
		local world, party = start(2)
		local dead, alive = party.players[1], party.players[2]
		dead.alive = false
		dead.Died.fire()
		world.advance(1)
		assert(assert(dead.result).outcome == "Died" and world.server.state(alive).phase == "Looting")
		assert(world.server.cycle.snapshot().participants == 1 and world.raid().mix[2] == 1)
	end,
	["the deadline settles whoever is left, then the server retires"] = function()
		local world, party = start(1)
		local player = party.players[1]
		world.advance(481)
		assert(assert(player.result).outcome == "MissedExtraction" and world.phase() == "Finishing")
		world.advance(60)
		assert(world.phase() == "Retired" and world.server.host.dismissed[player])
	end,
	["shutdown in play saves the raid as a shutdown"] = function()
		local world, party = start(1)
		local player = party.players[1]
		world.advance(0)
		assert(world.server.open(player, "Beach"))
		local box = world.close()
		world.advance(1)
		assert(box.done and world.server.profiles.isIdle())
		local record = world.fake.time.read(player.key)
		assert(record.lock == nil and record.data.raid == nil and #record.data.stash == 0)
	end,
}
