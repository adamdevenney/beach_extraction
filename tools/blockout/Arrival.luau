--!strict
-- Arrival.luau: hotel forecourt, porte-cochère canopy at reception and the head of the road inland.
-- Entry to the protected service route: beach stair or terrace stair -> forecourt -> reception.

local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Arrival = {}

Arrival.CANOPY_UNDERSIDE, Arrival.CANOPY_TOP = 12, 13
local SLAB = { x0 = -118, x1 = -90, z0 = -44, z1 = -18 }
local FRONT = { x = -118, z = -31, radius = 13 }
local FACE_GAP = 0.05 -- the slab sits inside the rounded front's faces, so the two never flicker where they overlap

-- The lowest point of a part that hangs over the canopy, or nil when it is clear of the footprint.
function Arrival.lowestOverCanopy(part: BasePart): number?
	local half = Flora.extents(part)
	local x, z = part.Position.X, part.Position.Z
	local onSlab = x + half.X > SLAB.x0 and x - half.X < SLAB.x1 and z + half.Z > SLAB.z0 and z - half.Z < SLAB.z1
	local dx, dz = math.max(math.abs(x - FRONT.x) - half.X, 0), math.max(math.abs(z - FRONT.z) - half.Z, 0)
	if onSlab or dx * dx + dz * dz < FRONT.radius * FRONT.radius then
		return part.Position.Y - half.Y
	end
	return nil
end

local function buildBounds(model: Model)
	-- Walls sit just outside the paving, so they run down to the base instead of floating.
	local h, b = 9, Y.SeaFloor
	-- Open to the shopping street (west), the hotel garden (east) and the road inland (south).
	Kit.box(model, "WestWallN", -172, b, -64, -170, h, -50, S.Wall)
	Kit.box(model, "WestWallS", -172, b, -92, -170, h, -87, S.Wall)
	Kit.box(model, "SouthWallW", -170, b, -92, -152, h, -90, S.Wall)
	Kit.box(model, "SouthWallE", -120, b, -92, -88.5, h, -90, S.Wall)
	Kit.box(model, "HotelCornerFoot", -90, b, -90, -88.5, Y.Plaza, -70, S.Wall)
	Kit.wall(model, "HotelCornerWall", "z", -90, -88.5, -90, -70, Y.Plaza, 12, { { -86, -75, 10 } }, S.Wall)
	Build.arch(model, "z", -90, -88.5, -86, -75, 10, 5, S.Wall)
	Kit.box(model, "RoadWallW", -152, b, -112, -150, h, -92, S.Wall)
	Kit.box(model, "RoadWallE", -122, b, -112, -120, h, -92, S.Wall)
end

local function buildCanopy(model: Model)
	local under, top = Arrival.CANOPY_UNDERSIDE, Arrival.CANOPY_TOP
	Kit.box(model, "Slab", SLAB.x0, under + FACE_GAP, SLAB.z0, SLAB.x1, top - FACE_GAP, SLAB.z1, S.Wall)
	Kit.cyl(model, "RoundFront", FRONT.x, under, FRONT.z, FRONT.radius, top, { color = C.Ivory, overlap = true })
	Kit.cyl(model, "ColumnS", -124, Y.Plaza, -38, 0.8, 12, S.Wall)
	Kit.cyl(model, "ColumnN", -124, Y.Plaza, -24, 0.8, 12, S.Wall)
	-- Raised on a plinth: below Y 16 the disc edge hides it from the forecourt at eye height.
	Kit.box(model, "SignPlinth", -120.4, 13, -40, -119.2, 16, -22, S.WallShade)
	Kit.sign(model, "Sign", -120, 16, -42, -119.6, 20, -20, Enum.NormalId.Left, "RECEPTION", C.Petrol, C.Ivory)
end

function Arrival.build(ctx: Kit.Ctx)
	local model = Kit.model(ctx.root, "Forecourt")
	Kit.box(model, "Paving", -170, Y.SeaFloor, -90, -90, Y.Plaza, -12, S.Deck)
	Kit.box(model, "TownRoad", -150, Y.SeaFloor, -126, -122, Y.Plaza, -90, S.Asphalt)
	buildBounds(model)
	buildCanopy(Kit.model(model, "Canopy"))

	-- Drop-off planter and abandoned luggage: cover across the open forecourt.
	Props.roundPlanter(model, "DropOffPlanter", -142, Y.Plaza, -58, 8)
	Props.crate(model, "LuggagePile", -112, -62, -105, -57, Y.Plaza, 3.5, C.Coral)
	Props.crate(model, "LuggageTrolley", -100, -52, -96, -46, Y.Plaza, 4.5, C.Steel)
	Props.crate(model, "GolfCart", -162, -40, -155, -32, Y.Plaza, 4.5, C.White)
	Props.crate(model, "ShuttleVan", -118, -84, -102, -74, Y.Plaza, 8, C.White)
	Props.palm(model, "PalmForecourt", -162, Y.Plaza, -78, 21, 8, 20)

	-- Evacuation barriers narrow the road inland without closing it.
	local barrier = Kit.model(model, "RoadBarrier")
	Kit.box(barrier, "JerseyW", -150, Y.Plaza, -120, -142, 3, -118, S.Concrete)
	Kit.box(barrier, "JerseyE", -131, Y.Plaza, -120, -122, 3, -118, S.Concrete)
end

return Arrival
