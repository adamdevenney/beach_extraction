--!strict
-- Land.luau: the island as data: coastline, hills, level sites, paths, sea rocks and tunnel voids.
-- Shape.luau turns this into heights. Every {x, z} is in world studs, and heights are the walking surface.

export type Pad = { x: number, z: number, hx: number, hz: number, deg: number?, round: boolean?, y: number, blend: number, mat: string? }
export type Path = { name: string, width: number, mat: string, points: { { number } } } -- { x, z, height }
export type Site = { x: number, z: number, y: number, deg: number, hx: number, hz: number }
export type Box = { number } -- x0, y0, z0, x1, y1, z1

local Land = {}

Land.SEED = 4210

-- Clockwise from the north-east corner of the promenade. Third value: 0 = beach, 1 = cliff or sea wall.
Land.COAST = {
	{ 140, 128, 1 },
	{ 95, 131, 1 },
	{ 40, 127, 1 },
	{ -20, 132, 1 },
	{ -80, 128, 1 },
	{ -128, 132, 1 },
	{ -156, 142, 0 },
	{ -192, 153, 0 },
	{ -238, 154, 0 },
	{ -286, 141, 0 },
	{ -324, 112, 0 },
	{ -346, 68, 0 },
	{ -351, 22, 0 },
	{ -345, -18, 0.2 },
	{ -354, -50, 1 },
	{ -374, -84, 1 },
	{ -383, -128, 1 },
	{ -371, -172, 1 },
	{ -393, -212, 1 },
	{ -388, -262, 1 },
	{ -358, -302, 1 },
	{ -342, -346, 1 },
	{ -296, -374, 1 },
	{ -262, -410, 1 },
	{ -206, -420, 1 },
	{ -160, -448, 1 },
	{ -104, -442, 1 },
	{ -62, -464, 1 },
	{ -10, -450, 1 },
	{ 28, -420, 1 },
	{ 62, -414, 1 },
	{ 96, -432, 1 },
	{ 110, -404, 0.8 },
	{ 124, -374, 0 },
	{ 152, -358, 0 },
	{ 184, -364, 0 },
	{ 206, -388, 0.8 },
	{ 228, -410, 1 },
	{ 252, -392, 1 },
	{ 254, -350, 1 },
	{ 241, -310, 1 },
	{ 252, -270, 1 },
	{ 237, -232, 1 },
	{ 219, -196, 1 },
	{ 223, -150, 1 },
	{ 206, -112, 1 },
	{ 194, -64, 1 },
	{ 142, -64, 1 },
	{ 134, -60, 1 },
	{ 134, 120, 1 },
}
-- The stretch of COAST that needs a boundary: from the beach club round to the service dock. The rest is walled.
Land.OPEN_COAST = { first = 7, last = 46, from = { -150, 119 }, to = { 190.5, -80 } }

-- Loose control points for the ground between the sites.
Land.HILLS = {
	{ -20, 40, 0 },
	{ -20, -80, 0 },
	{ -140, -60, 0 },
	{ -250, -40, 0 },
	{ 100, -150, 0 },
	{ 150, -120, 0 },
	{ -10, -170, 0 },
	{ -120, -170, 2 },
	{ -70, -130, 3 },
	{ 45, -120, 3 },
	{ -355, -120, 8 },
	{ -362, -220, 22 },
	{ -260, -170, 8 },
	{ -260, -255, 24 },
	{ -150, -268, 34 },
	{ -30, -312, 33 },
	{ 60, -350, 20 },
	{ -300, -330, 28 },
	{ -160, -400, 26 },
	{ 10, -400, 19 },
	{ 110, -290, 22 },
	{ 215, -330, 20 },
	{ 222, -250, 15 },
	{ 200, -180, 4 },
	{ 40, -290, 18 },
}

-- Villas face their pool (local -Z). Villas.luau builds on these.
Land.VILLAS = {
	Arcade = { x = -200, z = -194, y = 12, deg = 180, hx = 27, hz = 21 },
	Tower = { x = -320, z = -274, y = 24, deg = 90, hx = 27, hz = 23 },
	Court = { x = -212, z = -332, y = 28, deg = 0, hx = 27, hz = 22 },
	Roof = { x = -98, z = -392, y = 22, deg = 0, hx = 27, hz = 20 },
} :: { [string]: Site }
Land.VILLA_POOL = { x0 = -8, z0 = -16, x1 = 10, z1 = -6 }

Land.GARDEN = { x = -10, z = -175 }
Land.SPA = { x = 166, z = -290, y = 20 }

-- Applied in order, so a later site overrides an earlier one where they meet.
Land.PADS = {
	{ x = -20, z = 14, hx = 160, hz = 104, y = -0.4, blend = 10, mat = "Path" }, -- hotel, pool deck, quay
	{ x = -130, z = -51, hx = 40, hz = 40, y = -0.4, blend = 10, mat = "Path" }, -- forecourt
	{ x = 0, z = 126, hx = 150, hz = 5, y = -5, blend = 4, mat = "Cliff" }, -- rocks below the sea wall
	{ x = -10, z = 40, hx = 49, hz = 21, y = -8, blend = 5 }, -- under the swimming pools
	{ x = -122, z = 50.5, hx = 26, hz = 66.5, y = -3.6, blend = 5 }, -- beach club terrace, reaching a cell under the hotel paving
	{ x = -246, z = 62, hx = 95, hz = 70, y = -6, blend = 18, mat = "Sand" },
	{ x = -252, z = -40, hx = 80, hz = 13, y = -0.4, blend = 12 }, -- garden above the beach
	{ x = 164, z = -92, hx = 30, hz = 7.5, y = -0.4, blend = 3.5, mat = "Path" }, -- landing between the service dock and staff quarters
	{ x = -240, z = -88, hx = 72, hz = 34, y = -0.4, blend = 14, mat = "Path" }, -- shopping street
	{ x = -136, z = -108, hx = 17, hz = 20, y = -0.4, blend = 6, mat = "Path" }, -- head of the town road
	{ x = -281, z = -129, hx = 14, hz = 11.5, deg = 146, y = -0.4, blend = 6 }, -- swimwear shop
	{ x = -321, z = -113, hx = 13, hz = 12, y = -0.4, blend = 7, mat = "Path" }, -- café square
	{ x = -202, z = -130, hx = 7, hz = 6, y = -0.4, blend = 4, mat = "Path" }, -- alley bins
	{ x = -10, z = -84, hx = 78, hz = 12, y = -0.4, blend = 10, mat = "Path" }, -- hotel garden terrace
	{ x = 129, z = -148, hx = 62, hz = 62, y = -0.4, blend = 12, mat = "Path" }, -- staff quarters
	{ x = 152, z = -84, hx = 14, hz = 6, y = -3.6, blend = 1 }, -- under the staff stair and its landing
	{ x = -6, z = -248, hx = 98, hz = 27, y = 13.6, blend = 12 }, -- upper garden terrace
	{ x = -10, z = -175, hx = 62, hz = 62, round = true, y = -0.4, blend = 5 },
	{ x = -10, z = -175, hx = 50, hz = 50, round = true, y = -0.4, blend = 1, mat = "Path" },
	{ x = 166, z = -290, hx = 37, hz = 37, round = true, y = 19.6, blend = 12 },
	{ x = 0, z = -432, hx = 10, hz = 10, round = true, y = 17.4, blend = 8, mat = "Path" }, -- cliff lookout
} :: { Pad }

for _, v in Land.VILLAS do
	local a = math.rad(v.deg)
	table.insert(Land.PADS, { x = v.x, z = v.z, hx = v.hx + 3, hz = v.hz + 3, deg = v.deg, y = v.y - 0.4, blend = 11 })
	local p = Land.VILLA_POOL
	local lx, lz = (p.x0 + p.x1) / 2, (p.z0 + p.z1) / 2
	table.insert(Land.PADS, {
		x = v.x + lx * math.cos(a) + lz * math.sin(a),
		z = v.z - lx * math.sin(a) + lz * math.cos(a),
		hx = (p.x1 - p.x0) / 2 + 1,
		hz = (p.z1 - p.z0) / 2 + 1,
		deg = v.deg,
		y = v.y - 6,
		blend = 3,
	})
end

Land.PATHS = {
	{
		name = "Street",
		width = 18,
		mat = "Path",
		points = { { -168, -75, -0.4 }, { -215, -80, -0.4 }, { -262, -90, -0.4 }, { -300, -112, -0.4 }, { -322, -146, 1 } },
	},
	{
		name = "WestClimb",
		width = 10,
		mat = "Path",
		points = { { -322, -146, 1 }, { -340, -186, 8 }, { -334, -222, 16 }, { -302, -234, 21 }, { -284, -250, 23.5 }, { -280, -270, 24 } },
	},
	{
		name = "RearAlley",
		width = 9,
		mat = "Path",
		points = { { -136, -130, -0.4 }, { -172, -122, -0.4 }, { -225, -126, -0.4 }, { -272, -142, 0 }, { -318, -150, 1 } },
	},
	{
		name = "TownRoad",
		width = 13,
		mat = "Path",
		points = {
			{ -136, -120, -0.4 },
			{ -134, -160, 0 },
			{ -130, -198, 2 },
			{ -152, -222, 8 },
			{ -196, -232, 12 },
			{ -240, -238, 17 },
			{ -282, -262, 24 },
		},
	},
	{
		name = "HillRoad",
		width = 11,
		mat = "Path",
		points = {
			{ -282, -262, 24 },
			{ -268, -292, 26 },
			{ -210, -300, 28 },
			{ -160, -320, 26 },
			{ -128, -350, 23 },
			{ -92, -360, 22 },
			{ -48, -368, 22 },
			{ 2, -354, 20 },
			{ 40, -322, 17 },
			{ 52, -288, 15 },
			{ 46, -262, 13.6 },
		},
	},
	{
		name = "RidgeWest",
		width = 9,
		mat = "Path",
		points = { { -88, -262, 13.6 }, { -112, -286, 19 }, { -142, -308, 25 }, { -160, -320, 26 } },
	},
	{ name = "RidgeEast", width = 11, mat = "Path", points = { { 70, -256, 13.6 }, { 104, -258, 15.5 }, { 132, -274, 19.6 } } },
	{ name = "GardenWest", width = 12, mat = "Path", points = { { -132, -152, 0 }, { -98, -160, -0.4 }, { -56, -170, -0.4 } } },
	{ name = "GardenNorthWest", width = 11, mat = "Path", points = { { -51, -84, -0.4 }, { -46, -112, -0.4 }, { -32, -134, -0.4 } } },
	{ name = "GardenNorthEast", width = 10, mat = "Path", points = { { 16, -84, -0.4 }, { 26, -110, -0.4 }, { 14, -136, -0.4 } } },
	{ name = "GardenEast", width = 11, mat = "Path", points = { { 34, -168, -0.4 }, { 64, -150, -0.4 }, { 112, -147, -0.4 } } },
	{
		name = "StaffRoad",
		width = 13,
		mat = "Path",
		points = { { 116, -80, -0.4 }, { 116, -150, -0.4 }, { 122, -206, -0.4 }, { 150, -224, 4 }, { 184, -238, 13 }, { 191, -262, 19.6 } },
	},
	{
		name = "TunnelWest",
		width = 11,
		mat = "Path",
		points = { { -103, -257, -0.6 }, { -118, -248, -0.4 }, { -128, -226, 0 }, { -130, -198, 2 } },
	},
	{
		name = "CoveEast",
		width = 8,
		mat = "Path",
		points = { { 200, -300, 19.6 }, { 222, -324, 14 }, { 226, -352, 6 }, { 208, -366, 0 }, { 182, -350, -5 } },
	},
	{
		name = "CoveWest",
		width = 8,
		mat = "Path",
		points = { { 46, -306, 16.5 }, { 78, -326, 12 }, { 96, -349, 1 }, { 110, -354, -3.5 }, { 118, -355, -5 }, { 136, -346, -5 } },
	},
	{
		name = "Lookout",
		width = 8,
		mat = "Path",
		points = { { -60, -368, 22 }, { -48, -404, 21 }, { 0, -430, 17.4 }, { 24, -396, 18.5 }, { 14, -350, 19.5 } },
	},
	{ name = "BeachEast", width = 10, mat = "Path", points = { { -226, -76, -0.4 }, { -226, -34, -0.4 }, { -230, -6, -6 } } },
	{ name = "BeachWest", width = 10, mat = "Path", points = { { -306, -112, -0.4 }, { -322, -62, -0.4 }, { -316, -12, -6 } } },
} :: { Path }

-- The rock arm that shelters the marina, and loose sea rocks: { x, z, radius, top }.
Land.BREAKWATER = { { 196, -92 }, { 262, -84 }, { 304, -44 }, { 314, 30 }, { 308, 100 }, { 304, 138 } }
Land.ROCKS = {
	{ -372, 40, 9, -3 },
	{ -366, 88, 7, -5 },
	{ -338, 142, 10, -4 },
	{ -402, -20, 12, 2 },
	{ -412, -160, 10, 3 },
	{ -410, -300, 14, 6 },
	{ -318, -420, 12, 4 },
	{ -196, -462, 9, 1 },
	{ -40, -492, 13, 5 },
	{ 50, -452, 10, 2 },
	{ 158, -436, 8, -4 },
	{ 270, -430, 12, 6 },
	{ 284, -330, 9, 1 },
	{ 272, -200, 11, 4 },
	{ 250, -140, 8, 0 },
	{ -170, 176, 8, -6 },
	{ -60, 158, 9, -5 },
	{ 70, 160, 10, -4 },
	{ 122, 150, 8, -5 },
}

-- Interior of each covered route. Tunnels.luau and Spa.luau build the shells.
Land.VOIDS = {
	WestTunnel = { -104, 0, -262, -20, 10, -252 },
	Hub = { -20, 0, -262, 4, 10, -238 },
	EastTunnel = { 4, 0, -250, 80, 10, -240 },
	EastRamp = { 70, 0, -240, 80, 10, -212 },
	Grotto = { 138, -5, -338, 162, 6, -312 },
} :: { [string]: Box }

return Land
