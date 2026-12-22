--!strict
-- Service.luau: maintenance courtyard, service dock and the pontoon walkway that reaches Pier 3 from the east.
-- Protected route: hotel service door -> courtyard -> dock stair -> walkway around the yacht's bow -> Pier 3.

local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Service = {}

local FLOOR = Y.SeaFloor
local GUARD_UP = 14 -- guard height above the deck it protects

local function buildCourtyard(model: Model)
	Kit.box(model, "Yard", 70, FLOOR, -80, 140, Y.Plaza, -12, S.Concrete)
	Kit.wall(model, "NorthWall", "x", -13.5, -12, 70, 140, Y.Plaza, 9, { { 96, 106, 9 } }, S.Wall)
	Kit.box(model, "SouthFoundation", 68.5, FLOOR, -81.5, 141.5, Y.Plaza, -80, S.Wall)
	Kit.wall(model, "SouthWall", "x", -81.5, -80, 68.5, 141.5, Y.Plaza, 9, { { 110, 122, 9 } }, S.Wall)
	Kit.box(model, "ServiceGate", 122.5, Y.Plaza, -82.4, 134.5, 8.5, -81.6, S.Petrol) -- slid open: the road to the staff quarters
	Kit.box(model, "WestWall", 68.5, FLOOR, -80, 70, 9, -70, S.Wall)
	-- Waterside: low walls with a stair gap down to the dock; guards where the drop is into the marina.
	Kit.box(model, "LowWallS", 138.5, Y.Plaza, -80, 140, Metrics.LOW_COVER, -74, S.Wall)
	Kit.box(model, "LowWallN", 138.5, Y.Plaza, -58, 140, Metrics.LOW_COVER, -13.5, S.Wall)
	Kit.guard(model, "WaterGuard", 138.5, Metrics.LOW_COVER, -45, 140, GUARD_UP, -13.5)

	-- Yard clutter: big pieces break the gate-to-stair sightline, pallets give low cover.
	local pump = Kit.model(model, "PumpHouse")
	Kit.box(pump, "Body", 80, Y.Plaza, -80, 98, 10, -62, S.WallShade)
	Kit.box(pump, "Roof", 79, 10, -80, 99, 11, -61, S.Wall)
	Props.crate(model, "Dumpster", 100, -80, 106, -76, Y.Plaza, 5, C.Petrol)
	Props.crate(model, "DeliveryVan", 104, -46, 112, -28, Y.Plaza, 7, C.White)
	Props.crate(model, "CrateStack", 114, -40, 120, -34, Y.Plaza, 7, nil)
	Props.crate(model, "PalletsW", 86, -30, 92, -26, Y.Plaza, Metrics.LOW_COVER, nil)
	Props.crate(model, "PalletsE", 122, -24, 128, -20, Y.Plaza, Metrics.LOW_COVER, nil)
	Props.crate(model, "Chillers", 70, -38, 76, -24, Y.Plaza, 5, C.Steel)
	local sign = Kit.model(model, "DockSign")
	Kit.cyl(sign, "Post", 134.5, Y.Plaza, -56, 0.25, 8, S.SteelDecor)
	Kit.sign(sign, "Panel", 134, 5, -60, 134.3, 8, -52, Enum.NormalId.Left, "SERVICE DOCK  ↓", C.Petrol, C.Ivory)
end

local function buildDock(model: Model)
	Kit.box(model, "Wharf", 144, FLOOR, -80, 190, Y.Dock, -45, S.Concrete)
	Kit.steps(model, "CourtyardStair", "x", 1, 140, -74, -58, { -1, -2 }, 2, FLOOR, S.Concrete)
	Kit.box(model, "WharfStripS", 140, FLOOR, -80, 144, Y.Dock, -74, S.Concrete)
	Kit.box(model, "WharfStripN", 140, FLOOR, -58, 144, Y.Dock, -45, S.Concrete)
	Kit.steps(model, "StaffStair", "z", -1, -80, 150, 162, { -2, -1 }, 2, FLOOR, S.Concrete) -- up to the staff quarters
	-- Paved landing: terrain cannot hold a clean edge this close to the drop.
	for i, l in { { 135, -92, 150, -81.5 }, { 141.5, -81.5, 150, -80 }, { 150, -92, 162, -84 }, { 162, -92, 169, -82 } } do
		Kit.box(model, `StaffLanding{i}`, l[1], FLOOR, l[2], l[3], Y.Plaza, l[4], S.Concrete)
	end
	Kit.guard(model, "NorthGuard", 140, Y.Dock, -45, 190, Y.Dock + GUARD_UP, -44.5)
	Kit.guard(model, "EastGuardS", 190, Y.Dock, -80, 190.5, Y.Dock + GUARD_UP, -56)
	Kit.guard(model, "EastGuardN", 190, Y.Dock, -48, 190.5, Y.Dock + GUARD_UP, -45)

	local crane = Kit.model(model, "Davit")
	Kit.box(crane, "Post", 178, Y.Dock, -78, 180, 12, -76, S.Steel)
	Kit.box(crane, "Arm", 179, 11, -77, 186, 12, -70, S.SteelDecor)
	Props.crate(model, "DockCrates", 160, -78, 166, -72, Y.Dock, 4, nil)
	Kit.cyl(model, "FuelTank", 172, Y.Dock, -64, 2.5, Y.Dock + 6, S.Steel)
	for i, z in { -78, -66, -46 } do
		Props.bollard(model, `Bollard{i}`, 188.5, Y.Dock, z)
	end
	local sign = Kit.model(model, "WalkwaySign")
	Kit.cyl(sign, "Post", 187.5, Y.Dock, -60, 0.25, 6, S.SteelDecor)
	Kit.sign(sign, "Panel", 187, 3, -64, 187.3, 6, -56, Enum.NormalId.Left, "PIER 3  →", C.Petrol, C.Ivory)
end

local function buildWalkway(model: Model)
	-- Floating pontoon: deck at -4, underside resting on the water surface.
	local bottom = Y.Sea
	Kit.box(model, "EastRun", 190, bottom, -56, 244, Y.Walkway, -48, S.Timber)
	Kit.box(model, "NorthRun", 244, bottom, -56, 252, Y.Walkway, 32, S.Timber)
	Kit.box(model, "FuelKiosk", 220, Y.Walkway, -56, 228, 3, -54, S.WallShade)
	local top = Y.Walkway + GUARD_UP
	Kit.guard(model, "GuardS", 190, Y.Walkway, -56.5, 252.5, top, -56)
	Kit.guard(model, "GuardN", 190.5, Y.Walkway, -48, 244, top, -47.5)
	Kit.guard(model, "GuardInner", 243.5, Y.Walkway, -47.5, 244, top, 32)
	Kit.guard(model, "GuardOuter", 252, Y.Walkway, -56, 252.5, top, 32)
end

function Service.build(ctx: Kit.Ctx)
	buildCourtyard(Kit.model(ctx.root, "Courtyard"))
	buildDock(Kit.model(ctx.root, "ServiceDock"))
	buildWalkway(Kit.model(ctx.root, "ServiceWalkway"))
end

return Service
