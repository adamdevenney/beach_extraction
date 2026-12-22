--!strict
-- Inventory.luau: one player's stash, loadout and active raid items. Every item is in exactly one of stash or raid.
-- In memory only. Functions never yield, so each change is atomic. Rejections return a reason and change nothing.

local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Items = require(Shared:WaitForChild("Configs"):WaitForChild("Items"))
local Settlement = require(script.Parent.Settlement)

type ItemInstance = Types.ItemInstance

export type ActiveRaid = {
	raidId: string,
	committed: { ItemInstance },
	inventory: Types.RaidInventory,
}

export type Holdings = {
	stash: { ItemInstance }, -- uncapped, so settlement never has to drop anything
	loadout: { string }, -- uids of stash items to reserve on the next deployment
	raid: ActiveRaid?,
}

local Inventory = {}

local function indexOf(items: { ItemInstance }, uid: string): number?
	for i, item in items do
		if item.uid == uid then
			return i
		end
	end
	return nil
end

function Inventory.new(): Holdings
	return { stash = {}, loadout = {}, raid = nil }
end

function Inventory.create(itemId: string, ownership: Types.ItemOwnership): ItemInstance
	Items.get(itemId)
	return { uid = HttpService:GenerateGUID(false), itemId = itemId, ownership = ownership }
end

function Inventory.selectLoadout(holdings: Holdings, uids: { string }): (boolean, string?)
	if holdings.raid then
		return false, "RaidInProgress"
	end
	local chosen: { [string]: boolean } = {}
	for _, uid in uids do
		local index = indexOf(holdings.stash, uid)
		if not index or chosen[uid] then
			return false, "NotInStash"
		elseif Items.get(holdings.stash[index].itemId).category ~= "Equipment" then
			return false, "NotEquipment"
		end
		chosen[uid] = true
	end
	holdings.loadout = table.clone(uids)
	return true, nil
end

-- Moves the loadout out of the stash and adds the free recovery loadout.
function Inventory.beginRaid(holdings: Holdings, raidId: string): (boolean, string?)
	if holdings.raid then
		return false, "RaidInProgress"
	end
	local committed: { ItemInstance } = {}
	for _, uid in holdings.loadout do
		local index = indexOf(holdings.stash, uid)
		local item = if index then table.remove(holdings.stash, index) else nil
		if item then
			table.insert(committed, item)
		end
	end
	local items = table.clone(committed)
	for _, itemId in Items.RECOVERY_LOADOUT do
		table.insert(items, Inventory.create(itemId, "Loaner"))
	end
	local bagSlots = 0
	for _, item in items do
		bagSlots = math.max(bagSlots, Items.get(item.itemId).bagSlots or 0)
	end
	holdings.raid = {
		raidId = raidId,
		committed = committed,
		inventory = { items = items, bagSlots = bagSlots, insuredUid = nil },
	}
	return true, nil
end

function Inventory.hasBagSpace(inventory: Types.RaidInventory): boolean
	local used = 0
	for _, item in inventory.items do
		used += if item.ownership == "Scavenged" then 1 else 0
	end
	return used < inventory.bagSlots
end

function Inventory.addFind(holdings: Holdings, item: ItemInstance): (boolean, string?)
	local raid = holdings.raid
	if not raid then
		return false, "NotInRaid"
	elseif item.ownership ~= "Scavenged" then
		return false, "BadItem"
	elseif indexOf(holdings.stash, item.uid) or indexOf(raid.inventory.items, item.uid) then
		return false, "DuplicateItem"
	elseif not Inventory.hasBagSpace(raid.inventory) then
		return false, "BagFull"
	end
	table.insert(raid.inventory.items, item)
	return true, nil
end

local function mostValuable(items: { ItemInstance }): string?
	local best: string?, bestValue = nil, -1
	for _, item in items do
		local value = Items.get(item.itemId).value
		if item.ownership ~= "Loaner" and value > bestValue then
			best, bestValue = item.uid, value
		end
	end
	return best
end

-- The insured item stays where it is; only the mark moves. A nil uid insures the best item if nothing is insured yet.
function Inventory.insure(holdings: Holdings, uid: string?): (boolean, string?)
	local raid = holdings.raid
	if not raid then
		return false, "NotInRaid"
	end
	local inventory = raid.inventory
	if inventory.insuredUid and (uid == nil or uid == inventory.insuredUid) then
		return true, "AlreadyInsured"
	end
	local target = uid or mostValuable(inventory.items)
	if not target then
		return false, "NothingToInsure"
	end
	local index = indexOf(inventory.items, target)
	if not index then
		return false, "NotCarried"
	elseif inventory.items[index].ownership == "Loaner" then
		return false, "LoanerItem"
	end
	inventory.insuredUid = target
	return true, nil
end

-- Ends the raid once. Returns nil when raidId is not the active raid, which includes one that has already settled.
function Inventory.settle(holdings: Holdings, raidId: string, outcome: Types.RaidOutcome): Types.SettlementResult?
	local raid = holdings.raid
	if not raid or raid.raidId ~= raidId then
		return nil
	end
	local result = Settlement.resolve(raid.inventory, raid.committed, outcome)
	holdings.raid = nil
	for _, items in { result.kept, result.banked } do
		table.move(items, 1, #items, #holdings.stash + 1, holdings.stash)
	end
	local remaining: { string } = {}
	for _, uid in holdings.loadout do
		if indexOf(holdings.stash, uid) then
			table.insert(remaining, uid)
		end
	end
	holdings.loadout = remaining
	return result
end

return Inventory
