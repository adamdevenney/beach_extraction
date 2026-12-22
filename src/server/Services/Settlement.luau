--!strict
-- Settlement.luau: decides what happens to every raid item for a given outcome. Pure: same input, same result.
-- Inventory applies the result. Loaned items never appear in it.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))

local Settlement = {}

local function owned(item: Types.ItemInstance): Types.ItemInstance
	return { uid = item.uid, itemId = item.itemId, ownership = "Personal" }
end

-- `committed` is the personal equipment reserved at deployment. It is what the player gets back if the raid is voided.
function Settlement.resolve(
	inventory: Types.RaidInventory,
	committed: { Types.ItemInstance },
	outcome: Types.RaidOutcome
): Types.SettlementResult
	local result: Types.SettlementResult = { kept = {}, banked = {}, lost = {} }
	if outcome == "DeployFailed" or outcome == "Shutdown" then
		for _, item in committed do
			table.insert(result.kept, owned(item))
		end
		for _, item in inventory.items do
			if item.ownership ~= "Scavenged" then
				continue
			elseif outcome == "Shutdown" and item.uid == inventory.insuredUid then
				table.insert(result.kept, owned(item))
			else
				table.insert(result.lost, table.clone(item))
			end
		end
		return result
	end

	for _, item in inventory.items do
		if item.ownership == "Loaner" then
			continue
		elseif outcome == "Extracted" then
			table.insert(if item.ownership == "Scavenged" then result.banked else result.kept, owned(item))
		elseif item.uid == inventory.insuredUid then
			table.insert(result.kept, owned(item))
		else
			table.insert(result.lost, table.clone(item))
		end
	end
	return result
end

return Settlement
