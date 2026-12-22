--!strict
-- RaidService.luau: each player's lifecycle: Yacht, Deploying, Looting, Boarding, Results and back to Yacht.
-- Server-authoritative. RaidCycle owns the shared raid clock, and RaidExit every way a raid ends.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))
local SpawnConfig = require(Shared:WaitForChild("Configs"):WaitForChild("SpawnConfig"))
local CharacterService = require(script.Parent.CharacterService)
local Clock = require(script.Parent.Clock)
local Inventory = require(script.Parent.Inventory)
local LootService = require(script.Parent.LootService)
local Profile = require(script.Parent.Profile)
local ProfileService = require(script.Parent.ProfileService)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidExit = require(script.Parent.RaidExit)
local RaidStates = require(script.Parent.RaidStates)
local RequestGuard = require(script.Parent.RequestGuard)
local SpawnService = require(script.Parent.SpawnService)
local SpawnWorld = require(script.Parent.SpawnWorld)
local WorldQuery = require(script.Parent.WorldQuery)

local DEPLOY_TIMEOUT_SECONDS = 20 -- covers saving the reservation and loading the character

local RaidService = {}

local states = RaidStates.byPlayer
local push = RaidStates.push

local broadcastQueued = false

-- Tells everyone on the yacht whether they can deploy. Several changes in one step send one message.
RaidCycle.on("AdmissionChanged", function()
	if broadcastQueued then
		return
	end
	broadcastQueued = true
	Clock.defer(function()
		broadcastQueued = false
		for player, state in table.clone(states) do
			if state.phase == "Yacht" then
				push(player, nil)
			end
		end
	end)
end)

for _, event in RaidConfig.EVENTS do
	RaidCycle.on(event.id, function(cycleId: string)
		for player, state in states do
			if state.cycleId == cycleId and RaidStates.isInPlay(state) then
				RaidStates.send(Remotes.RaidEvent, player, event.id)
			end
		end
	end)
end

RaidCycle.on("RaidEnded", function()
	LootService.resetWorld()
end)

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
	local completesAt = if state then state.boardingEndsAt else nil
	if not state or state.raidId ~= raidId or state.phase ~= "Boarding" or not completesAt then
		return -- died, left or already settled during boarding
	end
	local early = completesAt - Clock.synced() -- timers and server time are different clocks
	if early > 0 then
		Clock.delay(early, completeExtract, player, raidId)
	elseif RaidExit.hasBoarded(player, state) then
		RaidExit.finish(player, state, "Extracted", nil)
	else
		state.phase, state.boardingEndsAt = "Looting", nil
		push(player, nil)
	end
end

local function abortDeploy(player: Player, state: Types.PlayerRaidState, reason: string, shown: string?)
	if states[player] ~= state or state.phase ~= "Deploying" then
		return
	end
	warn(`[RaidService] deployment failed: {reason}`)
	RaidCycle.leave(player.UserId, state.cycleId)
	local profile = ProfileService.get(player)
	if profile then
		Profile.settle(profile, state.raidId, "DeployFailed")
		task.spawn(ProfileService.commit, player)
	end
	enterYacht(player, { requestId = "", action = "Deploy", ok = false, reason = shown or "DeployFailed" })
end

local function beginRaid(player: Player, state: Types.PlayerRaidState, humanoid: Humanoid)
	local profile = ProfileService.get(player)
	if not profile then
		abortDeploy(player, state, "profile is no longer owned by this server")
		return
	elseif not state.cycleId or not RaidCycle.enter(player.UserId, state.cycleId) then
		abortDeploy(player, state, "the raid ended before the player arrived")
		return
	end
	SpawnService.arrived(player.UserId)
	RaidExit.watch(player, state, humanoid)
	profile.raidsStarted += 1
	state.raidNumber = profile.raidsStarted
	state.starterAvailable = state.raidNumber == 1
	state.raidStartedAt = Clock.synced()
	state.phase = "Looting"
	Clock.delay(RaidConfig.PIER_REVEAL_SECONDS, revealPier, player, state.raidId)
	push(player, nil)
end

local function requestSpawn(player: Player): SpawnWorld.Spot?
	local profile = ProfileService.get(player)
	local enemies = {}
	for other, otherState in states do
		local root = if other ~= player and RaidStates.isInPlay(otherState) then WorldQuery.root(other) else nil
		if root then
			table.insert(enemies, root.Position)
		end
	end
	return SpawnService.reserve({
		userId = player.UserId,
		enemies = enemies,
		beginner = profile ~= nil and profile.raidsStarted == 0,
	})
end

-- Yields while nowhere is safe. Players move on quickly, so a short wait usually frees a place.
local function waitForSpawn(player: Player, state: Types.PlayerRaidState): SpawnWorld.Spot?
	local giveUpAt = Clock.time() + SpawnConfig.WAIT_SECONDS
	while states[player] == state do
		local spot = requestSpawn(player)
		if spot or Clock.time() >= giveUpAt then
			return spot
		end
		Clock.wait(SpawnConfig.RETRY_SECONDS)
	end
	return nil
end

local function deploy(player: Player, state: Types.PlayerRaidState)
	Clock.delay(DEPLOY_TIMEOUT_SECONDS, abortDeploy, player, state, "timed out")
	if not ProfileService.commit(player) then
		abortDeploy(player, state, "the equipment reservation was not saved")
		return
	elseif states[player] ~= state then
		return
	end
	if not waitForSpawn(player, state) then
		abortDeploy(player, state, "nowhere is safe to arrive", "NoSafeSpawn")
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
	local spot = requestSpawn(player) -- opponents may have moved while the character loaded
	if not spot then
		abortDeploy(player, state, "the arrival point became unsafe", "NoSafeSpawn")
		return
	end
	local humanoid = if loaded then CharacterService.prepare(player, state.occupation, spot.cframe) else nil
	if humanoid then
		beginRaid(player, state, humanoid)
	else
		abortDeploy(player, state, err or "no living character")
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
	local cycleId, blocked = RaidCycle.admit(player.UserId)
	if not cycleId then
		return false, blocked
	end
	local state = RaidStates.new("Deploying")
	state.cycleId = cycleId
	local reserved, reason = Inventory.beginRaid(profile.holdings, state.raidId)
	if not reserved then
		RaidCycle.leave(player.UserId, cycleId)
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
	elseif not WorldQuery.isAliveNear(player, pierPosition(), RaidConfig.EXTRACT_RADIUS) then
		return false, "TooFar"
	end
	local completesAt, deadline = Clock.synced() + RaidConfig.BOARDING_SECONDS, RaidCycle.endsAt(state.cycleId)
	if not deadline or completesAt > deadline then
		return false, "TooLate"
	end
	state.phase, state.boardingEndsAt = "Boarding", completesAt
	Clock.delay(RaidConfig.BOARDING_SECONDS, completeExtract, player, state.raidId)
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
