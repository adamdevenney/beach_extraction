--!strict
-- RaidService.luau: each player's raid lifecycle: beach spawn, 15s kit window, Pier 3 reveal, death and extraction.
-- Server-authoritative. A raid settles exactly once per raidId, whether by extraction, death or disconnect.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kits = require(Shared:WaitForChild("Configs"):WaitForChild("Kits"))
local LootService = require(script.Parent.LootService)
local ProfileService = require(script.Parent.ProfileService)
local RequestGuard = require(script.Parent.RequestGuard)
local WorldQuery = require(script.Parent.WorldQuery)

local PIER_REVEAL_SECONDS = 50 -- CLAUDE.md: reveal Pier 3 by 60s
local BOARDING_SECONDS = 5
local EXTRACT_RADIUS = 14

local RaidService = {}
RaidService.Hooks = ProfileService.Hooks -- onVillaWatchDisplayed, onCrewInviteOffered, onYachtRepairsOffered, onCosmeticsUnlocked

local states: { [Player]: Types.PlayerRaidState } = {}
local rng = Random.new()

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

local function applyKitStats(humanoid: Humanoid, kitId: Types.KitId)
	local kit = Kits.get(kitId)
	humanoid.MaxHealth = kit.maxHealth
	humanoid.Health = kit.maxHealth
	humanoid.WalkSpeed = kit.walkSpeed
end

local function applyKit(player: Player, state: Types.PlayerRaidState, kitId: Types.KitId, riskOptIn: boolean)
	state.kitId = kitId
	state.riskOptIn = state.lossPolicy == "OptionalRisk" and riskOptIn
	state.phase = "Looting"
	local humanoid = WorldQuery.humanoid(player)
	if humanoid then
		applyKitStats(humanoid, kitId)
	end
end

local function placeOnBeach(character: Model)
	local spawnAt = WorldQuery.position("Spawns", "Beach")
	if not spawnAt then
		warn("[RaidService] workspace.Spawns.Beach missing; using default spawn")
		return
	end
	local standAt = spawnAt + Vector3.new(rng:NextNumber(-4, 4), 3, rng:NextNumber(-4, 4))
	local yacht = WorldQuery.position("Landmarks", "Yacht")
	local lookAt = if yacht then Vector3.new(yacht.X, standAt.Y, yacht.Z) else standAt + Vector3.zAxis
	if (lookAt - standAt).Magnitude < 0.1 then
		lookAt = standAt + Vector3.zAxis
	end
	character:PivotTo(CFrame.lookAt(standAt, lookAt))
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
	if not state or state.raidId ~= raidId or state.phase == "Dead" or state.phase == "Extracted" then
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
	state.phase, state.boardingEndsAt = "Extracted", nil
	push(player, nil)
	Remotes.ExtractionComplete:FireClient(player, unlock, secured)
end

local function endRaid(player: Player, raidId: string, cause: string)
	local state = states[player]
	if not state or state.raidId ~= raidId then
		return
	end
	if state.phase ~= "KitSelect" and state.phase ~= "Looting" and state.phase ~= "Boarding" then
		return
	end
	if not settle(player, state) then
		return
	end
	local losesContraband = state.lossPolicy == "LoseUnsecuredContraband"
		or (state.lossPolicy == "OptionalRisk" and state.riskOptIn)
	local lost: { Types.LootItem }, kept: { Types.LootItem } = {}, {}
	for _, item in state.carried do
		table.insert(if losesContraband and item.category == "Contraband" then lost else kept, item)
	end
	table.move(state.pouch.slots, 1, #state.pouch.slots, #kept + 1, kept) -- the pouch is never lost
	ProfileService.bank(player, kept)
	state.phase, state.boardingEndsAt = "Dead", nil

	local recap: Types.DeathRecap = {
		raidNumber = state.raidNumber,
		lossPolicy = state.lossPolicy,
		lostItems = lost,
		keptItems = kept,
		survivedSeconds = math.floor(now() - state.raidStartedAt),
		cause = cause,
	}
	push(player, nil)
	if player.Parent then
		Remotes.ShowDeathRecap:FireClient(player, recap)
	end
end

local function startRaid(player: Player)
	local raidNumber = ProfileService.beginRaid(player)
	local t = now()
	local state: Types.PlayerRaidState = {
		raidId = HttpService:GenerateGUID(false),
		raidNumber = raidNumber,
		phase = "KitSelect",
		kitId = nil,
		lossPolicy = ProfileService.lossPolicyFor(raidNumber),
		riskOptIn = false,
		carried = {},
		pouch = { capacity = Kits.POUCH_CAPACITY, slots = {} },
		pierRevealed = false,
		raidStartedAt = t,
		kitSelectEndsAt = t + Kits.KIT_SELECT_SECONDS,
		boardingEndsAt = nil,
	}
	states[player] = state -- set before yielding so a double retry is rejected
	local raidId = state.raidId
	local hidden: Types.PierMarker = { visible = false, position = nil }
	Remotes.PierMarkerUpdated:FireClient(player, hidden)
	push(player, nil)

	task.delay(Kits.KIT_SELECT_SECONDS, function()
		local current = states[player]
		if current and current.raidId == raidId and current.phase == "KitSelect" then
			applyKit(player, current, Kits.DEFAULT_KIT, false)
			push(player, nil)
		end
	end)
	task.delay(PIER_REVEAL_SECONDS, revealPier, player, raidId)

	local ok, err = pcall(player.LoadCharacter, player)
	if not ok then
		warn("[RaidService] LoadCharacter failed:", err)
	end
end

local function onCharacterAdded(player: Player, character: Model)
	local state = states[player]
	if not state then
		return
	end
	local raidId = state.raidId
	task.defer(function()
		if character.Parent then
			placeOnBeach(character)
		end
	end)
	local found = character:WaitForChild("Humanoid", 10)
	if not found or not found:IsA("Humanoid") then
		return
	end
	local humanoid = found :: Humanoid
	if state.kitId then
		applyKitStats(humanoid, state.kitId)
	end
	humanoid.Died:Connect(function()
		endRaid(player, raidId, "Knocked out")
	end)
end

local function onSelectKit(player: Player, kitId: unknown, riskOptIn: unknown): (boolean, string?)
	local state = states[player]
	local kit = Kits.parse(kitId)
	if not state or state.phase ~= "KitSelect" then
		return false, "NotSelecting"
	elseif not kit then
		return false, "BadKit"
	end
	applyKit(player, state, kit, riskOptIn == true)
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

local function onRequestRetry(player: Player): (boolean, string?)
	local state = states[player]
	if state and state.phase ~= "Dead" and state.phase ~= "Extracted" then
		return false, "RaidInProgress"
	end
	task.spawn(startRaid, player) -- replaces state synchronously, then yields on LoadCharacter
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

	Remotes.SelectKit.OnServerEvent:Connect(function(player: Player, requestId: unknown, kitId: unknown, risk: unknown)
		RequestGuard.run(player, requestId, "SelectKit", push, function()
			return onSelectKit(player, kitId, risk)
		end)
	end)
	Remotes.StartExtract.OnServerEvent:Connect(function(player: Player, requestId: unknown)
		RequestGuard.run(player, requestId, "StartExtract", push, function()
			return onStartExtract(player)
		end)
	end)
	Remotes.RequestRetry.OnServerEvent:Connect(function(player: Player, requestId: unknown)
		RequestGuard.run(player, requestId, "RequestRetry", push, function()
			return onRequestRetry(player)
		end)
	end)

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function(character: Model)
			onCharacterAdded(player, character)
		end)
		startRaid(player)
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
		states[player] = nil
		ProfileService.release(player)
		RequestGuard.clear(player)
	end)
end

return RaidService
