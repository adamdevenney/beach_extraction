--!strict
-- Inventory.spec.luau: ownership across the stash and one active raid.
-- Each case builds fresh holdings, so cases do not depend on order.

local Services = game:GetService("ServerScriptService").Server.Services
local Shared = game:GetService("ReplicatedStorage").Shared
local Types = require(Shared.Types)
local Items = require(Shared.Configs.Items)
local Inventory = require(Services.Inventory)

type Holdings = Inventory.Holdings

local function stashed(holdings: Holdings, itemId: string): string
	local item = Inventory.create(itemId, "Personal")
	table.insert(holdings.stash, item)
	return item.uid
end

local function find(holdings: Holdings, itemId: string): string
	local item = Inventory.create(itemId, "Scavenged")
	assert(Inventory.addFind(holdings, item))
	return item.uid
end

local function inventoryOf(holdings: Holdings): Types.RaidInventory
	local raid = holdings.raid
	assert(raid, "expected an active raid")
	return raid.inventory
end

local function has(items: { Types.ItemInstance }, uid: string): boolean
	for _, item in items do
		if item.uid == uid then
			return true
		end
	end
	return false
end

local function rejects(reason: string, ok: boolean, actual: string?)
	assert(not ok and actual == reason, `expected {reason}, got {ok} {actual}`)
end

-- A raid carrying a personal knife, with an unselected bandage left in the stash.
local function raiding(): (Holdings, string, string)
	local holdings = Inventory.new()
	local knife, bandage = stashed(holdings, "BasicKnife"), stashed(holdings, "Bandage")
	assert(Inventory.selectLoadout(holdings, { knife }))
	assert(Inventory.beginRaid(holdings, "raid"))
	return holdings, knife, bandage
end

return {
	["every instance gets its own uid"] = function()
		assert(Inventory.create("Bandage", "Loaner").uid ~= Inventory.create("Bandage", "Loaner").uid)
	end,
	["unknown items cannot be created"] = function()
		assert(not pcall(Inventory.create, "Nonsense", "Personal"))
	end,
	["deployment moves the loadout out of the stash"] = function()
		local holdings, knife, bandage = raiding()
		assert(not has(holdings.stash, knife), "knife is still in the stash")
		assert(has(inventoryOf(holdings).items, knife), "knife is not in the raid")
		assert(has(holdings.stash, bandage) and #holdings.stash == 1, "the rest of the stash moved")
	end,
	["every deployment issues the whole recovery loadout on loan"] = function()
		local holdings = Inventory.new()
		assert(Inventory.beginRaid(holdings, "raid"))
		local inventory = inventoryOf(holdings)
		local issued = {}
		for _, item in inventory.items do
			assert(item.ownership == "Loaner", "recovery items must be loaned")
			table.insert(issued, item.itemId)
		end
		assert(table.concat(issued, ",") == "BasicPistol,PistolMagazine,PistolMagazine,BasicKnife,Bandage,SixSlotBackpack")
		assert(inventory.bagSlots == 6, "expected six bag slots")
	end,
	["a second raid cannot start while one is active"] = function()
		local holdings, knife = raiding()
		rejects("RaidInProgress", Inventory.beginRaid(holdings, "other"))
		rejects("RaidInProgress", Inventory.selectLoadout(holdings, { knife }))
		assert((holdings.raid :: any).raidId == "raid", "the active raid was replaced")
	end,
	["the loadout rejects missing, repeated and non-equipment items"] = function()
		local holdings = Inventory.new()
		local knife, watch = stashed(holdings, "BasicKnife"), stashed(holdings, "GoldWatch")
		rejects("NotInStash", Inventory.selectLoadout(holdings, { "missing" }))
		rejects("NotInStash", Inventory.selectLoadout(holdings, { knife, knife }))
		rejects("NotEquipment", Inventory.selectLoadout(holdings, { watch }))
		assert(#holdings.loadout == 0, "a rejected loadout was saved")
	end,
	["an item cannot be owned twice"] = function()
		local holdings, _, bandage = raiding()
		local item = Inventory.create("SignetRing", "Scavenged")
		assert(Inventory.addFind(holdings, item))
		rejects("DuplicateItem", Inventory.addFind(holdings, item))
		rejects("DuplicateItem", Inventory.addFind(holdings, { uid = bandage, itemId = "Bandage", ownership = "Scavenged" }))
	end,
	["a full bag rejects the find and keeps what it holds"] = function()
		local holdings = raiding()
		for _ = 1, 6 do
			find(holdings, "SuiteKeycard")
		end
		local before = #inventoryOf(holdings).items
		rejects("BagFull", Inventory.addFind(holdings, Inventory.create("GoldWatch", "Scavenged")))
		assert(#inventoryOf(holdings).items == before, "a full bag changed")
		local result = Inventory.settle(holdings, "raid", "Extracted")
		assert(result and #result.banked == 6, "expected all six finds banked")
	end,
	["one tap insures the most valuable eligible item"] = function()
		local holdings = raiding()
		find(holdings, "SuiteKeycard")
		local watch = find(holdings, "GoldWatch")
		assert(Inventory.insure(holdings, nil))
		assert(inventoryOf(holdings).insuredUid == watch)
	end,
	["replacing insurance protects only the new item and loses neither"] = function()
		local holdings = raiding()
		local ring, watch = find(holdings, "SignetRing"), find(holdings, "GoldWatch")
		assert(Inventory.insure(holdings, ring))
		assert(Inventory.insure(holdings, watch))
		assert(has(inventoryOf(holdings).items, ring) and has(inventoryOf(holdings).items, watch))
		local result = Inventory.settle(holdings, "raid", "Died")
		assert(result and #result.kept == 1 and result.kept[1].uid == watch, "expected only the watch kept")
		assert(has(result.lost, ring), "expected the ring lost")
	end,
	["a rejected replacement keeps the current insurance"] = function()
		local holdings = raiding()
		local ring = find(holdings, "SignetRing")
		assert(Inventory.insure(holdings, ring))
		rejects("NotCarried", Inventory.insure(holdings, "missing"))
		assert(inventoryOf(holdings).insuredUid == ring)
	end,
	["loaned equipment cannot be insured or banked"] = function()
		local holdings = Inventory.new()
		assert(Inventory.beginRaid(holdings, "raid"))
		for _, item in inventoryOf(holdings).items do
			rejects("LoanerItem", Inventory.insure(holdings, item.uid))
		end
		rejects("NothingToInsure", Inventory.insure(holdings, nil))
		rejects("BadItem", Inventory.addFind(holdings, Inventory.create("BasicPistol", "Loaner")))
		assert(Inventory.settle(holdings, "raid", "Extracted"))
		assert(#holdings.stash == 0, "loaned equipment reached the stash")
	end,
	["a failed deployment returns the loadout ready to use again"] = function()
		local holdings, knife = raiding()
		assert(Inventory.settle(holdings, "raid", "DeployFailed"))
		assert(has(holdings.stash, knife) and #holdings.stash == 2, "stash was not restored")
		assert(holdings.loadout[1] == knife, "loadout selection was lost")
	end,
	["shutdown restores equipment and keeps only the insured find"] = function()
		local holdings, knife = raiding()
		local watch = find(holdings, "GoldWatch")
		local ring = find(holdings, "SignetRing")
		assert(Inventory.insure(holdings, watch))
		assert(Inventory.settle(holdings, "raid", "Shutdown"))
		assert(has(holdings.stash, knife) and has(holdings.stash, watch) and not has(holdings.stash, ring))
	end,
	["a raid settles once"] = function()
		local holdings = raiding()
		find(holdings, "GoldWatch")
		assert(Inventory.settle(holdings, "raid", "Extracted"))
		local after = #holdings.stash
		assert(Inventory.settle(holdings, "raid", "Extracted") == nil, "settled twice")
		assert(#holdings.stash == after, "a repeated settlement changed the stash")
	end,
	["the first terminal outcome wins"] = function()
		for _, order in { { "Died", "Extracted" }, { "Extracted", "Died" }, { "Shutdown", "Died" } } do
			local holdings = raiding()
			local watch = find(holdings, "GoldWatch")
			assert(Inventory.settle(holdings, "raid", order[1] :: Types.RaidOutcome))
			assert(Inventory.settle(holdings, "raid", order[2] :: Types.RaidOutcome) == nil)
			assert(has(holdings.stash, watch) == (order[1] == "Extracted"), `{order[1]} did not decide the outcome`)
		end
	end,
	["a stale raid id cannot settle the current raid"] = function()
		local holdings = raiding()
		assert(Inventory.settle(holdings, "earlier", "Died") == nil)
		assert(holdings.raid, "the current raid ended")
	end,
	["death leaves the stash alone and clears lost equipment from the loadout"] = function()
		local holdings, knife, bandage = raiding()
		assert(Inventory.settle(holdings, "raid", "Died"))
		assert(#holdings.stash == 1 and has(holdings.stash, bandage), "the stash changed")
		assert(not has(holdings.stash, knife) and #holdings.loadout == 0, "lost equipment is still selected")
	end,
	["the recovery loadout only names real equipment"] = function()
		for _, itemId in Items.RECOVERY_LOADOUT do
			assert(Items.get(itemId).category == "Equipment", itemId)
		end
	end,
}
