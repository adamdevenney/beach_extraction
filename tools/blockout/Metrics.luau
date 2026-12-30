--!strict
-- Metrics.luau: player-scale metrics, levels, palette and reference routes for the resort blockout.
-- Every zone builds from these numbers. Units are studs; +X is east, +Z is north (towards the sea).

local Metrics = {}

-- Movement (src/shared/Configs/Kits.luau: walk speeds 16-18). Routes are timed at the slowest kit.
Metrics.WALK_SPEED = 16
Metrics.CHARACTER_HEIGHT = 5.5 -- R15 default
Metrics.JUMP_HEIGHT = 7.2 -- JumpPower 50: walls above this cannot be mantled
Metrics.STEP_RISE = 1 -- humanoids walk up 1-stud risers without jumping
Metrics.STEP_TREAD = 2

-- Architecture sized for a third-person camera (about 10 studs behind and 2.5 above the head).
Metrics.DOOR_HEIGHT = 9
Metrics.WIDE_OPENING_HEIGHT = 10
Metrics.CORRIDOR_WIDTH = 10
Metrics.GROUND_STOREY = 14
Metrics.UPPER_STOREY = 12
Metrics.WALL = 1.5
Metrics.LOW_COVER = 3.5 -- hides the torso of a standing character
Metrics.FULL_COVER = 8 -- hides a standing character and cannot be jumped onto
Metrics.GUARD_TOP = 14 -- invisible edge guards reach above any jump

-- Levels (top surfaces).
Metrics.Y = {
	SeaFloor = -14,
	Sea = -9,
	Beach = -6,
	Terrace = -3,
	Plaza = 0, -- pool deck, promenade, forecourt, hotel ground floor, courtyard, quay
	Dock = -3,
	Walkway = -4,
	Pier = -5,
	Pool = -3.5,
	Lagoon = -1.5,
}

-- Shared with src/client/Controllers/HudView.luau so the world and HUD read as one palette.
Metrics.Color = {
	Ivory = Color3.fromRGB(230, 219, 197),
	IvoryShade = Color3.fromRGB(209, 195, 169),
	Deck = Color3.fromRGB(200, 182, 150),
	Promenade = Color3.fromRGB(190, 170, 138),
	Sand = Color3.fromRGB(230, 210, 166),
	WetSand = Color3.fromRGB(198, 176, 134),
	Timber = Color3.fromRGB(166, 126, 90),
	Pool = Color3.fromRGB(64, 200, 206),
	PoolTile = Color3.fromRGB(150, 214, 214),
	Sea = Color3.fromRGB(36, 126, 148),
	SeaFloor = Color3.fromRGB(168, 158, 126),
	Coral = Color3.fromRGB(214, 140, 120),
	Petrol = Color3.fromRGB(31, 78, 90),
	Rescue = Color3.fromRGB(255, 90, 31), -- exits only, always with the boat symbol
	Glass = Color3.fromRGB(62, 58, 52),
	Foliage = Color3.fromRGB(86, 116, 54),
	FoliageDark = Color3.fromRGB(58, 84, 42),
	Trunk = Color3.fromRGB(132, 106, 78),
	Rock = Color3.fromRGB(162, 150, 128),
	Concrete = Color3.fromRGB(198, 192, 180),
	Asphalt = Color3.fromRGB(98, 98, 100),
	Steel = Color3.fromRGB(142, 148, 152),
	White = Color3.fromRGB(250, 250, 247),
	Limestone = Color3.fromRGB(198, 178, 144),
	Terracotta = Color3.fromRGB(176, 106, 74),
	Shutter = Color3.fromRGB(112, 78, 54),
	Canvas = Color3.fromRGB(236, 226, 204),
	Bark = Color3.fromRGB(110, 88, 66),
	Leaf = Color3.fromRGB(86, 116, 54),
	LeafDeep = Color3.fromRGB(58, 84, 42),
	LeafPale = Color3.fromRGB(122, 146, 72),
	Bougainvillea = Color3.fromRGB(168, 46, 98),
}

Metrics.BOAT = "⛴" -- same glyph as HudView.BOAT

-- Reference routes, as walking waypoints {x, z}. Validate.luau walks each one and reports length,
-- time at WALK_SPEED, steps that need a jump and blocked headroom. Keep in step with the zones.
Metrics.Routes = {
	Critical = { -- spawn -> coral suitcase
		{ -250, 30 },
		{ -200, 40 },
		{ -160, 45 },
		{ -140, 45 },
		{ -129, 45 },
	},
	Exposed = { -- suitcase -> pool deck south lane -> quay -> Pier 3 (west approach)
		{ -129, 45 },
		{ -129, 38 },
		{ -108, 38 },
		{ -92, 40 },
		{ -62, 20 },
		{ 18, 20 },
		{ 88, 22 },
		{ 118, 30 },
		{ 136, 37 },
		{ 150, 37 },
		{ 196, 37 },
	},
	Service = { -- suitcase -> reception -> service corridor -> courtyard -> dock -> walkway -> Pier 3 (east approach)
		{ -129, 45 },
		{ -130, 0 },
		{ -130, -31 },
		{ -86, -31 },
		{ -70, -40 },
		{ -50, -63 },
		{ 5, -63.5 },
		{ 12, -63 },
		{ 25, -62 },
		{ 26, -47 },
		{ 68, -47 },
		{ 74, -47 },
		{ 90, -52 },
		{ 128, -66 },
		{ 150, -66 },
		{ 186, -52 },
		{ 248, -52 },
		{ 248, 30 },
		{ 248, 37 },
		{ 196, 37 },
	},
	LobbyFlank = { -- reception <-> arcade
		{ -70, -40 },
		{ -70, -16 },
		{ -70, -5 },
	},
	KitchenFlank = { -- service hub -> kitchen -> breakfast hall -> arcade
		{ 18, -44 },
		{ 17, -32 },
		{ 12, -27 },
		{ 0, -27 },
		{ -3, -16 },
		{ -3, -5 },
	},
	CourtyardFlank = { -- courtyard <-> pool bar side of the plaza
		{ 101, -30 },
		{ 101, -12 },
		{ 101, 8 },
		{ 70, 50 },
	},
	PromenadeFlank = { -- terrace -> promenade -> Pier 1 root
		{ -110, 105 },
		{ -94, 103 },
		{ -90, 97 },
		{ -78, 97 },
		{ 30, 108 },
		{ 136, 100 },
	},
	-- Island districts.
	Garden = { -- hotel lobby -> courtyard -> west curved stair -> upper terrace
		{ -51, -62 },
		{ -51, -84 },
		{ -46, -112 },
		{ -58, -140 },
		{ -66, -170 },
		{ -62, -187 },
		{ -60.7, -193.5 },
		{ -57.7, -200.4 },
		{ -53.7, -206.7 },
		{ -48.8, -212.5 },
		{ -43.2, -217.6 },
		{ -43, -228 },
		{ -48, -238 },
		{ -48, -250 },
	},
	HillClimb = { -- forecourt -> shopping street -> west climb -> villas -> ridge -> upper terrace
		{ -166, -72 },
		{ -192, -71 },
		{ -205, -86 },
		{ -222, -86 },
		{ -238, -79 },
		{ -268, -80 },
		{ -279, -88 },
		{ -297, -104 },
		{ -307, -114 },
		{ -311, -126 },
		{ -323, -148 },
		{ -340, -186 },
		{ -334, -222 },
		{ -302, -234 },
		{ -284, -250 },
		{ -280, -266 },
		{ -268, -292 },
		{ -210, -300 },
		{ -160, -320 },
		{ -128, -350 },
		{ -92, -360 },
		{ -48, -367 },
		{ 2, -354 },
		{ 40, -322 },
		{ 52, -288 },
		{ 46, -262 },
	},
	Inland = { -- forecourt -> town road -> Arcade villa -> hill
		{ -136.5, -100 },
		{ -136.5, -120 },
		{ -134, -160 },
		{ -130, -198 },
		{ -152, -222 },
		{ -196, -232 },
		{ -240, -238 },
		{ -282, -262 },
	},
	DockShortcut = { -- service dock -> staff stair -> staff quarters
		{ 156, -70 },
		{ 156, -88 },
		{ 156, -92 },
		{ 122, -91 },
		{ 116, -100 },
	},
	SpaLoop = { -- yard gate -> staff quarters -> spa -> cove -> ridge
		{ 116, -70 },
		{ 116, -100 },
		{ 116, -150 },
		{ 122, -206 },
		{ 150, -224 },
		{ 184, -238 },
		{ 190, -258 },
		{ 187.6, -269 },
		{ 181, -274.5 },
		{ 188, -290 },
		{ 204, -302 },
		{ 222, -324 },
		{ 226, -352 },
		{ 208, -365 },
		{ 182, -351 },
		{ 160, -346 },
		{ 136, -346 },
		{ 116, -356 },
		{ 98, -350 },
		{ 78, -326 },
		{ 47, -306 },
	},
	Tunnel = { -- town road -> west tunnel -> hub -> east tunnel -> staff quarters
		{ -130, -198 },
		{ -128, -226 },
		{ -118, -248 },
		{ -100, -257 },
		{ -24, -257 },
		{ -11, -248 },
		{ 2, -245 },
		{ 66, -245 },
		{ 75, -245 },
		{ 75, -206 },
	},
	Rooftop = { -- hotel service door -> three flights -> helipad
		{ 15.5, -66 },
		{ 22, -80 },
		{ 31, -80 },
		{ 65.3, -80 },
		{ 65.3, -74 },
		{ 28.7, -74 },
		{ 28.7, -80 },
		{ 65.3, -80 },
		{ 65.3, -58 },
	},
}

return Metrics
