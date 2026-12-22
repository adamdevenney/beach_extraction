--!strict
-- RaidService.luau: each player's lifecycle: Yacht, Deploying, Looting, Boarding, Results and back to Yacht.
-- Server-authoritative. A raid settles exactly once per raidId, whether by extraction, death or disconnect.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kits = require(Shared:WaitForChild("Configs"):WaitForChild("Kits"))
local CharacterService = require(script.Parent.CharacterService)
local LootService = require(script.Parent.LootService)
local ProfileService = require(script.Parent.ProfileService)
local RequestGuard = require(script.Parent.RequestGuard)
local WorldQuery = require(script.Parent.WorldQuery)

local DEPLOY_TIMEOUT_SECONDS = 15
local PIER_REVEAL_SECONDS = 50 -- GDD: a clear Pier 3 route by 60s
local BOARDING_SECONDS = 5
local EXTRACT_RADIUS = 14

local RaidService = {}
RaidService.Hooks = ProfileService.Hooks -- onVillaWatchDisplayed, onCrewInviteOffered, onYachtRepairsOffered, onCosmeticsUnlocked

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
		kitId = Kits.DEFAULT_KIT,
		lossPolicy = "ProtectAll",
		carried = {},
		pouch = { capacity = Kits.POUCH_CAPACITY, slots = {} },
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

local function enterResults(player: Player, state: Types.PlayerRaidState)
	state.phase, state.boardingEndsAt = "Results", nil
	leaveRaidWorld(player)
	push(player, nil)
end

local function settle(player: Player, state: Types.PlayerRaidState): boolean
	if not ProfileService.settle(player, state.raidId) then
		return false
	end
	LootService.forgetRaid(state.raidId)
	return true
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
	if not settle(player, state) then
		return
	end
	local secured: { Types.LootItem } = table.clone(state.carried)
	table.move(state.pouch.slots, 1, #state.pouch.slots, #secured + 1, secured)
	ProfileService.bank(player, secured)
	local unlock = ProfileService.recordExtract(player)
	enterResults(player, state)
	Remotes.ExtractionComplete:FireClient(player, unlock, secured)
end

local function endRaid(player: Player, raidId: string, cause: string)
	local state = states[player]
	if not state or state.raidId ~= raidId then
		return
	end
	if state.phase ~= "Looting" and state.phase ~= "Boarding" then
		return
	end
	if not settle(player, state) then
		return
	end
	local losesContraband = state.lossPolicy == "LoseUnsecuredContraband"
	local lost: { Types.LootItem }, kept: { Types.LootItem } = {}, {}
	for _, item in state.carried do
		table.insert(if losesContraband and item.category == "Contraband" then lost else kept, item)
	end
	table.move(state.pouch.slots, 1, #state.pouch.slots, #kept + 1, kept) -- the pouch is never lost
	ProfileService.bank(player, kept)

	local recap: Types.DeathRecap = {
		raidNumber = state.raidNumber,
		lossPolicy = state.lossPolicy,
		lostItems = lost,
		keptItems = kept,
		survivedSeconds = math.floor(now() - state.raidStartedAt),
		cause = cause,
	}
	enterResults(player, state)
	if player.Parent then
		Remotes.ShowDeathRecap:FireClient(player, recap)
	end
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
	state.raidNumber = ProfileService.beginRaid(player)
	state.lossPolicy = ProfileService.lossPolicyFor(state.raidNumber)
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
	local humanoid = if loaded then CharacterService.prepare(player, state.kitId) else nil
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

function RaidService.getUnlockState(player: Player): Types.ExtractUnlockState
	return ProfileService.unlockState(player)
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

	Players.PlayerRemoving:Connect(function(player: Player)
		local state = states[player]
		if state then
			endRaid(player, state.raidId, "Disconnected") -- a disconnect counts as death under the same loss policy
		end
		leaveRaidWorld(player)
		states[player] = nil
		ProfileService.release(player)
		RequestGuard.clear(player)
	end)
end

return RaidService
