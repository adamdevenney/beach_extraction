--!strict
-- HotelUpper.luau: sealed upper storeys of the hotel: stepped massing, round stair tower, curved ivory balconies.
-- Nothing up here is reachable; balconies and roofs sit above jump height and are not traversal space.

local Kit = require(script.Parent.Kit)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color

local HotelUpper = {}

local BASE = Metrics.GROUND_STOREY + 1 -- top of the level-2 slab
local STOREY = Metrics.UPPER_STOREY

type Block = {
	name: string,
	x0: number, x1: number, z0: number, z1: number,
	floors: number,
	balconyX: { number }, -- x0, x1 of the north balcony bands
}

-- Three blocks step down from west to east: the tall west tower is the landmark seen from spawn.
local BLOCKS: { Block } = {
	{ name = "WestTower", x0 = -90, x1 = -36, z0 = -62, z1 = -8, floors = 4, balconyX = { -86, -40 } },
	{ name = "CentralWing", x0 = -36, x1 = 40, z0 = -58, z1 = -14, floors = 3, balconyX = { -32, 30 } },
	{ name = "EastWing", x0 = 40, x1 = 70, z0 = -66, z1 = -16, floors = 2, balconyX = { 48, 66 } },
}

local function buildBlock(parent: Model, b: Block)
	local model = Kit.model(parent, b.name)
	local top = BASE + b.floors * STOREY
	Kit.box(model, "Mass", b.x0, BASE, b.z0, b.x1, top, b.z1, S.Wall)
	-- The cornice overhangs into the taller neighbour's mass on purpose; the buried faces are hidden.
	Kit.box(model, "Cornice", b.x0 - 1, top, b.z0 - 1, b.x1 + 1, top + 1.5, b.z1 + 1, { color = C.IvoryShade, overlap = true })
	for f = 1, b.floors do
		local y = BASE + (f - 1) * STOREY
		Kit.pill(model, `Balcony{f}`, b.balconyX[1], b.balconyX[2], b.z1, b.z1 + 5, y, y + 4, S.Wall)
		Kit.box(model, `GlassNorth{f}`, b.x0 + 2, y + 4.5, b.z1, b.x1 - 2, y + 10.5, b.z1 + 0.2, S.Glass)
		Kit.box(model, `GlassSouth{f}`, b.x0 + 2, y + 3, b.z0 - 0.2, b.x1 - 2, y + 9, b.z0, S.Glass)
	end
end

function HotelUpper.build(ctx: Kit.Ctx)
	local hotel = ctx.root:FindFirstChild("Hotel")
	local upper = Kit.model(if hotel then hotel else ctx.root, "Upper")
	for _, b in BLOCKS do
		buildBlock(upper, b)
	end

	local west = BLOCKS[1]
	local westModel = upper:FindFirstChild(west.name) :: Model
	-- West face looks back at spawn: glazing below, petrol resort sign on the top storey.
	for f = 1, west.floors - 1 do
		local y = BASE + (f - 1) * STOREY
		Kit.box(westModel, `GlassWest{f}`, west.x0 - 0.2, y + 3, west.z0 + 4, west.x0, y + 9, west.z1 - 4, S.Glass)
	end
	local signY = BASE + (west.floors - 1) * STOREY
	Kit.sign(westModel, "ResortSign", west.x0 - 0.4, signY + 1, -54, west.x0, signY + 10, -16, Enum.NormalId.Left, "SUN-BLEACHED RESORT", C.Petrol, C.Ivory)
	Kit.box(westModel, "RoofTank", -80, BASE + west.floors * STOREY + 1.5, -50, -70, BASE + west.floors * STOREY + 7, -40, S.WallShade)

	local east = BLOCKS[3]
	local eastModel = upper:FindFirstChild(east.name) :: Model
	for f = 1, east.floors do
		local y = BASE + (f - 1) * STOREY
		Kit.box(eastModel, `GlassEast{f}`, east.x1, y + 3, east.z0 + 4, east.x1 + 0.2, y + 9, east.z1 - 4, S.Glass)
	end

	-- Round stair tower at the central/east junction: a vertical landmark from the pool deck.
	local tower = Kit.model(upper, "StairTower")
	Kit.cyl(tower, "Drum", 40, BASE, -14, 7, 58, { color = C.Ivory, overlap = true })
	Kit.cyl(tower, "Cap", 40, 58, -14, 7.6, 59.2, { color = C.Petrol, overlap = true })
	for f = 1, 3 do
		local y = BASE + 2 + (f - 1) * 14
		Kit.box(tower, `Slot{f}`, 39, y, -7.2, 41, y + 9, -6.8, { color = C.Glass, collide = false, query = false, overlap = true })
	end
end

return HotelUpper
