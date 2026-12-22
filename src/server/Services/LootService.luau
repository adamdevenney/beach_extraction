--!strict
-- LootService.luau: coral suitcase loot and the insurance request.
-- Server-authoritative: checks distance, phase, bag space and claims. Each suitcase pays out once.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local LootTable = require(Shared:WaitForChild("Configs"):WaitForChild("LootTable"))
local Clock = require(script.Parent.Clock)
local Inventory = require(script.Parent.Inventory)
local ProfileService = require(script.Parent.ProfileService)
local RequestGuard = require(script.Parent.RequestGuard)
local WorldQuery = require(script.Parent.WorldQuery)

export type Deps = {
	getState: (Player) -> Types.PlayerRaidState?,
	push: (Player, Types.ActionResult?) -> (),
}

-- Studio contract: tag each suitcase (Part or Model) "CoralSuitcase" and give it a string attribute
-- SuitcaseId. Set the boolean attribute Instanced = true on the beach suitcase so each player gets their own.
local SUITCASE_TAG = "CoralSuitcase"
local MAX_LOOT_DISTANCE = 12
local MAX_ID_LENGTH = 64
local INSURE_COOLDOWN_SECONDS = 2 -- each change is a data store write

local LootService = {}

local rng = Random.new()
local worldRound = 1
local claims: { [string]: number } = {} -- claim key -> UserId of the player who opened it
local insuredAt: { [string]: number } = {} -- raidId -> time of the last insurance write
local pushState: (Player, Types.ActionResult?) -> () = function() end

local function findSuitcase(suitcaseId: string): (Vector3?, boolean)
	for _, inst in CollectionService:GetTagged(SUITCASE_TAG) do
		if inst:GetAttribute("SuitcaseId") == suitcaseId and inst:IsA("PVInstance") then
			return (inst :: PVInstance):GetPivot().Position, inst:GetAttribute("Instanced") == true
		end
	end
	return nil, false
end

-- Opens a suitcase for this player. Does not yield, so two clients cannot both claim the same key.
function LootService.lootSuitcase(player: Player, state: Types.PlayerRaidState, suitcaseId: unknown): (boolean, string?)
	if state.phase ~= "Looting" then
		return false, "NotLooting"
	end
	if type(suitcaseId) ~= "string" or #suitcaseId == 0 or #suitcaseId > MAX_ID_LENGTH then
		return false, "BadSuitcase"
	end
	local position, instanced = findSuitcase(suitcaseId)
	if not position then
		return false, "BadSuitcase"
	end
	if not WorldQuery.isAliveNear(player, position, MAX_LOOT_DISTANCE) then
		return false, "TooFar"
	end

	local key = if instanced then `{state.raidId}:{suitcaseId}` else `world{worldRound}:{suitcaseId}`
	local claimedBy = claims[key]
	if claimedBy then
		return false, if claimedBy == player.UserId then "AlreadyLooted" else "TakenByOther"
	end

	local profile = ProfileService.get(player)
	if not profile then
		return false, "ProfileNotReady"
	end
	local item = Inventory.create(LootTable.rollCoralSuitcase(state.raidNumber, rng), "Scavenged")
	local added, reason = Inventory.addFind(profile.holdings, item)
	if not added then
		return false, reason -- the suitcase stays unclaimed, so nothing is destroyed when the bag is full
	end
	claims[key] = player.UserId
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

-- Drops per-raid records when a raid settles so the tables do not grow forever.
function LootService.forgetRaid(raidId: string)
	insuredAt[raidId] = nil
	local prefix = raidId .. ":"
	for key in claims do
		if string.sub(key, 1, #prefix) == prefix then
			claims[key] = nil
		end
	end
end

-- Respawns shared (non-instanced) suitcases for everyone, once the raid they belonged to has ended.
function LootService.resetWorld()
	worldRound += 1
	for key in claims do
		if string.sub(key, 1, 5) == "world" then
			claims[key] = nil
		end
	end
end

function LootService.start(deps: Deps)
	pushState = deps.push
	Remotes.LootSuitcase.OnServerEvent:Connect(function(player: Player, requestId: unknown, suitcaseId: unknown)
		RequestGuard.run(player, requestId, "LootSuitcase", deps.push, function()
			local state = deps.getState(player)
			if not state then
				return false, "NoRaid"
			end
			return LootService.lootSuitcase(player, state, suitcaseId)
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
