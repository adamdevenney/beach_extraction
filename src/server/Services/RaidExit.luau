--!strict
-- RaidExit.luau: every way a raid ends: extraction, death, disconnect and shutdown.
-- A raid settles exactly once per raidId, and results are final only once they are saved.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))
local CharacterService = require(script.Parent.CharacterService)
local Clock = require(script.Parent.Clock)
local Departure = require(script.Parent.Departure)
local LootService = require(script.Parent.LootService)
local Profile = require(script.Parent.Profile)
local ProfileService = require(script.Parent.ProfileService)
local RaidStates = require(script.Parent.RaidStates)
local RequestGuard = require(script.Parent.RequestGuard)

local RESAVE_SECONDS = 5
local REMOVAL_GRACE_SECONDS = 1
local SHUTDOWN_WAIT_SECONDS = 25 -- Roblox stops the server after 30

local RaidExit = {}

local states = RaidStates.byPlayer
local connections: { [Player]: { RBXScriptConnection } } = {}
local departure = Departure.new(Clock.wait)

function RaidExit.leaveWorld(player: Player)
	for _, connection in connections[player] or {} do
		connection:Disconnect()
	end
	connections[player] = nil
	if player.Parent then
		RaidStates.showPier(player, nil)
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
	state.phase, state.boardingEndsAt, state.inventory = "Settling", nil, nil
	local lastRaid = { saved = false }
	state.lastRaid = lastRaid -- carried over to the yacht state, so the lobby can show it too
	local summary: Types.RaidSummary = {
		outcome = outcome,
		cause = cause,
		survivedSeconds = math.floor(workspace:GetServerTimeNow() - state.raidStartedAt),
		saved = false,
		items = items,
	}
	RaidExit.leaveWorld(player)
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
	if not state or state.raidId ~= raidId or (state.phase ~= "Looting" and state.phase ~= "Boarding") then
		return
	elseif not player.Parent or departure.closeReason then
		return -- leave settles anyone who is departing
	end
	RaidExit.finish(player, state, "Died", "Knocked out")
end

-- A death is certain when Died fires. A removed character may instead mean the player is leaving, in either event
-- order, or fell out of the world. Waiting tells them apart.
function RaidExit.watch(player: Player, raidId: string, humanoid: Humanoid)
	connections[player] = {
		humanoid.Died:Connect(function()
			Clock.defer(die, player, raidId)
		end),
		player.CharacterRemoving:Connect(function()
			Clock.delay(REMOVAL_GRACE_SECONDS, die, player, raidId)
		end),
	}
end

-- Removing the state first stops every timer and character event from settling this raid.
function RaidExit.leave(player: Player)
	local state = states[player]
	if not state then
		return
	end
	states[player] = nil
	RaidExit.leaveWorld(player)
	RequestGuard.clear(player)
	local profile = ProfileService.get(player)
	if profile and profile.holdings.raid then
		Profile.settle(profile, state.raidId, Departure.outcome(departure, state.phase))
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
