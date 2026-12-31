--!strict
-- FakeServer.luau: runs the real raid and profile services as a separate simulated server.
-- It clones the modules, so live state is never touched, then replaces time, storage, characters and messages.

local Services = game:GetService("ServerScriptService").Server.Services
local Shared = game:GetService("ReplicatedStorage").Shared
local Types = require(Shared.Types)
local FakeStore = require(script.Parent.FakeStore)
local FakeTypes = require(script.Parent.FakeTypes)
local FakeWorld = require(script.Parent.FakeWorld)

export type Player = FakeTypes.Player
export type Server = FakeTypes.Server
type Signal = FakeTypes.Signal

local FakeServer = {}

local function signal(): Signal
	local handlers: { [any]: () -> () } = {}
	return {
		Connect = function(_, handler: () -> ())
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

local lastUserId = FakeStore.USER_ID

function FakeServer.player(key: string): Player
	lastUserId += 1
	local player: any =
		{ key = key, UserId = lastUserId, Parent = true, Died = signal(), CharacterRemoving = signal(), alive = true, atPier = true }
	player.Kick = function(_, message: string)
		player.kicked = message
	end
	return player
end

-- `idle` leaves the raid cycle to the test, which then starts the server in some role.
function FakeServer.new(store: FakeStore.Store, idle: boolean?): Server
	local modules: any = Services:Clone()
	local Clock = require(modules.Clock) :: any
	Clock.utc, Clock.time, Clock.wait, Clock.delay = store.now, store.now, store.wait, store.delay
	Clock.synced = store.now
	Clock.defer = function(action, ...)
		store.delay(0, action, ...)
	end
	Clock.between = function(low: number, high: number)
		return (low + high) / 2
	end

	-- One object per player, so services that hold on to it still see later changes.
	local function humanoid(player: any): any
		if player.characterGone then
			return nil
		end
		player.humanoid = player.humanoid
			or setmetatable({ Died = player.Died }, {
				__index = function(_, name: string)
					return if name == "Health" then (if player.alive then 100 else 0) else nil
				end,
			})
		return player.humanoid
	end
	local CharacterService = require(modules.CharacterService) :: any
	local realStream = CharacterService.stream
	CharacterService.stream = function()
		return true
	end
	CharacterService.load = function(player)
		player.alive, player.characterGone = true, false
		return true, nil
	end
	CharacterService.prepare = function(player, _, cframe)
		player.Position = cframe.Position
		return humanoid(player)
	end
	CharacterService.remove = function() end
	local world = FakeWorld.install(modules, humanoid)

	local RaidStates = require(modules.RaidStates) :: any
	local results: { Types.RaidSummary } = {}
	local events: { { player: Player, id: unknown } } = {}
	RaidStates.send = function(remote: RemoteEvent, player: Player, payload: any)
		if remote.Name == "RaidResults" then
			local result = table.clone(payload)
			player.result = result
			table.insert(results, result)
		elseif remote.Name == "RaidEvent" then
			table.insert(events, { player = player, id = payload })
		elseif remote.Name == "RaidStateUpdated" then
			player.seen = payload.extracts
		elseif remote.Name == "StashUpdated" then
			player.stash = payload
		end
	end
	local ProfileService = require(modules.ProfileService) :: any
	ProfileService.useStorage(function(player: any)
		return store.deps.storage, player.key
	end)

	local ServerHost = require(modules.ServerHost) :: any
	local host: FakeTypes.Host = { handled = {}, dismissed = {}, handlers = nil, role = nil, refused = nil }
	ServerHost.serve = function(handlers)
		assert(not host.handlers, "a second role connected to this server")
		host.handlers = handlers
	end
	ServerHost.handle = function(_, action: string, _, handler)
		assert(not host.handled[action], `{action} was connected twice`)
		host.handled[action] = handler
	end
	ServerHost.dismiss = function(player: Player, message: string)
		host.dismissed[player] = message
	end
	ServerHost.refuse = function(message: string)
		host.refused = message
	end
	ServerHost.publish = function(role)
		host.role = role
	end

	local Inventory = require(modules.Inventory) :: any
	local RaidExit = require(modules.RaidExit) :: any
	local RaidService = require(modules.RaidService) :: any
	if not idle then
		(require(modules.RaidCycle) :: any).startRepeating()
	end
	local server = {
		modules = modules,
		host = host,
		loads = 0,
		profiles = ProfileService,
		raids = RaidService,
		exit = RaidExit,
		cycle = require(modules.RaidCycle) :: any,
		characters = CharacterService,
		stream = realStream,
		spawns = require(modules.SpawnService) :: any,
		spawnWorld = world.spawnWorld,
		query = world.query,
		extraction = require(modules.ExtractionService) :: any,
		overrides = world.overrides, -- set before the first deployment of a raid: alternatives, opensAfter
		shown = world.shown, -- marker -> status in the map
		places = world.places,
		spots = world.spots,
		containers = world.containers,
		events = events, -- every timeline event sent to a client
		loot = require(modules.LootService) :: any,
		guard = require(modules.RequestGuard) :: any,
		stash = require(modules.StashService) :: any,
		results = results, -- every summary sent to a client, as it was when sent
	}

	function server.state(player: Player): Types.PlayerRaidState
		return assert(RaidStates.byPlayer[player], "the player has no raid state")
	end

	function server.join(key: string): Player
		local player = FakeServer.player(key)
		task.spawn(RaidService.join, player)
		return player
	end

	function server.removeCharacter(player: Player)
		player.characterGone = true
		player.CharacterRemoving.fire()
	end

	function server.leave(player: Player)
		task.spawn(RaidExit.leave, player)
		player.Parent = nil
	end

	-- Joins and reaches the beach with a personal knife. Returns the knife's uid.
	function server.startRaid(key: string): (Player, string)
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

	-- Walks to a container and opens it.
	function server.open(player: Player, id: string, raidId: string?): (boolean, string?)
		player.Position = Vector3.new(0, 0, -100)
		for _, container in world.containers do
			if container.id == id then
				player.Position = container.position
			end
		end
		local state = server.state(player)
		return server.loot.openContainer(player, state, id, raidId or state.raidId)
	end

	function server.items(player: Player): { Types.ItemInstance }
		local found = {}
		for _, item in ProfileService.get(player).holdings.raid.inventory.items do
			if item.ownership == "Scavenged" then
				table.insert(found, item)
			end
		end
		return found
	end

	function server.find(player: Player, itemId: string): string
		local item = Inventory.create(itemId, "Scavenged")
		assert(Inventory.addFind(ProfileService.get(player).holdings, item))
		return item.uid
	end

	function server.insure(player: Player, uid: string?): (boolean, string?)
		return server.loot.insureItem(player, server.state(player), uid)
	end

	-- Starts boarding where the player stands: player.zone, or Pier 3.
	function server.board(player: Player, id: string?): (boolean, string?)
		return RaidService.startExtract(player, id or player.zone or "Pier3", server.state(player).raidId)
	end

	function server.extract(player: Player)
		store.advance(50)
		assert(server.board(player))
		store.advance(12)
	end

	return server
end

-- True when the saved stash is exactly these uids, in any order.
function FakeServer.stashIs(record: FakeStore.Record, uids: { string }): boolean
	for _, item in record.data.stash do
		if not table.find(uids, item.uid) then
			return false
		end
	end
	return #record.data.stash == #uids
end

return FakeServer
