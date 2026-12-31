--!strict
-- LobbyService.luau: a server that is only the yacht: loads profiles, shows the stash and releases profiles again.
-- Loads no raid module. Deploying is refused until matchmaking and teleports are connected, never replaced by a local raid.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local CharacterService = require(script.Parent.CharacterService)
local Clock = require(script.Parent.Clock)
local ProfileService = require(script.Parent.ProfileService)
local RaidStates = require(script.Parent.RaidStates)
local RequestGuard = require(script.Parent.RequestGuard)
local ServerHost = require(script.Parent.ServerHost)
local StashService = require(script.Parent.StashService)

local SHUTDOWN_WAIT_SECONDS = 25 -- Roblox stops the server after 30

local LobbyService = {}

local states = RaidStates.byPlayer
local closing = false

local IN_RAID_ONLY: { [string]: RemoteEvent } = {
	OpenContainer = Remotes.OpenContainer,
	InsureItem = Remotes.InsureItem,
	StartExtract = Remotes.StartExtract,
	CallExtract = Remotes.CallExtract,
	ReturnToYacht = Remotes.ReturnToYacht,
}

RaidStates.useView(function(_, state)
	state.deployBlock = "DeployUnavailable"
end)

local function loadProfile(player: Player)
	ProfileService.load(player, function()
		RaidStates.push(player, nil)
	end)
end

function LobbyService.join(player: Player)
	if states[player] or closing then
		return
	end
	states[player] = RaidStates.new("Yacht")
	CharacterService.remove(player)
	RaidStates.push(player, nil)
	loadProfile(player)
end

-- The same button retries a profile that failed to load.
function LobbyService.deploy(player: Player): (boolean, string?)
	if not states[player] then
		return false, "NotOnYacht"
	elseif ProfileService.status(player) == "Failed" then
		Clock.defer(loadProfile, player)
		return false, "ProfileNotReady"
	end
	return false, "DeployUnavailable"
end

function LobbyService.leave(player: Player)
	if states[player] then
		states[player] = nil
		RequestGuard.clear(player)
		ProfileService.release(player)
	end
end

-- Yields until every profile is released or the shared deadline passes.
function LobbyService.close(_: Enum.CloseReason)
	closing = true
	local deadline = Clock.time() + SHUTDOWN_WAIT_SECONDS
	ProfileService.beginShutdown(deadline)
	for player in table.clone(states) do
		task.spawn(LobbyService.leave, player)
	end
	while not ProfileService.isIdle() and Clock.time() < deadline do
		Clock.wait(0.1)
	end
end

function LobbyService.start()
	ServerHost.handle(Remotes.Deploy, "Deploy", RaidStates.push, LobbyService.deploy)
	ServerHost.handle(Remotes.OpenStash, "OpenStash", RaidStates.push, StashService.open)
	for action, remote in IN_RAID_ONLY do
		ServerHost.handle(remote, action, RaidStates.push, function()
			return false, "NotInRaid"
		end)
	end
	ServerHost.serve({ join = LobbyService.join, leave = LobbyService.leave, close = LobbyService.close })
end

return LobbyService
