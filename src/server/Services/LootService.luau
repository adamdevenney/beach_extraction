--!strict
-- LootService.luau: who gets what from loot containers, and the insurance request.
-- Server-authoritative. Contents are rolled once per shared raid and never sent to clients until claimed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Reach = require(Shared:WaitForChild("Reach"))
local LootTable = require(Shared:WaitForChild("Configs"):WaitForChild("LootTable"))
local Clock = require(script.Parent.Clock)
local Inventory = require(script.Parent.Inventory)
local LootWorld = require(script.Parent.LootWorld)
local ProfileService = require(script.Parent.ProfileService)
local RaidCycle = require(script.Parent.RaidCycle)
local RequestGuard = require(script.Parent.RequestGuard)
local WorldQuery = require(script.Parent.WorldQuery)

export type Deps = {
	getState: (Player) -> Types.PlayerRaidState?,
	push: (Player, Types.ActionResult?) -> (),
}

type Slot = { container: LootWorld.Container, itemId: string, claimedBy: number? }

local MAX_ID_LENGTH = 64
local INSURE_COOLDOWN_SECONDS = 2 -- each change is a data store write

local LootService = {}

local seeds = Random.new()
local world: { cycleId: string, slots: { [string]: Slot } }? = nil
local insuredAt: { [string]: number } = {} -- raidId -> time of the last insurance write
local pushState: (Player, Types.ActionResult?) -> () = function(_player, _result) end -- set by start, before any request can arrive

function LootService.generate(containers: { LootWorld.Container }, seed: number): { [string]: Slot }
	local rng = Random.new(seed)
	local slots: { [string]: Slot } = {}
	for _, container in containers do
		slots[container.id] = { container = container, itemId = LootTable.roll(container.location, rng), claimedBy = nil }
	end
	return slots
end

-- The seed must stay private and unrelated to the cycle id, which clients can see.
local function slotsFor(cycleId: string): { [string]: Slot }
	if world and world.cycleId == cycleId then
		return world.slots
	end
	local slots = LootService.generate(LootWorld.containers(), seeds:NextInteger(1, 2 ^ 31))
	world = { cycleId = cycleId, slots = slots }
	return slots
end

-- Does not yield, so two players cannot both claim one container. Nothing is used up unless the item is received.
function LootService.openContainer(
	player: Player,
	state: Types.PlayerRaidState,
	containerId: unknown,
	raidId: unknown
): (boolean, string?)
	local cycleId = state.cycleId
	if state.phase ~= "Looting" or not cycleId or not RaidCycle.isActive(player.UserId, cycleId) then
		return false, "NotLooting"
	elseif raidId ~= state.raidId then
		return false, "OldRaid" -- sent during an earlier raid
	elseif type(containerId) ~= "string" or #containerId == 0 or #containerId > MAX_ID_LENGTH then
		return false, "BadContainer"
	end
	local starter = LootWorld.starter()
	local personal = starter ~= nil and starter.id == containerId
	local slot = if personal then nil else slotsFor(cycleId)[containerId]
	local position = if slot then slot.container.position elseif personal and starter then starter.position else nil
	local instance = if slot then slot.container.instance elseif personal and starter then starter.instance else nil
	if not position then
		return false, "BadContainer"
	elseif not WorldQuery.isAliveNear(player, position, Reach.SERVER_DISTANCE) then
		return false, "TooFar"
	elseif not WorldQuery.canReach(player, instance) then
		return false, "Obstructed"
	elseif personal and not state.starterAvailable then
		return false, "AlreadyLooted"
	elseif slot and slot.claimedBy then
		return false, if slot.claimedBy == player.UserId then "AlreadyLooted" else "TakenByOther"
	end

	local profile = ProfileService.get(player)
	if not profile then
		return false, "ProfileNotReady"
	end
	local item = Inventory.create(if slot then slot.itemId else LootTable.STARTER_ITEM, "Scavenged")
	local added, reason = Inventory.addFind(profile.holdings, item)
	if not added then
		return false, reason
	end
	if slot then
		slot.claimedBy = player.UserId
		LootWorld.setOpened(slot.container, true)
	else
		state.starterAvailable = false
	end
	return true, nil
end

-- Yields while the choice is saved. It is confirmed to the player only once it would survive a crash.
function LootService.insureItem(player: Player, state: Types.PlayerRaidState, itemUid: unknown): (boolean, string?)
	local humanoid = WorldQuery.humanoid(player)
	if (state.phase ~= "Looting" and state.phase ~= "Boarding") or not humanoid or humanoid.Health <= 0 then
		return false, "NotInRaid"
	end
	if itemUid ~= nil and (type(itemUid) ~= "string" or #itemUid > MAX_ID_LENGTH) then
		return false, "BadItem"
	end
	local uid = itemUid :: string?
	local profile = ProfileService.get(player)
	local raid = if profile then profile.holdings.raid else nil
	if not profile or not raid then
		return false, "ProfileNotReady"
	end
	local insuredUid = raid.inventory.insuredUid
	local unchanged = insuredUid ~= nil and (uid == nil or uid == insuredUid)
	local lastWrite = insuredAt[raid.raidId]
	if not unchanged and lastWrite and Clock.time() - lastWrite < INSURE_COOLDOWN_SECONDS then
		return false, "TooSoon"
	end
	local ok, reason = Inventory.insure(profile.holdings, uid, function(): boolean
		insuredAt[raid.raidId] = Clock.time()
		pushState(player, nil)
		return ProfileService.commit(player)
	end)
	if reason == "NotSaved" then
		task.spawn(ProfileService.commit, player) -- the failed write may have landed, so save the old choice over it
	end
	return ok, reason
end

-- Drops the per-raid record when a raid settles so the table does not grow forever.
function LootService.forgetRaid(raidId: string)
	insuredAt[raidId] = nil
end

-- Closes every container once the raid it was opened in has ended. The next raid rolls new contents.
function LootService.resetWorld()
	world = nil
	for _, container in LootWorld.containers() do
		LootWorld.setOpened(container, false)
	end
end

function LootService.start(deps: Deps)
	pushState = deps.push
	Remotes.OpenContainer.OnServerEvent:Connect(function(player: Player, requestId: unknown, containerId: unknown, raidId: unknown)
		RequestGuard.run(player, requestId, "OpenContainer", deps.push, function()
			local state = deps.getState(player)
			if not state then
				return false, "NoRaid"
			end
			return LootService.openContainer(player, state, containerId, raidId)
		end)
	end)

	Remotes.InsureItem.OnServerEvent:Connect(function(player: Player, requestId: unknown, itemUid: unknown)
		RequestGuard.run(player, requestId, "InsureItem", deps.push, function()
			local state = deps.getState(player)
			if not state then
				return false, "NoRaid"
			end
			return LootService.insureItem(player, state, itemUid)
		end)
	end)
end

return LootService
