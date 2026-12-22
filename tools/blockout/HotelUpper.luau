--!strict
-- HotelUpper.luau: the hotel's upper storeys: stacked curved balconies, planting, and a reachable east roof.
-- Only the roof of the east wing is traversal space. RooftopStair on the garden side is its one way up.

local Arrival = require(script.Parent.Arrival)
local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color

local HotelUpper = {}

local BASE = Metrics.GROUND_STOREY + 1 -- top of the level-2 slab
local STOREY = Metrics.UPPER_STOREY
local PARAPET = 4

type Block = { name: string, x0: number, x1: number, z0: number, z1: number, floors: number }

-- Three blocks step down from west to east: the tall west tower is the landmark seen from spawn.
local BLOCKS: { Block } = {
	{ name = "WestTower", x0 = -114, x1 = -28, z0 = -62, z1 = -8, floors = 4 },
	{ name = "CentralWing", x0 = -52, x1 = 52, z0 = -58, z1 = -14, floors = 3 },
	{ name = "EastWing", x0 = 20, x1 = 92, z0 = -66, z1 = -16, floors = 2 },
}
local GLASS: Kit.Style = { color = C.Glass, overlap = true }

local function buildBlock(parent: Model, b: Block, rng: Random): number
	local model = Kit.model(parent, b.name)
	local r = (b.z1 - b.z0) / 2
	for f = 1, b.floors do
		local y = BASE + (f - 1) * STOREY
		-- Each storey steps back slightly, so the balconies terrace towards the roof.
		local inset = (f - 1) * 1.5
		Kit.pill(model, `Balcony{f}`, b.x0 + inset, b.x1 - inset, b.z0 + inset, b.z1 - inset, y, y + PARAPET, S.Wall)
		local back = inset + 4
		Kit.pill(model, `Rooms{f}`, b.x0 + back, b.x1 - back, b.z0 + back, b.z1 - back, y + PARAPET, y + STOREY, GLASS)
		for side, z in { b.z0 + back, b.z1 - back } do
			local x = b.x0 + r + rng:NextNumber(0, 5)
			while x < b.x1 - r - 4 do
				if rng:NextNumber() < 0.75 then
					local w = rng:NextNumber(2.5, 4.5)
					Kit.box(model, `Shutter{f}_{side}`, x, y + PARAPET, z - 0.4, x + w, y + STOREY, z + 0.4, S.Shutter)
				end
				x += rng:NextNumber(7, 11)
			end
		end
		Flora.balcony(model, b.x0 + inset + r, b.x1 - inset - r, b.z0 + inset, -1, y + PARAPET, rng)
		Flora.balcony(model, b.x0 + inset + r, b.x1 - inset - r, b.z1 - inset, 1, y + PARAPET, rng)
	end
	-- Shutters and planting carry on round the outer ends.
	local ends = if b.name == "WestTower" then { b.x0, 1, 108, 252 } elseif b.name == "EastWing" then { b.x1, -1, -72, 72 } else nil
	for f = 1, if ends then b.floors else 0 do
		local e, inset, y = ends :: { number }, (f - 1) * 1.5, BASE + (f - 1) * STOREY + PARAPET
		local radius = r - inset
		local cx, cz = e[1] + e[2] * r, (b.z0 + b.z1) / 2
		for deg = e[3], e[4], 16 do
			Kit.block(model, `EndShutter{f}`, Vector3.new(0.8, STOREY - PARAPET, rng:NextNumber(2.5, 4.5)), Build.polar(cx, cz, radius - 4, deg + rng:NextNumber(-4, 4)) + Vector3.new(0, y + 4, 0), S.Shutter)
			if rng:NextNumber() < 0.7 then
				local edge = Build.polar(cx, cz, radius, deg) * CFrame.Angles(0, math.rad(90), 0) + Vector3.new(0, y, 0)
				Flora.creeper(model, edge, rng:NextNumber(3, 6), 9, rng)
			end
		end
	end
	local top, inset = BASE + b.floors * STOREY, b.floors * 1.5
	Kit.pill(model, "RoofSlab", b.x0 + inset, b.x1 - inset, b.z0 + inset, b.z1 - inset, top, top + 1.5, S.Wall)
	return top + 1.5
end

local function buildEastRoof(ctx: Kit.Ctx, model: Model, y: number)
	-- Tall plant screens stop the roof overlooking the marina and pool deck.
	Kit.box(model, "ScreenNorth", 46, y, -22, 70, y + Metrics.FULL_COVER, -20.8, S.WallShade)
	Build.arcWall(model, "ScreenEast", 67, -41, 20.5, 1, -62, 62, 7, y, y + Metrics.FULL_COVER, S.WallShade)
	Kit.box(model, "ParapetSouth", 45, y, -62.6, 60.5, y + Metrics.LOW_COVER, -61.6, S.Wall)
	Kit.cyl(model, "Pad", 66, y, -42, 11, y + 0.2, S.Concrete)
	Kit.cyl(model, "PadRing", 66, y + 0.2, -42, 7, y + 0.26, { color = C.Ivory, collide = false, query = false, overlap = true })
	Kit.box(model, "Condenser", 54, y, -33, 58, y + 5, -27, S.Steel)
	Kit.box(model, "PlanterRoof", 48, y, -56, 53, y + Metrics.LOW_COVER, -48, S.Hedge)
	Build.site(ctx, "Extraction", "HotelRooftopHelipad", 66, y, -42)
end

-- Three flights against the garden front, clear of the service door at x 11..20.
local function buildRoofStair(hotel: Instance, roofY: number)
	local model = Kit.model(hotel, "RooftopStair")
	local west, east, inner, outer = 32, 62, -74, -80
	local rise = roofY / 3
	local s = S.Limestone
	Build.ramp(model, "Flight1", Vector3.new(west, 0, outer), Vector3.new(east, rise, outer), 5, 3, s)
	Build.ramp(model, "Flight2", Vector3.new(east, rise, inner), Vector3.new(west, rise * 2, inner), 5, 3, s)
	Build.ramp(model, "Flight3", Vector3.new(west, rise * 2, outer), Vector3.new(east, roofY, outer), 5, 3, s)
	for i, l in { { east, rise }, { west - 6, rise * 2 }, { east, roofY } } do
		local x, y = l[1], l[2]
		Kit.box(model, `Landing{i}`, x, y - 1, -82.5, x + 6, y, -71.5, s)
		local edge = if x < east then x else x + 5.5
		Kit.box(model, `LandingRail{i}`, edge, y, -82.5, edge + 0.5, y + 3, -71.5, s)
		Kit.box(model, `LandingRailS{i}`, x, y, -82.5, x + 6, y + 3, -82, s)
	end
	Kit.cyl(model, "PostE", east + 6.9, 0, -77, 0.8, roofY - 1, S.Wall)
	Kit.cyl(model, "PostW", west - 6.9, 0, -77, 0.8, rise * 2 - 1, S.Wall)
	Kit.box(model, "RoofBridge", east, roofY - 1, -71.5, east + 6, roofY, -59, s)
end

function HotelUpper.build(ctx: Kit.Ctx)
	local hotel = ctx.root:FindFirstChild("Hotel") or ctx.root
	local upper = Kit.model(hotel, "Upper")
	local rng = Random.new(1961)
	local tops = {}
	for _, b in BLOCKS do
		tops[b.name] = buildBlock(upper, b, rng)
	end
	local roof = Kit.model(upper, "Roofscape")
	local west, central = tops.WestTower, tops.CentralWing
	Build.pergola(roof, "PergolaWest", -84, -46, -62, -30, west, 8)
	Kit.box(roof, "ChimneyW", -58, west, -44, -54, west + 9, -40, S.Wall)
	Kit.cyl(roof, "StairDrum", -46, west, -34, 5, west + 10, S.Wall)
	Build.pergola(roof, "PergolaCentral", -8, -46, 10, -32, central, 7)
	Kit.box(roof, "ChimneyC", 14, central, -30, 18, central + 8, -26, S.Wall)
	buildEastRoof(ctx, Kit.model(upper, "EastRoof"), tops.EastWing)
	buildRoofStair(hotel, tops.EastWing)
	Flora.restOn(upper, Arrival.CANOPY_TOP, Arrival.lowestOverCanopy)
	local level2 = hotel:FindFirstChild("Level2Slab", true) -- the arcade roof and the ground floor's ceiling
	if level2 and level2:IsA("BasePart") then
		Flora.restOn(upper, level2.Position.Y + level2.Size.Y / 2, function(part)
			return Flora.lowestOver(part, level2)
		end)
	end
end

return HotelUpper
