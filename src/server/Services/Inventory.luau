--!strict
-- Inventory.luau: one player's stash, loadout and active raid items. Every item is in exactly one of stash or raid.
-- Functions never yield, except insure while it saves. Rejections return a reason and change nothing.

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
	settledRaids: { string }, -- most recent last
	sealed: boolean, -- true while another server may own this raid. Never saved. Its items cannot change and it cannot settle
}

local MAX_SETTLED_RAIDS = 20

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
	return { stash = {}, loadout = {}, raid = nil, settledRaids = {}, sealed = false }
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

-- Adds the free recovery loadout and returns the bag slots everything carried gives.
local function issueKit(items: { ItemInstance }): number
	for _, itemId in Items.RECOVERY_LOADOUT do
		table.insert(items, Inventory.create(itemId, "Loaner"))
	end
	local bagSlots = 0
	for _, item in items do
		bagSlots = math.max(bagSlots, Items.get(item.itemId).bagSlots or 0)
	end
	return bagSlots
end

-- Moves the loadout out of the stash and adds the free recovery loadout.
function Inventory.beginRaid(holdings: Holdings, raidId: string): (boolean, string?)
	if holdings.raid then
		return false, "RaidInProgress"
	elseif table.find(holdings.settledRaids, raidId) then
		return false, "AlreadySettled"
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
	local bagSlots = issueKit(items)
	holdings.raid = {
		raidId = raidId,
		committed = committed,
		inventory = { items = items, bagSlots = bagSlots, insuredUid = nil },
	}
	return true, nil
end

-- Makes a raid that was just loaded playable. Loaned items are never saved, so they are issued again.
function Inventory.resumeRaid(holdings: Holdings)
	local raid = holdings.raid
	assert(raid and raid.inventory.bagSlots == 0, "only a raid that was just loaded can be resumed")
	raid.inventory.bagSlots = issueKit(raid.inventory.items)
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
	if holdings.sealed then
		return false, "HandingOff"
	elseif not raid then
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
-- `commit` saves the choice and may yield. Until it succeeds the previous item stays protected, and a raid that ends
-- meanwhile settles with that one.
function Inventory.insure(holdings: Holdings, uid: string?, commit: (() -> boolean)?): (boolean, string?)
	local raid = holdings.raid
	if holdings.sealed then
		return false, "HandingOff"
	elseif not raid then
		return false, "NotInRaid"
	end
	local inventory = raid.inventory
	if inventory.pendingInsuredUid then
		return false, "InsurancePending"
	elseif inventory.insuredUid and (uid == nil or uid == inventory.insuredUid) then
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
	if commit then
		inventory.pendingInsuredUid = target
		local saved = commit()
		inventory.pendingInsuredUid = nil
		if holdings.raid ~= raid then
			return false, "NotInRaid"
		elseif not saved then
			return false, "NotSaved"
		end
	end
	inventory.insuredUid = target
	return true, nil
end

-- Ends the raid once. Returns nil when raidId is not the active raid, which includes one that has already settled, and
-- while the profile is sealed.
function Inventory.settle(holdings: Holdings, raidId: string, outcome: Types.RaidOutcome): Types.SettlementResult?
	local raid = holdings.raid
	if holdings.sealed or not raid or raid.raidId ~= raidId or table.find(holdings.settledRaids, raidId) then
		return nil
	end
	local result = Settlement.resolve(raid.inventory, raid.committed, outcome)
	holdings.raid = nil
	table.insert(holdings.settledRaids, raidId)
	if #holdings.settledRaids > MAX_SETTLED_RAIDS then
		table.remove(holdings.settledRaids, 1)
	end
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
