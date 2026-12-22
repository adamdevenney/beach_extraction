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
	Ivory = Color3.fromRGB(244, 239, 227),
	IvoryShade = Color3.fromRGB(226, 218, 200),
	Deck = Color3.fromRGB(226, 214, 190),
	Promenade = Color3.fromRGB(204, 188, 160),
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
	Glass = Color3.fromRGB(58, 80, 88),
	Foliage = Color3.fromRGB(94, 130, 76),
	FoliageDark = Color3.fromRGB(66, 102, 62),
	Trunk = Color3.fromRGB(132, 106, 78),
	Rock = Color3.fromRGB(162, 150, 128),
	Concrete = Color3.fromRGB(198, 192, 180),
	Asphalt = Color3.fromRGB(98, 98, 100),
	Steel = Color3.fromRGB(142, 148, 152),
	White = Color3.fromRGB(250, 250, 247),
}

Metrics.BOAT = "⛴" -- same glyph as HudView.BOAT

-- Reference routes, as walking waypoints {x, z}. Validate.luau walks each one and reports length,
-- time at WALK_SPEED, steps that need a jump and blocked headroom. Keep in step with the zones.
Metrics.Routes = {
	Critical = { -- spawn -> coral suitcase
		{ -250, 30 }, { -200, 40 }, { -160, 45 }, { -140, 45 }, { -129, 45 },
	},
	Exposed = { -- suitcase -> pool deck south lane -> quay -> Pier 3 (west approach)
		{ -129, 45 }, { -129, 38 }, { -108, 38 }, { -92, 40 }, { -62, 20 }, { 18, 20 }, { 88, 22 },
		{ 118, 30 }, { 136, 37 }, { 150, 37 }, { 196, 37 },
	},
	Service = { -- suitcase -> reception -> service corridor -> courtyard -> dock -> walkway -> Pier 3 (east approach)
		{ -129, 45 }, { -130, 0 }, { -130, -31 }, { -86, -31 }, { -70, -40 },
		{ -50, -63 }, { 5, -63.5 }, { 12, -63 }, { 25, -62 }, { 26, -47 }, { 68, -47 },
		{ 74, -47 }, { 90, -52 }, { 128, -66 }, { 150, -66 }, { 186, -52 }, { 248, -52 },
		{ 248, 30 }, { 248, 37 }, { 196, 37 },
	},
	LobbyFlank = { -- reception <-> arcade
		{ -70, -40 }, { -70, -16 }, { -70, -5 },
	},
	KitchenFlank = { -- service hub -> kitchen -> breakfast hall -> arcade
		{ 18, -44 }, { 17, -32 }, { 12, -27 }, { 0, -27 }, { -3, -16 }, { -3, -5 },
	},
	CourtyardFlank = { -- courtyard <-> pool bar side of the plaza
		{ 101, -30 }, { 101, -12 }, { 101, 8 }, { 70, 50 },
	},
	PromenadeFlank = { -- terrace -> promenade -> Pier 1 root
		{ -110, 105 }, { -92, 105 }, { 30, 108 }, { 136, 100 },
	},
}

return Metrics
