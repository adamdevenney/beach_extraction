--!strict
-- RaidService.luau: each player's lifecycle: Yacht, Deploying, Looting, Boarding, Results and back to Yacht.
-- Server-authoritative. RaidCycle owns the shared clock, RaidDeploy each deployment and RaidExit every way a raid ends.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Reach = require(Shared:WaitForChild("Reach"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))
local Boarding = require(script.Parent.Boarding)
local Clock = require(script.Parent.Clock)
local ExtractionService = require(script.Parent.ExtractionService)
local Inventory = require(script.Parent.Inventory)
local LootService = require(script.Parent.LootService)
local ProfileService = require(script.Parent.ProfileService)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidDeploy = require(script.Parent.RaidDeploy)
local RaidExit = require(script.Parent.RaidExit)
local RaidStates = require(script.Parent.RaidStates)
local ServerHost = require(script.Parent.ServerHost)
local StashService = require(script.Parent.StashService)
local WorldQuery = require(script.Parent.WorldQuery)

local RaidService = {}

local states = RaidStates.byPlayer
local push = RaidStates.push

local broadcastQueued = false

RaidStates.useView(function(player, state)
	state.cycle = RaidCycle.snapshot()
	state.extracts = if RaidStates.isInPlay(state) then ExtractionService.views(state.cycleId) else nil
	state.deployBlock = if state.phase == "Yacht" then RaidCycle.blockReason(player.UserId) else nil
end)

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

ExtractionService.onChanged(function(cycleId: string)
	for player, state in table.clone(states) do
		if state.cycleId == cycleId and RaidStates.isInPlay(state) then
			push(player, nil)
		end
	end
end)

local function enterYacht(player: Player, result: Types.ActionResult?)
	local previous = states[player]
	local state = RaidStates.new("Yacht")
	state.lastRaid = if previous then previous.lastRaid else nil
	states[player] = state
	RaidExit.leaveWorld(player)
	push(player, result)
end

local function revealExtracts(player: Player, raidId: string)
	local state = states[player]
	if state and state.raidId == raidId and RaidStates.isInPlay(state) then
		state.extractsRevealed = true
		push(player, nil)
	end
end

local deployDeps: RaidDeploy.Deps = { enterYacht = enterYacht, revealExtracts = revealExtracts }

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
	Clock.defer(RaidDeploy.run, player, state, deployDeps)
	return true, nil
end

function RaidService.startExtract(player: Player, extractId: unknown, raidId: unknown): (boolean, string?)
	local state = states[player]
	if not state then
		return false, "NotReady"
	elseif raidId ~= state.raidId then
		return false, "OldRaid"
	end
	return Boarding.start(player, state, extractId, function(boarded: boolean)
		if states[player] ~= state then
			return
		elseif boarded then
			RaidExit.finish(player, state, "Extracted", nil)
		else
			state.phase, state.boarding = "Looting", nil
			push(player, nil)
		end
	end)
end

function RaidService.callExtract(player: Player, extractId: unknown, raidId: unknown): (boolean, string?)
	local state = states[player]
	if not state or state.phase ~= "Looting" then
		return false, "NotReady"
	elseif raidId ~= state.raidId then
		return false, "OldRaid"
	end
	local radio, instance = ExtractionService.radio(state.cycleId, extractId)
	if not radio then
		return false, "BadExtract"
	elseif not WorldQuery.isAliveNear(player, radio, Reach.SERVER_DISTANCE) then
		return false, "TooFar"
	elseif not WorldQuery.canReach(player, instance) then
		return false, "Obstructed"
	end
	return ExtractionService.activate(state.cycleId, extractId)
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

-- What every server with an island needs, whoever decides how players get there.
function RaidService.startWorld()
	ExtractionService.start()
	LootService.start({
		getState = function(player: Player): Types.PlayerRaidState?
			return states[player]
		end,
		push = push,
	})
	ServerHost.handle(Remotes.StartExtract, "StartExtract", push, RaidService.startExtract)
	ServerHost.handle(Remotes.CallExtract, "CallExtract", push, RaidService.callExtract)
end

-- The Combined role: yacht and island in one server, raid after raid.
function RaidService.start()
	RaidService.startWorld()
	ServerHost.handle(Remotes.Deploy, "Deploy", push, RaidService.deploy)
	ServerHost.handle(Remotes.ReturnToYacht, "ReturnToYacht", push, RaidService.returnToYacht)
	ServerHost.handle(Remotes.OpenStash, "OpenStash", push, StashService.open)
	ServerHost.serve({ join = RaidService.join, leave = RaidExit.leave, close = RaidExit.close })
end

return RaidService
