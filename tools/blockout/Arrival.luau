--!strict
-- Arrival.luau: hotel forecourt, porte-cochère canopy at reception and the closed town road (expansion connection).
-- Entry to the protected service route: beach stair or terrace stair -> forecourt -> reception.

local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Arrival = {}

local function buildBounds(model: Model)
	-- Walls sit just outside the paving, so they run down to the base instead of floating.
	local h, b = 9, Y.SeaFloor
	Kit.box(model, "WestWall", -172, b, -126, -170, h, -50, S.Wall)
	Kit.box(model, "SouthWallW", -170, b, -92, -152, h, -90, S.Wall)
	Kit.box(model, "SouthWallE", -120, b, -92, -88.5, h, -90, S.Wall)
	Kit.box(model, "HotelCornerWall", -90, b, -90, -88.5, h, -70, S.Wall)
	Kit.box(model, "RoadWallW", -152, b, -126, -150, h, -92, S.Wall)
	Kit.box(model, "RoadWallE", -122, b, -126, -120, h, -92, S.Wall)
end

local function buildCanopy(model: Model)
	Kit.box(model, "Slab", -118, 12, -44, -90, 13, -18, S.Wall)
	Kit.cyl(model, "RoundFront", -118, 12, -31, 13, 13, { color = C.Ivory, overlap = true })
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

	-- Town road: closed by evacuation barriers. A future district joins here.
	local barrier = Kit.model(model, "RoadBarrier")
	Kit.box(barrier, "JerseyW", -150, Y.Plaza, -120, -137, 3, -118, S.Concrete)
	Kit.box(barrier, "JerseyE", -135, Y.Plaza, -120, -122, 3, -118, S.Concrete)
	Kit.sign(barrier, "Sign", -143, 3, -119.2, -129, 6, -118.8, Enum.NormalId.Back, "ROAD CLOSED · EVACUATION", C.Petrol, C.Ivory)
	Kit.guard(barrier, "Guard", -150, Y.Plaza, -126, -122, 30, -124)
	Kit.expansion(ctx, "TownRoad", -136, Y.Plaza, -124, "Town district via the coast road (south)")
end

return Arrival
