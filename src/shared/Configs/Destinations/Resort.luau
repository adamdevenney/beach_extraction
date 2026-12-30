--!strict
-- Resort.luau: the Sun-Bleached Resort: its map names and what each part of it can hold.
-- Weights replace only the rarities they name. LootTable holds the shared odds and the rolling rules.

return {
	id = "SunBleachedResort",
	-- Every number here is a provisional balance setting. See GDD.md, section 3.
	extracts = {
		{
			id = "Pier3",
			displayName = "Pier 3",
			vehicle = "Ferry",
			marker = "Pier3",
			kind = "Always",
			guaranteed = true,
			boardingSeconds = 12,
			radius = 14,
			height = 8,
		},
		{
			id = "Rooftop",
			displayName = "Hotel rooftop",
			vehicle = "Helicopter",
			marker = "Rooftop",
			kind = "Scheduled",
			boardingSeconds = 8,
			radius = 11,
			height = 8,
			opensAfter = { min = 150, max = 270 },
			announceSeconds = 60,
			openSeconds = 90,
		},
		{
			id = "Cove",
			displayName = "Smuggler's Cove",
			vehicle = "Small boat",
			marker = "Cove",
			kind = "Always",
			boardingSeconds = 18,
			radius = 12,
			height = 8,
		},
		{
			id = "ServiceDock",
			displayName = "Service dock",
			vehicle = "Maintenance boat",
			marker = "ServiceDock",
			kind = "Activated",
			boardingSeconds = 12,
			radius = 11,
			height = 8,
			arrivalSeconds = 30,
		},
	},
	alternativesPerRaid = 2,
	firstRaidHint = "Pier 3 is open. Pool deck or service corridor?",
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
				"SilverTeaspoons",
				"SuiteKeycard",
				"TravelRadio",
				"PearlCufflinks",
				"CrystalDecanter",
				"SilverCandlestick",
				"SignetRing",
				"SatellitePhone",
				"SapphireBrooch",
				"CoralTiara",
			},
			weights = { Rare = 16, Epic = 7 },
		},
		Shops = {
			items = {
				"DesignerSunglasses",
				"DutyFreeCigars",
				"PerfumeCase",
				"VintageCamera",
				"PearlCufflinks",
				"GoldWatch",
				"SapphireBrooch",
			},
		},
		Villas = {
			items = {
				"DutyFreeCigars",
				"SilverTeaspoons",
				"CrystalDecanter",
				"PearlCufflinks",
				"SilverCandlestick",
				"SignetRing",
				"SatellitePhone",
				"SapphireBrooch",
				"CoralTiara",
			},
			weights = { Common = 45, Uncommon = 30, Rare = 17, Epic = 7 },
		},
		Gardens = { -- spa, botanical gardens and cove
			items = { "BathSalts", "SilverTeaspoons", "OrchidExtract", "PerfumeCase", "SignetRing", "SapphireBrooch" },
		},
		Maintenance = { -- service yard and staff quarters
			items = {
				"BrassKeyFob",
				"ToolRoll",
				"DutyFreeCigars",
				"BosunsWhistle",
				"PumpValve",
				"DivingCompass",
				"PearlCufflinks",
				"GeneratorGovernor",
				"BrassSextant",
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
