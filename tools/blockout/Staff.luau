--!strict
-- Staff.luau: staff quarters south of the maintenance yard: laundry, prep kitchen, dormitory, deliveries, shuttle stop.
-- Plainer than the guest side: terracotta roofs, concrete, washing lines. Joins the marina, tunnels, garden and spa road.

local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local DOOR = Metrics.DOOR_HEIGHT
local LOW = Metrics.LOW_COVER

local Staff = {}

local function buildLaundry(m: Model)
	Build.room(m, "Laundry", { x0 = 76, z0 = -128, x1 = 106, z1 = -100, y = 0, h = 12, roof = "tile", wall = S.WallShade, floor = S.Concrete,
		east = { { -120, -111, 10 } }, west = { { -108, -103, DOOR } }, south = { { 80, 85, DOOR } } })
	for i = 0, 3 do
		Kit.box(m, `Washer{i}`, 88 + i * 4, 0, -104.6, 91 + i * 4, 4.5, -101.3, S.White)
	end
	Kit.box(m, "FoldingTable", 82, 0, -116, 92, LOW, -112, S.Steel)
	Kit.box(m, "LinenStack", 95, 0, -126.5, 101, 7, -122, S.White)
end

local function buildKitchen(m: Model)
	Build.room(m, "PrepKitchen", { x0 = 128, z0 = -116, x1 = 160, z1 = -94, y = 0, h = 11, wall = S.Wall, floor = S.Concrete,
		west = { { -110, -101, 9.5 } }, south = { { 148, 153, DOOR } }, north = { { 152, 157, DOOR } } })
	Kit.box(m, "PrepIsland", 137, 0, -107, 149, LOW, -103, S.Steel)
	Kit.box(m, "ColdStore", 129.3, 0, -100, 135, 8, -95.3, S.Steel)
	Kit.box(m, "Flue", 154, 12.2, -112, 157, 19, -109, S.Steel)
end

local function buildDormitory(m: Model)
	Build.room(m, "Dormitory", { x0 = 84, z0 = -200, x1 = 106, z1 = -162, y = 0, h = 10.5, wall = S.WallShade, floor = S.Concrete,
		east = { { -186, -181, DOOR } }, north = { { 92, 97, DOOR } }, west = { { -196, -191, DOOR } } })
	Kit.wall(m, "Partition", "x", -180, -179, 85.2, 104.8, 0, 10.5, { { 98, 103, DOOR } }, S.Wall)
	Build.room(m, "UpperRooms", { x0 = 84, z0 = -200, x1 = 100, z1 = -168, y = 11.7, h = 9.5, depth = 0.1, wall = S.Wall, roof = "tile",
		east = { { -192, -187, DOOR }, { -178, -173, DOOR } } })
	-- Gallery along the east side, reached by an outside stair.
	Build.ramp(m, "GalleryStair", Vector3.new(109, 0, -163), Vector3.new(109, 11.7, -184), 4, 3, S.Concrete)
	Kit.box(m, "GalleryLanding", 106.8, 10.7, -194, 111, 11.7, -184, S.Concrete)
	Kit.box(m, "GalleryRail", 110.5, 11.7, -194, 111, 14.7, -184, S.Timber)
	for i, p in { { 98.6, -196.5 }, { 98.6, -190.5 }, { 85.4, -174 }, { 85.4, -168 } } do
		Kit.box(m, `Bunk{i}`, p[1], 0, p[2] - 1.8, p[1] + 6, 5, p[2] + 1.8, S.Timber)
	end
end

local function buildYard(m: Model)
	Kit.box(m, "LoadingPlatform", 160, -2, -146, 178, LOW, -124, S.Concrete)
	Build.ramp(m, "LoadingRamp", Vector3.new(169, 0, -157), Vector3.new(169, LOW, -146), 6, nil, S.Concrete)
	Props.crate(m, "DeliveryTruck", 134, -146, 143, -126, 0, 9, C.White)
	Props.crate(m, "Produce", 164, -134, 170, -128, LOW, LOW, nil)
	Props.crate(m, "Pallets", 148, -152, 154, -148, 0, LOW, nil)
	Props.crate(m, "Skip", 176, -168, 184, -162, 0, 5, C.Petrol)
	Kit.box(m, "YardWallN", 126, -2, -122, 144, 7, -120.8, S.WallShade)
	Kit.box(m, "YardWallS", 126, -2, -168, 142, 7, -166.8, S.WallShade)
	-- Washing lines: they hide players but stop nothing.
	local lines = Kit.model(m, "WashingLines")
	for i, z in { -154, -146, -138 } do
		Kit.cyl(lines, `PostW{i}`, 76, 0, z, 0.3, 9, S.SteelDecor)
		Kit.cyl(lines, `PostE{i}`, 104, 0, z, 0.3, 9, S.SteelDecor)
		for k = 0, 2 do
			local x = 79 + k * 8 + (i % 2) * 2
			local sheet = Kit.box(lines, `Sheet{i}_{k}`, x, 1.5, z - 0.1, x + 5.5, 8.6, z + 0.1, S.Canvas)
			sheet:SetAttribute("GameplayConcealment", true)
		end
	end
end

local function buildShuttleStop(ctx: Kit.Ctx, m: Model)
	for i, p in { { 146, -200 }, { 174, -200 }, { 146, -184 }, { 174, -184 } } do
		Kit.cyl(m, `Post{i}`, p[1], -1, p[2], 0.7, 11, S.Wall)
	end
	Kit.box(m, "Canopy", 143, 11, -203, 177, 12.2, -181, S.Wall)
	Props.crate(m, "Shuttle", 150, -196, 168, -188, 0, 8, C.White)
	Kit.box(m, "Bench", 150, 0, -183.5, 164, 2, -181.5, S.Timber)
	Build.site(ctx, "Extraction", "StaffShuttle", 140, 0.2, -192)
end

function Staff.build(ctx: Kit.Ctx)
	local model = Kit.model(ctx.root, "StaffQuarters")
	buildLaundry(Kit.model(model, "LaundryBlock"))
	buildKitchen(Kit.model(model, "KitchenBlock"))
	buildDormitory(Kit.model(model, "DormitoryBlock"))
	buildYard(Kit.model(model, "DeliveryYard"))
	buildShuttleStop(ctx, Kit.model(model, "ShuttleStop"))

	-- Covered way from the hotel service door to the laundry.
	local way = Kit.model(model, "CoveredWay")
	for i, x in { 12, 26, 40, 54, 68 } do
		Kit.cyl(way, `PostN{i}`, x, -1, -85, 0.5, 9.6, S.Timber)
		Kit.cyl(way, `PostS{i}`, x, -1, -95, 0.5, 9.6, S.Timber)
	end
	Kit.box(way, "Roof", 10, 9.6, -96, 71, 10.4, -84, S.Timber)
	Kit.box(way, "CartA", 30, -1, -94, 36, LOW, -90.5, S.Steel)
	Kit.box(way, "CartB", 50, -1, -88, 55, LOW, -85.8, S.Steel)

	local rng = Random.new(64)
	Flora.vines(Kit.model(model, "LaundryVines"), 77, 105, -100, 1, 12.5, 6, rng)
	Flora.vines(Kit.model(model, "KitchenVines"), 129, 159, -94, 1, 12, 6, rng)
	Build.site(ctx, "Loot", "Laundry", 98, 0.2, -108)
	Build.site(ctx, "Loot", "DormitoryUpper", 90, 12, -180)
	Build.site(ctx, "Loot", "LoadingPlatform", 174, LOW + 0.2, -130)
	Build.site(ctx, "Spawn", "StaffYardEast", 182, 0.2, -178)
end

return Staff
