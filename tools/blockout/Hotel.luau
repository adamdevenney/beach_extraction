--!strict
-- Hotel.luau: accessible ground floor of the resort hotel (reception, breakfast hall, kitchen, service corridor, arcade).
-- The service corridor dog-legs through a hub so no single sightline covers the protected route end to end.

local Build = require(script.Parent.Build)
local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Hotel = {}

local H = Metrics.GROUND_STOREY
local DOOR = Metrics.DOOR_HEIGHT
local WIDE = Metrics.WIDE_OPENING_HEIGHT

local function buildShell(model: Model)
	Kit.box(model, "Floor", -90, Y.SeaFloor, -70, 70, Y.Plaza, -12, S.Deck)
	Kit.box(model, "Level2Slab", -90, H, -70, 70, H + 1, 0, S.Wall)
	Kit.wall(model, "WestWall", "z", -90, -88.5, -70, -12, 0, H, { { -38, -24, WIDE } }, S.Wall)
	Kit.wall(model, "SouthWall", "x", -70, -68.5, -88.5, 68.5, 0, H, { { -57, -45, WIDE }, { 11, 20, DOOR } }, S.Wall)
	Build.arch(model, "x", -70, -68.5, -57, -45, WIDE, 5, S.Wall)
	Kit.wall(model, "EastWall", "z", 68.5, 70, -70, -12, 0, H, { { -52, -42, WIDE } }, S.Wall)
	Kit.wall(model, "NorthWall", "x", -13.5, -12, -88.5, 68.5, 0, H, { { -76, -64, WIDE }, { -30, -20, WIDE }, { -8, 2, WIDE } }, S.Wall)
	-- Dark glazing on the arcade frontage so the facade reads as a hotel, not a box.
	for i, g in { { -86, -78 }, { -62, -32 }, { -18, -10 }, { 4, 66 } } do
		Kit.box(model, `ArcadeGlazing{i}`, g[1], 1, -12, g[2], 11, -11.8, S.Glass)
	end
end

local function buildPartitions(model: Model)
	Kit.wall(model, "LobbyEastWall", "z", -42, -40.5, -68.5, -13.5, 0, H, { { -66, -60, DOOR } }, S.WallShade)
	Kit.wall(model, "CorridorANorth", "x", -58.5, -57, -40.5, 8, 0, H, nil, S.WallShade)
	Kit.wall(model, "HallEastWall", "z", 8, 9.5, -57, -13.5, 0, H, { { -30, -24, DOOR } }, S.WallShade)
	Kit.wall(model, "HubNorthWall", "x", -40, -38.5, 9.5, 28, 0, H, { { 14, 20, DOOR } }, S.WallShade)
	Kit.wall(model, "ServiceEastWall", "z", 28, 29.5, -68.5, -13.5, 0, H, { { -52, -42, WIDE } }, S.WallShade)
	Kit.wall(model, "CorridorBSouth", "x", -53.5, -52, 29.5, 68.5, 0, H, nil, S.WallShade)
	Kit.wall(model, "CorridorBNorth", "x", -42, -40.5, 29.5, 68.5, 0, H, nil, S.WallShade)
end

local function buildLobby(model: Model)
	Kit.pill(model, "ReceptionDesk", -76, -60, -58, -55, Y.Plaza, Metrics.LOW_COVER, S.WallShade)
	Kit.sign(model, "DeskSign", -76, 5, -68.5, -60, 9, -68.2, Enum.NormalId.Back, "SUN-BLEACHED RESORT", C.Petrol, C.Ivory)
	Kit.cyl(model, "ColumnS", -62, Y.Plaza, -44, 1.5, H, S.Wall)
	Kit.cyl(model, "ColumnN", -62, Y.Plaza, -26, 1.5, H, S.Wall)
	Kit.box(model, "SofaW", -86, Y.Plaza, -50, -80, 2.5, -46, S.Coral) -- clear of the entrance axis (Z -31)
	Kit.box(model, "SofaN", -86, Y.Plaza, -22, -80, 2.5, -18, S.Coral)
	Kit.cyl(model, "Planter", -52, Y.Plaza, -24, 3, Metrics.LOW_COVER, S.WallShade)
	Kit.ball(model, "PlanterShrub", Vector3.new(-52, 5, -24), 5, S.Foliage)
	Props.crate(model, "AbandonedLuggage", -56, -40, -50, -36, Y.Plaza, 3, C.Coral)
	Kit.sign(model, "StaffOnlySign", -42.2, 9.5, -66, -42, 11.5, -60, Enum.NormalId.Left, "STAFF ONLY · SERVICE", C.Petrol, C.Ivory)
end

local function buildHallAndKitchen(model: Model)
	Kit.box(model, "BuffetCounter", -36, Y.Plaza, -57, -6, Metrics.LOW_COVER, -54, S.White)
	Kit.box(model, "BanquetteW", -40, Y.Plaza, -36, -34, Metrics.LOW_COVER, -32, S.Coral)
	Kit.box(model, "BanquetteE", -14, Y.Plaza, -50, -8, Metrics.LOW_COVER, -47, S.Coral)
	for i, t in { { -34, -44 }, { -24, -38 }, { -16, -46 }, { -30, -24 }, { -18, -22 }, { -8, -34 }, { 2, -44 } } do
		Props.table(model, `Table{i}`, t[1], Y.Plaza, t[2])
	end
	Kit.box(model, "KitchenIsland", 16, Y.Plaza, -24, 26, Metrics.LOW_COVER, -20, S.Steel)
	Kit.box(model, "KitchenRange", 24.5, Y.Plaza, -36, 28, Metrics.LOW_COVER, -27, S.Steel)
end

local function buildService(model: Model)
	Kit.box(model, "GoodsLiftCore", 14, Y.Plaza, -56, 22, H, -48, S.WallShade)
	Kit.box(model, "GoodsLiftDoor", 13.8, Y.Plaza, -54, 14, 8, -50, S.SteelDecor)
	Kit.sign(model, "DockSign", 22, 8, -54, 22.2, 10, -50, Enum.NormalId.Right, "SERVICE DOCK  →", C.Petrol, C.Ivory)
	-- Laundry carts and crates alternate sides: cover without blocking the 10-stud corridor.
	Props.crate(model, "CartA1", -22, -68.5, -18, -65.5, Y.Plaza, Metrics.LOW_COVER, C.Steel)
	Props.crate(model, "CartA2", -4, -61.5, 0, -58.5, Y.Plaza, Metrics.LOW_COVER, C.Steel)
	Props.crate(model, "CartHub", 10, -46, 13, -42, Y.Plaza, Metrics.LOW_COVER, C.Steel)
	Props.crate(model, "CartB1", 42, -52, 46, -49, Y.Plaza, Metrics.LOW_COVER, C.Steel)
	Props.crate(model, "CratesB2", 56, -45, 60, -42, Y.Plaza, 5, nil)
end

local function buildArcade(model: Model)
	local columns = { -84, -71, -58, -45, -32, -19, -6, 7, 20, 33, 46, 59 }
	for i, x in columns do
		Kit.cyl(model, `Column{i}`, x, Y.Plaza, -1, 0.8, H, S.Wall)
		if columns[i + 1] then
			Build.arch(model, "x", -1.6, -0.4, x + 0.6, columns[i + 1] - 0.6, H, 6, S.Wall)
		end
	end
end

function Hotel.build(ctx: Kit.Ctx)
	local hotel = Kit.model(ctx.root, "Hotel")
	buildShell(Kit.model(hotel, "Shell"))
	buildPartitions(Kit.model(hotel, "Partitions"))
	buildLobby(Kit.model(hotel, "Lobby"))
	buildHallAndKitchen(Kit.model(hotel, "BreakfastHall"))
	buildService(Kit.model(hotel, "ServiceCorridor"))
	buildArcade(Kit.model(hotel, "Arcade"))
end

return Hotel
