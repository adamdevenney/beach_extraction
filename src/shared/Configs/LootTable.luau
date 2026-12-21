--!strict
-- LootTable.luau: item definitions and suitcase odds. The same odds apply to every player.
-- On a player's first raid the coral suitcase always holds the gold watch (scripted onboarding).

local Types = require(script.Parent.Parent.Types)

export type ItemDef = {
	itemId: string,
	displayName: string,
	category: Types.ItemCategory,
	value: number,
}

export type WeightedEntry = {
	itemId: string,
	weight: number,
}

local LootTable = {}

LootTable.FIRST_RAID_ITEM = "GoldWatch"
LootTable.SOUVENIR_ITEM = "GoldWatch" -- displayed in the villa after extraction

local ITEMS: { [string]: ItemDef } = {
	GoldWatch = { itemId = "GoldWatch", displayName = "Gold Watch", category = "Souvenir", value = 250 },
	PearlCufflinks = { itemId = "PearlCufflinks", displayName = "Pearl Cufflinks", category = "Contraband", value = 120 },
	SignetRing = { itemId = "SignetRing", displayName = "Signet Ring", category = "Contraband", value = 180 },
	DutyFreeCigars = { itemId = "DutyFreeCigars", displayName = "Duty-Free Cigars", category = "Contraband", value = 60 },
	SuiteKeycard = { itemId = "SuiteKeycard", displayName = "Suite Keycard", category = "Valuable", value = 40 },
}

-- Weights are relative. Sum: 100, so each weight is also its percentage.
local CORAL_SUITCASE: { WeightedEntry } = {
	{ itemId = "GoldWatch", weight = 10 },
	{ itemId = "SignetRing", weight = 15 },
	{ itemId = "PearlCufflinks", weight = 25 },
	{ itemId = "DutyFreeCigars", weight = 30 },
	{ itemId = "SuiteKeycard", weight = 20 },
}

function LootTable.getItem(itemId: string): ItemDef?
	return ITEMS[itemId]
end

local function weightedPick(entries: { WeightedEntry }, rng: Random): string
	local total = 0
	for _, entry in entries do
		total += entry.weight
	end
	local roll = rng:NextNumber(0, total)
	for _, entry in entries do
		roll -= entry.weight
		if roll <= 0 then
			return entry.itemId
		end
	end
	return entries[#entries].itemId
end

-- Returns the itemId for one coral suitcase opening.
function LootTable.rollCoralSuitcase(raidNumber: number, rng: Random): string
	if raidNumber <= 1 then
		return LootTable.FIRST_RAID_ITEM
	end
	return weightedPick(CORAL_SUITCASE, rng)
end

return LootTable
