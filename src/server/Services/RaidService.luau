--!strict
-- RaidService.luau: each player's lifecycle: Yacht, Deploying, Looting, Boarding, Results and back to Yacht.
-- Server-authoritative. A raid settles exactly once per raidId, whether by extraction, death or disconnect.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Occupations = require(Shared:WaitForChild("Configs"):WaitForChild("Occupations"))
local CharacterService = require(script.Parent.CharacterService)
local Inventory = require(script.Parent.Inventory)
local LootService = require(script.Parent.LootService)
local ProfileService = require(script.Parent.ProfileService)
local RequestGuard = require(script.Parent.RequestGuard)
local WorldQuery = require(script.Parent.WorldQuery)

local DEPLOY_TIMEOUT_SECONDS = 15
local PIER_REVEAL_SECONDS = 50 -- GDD: a clear Pier 3 route by 60s
local BOARDING_SECONDS = 5
local EXTRACT_RADIUS = 14

local RaidService = {}

local states: { [Player]: Types.PlayerRaidState } = {}
local raidConnections: { [Player]: { RBXScriptConnection } } = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function pierPosition(): Vector3?
	return WorldQuery.position("Extracts", "Pier3")
end

local function push(player: Player, result: Types.ActionResult?)
	local state = states[player]
	if state and player.Parent then
		Remotes.RaidStateUpdated:FireClient(player, state, result)
	end
end

local function newState(phase: Types.RaidPhase): Types.PlayerRaidState
	return {
		raidId = HttpService:GenerateGUID(false),
		raidNumber = 0,
		phase = phase,
		occupation = Occupations.DEFAULT,
		inventory = nil,
		pierRevealed = false,
		raidStartedAt = 0,
		boardingEndsAt = nil,
	}
end

local function hidePier(player: Player)
	local hidden: Types.PierMarker = { visible = false, position = nil }
	Remotes.PierMarkerUpdated:FireClient(player, hidden)
end

local function leaveRaidWorld(player: Player)
	for _, connection in raidConnections[player] or {} do
		connection:Disconnect()
	end
	raidConnections[player] = nil
	if not player.Parent then
		return
	end
	hidePier(player)
	CharacterService.remove(player)
end

local function enterYacht(player: Player, result: Types.ActionResult?)
	states[player] = newState("Yacht")
	leaveRaidWorld(player)
	push(player, result)
end

-- Settling clears the active raid, so whichever of death, extraction or shutdown comes first is the only outcome.
local function finishRaid(player: Player, state: Types.PlayerRaidState, outcome: Types.RaidOutcome, cause: string?)
	local profile = ProfileService.get(player)
	local items = Inventory.settle(profile.holdings, state.raidId, outcome)
	if not items then
		return
	end
	LootService.forgetRaid(state.raidId)
	profile.successfulExtracts += if outcome == "Extracted" then 1 else 0
	state.phase, state.boardingEndsAt, state.inventory = "Results", nil, nil
	leaveRaidWorld(player)
	push(player, nil)
	if player.Parent then
		local summary: Types.RaidSummary = {
			outcome = outcome,
			cause = cause,
			survivedSeconds = math.floor(now() - state.raidStartedAt),
			items = items,
		}
		Remotes.RaidResults:FireClient(player, summary)
	end
end

local function revealPier(player: Player, raidId: string)
	local state = states[player]
	if not state or state.raidId ~= raidId or state.phase ~= "Looting" then
		return
	end
	state.pierRevealed = true
	local marker: Types.PierMarker = { visible = true, position = pierPosition() }
	Remotes.PierMarkerUpdated:FireClient(player, marker)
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
	finishRaid(player, state, "Extracted", nil)
end

local function endRaid(player: Player, raidId: string, cause: string)
	local state = states[player]
	if not state or state.raidId ~= raidId then
		return
	end
	if state.phase ~= "Looting" and state.phase ~= "Boarding" then
		return
	end
	finishRaid(player, state, "Died", cause)
end

local function beginRaid(player: Player, state: Types.PlayerRaidState, humanoid: Humanoid)
	local raidId = state.raidId
	raidConnections[player] = {
		humanoid.Died:Connect(function()
			endRaid(player, raidId, "Knocked out")
		end),
		-- A character can be removed without Died firing, for example by falling out of the world.
		player.CharacterRemoving:Connect(function()
			endRaid(player, raidId, "Knocked out")
		end),
	}
	local profile = ProfileService.get(player)
	profile.raidsStarted += 1
	state.raidNumber = profile.raidsStarted
	state.raidStartedAt = now()
	state.phase = "Looting"
	task.delay(PIER_REVEAL_SECONDS, revealPier, player, raidId)
	push(player, nil)
end

local function abortDeploy(player: Player, state: Types.PlayerRaidState, reason: string)
	if states[player] ~= state or state.phase ~= "Deploying" then
		return
	end
	warn(`[RaidService] deployment failed: {reason}`)
	Inventory.settle(ProfileService.get(player).holdings, state.raidId, "DeployFailed")
	enterYacht(player, { requestId = "", action = "Deploy", ok = false, reason = "DeployFailed" })
end

local function deploy(player: Player, state: Types.PlayerRaidState)
	task.delay(DEPLOY_TIMEOUT_SECONDS, abortDeploy, player, state, "timed out")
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

local function onDeploy(player: Player): (boolean, string?)
	local current = states[player]
	if not current or current.phase ~= "Yacht" then
		return false, "NotOnYacht"
	end
	local state = newState("Deploying")
	local holdings = ProfileService.get(player).holdings
	local reserved, reason = Inventory.beginRaid(holdings, state.raidId)
	if not reserved then
		return false, reason
	end
	state.inventory = if holdings.raid then holdings.raid.inventory else nil
	states[player] = state -- set before yielding so a second request is rejected
	task.defer(deploy, player, state)
	return true, nil
end

local function onStartExtract(player: Player): (boolean, string?)
	local state = states[player]
	if not state or state.phase ~= "Looting" or not state.pierRevealed then
		return false, "NotReady"
	elseif not WorldQuery.isAliveNear(player, pierPosition(), EXTRACT_RADIUS) then
		return false, "TooFar"
	end
	state.phase, state.boardingEndsAt = "Boarding", now() + BOARDING_SECONDS
	task.delay(BOARDING_SECONDS, completeExtract, player, state.raidId)
	return true, nil
end

local function onReturnToYacht(player: Player): (boolean, string?)
	local state = states[player]
	if not state or state.phase ~= "Results" then
		return false, "RaidInProgress"
	end
	enterYacht(player, nil)
	return true, nil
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
	handle(Remotes.Deploy, "Deploy", onDeploy)
	handle(Remotes.StartExtract, "StartExtract", onStartExtract)
	handle(Remotes.ReturnToYacht, "ReturnToYacht", onReturnToYacht)

	local function onPlayerAdded(player: Player)
		if not states[player] then
			enterYacht(player, nil)
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	game:BindToClose(function()
		for player, state in states do
			Inventory.settle(ProfileService.get(player).holdings, state.raidId, "Shutdown")
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		local state = states[player]
		if state then
			if state.phase == "Deploying" then
				Inventory.settle(ProfileService.get(player).holdings, state.raidId, "DeployFailed")
			end
			endRaid(player, state.raidId, "Disconnected") -- provisional: a disconnect counts as death
		end
		leaveRaidWorld(player)
		states[player] = nil
		ProfileService.release(player)
		RequestGuard.clear(player)
	end)
end

return RaidService
