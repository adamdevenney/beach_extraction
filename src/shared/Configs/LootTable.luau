--!strict
-- LootTable.luau: what each part of the resort can hold and how likely each rarity is. The same for every player.
-- Rolls a rarity first, then an item of that rarity from the location's pool.

local Items = require(script.Parent.Items)

export type Location = "Beach" | "BeachClub" | "Reception" | "Hotel" | "Maintenance" | "Marina"
export type Weights = { [Items.Rarity]: number }

type Pool = {
	items: { string },
	weights: Weights?, -- replaces only the rarities it names
}

local LootTable = {}

-- A new player's own suitcase holds this once, on their first raid.
LootTable.STARTER_ITEM = "GoldWatch"

LootTable.RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary" } :: { Items.Rarity }

LootTable.BASE_WEIGHTS = { Common = 55, Uncommon = 27, Rare = 12, Epic = 5, Legendary = 1 } :: Weights

LootTable.POOLS = {
	Beach = {
		items = { "PaintedShells", "DesignerSunglasses", "BosunsWhistle", "VintageCamera", "DivingCompass", "GoldWatch" },
		weights = { Common = 65 },
	},
	BeachClub = {
		items = { "DesignerSunglasses", "DutyFreeCigars", "CrystalDecanter", "PerfumeCase", "SignetRing", "SapphireBrooch" },
	},
	Reception = {
		items = { "BrassKeyFob", "SuiteKeycard", "PerfumeCase", "VintageCamera", "GoldWatch", "SapphireBrooch", "CoralTiara" },
	},
	Hotel = {
		items = { "SilverTeaspoons", "SuiteKeycard", "PearlCufflinks", "CrystalDecanter", "SilverCandlestick", "SignetRing", "SapphireBrooch", "CoralTiara" },
		weights = { Rare = 16, Epic = 7 },
	},
	Maintenance = {
		items = { "BrassKeyFob", "DutyFreeCigars", "BosunsWhistle", "DivingCompass", "PearlCufflinks", "BrassSextant" },
	},
	Marina = {
		items = { "BosunsWhistle", "DutyFreeCigars", "DivingCompass", "BrassSextant", "ShipsChronometer", "CoralTiara" },
		weights = { Epic = 7, Legendary = 2 },
	},
} :: { [string]: Pool }

local function ofRarity(pool: Pool, rarity: Items.Rarity): { string }
	local found = {}
	for _, itemId in pool.items do
		if Items.get(itemId).rarity == rarity then
			table.insert(found, itemId)
		end
	end
	return found
end

-- A rarity with no items here has no chance here, so the others share it in proportion.
function LootTable.weightsFor(location: string): Weights
	local pool = LootTable.POOLS[location]
	local weights: Weights = {}
	for _, rarity in LootTable.RARITIES do
		local override = if pool.weights then pool.weights[rarity] else nil
		weights[rarity] = if #ofRarity(pool, rarity) > 0 then override or LootTable.BASE_WEIGHTS[rarity] else 0
	end
	return weights
end

-- `roll` is in [0, 1). Each rarity owns the half-open range up to its running total.
function LootTable.pickRarity(weights: Weights, roll: number): Items.Rarity
	local total = 0
	for _, rarity in LootTable.RARITIES do
		total += weights[rarity]
	end
	assert(total > 0, "no rarity has any weight")
	local target, reached, last = roll * total, 0, nil :: Items.Rarity?
	for _, rarity in LootTable.RARITIES do
		if weights[rarity] > 0 then
			reached += weights[rarity]
			last = rarity
			if target < reached then
				return rarity
			end
		end
	end
	return last :: Items.Rarity
end

function LootTable.roll(location: string, rng: Random): string
	local rarity = LootTable.pickRarity(LootTable.weightsFor(location), rng:NextNumber())
	local choices = ofRarity(LootTable.POOLS[location], rarity)
	return choices[rng:NextInteger(1, #choices)]
end

return LootTable
