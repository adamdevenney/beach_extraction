--!strict
-- Spa.luau: a crescent spa on the south-east cliff, and the sheltered cove and sea grotto below it.

local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Props = require(script.Parent.Props)
local Land = require(script.Parent.Land)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local X, Z, Y = Land.SPA.x, Land.SPA.z, Land.SPA.y
local LOW = Metrics.LOW_COVER

local Spa = {}

-- The crescent opens south over the cove. Angles 20..160 are its landward back.
local function buildCrescent(m: Model)
	local top = Y + 12
	Kit.cyl(m, "Terrace", X, Y - 9, Z, 36, Y, S.Limestone)
	for i, a in { { 8, 38, 4 }, { 50, 84, 4 }, { 96, 130, 4 }, { 142, 172, 4 } } do -- three rear doors between these
		Build.arcWall(m, `Back{i}`, X, Z, 31, 1.6, a[1], a[2], a[3], Y, top, S.Wall)
	end
	Build.arcWall(m, "Lintels", X, Z, 31, 1.5, 8, 172, 16, Y + 9, top, S.Wall)
	Build.arcWall(m, "Roof", X, Z, 24.5, 17, 6, 174, 14, top, top + 1.4, S.Wall)
	Build.arcWall(m, "RoofGarden", X, Z, 26, 9, 14, 166, 12, top + 1.4, top + 2.1, S.Foliage)
	for i = 0, 8 do
		local p = Build.polar(X, Z, 17.5, 10 + i * 20).Position
		Kit.cyl(m, `Column{i}`, p.X, Y, p.Z, 0.9, top, S.Wall)
	end
	for i, deg in { 44, 136 } do -- treatment rooms at each end
		Kit.block(m, `Screen{i}`, Vector3.new(6, 9, 0.8), Build.polar(X, Z, 27, deg + (if i == 1 then -12 else 12)) + Vector3.new(0, Y + 4.5, 0), S.TimberScreen)
		Kit.block(m, `Couch{i}`, Vector3.new(3, 2.6, 7), Build.polar(X, Z, 26, deg + (if i == 1 then -22 else 22)) + Vector3.new(0, Y + 1.3, 0), S.White)
	end
	Kit.block(m, "Reception", Vector3.new(2.4, LOW, 11), Build.polar(X, Z, 24, 74) + Vector3.new(0, Y + LOW / 2, 0), S.Limestone)
end

local function buildTerrace(m: Model)
	-- Raised plunge pool, so nothing has to be cut into the cliff.
	Build.arcWall(m, "PoolRim", X, Z - 8, 11, 1.4, 0, 360, 16, Y, Y + 2, S.Limestone)
	Kit.cyl(m, "PoolWater", X, Y + 0.2, Z - 8, 10.6, Y + 1.5, S.Water)
	for i, a in { { 200, 246, 6 }, { 254, 286, 4 }, { 294, 340, 6 } } do
		Build.arcWall(m, `Parapet{i}`, X, Z, 35, 1.2, a[1], a[2], a[3], Y, Y + LOW, S.Wall)
	end
	for i, a in { { 246, 254 }, { 286, 294 } } do
		Build.arcWall(m, `ParapetLow{i}`, X, Z, 35, 1, a[1], a[2], 1, Y, Y + 1.8, S.Wall)
	end
	for i, p in { { -26, -8, 60 }, { -24, -13, 60 }, { 25, -10, -60 } } do
		Props.lounger(m, `Lounger{i}`, X + p[1], Y, Z + p[2], p[3])
	end
	Props.parasol(m, "ParasolW", X - 21, Y, Z - 15, 4)
	local rng = Random.new(19)
	for _, deg in { 186, 226, 314, 354 } do
		local p = Build.polar(X, Z, 31, deg).Position
		Flora.urn(m, p.X, Y, p.Z, rng)
	end
	for _, deg in { 14, 30, 56, 78, 104, 126, 150, 166 } do
		local edge = Build.polar(X, Z, 33, deg) * CFrame.Angles(0, math.rad(90), 0) + Vector3.new(0, Y + 13.4, 0)
		Flora.creeper(m, edge, rng:NextNumber(4, 8), 8, rng)
	end
end

local function buildCove(ctx: Kit.Ctx, m: Model)
	local v = Land.VOIDS.Grotto
	local x0, y0, z0, x1, y1, z1 = v[1], v[2], v[3], v[4], v[5], v[6]
	Kit.box(m, "GrottoFloor", x0, y0 - 3, z0, x1, y0, z1, S.CaveRock)
	Kit.box(m, "GrottoRoof", x0 - 4, y1, z0 - 1, x1 + 4, y1 + 3.5, z1 + 4, S.CaveRock)
	Kit.box(m, "GrottoBack", x0 - 4, y0 - 3, z1, x1 + 4, y1, z1 + 4, S.CaveRock)
	Kit.box(m, "GrottoWest", x0 - 4, y0 - 3, z0, x0, y1, z1, S.CaveRock)
	Kit.box(m, "GrottoEast", x1, y0 - 3, z0, x1 + 4, y1, z1, S.CaveRock)
	Build.arch(m, "x", z0 - 1, z0 + 2, x0, x1, y1, 7, S.CaveRock)
	Kit.box(m, "Pillar", 147, y0, -328, 151, y1, -324, S.CaveRock)
	-- A dinghy pulled up by the rocks: the cove's only hard cover.
	local boat = Kit.model(m, "Dinghy")
	Kit.block(boat, "Hull", Vector3.new(13, 3, 5.5), CFrame.new(168, -8, -360) * CFrame.Angles(0.12, 0.5, 0), { color = C.Timber, material = Enum.Material.WoodPlanks, overlap = true })
	Kit.block(boat, "Thwart", Vector3.new(2, 0.4, 5), CFrame.new(168, -6.2, -360) * CFrame.Angles(0.12, 0.5, 0), S.TimberDecor)
	Props.crate(m, "Stores", 142, -317, 148, -313, y0, LOW, C.Petrol)
	Build.site(ctx, "Extraction", "CoveBoat", 152, -7, -355)
	Build.site(ctx, "Loot", "Grotto", 156, y0 + 0.2, -318)
end

function Spa.build(ctx: Kit.Ctx)
	local model = Kit.model(ctx.root, "CliffsideSpa")
	buildCrescent(Kit.model(model, "Crescent"))
	buildTerrace(Kit.model(model, "Terrace"))
	buildCove(ctx, Kit.model(ctx.root, "Cove"))
	Build.site(ctx, "Loot", "SpaTreatment", X - 20, Y + 0.2, Z + 8)
	Build.site(ctx, "Spawn", "SpaTerrace", X + 22, Y + 0.2, Z - 18)

	local lookout = Kit.model(ctx.root, "CliffLookout")
	Build.arcWall(lookout, "Parapet", 0, -432, 10, 1.2, 190, 350, 7, 16, 18 + LOW, S.Limestone)
	Kit.cyl(lookout, "Paving", 0, 15, -432, 10.5, 18.2, S.Limestone)
	Build.site(ctx, "Extraction", "CliffEvacuation", 0, 18.4, -427)
end

return Spa
