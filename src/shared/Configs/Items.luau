--!strict
-- Items.luau: item definitions and the free recovery loadout. Instances store only an itemId that points here.
-- Equipment is data only until combat exists.

local Types = require(script.Parent.Parent.Types)

export type ItemDef = {
	displayName: string,
	category: Types.ItemCategory,
	value: number,
	bagSlots: number?,
}

local Items = {}

-- Issued as loaned instances on every deployment.
Items.RECOVERY_LOADOUT = { "BasicPistol", "PistolMagazine", "PistolMagazine", "BasicKnife", "Bandage", "SixSlotBackpack" }

local DEFINITIONS: { [string]: ItemDef } = {
	GoldWatch = { displayName = "Gold Watch", category = "Souvenir", value = 250 },
	PearlCufflinks = { displayName = "Pearl Cufflinks", category = "Contraband", value = 120 },
	SignetRing = { displayName = "Signet Ring", category = "Contraband", value = 180 },
	DutyFreeCigars = { displayName = "Duty-Free Cigars", category = "Contraband", value = 60 },
	SuiteKeycard = { displayName = "Suite Keycard", category = "Valuable", value = 40 },
	BasicPistol = { displayName = "Basic Pistol", category = "Equipment", value = 30 },
	PistolMagazine = { displayName = "Pistol Magazine", category = "Equipment", value = 5 },
	BasicKnife = { displayName = "Basic Knife", category = "Equipment", value = 15 },
	Bandage = { displayName = "Bandage", category = "Equipment", value = 5 },
	SixSlotBackpack = { displayName = "Six-Slot Backpack", category = "Equipment", value = 20, bagSlots = 6 },
}

function Items.find(itemId: string): ItemDef?
	return DEFINITIONS[itemId]
end

function Items.get(itemId: string): ItemDef
	local def = DEFINITIONS[itemId]
	assert(def, `unknown item {itemId}`)
	return def
end

return Items
