--!strict
-- LootService.luau: coral suitcase loot and one-tap transfer into the 2-slot waterproof pouch.
-- Server-authoritative: checks distance, phase and claims. Each suitcase pays out once and each item uid moves once.

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local LootTable = require(Shared:WaitForChild("Configs"):WaitForChild("LootTable"))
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

local LootService = {}

local rng = Random.new()
local worldRound = 1
local claims: { [string]: number } = {} -- claim key -> UserId of the player who opened it

local function findSuitcase(suitcaseId: string): (Vector3?, boolean)
	for _, inst in CollectionService:GetTagged(SUITCASE_TAG) do
		if inst:GetAttribute("SuitcaseId") == suitcaseId and inst:IsA("PVInstance") then
			return (inst :: PVInstance):GetPivot().Position, inst:GetAttribute("Instanced") == true
		end
	end
	return nil, false
end

local function newItem(itemId: string): Types.LootItem?
	local def = LootTable.getItem(itemId)
	if not def then
		return nil
	end
	return {
		uid = HttpService:GenerateGUID(false),
		itemId = def.itemId,
		displayName = def.displayName,
		category = def.category,
		value = def.value,
	}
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

	local item = newItem(LootTable.rollCoralSuitcase(state.raidNumber, rng))
	if not item then
		return false, "BadItem"
	end
	claims[key] = player.UserId
	table.insert(state.carried, item)
	return true, nil
end

-- Moves one carried item into the pouch. itemUid nil = one-tap: store the most valuable carried item.
function LootService.transferLoot(state: Types.PlayerRaidState, itemUid: unknown): (boolean, string?)
	if state.phase ~= "Looting" and state.phase ~= "Boarding" then
		return false, "NotInRaid"
	end
	if itemUid ~= nil and (type(itemUid) ~= "string" or #itemUid > MAX_ID_LENGTH) then
		return false, "BadItem"
	end
	for _, item in state.pouch.slots do
		if item.uid == itemUid then
			return true, "AlreadySecured" -- idempotent: nothing moves twice
		end
	end
	if #state.pouch.slots >= state.pouch.capacity then
		return false, "PouchFull"
	end

	local index: number? = nil
	for i, item in state.carried do
		if itemUid ~= nil then
			if item.uid == itemUid then
				index = i
				break
			end
		elseif index == nil or item.value > state.carried[index].value then
			index = i
		end
	end
	if index == nil then
		return false, if itemUid ~= nil then "NotCarried" else "NothingToStore"
	end

	local item = table.remove(state.carried, index)
	if not item then
		return false, "NotCarried"
	end
	table.insert(state.pouch.slots, item)
	return true, nil
end

-- Drops instanced claims when a raid settles so the table does not grow forever.
function LootService.forgetRaid(raidId: string)
	local prefix = raidId .. ":"
	for key in claims do
		if string.sub(key, 1, #prefix) == prefix then
			claims[key] = nil
		end
	end
end

-- Respawns shared (non-instanced) suitcases for everyone. Not called anywhere in the slice yet.
function LootService.resetWorld()
	worldRound += 1
	for key in claims do
		if string.sub(key, 1, 5) == "world" then
			claims[key] = nil
		end
	end
end

function LootService.start(deps: Deps)
	Remotes.LootSuitcase.OnServerEvent:Connect(function(player: Player, requestId: unknown, suitcaseId: unknown)
		RequestGuard.run(player, requestId, "LootSuitcase", deps.push, function()
			local state = deps.getState(player)
			if not state then
				return false, "NoRaid"
			end
			return LootService.lootSuitcase(player, state, suitcaseId)
		end)
	end)

	Remotes.TransferLoot.OnServerEvent:Connect(function(player: Player, requestId: unknown, itemUid: unknown)
		RequestGuard.run(player, requestId, "TransferLoot", deps.push, function()
			local state = deps.getState(player)
			if not state then
				return false, "NoRaid"
			end
			return LootService.transferLoot(state, itemUid)
		end)
	end)
end

return LootService
