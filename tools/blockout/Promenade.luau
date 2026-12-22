--!strict
-- Promenade.luau: the shopping street west of the forecourt: seven shopfronts, a café square and a rear alley.
-- Shops are drawn with their front on -Z, then turned to face the street.

local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local DOOR = Metrics.DOOR_HEIGHT
local LOW = Metrics.LOW_COVER

local Promenade = {}

type Shop = {
	name: string, x: number, z: number, deg: number, w: number, d: number, h: number,
	bays: number, -- arched openings on the street
	upper: number?, -- width of a set-back upper storey
	tile: boolean?, awning: Color3?, back: number, -- rear door position
}

local SHOPS: { Shop } = {
	{ name = "Gallery", x = -194, z = -56, deg = -5, w = 30, d = 19, h = 12, bays = 3, upper = 16, awning = C.Canvas, back = 8 },
	{ name = "Perfumery", x = -252, z = -62, deg = -9, w = 24, d = 18, h = 11, bays = 2, tile = true, awning = C.Coral, back = -6 },
	{ name = "Tailor", x = -282, z = -73, deg = -24, w = 22, d = 17, h = 14, bays = 2, awning = C.Canvas, back = 5 },
	{ name = "Bookshop", x = -189, z = -101, deg = 176, w = 25, d = 18, h = 11, bays = 2, awning = C.Coral, back = 7 },
	{ name = "Jeweller", x = -219, z = -105, deg = 171, w = 24, d = 19, h = 13, bays = 1, upper = 14, back = -7 },
	{ name = "Bakery", x = -249, z = -113, deg = 167, w = 25, d = 18, h = 10, bays = 3, tile = true, awning = C.Canvas, back = 0 },
	{ name = "Swimwear", x = -281, z = -129, deg = 146, w = 22, d = 17, h = 12, bays = 2, awning = C.Coral, back = 4 },
}

local function buildShop(parent: Instance, s: Shop, rng: Random)
	local m = Kit.model(parent, s.name)
	local x0, x1, z0, z1 = -s.w / 2, s.w / 2, -s.d / 2, s.d / 2
	local front, bay = {}, s.w / s.bays
	local wide = math.min(bay - 2.5, 9)
	for i = 1, s.bays do
		local mid = x0 + bay * (i - 0.5)
		table.insert(front, { mid - wide / 2, mid + wide / 2, 9.5 })
	end
	Build.room(m, "Shop", {
		x0 = x0, z0 = z0, x1 = x1, z1 = z1, y = 0.2, h = s.h, south = front,
		north = { { s.back - 2.5, s.back + 2.5, DOOR } }, roof = if s.tile then "tile" else "flat", wall = if s.upper then S.Wall else S.WallShade,
	})
	if s.upper then
		local u = s.upper / 2
		Build.room(m, "Upper", { x0 = -u, z0 = z0 + 4, x1 = u, z1 = z1, y = s.h + 1.4, h = 9, depth = 0.2, south = { { -4, 4, 8 } }, roof = "tile" })
		Kit.box(m, "UpperRail", x0, s.h + 1.4, z0 - 0.6, x1, s.h + 1.4 + LOW, z0 + 0.4, S.Wall)
	end
	if s.awning then
		local cf = CFrame.new(0, 9.4, z0 - 2) * CFrame.Angles(math.rad(-22), 0, 0)
		Kit.block(m, "Awning", Vector3.new(s.w - 3, 0.3, 4.6), cf, { color = s.awning, material = Enum.Material.Fabric, collide = false, query = false, overlap = true })
	end
	-- Counter and shelving: cover inside, offset so the front and rear doors do not line up.
	local side = if s.back > 0 then -1 else 1
	Kit.box(m, "Counter", side * 4 - 4, 0.2, 1, side * 4 + 4, LOW + 0.2, 3.2, S.Timber)
	Kit.box(m, "Shelves", s.back - 4, 0.2, -3.6, s.back + 3, 7, -2.2, S.Timber)
	Flora.vines(m, x0 + 1, x1 - 1, z0 - 0.8, -1, s.h + (if s.upper then 4 else 1.2), 5, rng)
	Build.place(m, s.x, 0, s.z, s.deg)
end

local function buildStreet(model: Model, rng: Random)
	-- Planters and café furniture stagger down the street so no view runs its full length.
	for i, p in { { -182, -79, 9, 5 }, { -211, -76, 5, 8 }, { -240, -88, 10, 5 }, { -268, -88, 5, 8 }, { -296, -114, 8, 6 } } do
		local x, z, w, d = p[1], p[2], p[3], p[4]
		Props.planter(model, `Planter{i}`, x - w / 2, z - d / 2, x + w / 2, z + d / 2, -0.4)
		if i % 2 == 0 then
			Flora.palm(model, Vector3.new(x, 3, z), rng)
		else
			Flora.tropical(model, Vector3.new(x, 4, z), rng)
		end
	end
	-- Café square at the bend, under a pergola.
	Build.pergola(model, "CafePergola", -330, -122, -312, -104, -0.4, 10)
	Kit.box(model, "CafeBar", -331, -2, -121, -328, LOW, -106, S.Limestone)
	for i, p in { { -323, -117 }, { -316, -110 }, { -322, -108 }, { -234, -72 }, { -262, -101 } } do
		Props.table(model, `CafeTable{i}`, p[1], -0.4, p[2])
	end
	for i, p in { { -175, -88 }, { -229, -66 }, { -236, -97 }, { -300, -92 }, { -308, -128 } } do
		Flora.urn(model, p[1], -0.4, p[2], rng)
	end
	-- Rear alley clutter.
	Props.crate(model, "AlleyBins", -206, -133, -199, -129, -0.4, 5, C.Petrol)
	Props.crate(model, "AlleyCrates", -238, -124, -233, -120, -0.4, LOW, nil)
	Props.crate(model, "AlleyCart", -264, -147, -258, -143, -0.4, 4.5, C.White)
	-- Low wall and steps of planting between the garden walk and the beach.
	for i, x in { { -308, -290 }, { -278, -252 }, { -246, -236 }, { -216, -190 } } do
		Kit.box(model, `GardenWall{i}`, x[1], -4, -29, x[2], 3, -27.6, S.Limestone)
	end
end

function Promenade.build(ctx: Kit.Ctx)
	local model = Kit.model(ctx.root, "ShoppingPromenade")
	local rng = Random.new(88)
	for _, shop in SHOPS do
		buildShop(model, shop, rng)
	end
	buildStreet(Kit.model(model, "Street"), rng)
	Build.site(ctx, "Loot", "Jeweller", -219, 0.4, -108)
	Build.site(ctx, "Loot", "Tailor", -282, 0.4, -72)
	Build.site(ctx, "Loot", "CafeSquare", -325, -0.2, -113)
	Build.site(ctx, "Spawn", "StreetWest", -324, 1, -152)
end

return Promenade
