--!strict
-- Settlement.spec.luau: the outcome rules, checked on hand-built inventories.
-- Expected results come from GDD section 4 and the milestone rules, not from the implementation.

local Services = game:GetService("ServerScriptService").Server.Services
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)
local Settlement = require(Services.Settlement)

local function item(uid: string, itemId: string, ownership: Types.ItemOwnership): Types.ItemInstance
	return { uid = uid, itemId = itemId, ownership = ownership }
end

local function sample(insuredUid: string?): (Types.RaidInventory, { Types.ItemInstance })
	local knife = item("knife", "BasicKnife", "Personal")
	return {
		items = {
			knife,
			item("loanPistol", "BasicPistol", "Loaner"),
			item("watch", "GoldWatch", "Scavenged"),
			item("ring", "SignetRing", "Scavenged"),
		},
		bagSlots = 6,
		insuredUid = insuredUid,
	}, { knife }
end

local function uids(items: { Types.ItemInstance }): string
	local list = {}
	for _, entry in items do
		table.insert(list, entry.uid)
	end
	return table.concat(list, ",")
end

local function expect(result: Types.SettlementResult, kept: string, banked: string, lost: string)
	assert(uids(result.kept) == kept, `kept {uids(result.kept)}, expected {kept}`)
	assert(uids(result.banked) == banked, `banked {uids(result.banked)}, expected {banked}`)
	assert(uids(result.lost) == lost, `lost {uids(result.lost)}, expected {lost}`)
end

return {
	["extraction keeps equipment, banks finds and drops loaners"] = function()
		local inventory, committed = sample("watch")
		local result = Settlement.resolve(inventory, committed, "Extracted")
		expect(result, "knife", "watch,ring", "")
		assert(result.banked[1].ownership == "Personal", "a banked find belongs to the player")
	end,
	["death without insurance loses everything carried"] = function()
		local inventory, committed = sample(nil)
		expect(Settlement.resolve(inventory, committed, "Died"), "", "", "knife,watch,ring")
	end,
	["death keeps an insured find"] = function()
		local inventory, committed = sample("watch")
		local result = Settlement.resolve(inventory, committed, "Died")
		expect(result, "watch", "", "knife,ring")
		assert(result.kept[1].ownership == "Personal", "a kept find belongs to the player")
	end,
	["death keeps insured personal equipment"] = function()
		local inventory, committed = sample("knife")
		expect(Settlement.resolve(inventory, committed, "Died"), "knife", "", "watch,ring")
	end,
	["a loaner marked as insured is still removed"] = function()
		local inventory, committed = sample("loanPistol")
		expect(Settlement.resolve(inventory, committed, "Died"), "", "", "knife,watch,ring")
	end,
	["shutdown restores committed equipment and the insured find only"] = function()
		local inventory, committed = sample("watch")
		table.remove(inventory.items, 1)
		expect(Settlement.resolve(inventory, committed, "Shutdown"), "knife,watch", "", "ring")
	end,
	["failed deployment restores equipment and grants nothing"] = function()
		local _, committed = sample(nil)
		local inventory: Types.RaidInventory = { items = table.clone(committed), bagSlots = 6, insuredUid = nil }
		expect(Settlement.resolve(inventory, committed, "DeployFailed"), "knife", "", "")
	end,
	["resolving is repeatable and leaves its input unchanged"] = function()
		local inventory, committed = sample("watch")
		local first = Settlement.resolve(inventory, committed, "Died")
		local second = Settlement.resolve(inventory, committed, "Died")
		expect(second, uids(first.kept), uids(first.banked), uids(first.lost))
		assert(uids(inventory.items) == "knife,loanPistol,watch,ring", "items changed")
		assert(inventory.items[3].ownership == "Scavenged", "ownership changed")
	end,
}
