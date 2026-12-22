--!strict
-- Items.luau: item definitions and the free recovery loadout. Instances store only an itemId that points here.
-- Equipment is data only until combat exists.

local Types = require(script.Parent.Parent.Types)

export type Rarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary"

export type ItemDef = {
	displayName: string,
	category: Types.ItemCategory,
	rarity: Rarity?, -- only items that can be found
	description: string?,
	value: number, -- provisional salvage value
	bagSlots: number?,
}

local Items = {}

-- Issued as loaned instances on every deployment.
Items.RECOVERY_LOADOUT = { "BasicPistol", "PistolMagazine", "PistolMagazine", "BasicKnife", "Bandage", "SixSlotBackpack" }

local DEFINITIONS: { [string]: ItemDef } = {
	PaintedShells = {
		displayName = "Painted Shell Set",
		category = "Souvenir",
		rarity = "Common",
		value = 25,
		description = "Hand-painted in the resort's craft hut.",
	},
	BrassKeyFob = {
		displayName = "Brass Key Fob",
		category = "Souvenir",
		rarity = "Common",
		value = 30,
		description = "Heavy enough that no guest forgot to return it.",
	},
	SilverTeaspoons = {
		displayName = "Silver Teaspoons",
		category = "Valuable",
		rarity = "Common",
		value = 35,
		description = "Six spoons rolled in a linen napkin.",
	},
	SuiteKeycard = {
		displayName = "Suite Keycard",
		category = "Valuable",
		rarity = "Common",
		value = 40,
		description = "Its corner is punched like a ferry ticket.",
	},
	BosunsWhistle = {
		displayName = "Bosun's Whistle",
		category = "Souvenir",
		rarity = "Common",
		value = 45,
		description = "Still loud. Best not to test it here.",
	},
	DesignerSunglasses = {
		displayName = "Designer Sunglasses",
		category = "Valuable",
		rarity = "Common",
		value = 50,
		description = "Left on a lounger in the rush to leave.",
	},
	DutyFreeCigars = {
		displayName = "Duty-Free Cigars",
		category = "Contraband",
		rarity = "Common",
		value = 60,
		description = "The customs seal was never broken.",
	},
	PerfumeCase = {
		displayName = "Travel Perfume Case",
		category = "Valuable",
		rarity = "Uncommon",
		value = 95,
		description = "Four small bottles, one of them missing.",
	},
	DivingCompass = {
		displayName = "Diving Compass",
		category = "Valuable",
		rarity = "Uncommon",
		value = 100,
		description = "Salt-worn, but it still finds north.",
	},
	CrystalDecanter = {
		displayName = "Crystal Decanter",
		category = "Valuable",
		rarity = "Uncommon",
		value = 110,
		description = "From the hotel bar's top shelf.",
	},
	PearlCufflinks = {
		displayName = "Pearl Cufflinks",
		category = "Contraband",
		rarity = "Uncommon",
		value = 120,
		description = "A gift that never reached its owner.",
	},
	VintageCamera = {
		displayName = "Vintage Camera",
		category = "Valuable",
		rarity = "Uncommon",
		value = 130,
		description = "There are nine photos left on the roll.",
	},
	SignetRing = {
		displayName = "Signet Ring",
		category = "Contraband",
		rarity = "Rare",
		value = 180,
		description = "The crest has been filed smooth.",
	},
	SilverCandlestick = {
		displayName = "Silver Candlestick",
		category = "Valuable",
		rarity = "Rare",
		value = 200,
		description = "One of a pair from the breakfast hall.",
	},
	GoldWatch = {
		displayName = "Gold Watch",
		category = "Souvenir",
		rarity = "Rare",
		value = 250,
		description = "Stopped at the minute the sirens began.",
	},
	BrassSextant = {
		displayName = "Brass Sextant",
		category = "Valuable",
		rarity = "Rare",
		value = 280,
		description = "Engraved with the name of a ship long gone.",
	},
	SapphireBrooch = {
		displayName = "Sapphire Brooch",
		category = "Valuable",
		rarity = "Epic",
		value = 520,
		description = "Listed as lost by three different guests.",
	},
	ShipsChronometer = {
		displayName = "Ship's Chronometer",
		category = "Valuable",
		rarity = "Epic",
		value = 600,
		description = "Accurate to a second after a year at sea.",
	},
	CoralTiara = {
		displayName = "Coral Tiara",
		category = "Valuable",
		rarity = "Legendary",
		value = 1500,
		description = "Worn once, at the resort's opening night.",
	},
	BathSalts = {
		displayName = "Mineral Bath Salts",
		category = "Supply",
		rarity = "Common",
		value = 30,
		description = "The jar is still sealed with spa wax.",
	},
	ToolRoll = {
		displayName = "Canvas Tool Roll",
		category = "Supply",
		rarity = "Common",
		value = 40,
		description = "Every spanner is in its place but one.",
	},
	TravelRadio = {
		displayName = "Travel Radio",
		category = "Valuable",
		rarity = "Common",
		value = 45,
		description = "It only finds the evacuation notice.",
	},
	PumpValve = {
		displayName = "Bronze Pump Valve",
		category = "Supply",
		rarity = "Uncommon",
		value = 100,
		description = "It kept the pools full for thirty years.",
	},
	OrchidExtract = {
		displayName = "Orchid Extract",
		category = "Supply",
		rarity = "Uncommon",
		value = 105,
		description = "Pressed from flowers grown in the courtyard.",
	},
	GeneratorGovernor = {
		displayName = "Generator Governor",
		category = "Supply",
		rarity = "Rare",
		value = 190,
		description = "Without it, the lights went out for good.",
	},
	SatellitePhone = {
		displayName = "Satellite Phone",
		category = "Valuable",
		rarity = "Rare",
		value = 230,
		description = "One bar of battery and eleven missed calls.",
	},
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
