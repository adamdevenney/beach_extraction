--!strict
-- RaidDeploy.luau: one deployment, from the saved reservation to standing in the raid, and every way it can fail.
-- After each yield the player may have timed out, left or started again, so `state` must still be their current one.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))
local SpawnConfig = require(Shared:WaitForChild("Configs"):WaitForChild("SpawnConfig"))
local CharacterService = require(script.Parent.CharacterService)
local Clock = require(script.Parent.Clock)
local Profile = require(script.Parent.Profile)
local ProfileService = require(script.Parent.ProfileService)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidExit = require(script.Parent.RaidExit)
local RaidStates = require(script.Parent.RaidStates)
local SpawnService = require(script.Parent.SpawnService)
local SpawnWorld = require(script.Parent.SpawnWorld)
local WorldQuery = require(script.Parent.WorldQuery)

export type Deps = {
	enterYacht: (Player, Types.ActionResult?) -> (),
	revealExtracts: (Player, string) -> (),
}

local TIMEOUT_SECONDS = 20 -- covers saving the reservation, finding a place, streaming and loading the character
local STREAM_SECONDS = 5
local LOAD_SECONDS = 5 -- left over for the character after streaming

local RaidDeploy = {}

local states = RaidStates.byPlayer

local function abort(player: Player, state: Types.PlayerRaidState, deps: Deps, reason: string, shown: string?)
	if states[player] ~= state or state.phase ~= "Deploying" then
		return
	end
	warn(`[RaidDeploy] deployment failed: {reason}`)
	RaidCycle.leave(player.UserId, state.cycleId)
	local profile = ProfileService.get(player)
	if profile then
		Profile.settle(profile, state.raidId, "DeployFailed")
		task.spawn(ProfileService.commit, player)
	end
	deps.enterYacht(player, { requestId = "", action = "Deploy", ok = false, reason = shown or "DeployFailed" })
end

local function begin(player: Player, state: Types.PlayerRaidState, deps: Deps, humanoid: Humanoid)
	local profile = ProfileService.get(player)
	if not profile then
		abort(player, state, deps, "profile is no longer owned by this server")
		return
	elseif not state.cycleId or not RaidCycle.enter(player.UserId, state.cycleId) then
		abort(player, state, deps, "the raid ended before the player arrived")
		return
	end
	SpawnService.arrived(player.UserId)
	RaidExit.watch(player, state, humanoid)
	profile.raidsStarted += 1
	state.raidNumber = profile.raidsStarted
	state.starterAvailable = state.raidNumber == 1
	state.raidStartedAt = Clock.synced()
	state.phase = "Looting"
	state.extractsRevealed = state.raidNumber > 1
	if not state.extractsRevealed then
		Clock.delay(RaidConfig.FIRST_RAID_REVEAL_SECONDS, deps.revealExtracts, player, state.raidId)
	end
	RaidStates.push(player, nil)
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

-- Yields. `state` must already be the player's current state, in the Deploying phase, with its equipment reserved.
function RaidDeploy.run(player: Player, state: Types.PlayerRaidState, deps: Deps)
	local deadline = Clock.time() + TIMEOUT_SECONDS
	Clock.delay(TIMEOUT_SECONDS, abort, player, state, deps, "timed out")
	if not ProfileService.commit(player) then
		abort(player, state, deps, "the equipment reservation was not saved")
		return
	elseif states[player] ~= state then
		return
	end
	local planned = waitForSpawn(player, state)
	if not planned then
		abort(player, state, deps, "nowhere is safe to arrive", "NoSafeSpawn")
		return
	end
	-- The player still has no character here, so an arrival sequence can later play over this wait.
	local seconds = math.min(STREAM_SECONDS, deadline - Clock.time() - LOAD_SECONDS)
	if seconds > 0 and not CharacterService.stream(player, planned.cframe.Position, seconds) then
		warn("[RaidDeploy] the arrival area was not confirmed in time. Deploying anyway")
	end
	if states[player] ~= state then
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
	local spot = requestSpawn(player) -- opponents may have moved while the area and character loaded
	if not spot then
		abort(player, state, deps, "the arrival point became unsafe", "NoSafeSpawn")
		return
	end
	if spot.id ~= planned.id then
		task.spawn(CharacterService.stream, player, spot.cframe.Position, STREAM_SECONDS)
	end
	local humanoid = if loaded then CharacterService.prepare(player, state.occupation, spot.cframe) else nil
	if humanoid then
		begin(player, state, deps, humanoid)
	else
		abort(player, state, deps, err or "no living character")
	end
end

return RaidDeploy
