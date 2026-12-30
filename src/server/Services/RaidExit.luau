--!strict
-- RaidExit.luau: every way a raid ends: extraction, death, the deadline, disconnect and shutdown.
-- A raid settles exactly once per raidId, and results are final only once they are saved.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Boarding = require(script.Parent.Boarding)
local CharacterService = require(script.Parent.CharacterService)
local Clock = require(script.Parent.Clock)
local Departure = require(script.Parent.Departure)
local LootService = require(script.Parent.LootService)
local Profile = require(script.Parent.Profile)
local ProfileService = require(script.Parent.ProfileService)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidStates = require(script.Parent.RaidStates)
local RequestGuard = require(script.Parent.RequestGuard)
local SpawnService = require(script.Parent.SpawnService)
local WorldQuery = require(script.Parent.WorldQuery)

local RESAVE_SECONDS = 5
local REMOVAL_GRACE_SECONDS = 1
local SHUTDOWN_WAIT_SECONDS = 25 -- Roblox stops the server after 30

local RaidExit = {}

local states = RaidStates.byPlayer
local connections: { [Player]: { RBXScriptConnection } } = {}
local departure = Departure.new(Clock.wait)

function RaidExit.leaveWorld(player: Player)
	SpawnService.release(player.UserId)
	for _, connection in connections[player] or {} do
		connection:Disconnect()
	end
	connections[player] = nil
	Boarding.forget(player)
	if player.Parent then
		CharacterService.remove(player)
	end
end

-- Settling clears the active raid, so whichever of death, extraction or shutdown comes first is the only outcome.
-- Yields until the outcome is saved. Until then the player is told it is not confirmed.
function RaidExit.finish(player: Player, state: Types.PlayerRaidState, outcome: Types.RaidOutcome, cause: string?)
	local profile = ProfileService.get(player)
	local items = if profile then Profile.settle(profile, state.raidId, outcome) else nil
	if not items then
		return
	end
	LootService.forgetRaid(state.raidId)
	local boarded = if outcome == "Extracted" then state.boarding else nil
	state.phase, state.boarding, state.inventory = "Settling", nil, nil
	local lastRaid: Types.LastRaid = { saved = false, outcome = outcome, banked = #items.banked, kept = #items.kept }
	state.lastRaid = lastRaid -- carried over to the yacht state, so the lobby can show it too
	local summary: Types.RaidSummary = {
		outcome = outcome,
		cause = if boarded then `Boarded at {Boarding.name(boarded)}` else cause,
		survivedSeconds = math.floor(Clock.synced() - state.raidStartedAt),
		saved = false,
		items = items,
	}
	RaidExit.leaveWorld(player)
	RaidCycle.leave(player.UserId, state.cycleId)
	RaidStates.push(player, nil)
	while not ProfileService.commit(player) do
		if not ProfileService.get(player) then
			return -- left, or this server can no longer save the profile
		end
		RaidStates.showResults(player, state, summary)
		Clock.wait(RESAVE_SECONDS)
	end
	lastRaid.saved, summary.saved = true, true
	RaidStates.showResults(player, state, summary)
	RaidStates.push(player, nil)
end

local function die(player: Player, raidId: string)
	local state = states[player]
	if not state or state.raidId ~= raidId or not RaidStates.isInPlay(state) then
		return
	elseif not player.Parent or departure.closeReason then
		return -- leave settles anyone who is departing
	end
	RaidExit.finish(player, state, "Died", "Knocked out")
end

-- A death is certain when Died fires. A removed character may instead mean the player is leaving, in either event
-- order, or fell out of the world. Waiting tells them apart. Neither undoes a boarding that had already finished.
function RaidExit.watch(player: Player, state: Types.PlayerRaidState, humanoid: Humanoid)
	local body = Boarding.track(player, humanoid)
	local function settledByBoarding(): boolean
		body.endedAt = body.endedAt or Clock.synced()
		if not Boarding.finished(player, state) then
			return false
		end
		RaidExit.finish(player, state, "Extracted", nil)
		return true
	end
	connections[player] = {
		humanoid.Died:Connect(function()
			if not settledByBoarding() then
				Clock.defer(die, player, state.raidId)
			end
		end),
		player.CharacterRemoving:Connect(function()
			if not settledByBoarding() then
				Clock.delay(REMOVAL_GRACE_SECONDS, die, player, state.raidId)
			end
		end),
	}
end

local function expire(player: Player, state: Types.PlayerRaidState)
	if not RaidStates.isInPlay(state) or not player.Parent or departure.closeReason then
		return -- already settled, or leave is about to settle it
	end
	local humanoid = WorldQuery.humanoid(player)
	if Boarding.finished(player, state) then
		RaidExit.finish(player, state, "Extracted", nil)
	elseif humanoid and humanoid.Health <= 0 then
		RaidExit.finish(player, state, "Died", "Knocked out")
	else
		RaidExit.finish(player, state, "MissedExtraction", "The evacuation ended without you")
	end
end

RaidCycle.on("RaidExpired", function(cycleId: string)
	for player, state in table.clone(states) do
		if state.cycleId ~= cycleId then
			continue
		elseif WorldQuery.humanoid(player) then
			task.spawn(expire, player, state)
		else
			-- A removed character may mean a death or a departure, so those get to settle first.
			Clock.delay(REMOVAL_GRACE_SECONDS * 2, expire, player, state)
		end
	end
end)

-- Removing the state first stops every timer and character event from settling this raid.
function RaidExit.leave(player: Player)
	local state = states[player]
	if not state then
		return
	end
	local boarded = Boarding.finished(player, state)
	states[player] = nil
	RaidExit.leaveWorld(player)
	RequestGuard.clear(player)
	RaidCycle.leave(player.UserId, state.cycleId)
	local profile = ProfileService.get(player)
	if profile and profile.holdings.raid then
		local outcome: Types.RaidOutcome = if boarded then "Extracted" else Departure.outcome(departure, state.phase)
		Profile.settle(profile, state.raidId, outcome)
		LootService.forgetRaid(state.raidId)
	end
	ProfileService.release(player)
end

function RaidExit.isClosing(): boolean
	return departure.closeReason ~= nil
end

-- Yields until every profile is released or the shared deadline passes. Profiles are released side by side.
function RaidExit.close(reason: Enum.CloseReason)
	local deadline = Clock.time() + SHUTDOWN_WAIT_SECONDS
	Departure.close(departure, reason)
	ProfileService.beginShutdown(deadline)
	for player in states do
		task.spawn(RaidExit.leave, player)
	end
	while not ProfileService.isIdle() and Clock.time() < deadline do
		Clock.wait(0.1)
	end
end

return RaidExit
