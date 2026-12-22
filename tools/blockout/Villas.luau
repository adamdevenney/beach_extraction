--!strict
-- Villas.luau: four hillside villas, each with its own plan. Drawn facing -Z around the origin, then placed on their site.

local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Props = require(script.Parent.Props)
local Land = require(script.Parent.Land)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local P = Land.VILLA_POOL
local DOOR = Metrics.DOOR_HEIGHT
local LOW = Metrics.LOW_COVER
local FOOT = -9 -- foundations reach below the sloping ground

local Villas = {}

-- Paved terrace around a sunken pool, with a parapet on the view side.
local function terrace(m: Model, site: Land.Site)
	local x, z = site.hx, site.hz
	Kit.box(m, "PavingN", -x, FOOT, P.z1, x, 0, z, S.Limestone)
	Kit.box(m, "PavingS", -x, FOOT, -z, x, 0, P.z0, S.Limestone)
	Kit.box(m, "PavingW", -x, FOOT, P.z0, P.x0, 0, P.z1, S.Limestone)
	Kit.box(m, "PavingE", P.x1, FOOT, P.z0, x, 0, P.z1, S.Limestone)
	Kit.box(m, "PoolFloor", P.x0, FOOT, P.z0, P.x1, -3, P.z1, S.PoolTile)
	Kit.box(m, "PoolWater", P.x0, -0.9, P.z0, P.x1, -0.6, P.z1, S.Water)
	Kit.box(m, "ParapetW", -x, 0, -z, -6, LOW, -z + 1, S.Wall)
	Kit.box(m, "ParapetE", 6, 0, -z, x, LOW, -z + 1, S.Wall)
	Kit.box(m, "ParapetMid", -6, 0, -z, 6, 1.8, -z + 1, S.Wall)
	Props.lounger(m, "LoungerA", P.x0 - 5, 0, -11, 90)
	Props.lounger(m, "LoungerB", P.x0 - 5, 0, -7.5, 90)
	Props.parasol(m, "Parasol", P.x0 - 9, 0, -9, 3.6)
end

local BUILDERS: { [string]: (Model, Random) -> () } = {}

-- Three arches onto the pool, and a lower tiled bedroom wing.
function BUILDERS.Arcade(m, rng)
	Build.room(m, "Salon", { x0 = -20, z0 = 0, x1 = 8, z1 = 18, y = 0.3, h = 13, depth = 4, south = { { -18, -10, 10 }, { -9, -1, 10 }, { 0, 7, 10 } }, north = { { -8, -3, DOOR } }, east = { { 8, 13, DOOR } } })
	Build.room(m, "Bedroom", { x0 = 8, z0 = 4, x1 = 25, z1 = 18, y = 0.3, h = 9.5, depth = 4, south = { { 12, 21, 8.5 } }, west = { { 8, 13, DOOR } }, roof = "tile" })
	Build.pergola(m, "Pergola", 13, -16, 24, -2, 0, 9)
	Kit.box(m, "Island", -14, 0.3, 11, -5, LOW, 13.5, S.Limestone)
	Kit.box(m, "Bed", 15, 0.3, 11, 22, 2.6, 16.5, S.Canvas)
	Kit.box(m, "Chimney", -17, 14, 12, -14, 19, 15, S.Wall)
	Flora.vines(m, -19, 7, 0, -1, 14, 7, rng)
end

-- Two storeys beside a round tower. An outside stair at the back reaches the upper room.
function BUILDERS.Tower(m, rng)
	Build.room(m, "Lower", { x0 = -20, z0 = 0, x1 = 6, z1 = 16, y = 0.3, h = 11, depth = 4, south = { { -17, -8, 10 }, { -5, 3, 10 } }, north = { { 0, 5, DOOR } }, west = { { 5, 10, DOOR } } })
	Build.room(m, "Upper", { x0 = -20, z0 = 4, x1 = -2, z1 = 16, y = 12.5, h = 10, depth = 0.4, south = { { -16, -7, 9 } }, north = { { -19, -14, DOOR } }, roof = "tile" })
	Build.ramp(m, "BackStair", Vector3.new(6, 0, 18.5), Vector3.new(-13, 12.5, 18.5), 4, 3, S.Limestone)
	Kit.box(m, "StairLanding", -20, 11.5, 16, -13, 12.5, 20.5, S.Limestone)
	Kit.box(m, "BalconyRail", -20.8, 12.5, -0.8, 6, 15.5, 0, S.Wall)
	Kit.cyl(m, "TowerDrum", 14, FOOT, 9, 7.5, 27, S.Wall)
	Kit.cyl(m, "TowerBand", 14, 20, 9, 7.9, 21, S.Limestone)
	Kit.cyl(m, "TowerRoof", 14, 27, 9, 8.2, 28.2, S.Terracotta)
	Kit.box(m, "Counter", -14, 0.3, 9, -4, LOW, 11.5, S.Limestone)
	Kit.box(m, "Daybed", -18, 12.5, 7, -13, 14.6, 12, S.Coral)
	Flora.vines(m, -20, 6, -0.8, -1, 13, 6, rng)
end

-- Three wings wrapped around the pool court.
function BUILDERS.Court(m, rng)
	Build.room(m, "Hall", { x0 = -12, z0 = 5, x1 = 13, z1 = 18, y = 0.3, h = 14, depth = 4, south = { { -8, 0, 10 }, { 2, 10, 10 } }, north = { { -3, 4, 10 } }, west = { { 9, 14, DOOR } }, east = { { 9, 14, DOOR } } })
	Build.room(m, "WestWing", { x0 = -26, z0 = -18, x1 = -12, z1 = 18, y = 0.3, h = 9.5, depth = 4, east = { { -10, -2, 8.5 }, { 9, 14, DOOR } }, south = { { -21, -17, DOOR } }, roof = "tile" })
	Build.room(m, "EastWing", { x0 = 13, z0 = -3, x1 = 26, z1 = 18, y = 0.3, h = 9.5, depth = 4, west = { { 9, 14, DOOR } }, south = { { 16, 23, 8.5 } } })
	Kit.box(m, "DiningTable", -5, 0.3, 11, 6, 3, 14, S.Timber)
	Kit.box(m, "Wardrobe", -24.7, 0.3, 2, -21.7, 8, 8, S.Timber)
	Kit.box(m, "WestBed", -24, 0.3, -9, -18, 2.6, -3, S.Canvas)
	Kit.box(m, "Bath", 17, 0.3, 11, 23, 2.8, 15, S.White)
	Flora.vines(m, -11, 12, 5, -1, 14.5, 7, rng)
end

-- Long and low, with a roof terrace reached from beside the pool.
function BUILDERS.Roof(m, rng)
	Build.room(m, "Gallery", { x0 = -25, z0 = 1, x1 = 18, z1 = 16, y = 0.3, h = 11, depth = 4, south = { { -22, -13, 10 }, { -10, -1, 10 }, { 3, 12, 10 } }, north = { { -5, 2, 10 } }, west = { { 6, 11, DOOR } } })
	Kit.wall(m, "Divider", "z", 0, 1.2, 2.2, 14.8, 0.3, 11.3, { { 9, 14, DOOR } }, S.WallShade)
	Build.ramp(m, "RoofStair", Vector3.new(22.5, 0, -14), Vector3.new(22.5, 12.5, 8), 5, 3, S.Limestone)
	Kit.box(m, "RoofLanding", 18, 11.5, 8, 25, 12.5, 15, S.Limestone)
	Kit.box(m, "RoofParapet", -25, 12.5, 0.4, 18, 12.5 + LOW, 1.4, S.Wall)
	Build.pergola(m, "RoofPergola", -20, 5, -4, 14, 12.5, 8)
	Kit.box(m, "RoofBar", 4, 12.5, 11, 12, 12.5 + LOW, 13, S.Timber)
	Kit.box(m, "Bench", -20, 0.3, 11, -12, LOW, 14, S.Coral)
	Flora.vines(m, -25, 18, 0.2, -1, 12.5, 6, rng)
end

function Villas.build(ctx: Kit.Ctx)
	local parent = Kit.model(ctx.root, "HillsideVillas")
	local names = {}
	for name in Land.VILLAS do
		table.insert(names, name)
	end
	table.sort(names)
	for i, name in names do
		local site = Land.VILLAS[name]
		local model = Kit.model(parent, `{name}Villa`)
		local rng = Random.new(500 + i)
		terrace(model, site)
		BUILDERS[name](model, rng)
		Flora.urn(model, -site.hx + 2.5, 0, -site.hz + 3.5, rng)
		Flora.urn(model, site.hx - 2.5, 0, -site.hz + 3.5, rng)
		Build.place(model, site.x, site.y, site.z, site.deg)
		local at = CFrame.new(site.x, site.y, site.z) * CFrame.Angles(0, math.rad(site.deg), 0)
		local inside = at * Vector3.new(-4, 0.5, 8)
		Build.site(ctx, "Loot", `Villa{name}`, inside.X, inside.Y, inside.Z)
	end
	Build.site(ctx, "Spawn", "VillaTowerDrive", -286, 24, -262)
	Build.site(ctx, "Spawn", "VillaRoofDrive", -112, 22, -366)
end

return Villas
