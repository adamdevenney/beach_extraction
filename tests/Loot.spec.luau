--!strict
-- Loot.spec.luau: what containers hold, and who gets it when several players want the same thing.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local Configs = game:GetService("ReplicatedStorage").Shared.Configs
local Items = require(Configs.Items)
local LootTable = require(Configs.LootTable)

local function start()
	local store = FakeStore.new()
	return store, FakeServer.new(store)
end

local function rejects(reason: string, ok: boolean, actual: string?)
	assert(not ok and actual == reason, `expected {reason}, got {ok} {actual}`)
end

local function contents(server: FakeServer.Server, seed: number): string
	local list = {}
	for id, slot in server.loot.generate(server.containers, seed) do
		table.insert(list, `{id}={slot.itemId}`)
	end
	table.sort(list)
	return table.concat(list, ",")
end

return {
	["every valuable is fully described and every pool is usable"] = function()
		local valuables = {}
		for location, pool in LootTable.POOLS do
			local weights, total = LootTable.weightsFor(location), 0
			for _, weight in weights do
				total += weight
			end
			assert(total > 0, location)
			for _, itemId in pool.items do
				local def = Items.get(itemId)
				assert(def.rarity and def.description and def.value > 0 and def.category ~= "Equipment", itemId)
				valuables[itemId] = true
			end
		end
		local count = 0
		for _ in valuables do
			count += 1
		end
		assert(count == 26, `{count} valuables can be found`)
		assert(valuables[LootTable.STARTER_ITEM])
	end,
	["rarity ranges start and end where the weights say"] = function()
		for _, case in
			{
				{ 0, "Common" },
				{ 0.5499, "Common" },
				{ 0.55, "Uncommon" },
				{ 0.8199, "Uncommon" },
				{ 0.82, "Rare" },
				{ 0.9399, "Rare" },
				{ 0.94, "Epic" },
				{ 0.9899, "Epic" },
				{ 0.99, "Legendary" },
				{ 0.99999, "Legendary" },
			} :: { { any } }
		do
			local rarity = LootTable.pickRarity(LootTable.BASE_WEIGHTS, case[1])
			assert(rarity == case[2], `{case[1]} gave {rarity}`)
		end
		local only = { Common = 0, Uncommon = 0, Rare = 3, Epic = 0, Legendary = 0 }
		assert(LootTable.pickRarity(only, 0) == "Rare" and LootTable.pickRarity(only, 0.99999) == "Rare")
	end,
	["locations keep to their own items and weights"] = function()
		assert(LootTable.weightsFor("Beach").Common == 65 and LootTable.weightsFor("Beach").Rare == 12)
		assert(LootTable.weightsFor("Beach").Legendary == 0, "a rarity with no items can still be rolled")
		local rng = Random.new(7)
		for location, pool in LootTable.POOLS do
			for _ = 1, 300 do
				assert(table.find(pool.items, LootTable.roll(location, rng)), location)
			end
		end
	end,
	["no location is a guaranteed high-value farm"] = function()
		local best, worst = 0, math.huge
		for location, pool in LootTable.POOLS do
			local weights, total, expected = LootTable.weightsFor(location), 0, 0
			for rarity, weight in weights do
				local sum, count = 0, 0
				for _, itemId in pool.items do
					if Items.get(itemId).rarity == rarity then
						sum, count = sum + assert(Items.get(itemId).value), count + 1
					end
				end
				total += weight
				expected += if count > 0 then weight * sum / count else 0
			end
			assert(weights.Legendary / total <= 0.025 and (weights.Epic + weights.Legendary) / total <= 0.1, location)
			assert(weights.Common / total >= 0.4, `{location} rarely disappoints`)
			best = math.max(best, expected / total)
			worst = math.min(worst, expected / total)
		end
		assert(best < worst * 2.5, `an average find is worth {worst} in one place and {best} in another`)
	end,
	["containers are listed in the order of their ids, whatever order the map gives"] = function()
		local made: { Part } = {}
		for _, id in { "~TestB", "!TestC", "~TestA" } do
			local container = Instance.new("Part")
			container:SetAttribute("ContainerId", id)
			container:SetAttribute("Location", "Beach")
			container:AddTag("LootContainer")
			container.Parent = workspace
			table.insert(made, container)
		end
		local fresh: any = game:GetService("ServerScriptService").Server.Services:Clone()
		local ok, containers = pcall(function(): { { id: string } }
			return (require(fresh.LootWorld) :: any).containers()
		end)
		for _, container in made do
			container:Destroy()
		end
		assert(ok, tostring(containers))
		assert(containers[1].id == "!TestC" and containers[#containers].id == "~TestB")
		for i = 2, #containers do
			assert(containers[i - 1].id < containers[i].id, `{containers[i].id} is out of order`)
		end
	end,
	["the same seed fills containers the same way"] = function()
		local _, server = start()
		assert(contents(server, 42) == contents(server, 42))
		local different = false
		for seed = 1, 10 do
			different = different or contents(server, seed) ~= contents(server, 42)
		end
		assert(different, "the seed is ignored")
	end,
	["each beginner has their own starter watch, once"] = function()
		local _, server = start()
		local a, b = server.startRaid("A"), server.startRaid("B")
		for _, player in { a, b } do
			assert(server.state(player).starterAvailable and server.open(player, "Starter"))
			assert(server.items(player)[1].itemId == "GoldWatch" and not server.state(player).starterAvailable)
			rejects("AlreadyLooted", server.open(player, "Starter"))
		end
	end,
	["the starter watch cannot be farmed"] = function()
		local store, server = start()
		local player = server.startRaid("A")
		assert(server.open(player, "Starter"))
		assert(server.insure(player, server.items(player)[1].uid))
		store.state.clock += 150 -- the server crashes and the profile opens elsewhere
		local nextServer = FakeServer.new(store)
		local again = nextServer.join("A")
		assert(assert(nextServer.profiles.get(again)).raidsStarted == 1)
		assert(nextServer.raids.deploy(again))
		store.advance(0)
		assert(not nextServer.state(again).starterAvailable)
		rejects("AlreadyLooted", nextServer.open(again, "Starter"))
	end,
	["a deployment that failed does not use up the starter watch"] = function()
		local store, server = start()
		local load = server.characters.load
		server.characters.load = function()
			return false, "simulated failure"
		end
		local player = server.join("A")
		assert(server.raids.deploy(player))
		store.advance(1)
		server.characters.load = load
		assert(server.raids.deploy(player))
		store.advance(0)
		assert(server.state(player).starterAvailable)
	end,
	["only one of two players gets a shared item"] = function()
		local _, server = start()
		local a, b = server.startRaid("A"), server.startRaid("B")
		assert(server.open(a, "Hotel"))
		rejects("TakenByOther", server.open(b, "Hotel"))
		rejects("AlreadyLooted", server.open(a, "Hotel"))
		assert(#server.items(a) == 1 and #server.items(b) == 0)
		assert(server.open(b, "Marina"), "taking one container closed another")
	end,
	["a full bag leaves the item for someone else"] = function()
		local _, server = start()
		local a, b = server.startRaid("A"), server.startRaid("B")
		for _ = 1, 6 do
			server.find(a, "PaintedShells")
		end
		rejects("BagFull", server.open(a, "Hotel"))
		rejects("BagFull", server.open(a, "Starter"))
		assert(not server.containers[4].opened and server.state(a).starterAvailable)
		assert(server.open(b, "Hotel"))
	end,
	["invalid requests take nothing"] = function()
		local _, server = start()
		local player = server.startRaid("A")
		local state = server.state(player)
		local function request(id: any): (boolean, string?)
			return server.loot.openContainer(player, state, id, state.raidId)
		end
		rejects("TooFar", request("Hotel"))
		rejects("TooFar", request("Starter"))
		for _, id in { "", "Nowhere", 5, {}, string.rep("x", 65) } :: { any } do
			rejects("BadContainer", request(id))
		end
		rejects("BadContainer", request(nil))
		player.alive = false
		rejects("TooFar", server.open(player, "Hotel"))
		player.alive = true
		state.phase = "Boarding"
		rejects("NotLooting", server.open(player, "Hotel"))
		assert(#server.items(player) == 0 and not server.containers[4].opened)
	end,
	["opened containers stay open until everyone has left, then refill"] = function()
		local store, server = start()
		local a, b = server.startRaid("A"), server.startRaid("B")
		assert(server.open(a, "Hotel") and server.containers[4].opened)
		server.leave(a)
		store.advance(10)
		assert(server.containers[4].opened, "leaving refilled a container")
		rejects("TakenByOther", server.open(b, "Hotel"))
		b.alive = false
		b.Died.fire()
		store.advance(5)
		assert(not server.containers[4].opened)
		assert(server.raids.returnToYacht(b) and server.raids.deploy(b))
		store.advance(10)
		assert(server.open(b, "Hotel"))
	end,
	["a request from an earlier raid is refused"] = function()
		local store, server = start()
		local player = server.startRaid("A")
		local old = server.state(player)
		player.alive = false
		player.Died.fire()
		store.advance(1)
		rejects("NotLooting", server.loot.openContainer(player, old, "Hotel", old.raidId))
		assert(server.raids.returnToYacht(player) and server.raids.deploy(player))
		store.advance(10)
		rejects("OldRaid", server.open(player, "Hotel", old.raidId))
		old.phase = "Looting"
		rejects("NotLooting", server.loot.openContainer(player, old, "Hotel", old.raidId))
		assert(#server.items(player) == 0 and not server.containers[4].opened)
	end,
}
