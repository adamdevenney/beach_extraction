--!strict
-- Resort.luau: the Sun-Bleached Resort: its map names and what each part of it can hold.
-- Weights replace only the rarities they name. LootTable holds the shared odds and the rolling rules.

return {
	id = "SunBleachedResort",
	extracts = { "Pier3" },
	arrivalLandmark = "Yacht",
	curatedSpawn = "Beach",
	lootPools = {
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
			items = {
				"SilverTeaspoons", "SuiteKeycard", "TravelRadio", "PearlCufflinks", "CrystalDecanter", "SilverCandlestick",
				"SignetRing", "SatellitePhone", "SapphireBrooch", "CoralTiara",
			},
			weights = { Rare = 16, Epic = 7 },
		},
		Shops = {
			items = { "DesignerSunglasses", "DutyFreeCigars", "PerfumeCase", "VintageCamera", "PearlCufflinks", "GoldWatch", "SapphireBrooch" },
		},
		Villas = {
			items = {
				"DutyFreeCigars", "SilverTeaspoons", "CrystalDecanter", "PearlCufflinks", "SilverCandlestick", "SignetRing",
				"SatellitePhone", "SapphireBrooch", "CoralTiara",
			},
			weights = { Common = 45, Uncommon = 30, Rare = 17, Epic = 7 },
		},
		Gardens = { -- spa, botanical gardens and cove
			items = { "BathSalts", "SilverTeaspoons", "OrchidExtract", "PerfumeCase", "SignetRing", "SapphireBrooch" },
		},
		Maintenance = { -- service yard and staff quarters
			items = {
				"BrassKeyFob", "ToolRoll", "DutyFreeCigars", "BosunsWhistle", "PumpValve", "DivingCompass", "PearlCufflinks",
				"GeneratorGovernor", "BrassSextant",
			},
		},
		Tunnels = {
			items = { "ToolRoll", "BrassKeyFob", "PumpValve", "GeneratorGovernor", "ShipsChronometer" },
			weights = { Common = 65, Epic = 3 },
		},
		Marina = {
			items = { "BosunsWhistle", "DutyFreeCigars", "DivingCompass", "BrassSextant", "ShipsChronometer", "CoralTiara" },
			weights = { Epic = 7, Legendary = 2 },
		},
	},
}
