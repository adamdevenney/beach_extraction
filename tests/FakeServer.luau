--!strict
-- FakeServer.luau: runs the real raid and profile services as a separate simulated server.
-- It clones the modules, so live state is never touched, then replaces time, storage, characters and messages.

local Services = game:GetService("ServerScriptService").Server.Services

local FakeServer = {}

local function signal()
	local handlers: { [any]: (...any) -> () } = {}
	return {
		Connect = function(_, handler)
			local connection = {}
			connection.Disconnect = function()
				handlers[connection] = nil
			end
			handlers[connection] = handler
			return connection
		end,
		fire = function()
			for _, handler in table.clone(handlers) do
				handler()
			end
		end,
	}
end

function FakeServer.player(key: string): any
	local player: any = { key = key, UserId = 1, Parent = true, Died = signal(), CharacterRemoving = signal(), alive = true }
	player.Kick = function(_, message)
		player.kicked = message
	end
	return player
end

function FakeServer.new(store: any)
	local modules: any = Services:Clone()
	local Clock = require(modules.Clock) :: any
	Clock.utc, Clock.time, Clock.wait, Clock.delay = store.now, store.now, store.wait, store.delay
	Clock.defer = function(action, ...)
		store.delay(0, action, ...)
	end
	Clock.between = function(low, high)
		return (low + high) / 2
	end

	local function humanoid(player: any): any
		return { Health = if player.alive then 100 else 0, Died = player.Died }
	end
	local CharacterService = require(modules.CharacterService) :: any
	CharacterService.load = function(player)
		player.alive = true
		return true, nil
	end
	CharacterService.prepare = humanoid
	CharacterService.remove = function() end
	local WorldQuery = require(modules.WorldQuery) :: any
	WorldQuery.position = function()
		return Vector3.zero
	end
	WorldQuery.humanoid = humanoid
	WorldQuery.isAliveNear = function(player)
		return player.alive
	end

	local RaidStates = require(modules.RaidStates) :: any
	local results: { any } = {}
	RaidStates.send = function(remote, _, payload)
		if remote.Name == "RaidResults" then
			table.insert(results, table.clone(payload))
		end
	end
	local ProfileService = require(modules.ProfileService) :: any
	ProfileService.useStorage(function(player: any)
		return store.deps.storage, player.key
	end)

	local Inventory = require(modules.Inventory) :: any
	local RaidExit = require(modules.RaidExit) :: any
	local RaidService = require(modules.RaidService) :: any
	local server = {
		profiles = ProfileService,
		raids = RaidService,
		exit = RaidExit,
		loot = require(modules.LootService) :: any,
		guard = require(modules.RequestGuard) :: any,
		results = results, -- every summary sent to a client, as it was when sent
	}

	function server.state(player: any): any
		return RaidStates.byPlayer[player]
	end

	function server.join(key: string): any
		local player = FakeServer.player(key)
		task.spawn(RaidService.join, player)
		return player
	end

	function server.leave(player: any)
		task.spawn(RaidExit.leave, player)
		player.Parent = nil
	end

	-- Joins and reaches the beach with a personal knife. Returns the knife's uid.
	function server.startRaid(key: string): (any, string)
		local player = server.join(key)
		local holdings = ProfileService.get(player).holdings
		local knife = Inventory.create("BasicKnife", "Personal")
		table.insert(holdings.stash, knife)
		assert(Inventory.selectLoadout(holdings, { knife.uid }))
		assert(RaidService.deploy(player))
		store.advance(0)
		assert(server.state(player).phase == "Looting", `expected Looting, got {server.state(player).phase}`)
		return player, knife.uid
	end

	function server.find(player: any, itemId: string): string
		local item = Inventory.create(itemId, "Scavenged")
		assert(Inventory.addFind(ProfileService.get(player).holdings, item))
		return item.uid
	end

	function server.insure(player: any, uid: string?): (boolean, string?)
		return server.loot.insureItem(player, server.state(player), uid)
	end

	function server.extract(player: any)
		store.advance(50)
		assert(RaidService.startExtract(player))
		store.advance(5)
	end

	return server
end

-- True when the saved stash is exactly these uids, in any order.
function FakeServer.stashIs(record: any, uids: { string }): boolean
	for _, item in record.data.stash do
		if not table.find(uids, item.uid) then
			return false
		end
	end
	return #record.data.stash == #uids
end

return FakeServer
