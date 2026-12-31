--!strict
-- Lobby.spec.luau: a yacht server on its own. The raid modules are removed first, so touching one would be an error.

local Services = game:GetService("ServerScriptService").Server.Services
local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local ISLAND = {
	"RaidCycle",
	"RaidService",
	"RaidServer",
	"RaidDeploy",
	"RaidExit",
	"RaidArrivals",
	"RaidReporter",
	"LootService",
	"LootWorld",
	"SpawnService",
	"SpawnWorld",
	"ExtractionService",
	"ExtractionWorld",
	"ExtractionPlan",
	"Boarding",
	"BoardStore",
	"BoardStorage",
	"Matchmaker",
}

local function start(): any
	local store = FakeStore.new()
	local modules: any = Services:Clone()
	for _, name in ISLAND do
		modules[name]:Destroy()
	end
	local Clock = require(modules.Clock) :: any
	Clock.utc, Clock.time, Clock.synced, Clock.wait, Clock.delay = store.now, store.now, store.now, store.wait, store.delay
	Clock.defer = function(action, ...)
		store.delay(0, action, ...)
	end
	local ProfileService = require(modules.ProfileService) :: any
	local lobby: any = { store = store, handled = {}, pushed = {}, characters = 0, profiles = ProfileService }
	local ServerHost = require(modules.ServerHost) :: any
	ServerHost.handle = function(_, action, _, handler)
		lobby.handled[action] = handler
	end
	ServerHost.serve = function(handlers)
		lobby.handlers = handlers
	end
	local CharacterService = require(modules.CharacterService) :: any
	CharacterService.remove = function() end
	CharacterService.load = function()
		lobby.characters += 1
		return true, nil
	end
	local RaidStates = require(modules.RaidStates) :: any
	RaidStates.send = function(remote: RemoteEvent, _, payload)
		lobby.pushed[remote.Name] = table.clone(payload)
	end
	lobby.states = RaidStates.byPlayer
	lobby.profiles.useStorage(function(player: any)
		return store.deps.storage, player.key
	end);
	(require(modules.LobbyService) :: any).start()
	lobby.join = function(key: string): any
		local player = FakeServer.player(key)
		task.spawn(lobby.handlers.join, player)
		return player
	end
	return lobby
end

return {
	["the yacht loads a profile and shows the stash without any raid module"] = function()
		local lobby = start()
		local player = lobby.join("A")
		local shown = lobby.pushed.RaidStateUpdated
		assert(shown.phase == "Yacht" and shown.profile == "Ready" and shown.deployBlock == "DeployUnavailable")
		assert(shown.cycle == nil and shown.extracts == nil)
		assert(lobby.handled.OpenStash(player) and lobby.pushed.StashUpdated.total == 0)
	end,
	["deploying is refused and changes nothing"] = function()
		local lobby = start()
		local player = lobby.join("A")
		local commits = lobby.store.state.commits
		local ok, reason = lobby.handled.Deploy(player)
		assert(not ok and reason == "DeployUnavailable")
		lobby.store.advance(25)
		assert(lobby.states[player].phase == "Yacht" and lobby.characters == 0)
		assert(lobby.profiles.get(player).holdings.raid == nil and lobby.store.state.commits == commits)
		for _, action in { "OpenContainer", "InsureItem", "StartExtract", "CallExtract", "ReturnToYacht" } do
			ok, reason = lobby.handled[action](player, "Beach", "raid")
			assert(not ok and reason == "NotInRaid", action)
		end
	end,
	["the deploy button retries a failed load"] = function()
		local lobby = start()
		lobby.store.state.down = true
		local player = lobby.join("A")
		lobby.store.advance(30)
		assert(lobby.profiles.status(player) == "Failed")
		lobby.store.state.down = false
		local ok, reason = lobby.handled.Deploy(player)
		assert(not ok and reason == "ProfileNotReady")
		lobby.store.advance(1)
		assert(lobby.profiles.status(player) == "Ready")
	end,
	["leaving and shutdown release every profile"] = function()
		local lobby = start()
		local first, second = lobby.join("A"), lobby.join("B")
		assert(lobby.store.read("A").lock and lobby.store.read("B").lock)
		task.spawn(lobby.handlers.leave, first)
		assert(lobby.store.read("A").lock == nil and lobby.states[first] == nil)
		local closed = false
		task.spawn(function()
			lobby.handlers.close(Enum.CloseReason.DeveloperShutdown)
			closed = true
		end)
		lobby.store.advance(1)
		assert(closed and lobby.store.read("B").lock == nil and lobby.states[second] == nil)
		local late = lobby.join("C")
		assert(lobby.states[late] == nil and lobby.store.read("C") == nil, "a closing yacht took a player")
	end,
}
