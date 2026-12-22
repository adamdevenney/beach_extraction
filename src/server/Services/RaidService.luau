--!strict
-- RaidService.luau: each player's lifecycle: Yacht, Deploying, Looting, Boarding, Results and back to Yacht.
-- Server-authoritative. RaidExit handles every way a raid ends.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local CharacterService = require(script.Parent.CharacterService)
local Clock = require(script.Parent.Clock)
local Inventory = require(script.Parent.Inventory)
local LootService = require(script.Parent.LootService)
local Profile = require(script.Parent.Profile)
local ProfileService = require(script.Parent.ProfileService)
local RaidExit = require(script.Parent.RaidExit)
local RaidStates = require(script.Parent.RaidStates)
local RequestGuard = require(script.Parent.RequestGuard)
local WorldQuery = require(script.Parent.WorldQuery)

local DEPLOY_TIMEOUT_SECONDS = 20 -- covers saving the reservation and loading the character
local PIER_REVEAL_SECONDS = 50 -- GDD: a clear Pier 3 route by 60s
local BOARDING_SECONDS = 5
local EXTRACT_RADIUS = 14

local RaidService = {}

local states = RaidStates.byPlayer
local push = RaidStates.push

local function now(): number
	return workspace:GetServerTimeNow()
end

local function pierPosition(): Vector3?
	return WorldQuery.position("Extracts", "Pier3")
end

local function enterYacht(player: Player, result: Types.ActionResult?)
	local previous = states[player]
	local state = RaidStates.new("Yacht")
	state.lastRaid = if previous then previous.lastRaid else nil
	states[player] = state
	RaidExit.leaveWorld(player)
	push(player, result)
end

local function revealPier(player: Player, raidId: string)
	local state = states[player]
	if not state or state.raidId ~= raidId or state.phase ~= "Looting" then
		return
	end
	state.pierRevealed = true
	RaidStates.showPier(player, pierPosition())
	push(player, nil)
end

local function completeExtract(player: Player, raidId: string)
	local state = states[player]
	if not state or state.raidId ~= raidId or state.phase ~= "Boarding" then
		return -- died, left or already settled during boarding
	end
	if not WorldQuery.isAliveNear(player, pierPosition(), EXTRACT_RADIUS) then
		state.phase, state.boardingEndsAt = "Looting", nil
		push(player, nil)
		return
	end
	RaidExit.finish(player, state, "Extracted", nil)
end

local function abortDeploy(player: Player, state: Types.PlayerRaidState, reason: string)
	if states[player] ~= state or state.phase ~= "Deploying" then
		return
	end
	warn(`[RaidService] deployment failed: {reason}`)
	local profile = ProfileService.get(player)
	if profile then
		Profile.settle(profile, state.raidId, "DeployFailed")
		task.spawn(ProfileService.commit, player)
	end
	enterYacht(player, { requestId = "", action = "Deploy", ok = false, reason = "DeployFailed" })
end

local function beginRaid(player: Player, state: Types.PlayerRaidState, humanoid: Humanoid)
	local profile = ProfileService.get(player)
	if not profile then
		abortDeploy(player, state, "profile is no longer owned by this server")
		return
	end
	RaidExit.watch(player, state.raidId, humanoid)
	profile.raidsStarted += 1
	state.raidNumber = profile.raidsStarted
	state.raidStartedAt = now()
	state.phase = "Looting"
	Clock.delay(PIER_REVEAL_SECONDS, revealPier, player, state.raidId)
	push(player, nil)
end

local function deploy(player: Player, state: Types.PlayerRaidState)
	Clock.delay(DEPLOY_TIMEOUT_SECONDS, abortDeploy, player, state, "timed out")
	if not ProfileService.commit(player) then
		abortDeploy(player, state, "the equipment reservation was not saved")
		return
	elseif states[player] ~= state then
		return
	end
	local loaded, err = CharacterService.load(player)
	local current = states[player]
	if current ~= state then
		if current and current.phase == "Yacht" then
			CharacterService.remove(player) -- the character arrived after the deployment timed out
		end
		return
	end
	local humanoid = if loaded then CharacterService.prepare(player, state.occupation) else nil
	if humanoid then
		beginRaid(player, state, humanoid)
	else
		abortDeploy(player, state, err or "no living character or no Spawns.Beach")
	end
end

local function loadProfile(player: Player)
	ProfileService.load(player, function()
		push(player, nil)
	end)
end

function RaidService.deploy(player: Player): (boolean, string?)
	local current = states[player]
	if not current or current.phase ~= "Yacht" then
		return false, "NotOnYacht"
	end
	local profile = ProfileService.get(player)
	if not profile then
		if ProfileService.status(player) == "Failed" then
			Clock.defer(loadProfile, player)
		end
		return false, "ProfileNotReady"
	end
	local state = RaidStates.new("Deploying")
	local reserved, reason = Inventory.beginRaid(profile.holdings, state.raidId)
	if not reserved then
		return false, reason
	end
	state.occupation = profile.occupation
	state.inventory = if profile.holdings.raid then profile.holdings.raid.inventory else nil
	states[player] = state -- set before yielding so a second request is rejected
	Clock.defer(deploy, player, state)
	return true, nil
end

function RaidService.startExtract(player: Player): (boolean, string?)
	local state = states[player]
	if not state or state.phase ~= "Looting" or not state.pierRevealed then
		return false, "NotReady"
	elseif not WorldQuery.isAliveNear(player, pierPosition(), EXTRACT_RADIUS) then
		return false, "TooFar"
	end
	state.phase, state.boardingEndsAt = "Boarding", now() + BOARDING_SECONDS
	Clock.delay(BOARDING_SECONDS, completeExtract, player, state.raidId)
	return true, nil
end

function RaidService.returnToYacht(player: Player): (boolean, string?)
	local state = states[player]
	if not state or state.phase ~= "Results" then
		return false, "RaidInProgress"
	end
	enterYacht(player, nil)
	return true, nil
end

function RaidService.join(player: Player)
	if not states[player] and not RaidExit.isClosing() then
		enterYacht(player, nil)
		loadProfile(player)
	end
end

function RaidService.start()
	Players.CharacterAutoLoads = false
	LootService.start({
		getState = function(player: Player): Types.PlayerRaidState?
			return states[player]
		end,
		push = push,
	})

	local function handle(remote: RemoteEvent, action: string, handler: (Player) -> (boolean, string?))
		remote.OnServerEvent:Connect(function(player: Player, requestId: unknown)
			RequestGuard.run(player, requestId, action, push, function()
				return handler(player)
			end)
		end)
	end
	handle(Remotes.Deploy, "Deploy", RaidService.deploy)
	handle(Remotes.StartExtract, "StartExtract", RaidService.startExtract)
	handle(Remotes.ReturnToYacht, "ReturnToYacht", RaidService.returnToYacht)

	Players.PlayerAdded:Connect(RaidService.join)
	for _, player in Players:GetPlayers() do
		task.spawn(RaidService.join, player)
	end
	Players.PlayerRemoving:Connect(RaidExit.leave)
	game:BindToClose(RaidExit.close)
end

return RaidService
