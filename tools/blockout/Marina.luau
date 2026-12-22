--!strict
-- Marina.luau: sea, piers 1-3, moored boats, harbour office, breakwater light, the yacht landmark and the Pier 3 extract.
-- Pier 3 has two approaches: west from the quay stair (exposed route) and east from the service walkway.

local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Marina = {}

local QUAY_X = 140
local PIER_GUARD_TOP = 10 -- above a jump from the quay (0 + 7.2)

-- Piers: z range, far end. Pier 3 carries the extraction; the walkway joins its far end from the south.
local PIERS = {
	{ name = "Pier1", z0 = 104, z1 = 112, xEnd = 212 },
	{ name = "Pier2", z0 = 68, z1 = 76, xEnd = 232 },
	{ name = "Pier3", z0 = 32, z1 = 42, xEnd = 252 },
}

local function buildSea(model: Model)
	local water = { -- x0, z0, x1, z1
		Sea = { -420, 152, 420, 460 },
		Front = { -150, 120, 300, 152 },
		Shallows = { -330, 144, -150, 152 },
		MarinaN = { QUAY_X, -45, 300, 120 },
		MarinaS = { 190, -80, 300, -45 },
		East = { 300, -80, 420, 152 },
	}
	for name, r in water do
		Kit.box(model, `Water{name}`, r[1], Y.Sea - 0.5, r[2], r[3], Y.Sea, r[4], S.Sea)
		if name ~= "Shallows" then
			Kit.box(model, `Floor{name}`, r[1], Y.SeaFloor - 2, r[2], r[3], Y.SeaFloor, r[4], S.SeaFloor)
		end
	end
	Kit.box(model, "BasinSouthWall", 141.5, Y.SeaFloor, -82, 300, -1, -80, S.Concrete)
	for i, r in { { 306, -40, 15 }, { 304, 30, -10 }, { 308, 100, 20 } } do
		Kit.block(model, `Breakwater{i}`, Vector3.new(18, 14, 64), CFrame.new(r[1], -8, r[2]) * CFrame.Angles(0, math.rad(r[3]), 0), S.Rock)
	end
	local light = Kit.model(model, "HarbourLight")
	Kit.cyl(light, "Tower", 306, -2, 140, 3, 24, S.White)
	Kit.cyl(light, "Lantern", 306, 24, 140, 2.2, 28, S.Petrol)
	Kit.box(light, "Footing", 298, Y.SeaFloor, 132, 314, -2, 148, S.Rock)
end

local function buildPier(model: Model, p: { name: string, z0: number, z1: number, xEnd: number }, index: number)
	local pier = Kit.model(model, p.name)
	Kit.box(pier, "Abutment", QUAY_X, Y.Sea, p.z0, QUAY_X + 8, -6, p.z1, S.Concrete)
	Kit.steps(pier, "QuayStair", "x", 1, QUAY_X, p.z0, p.z1, { -1, -2, -3, -4 }, 2, -6, S.Timber)
	Kit.box(pier, "Deck", QUAY_X + 8, -6, p.z0, p.xEnd, Y.Pier, p.z1, S.Timber)
	local x = QUAY_X + 20
	local i = 0
	while x < p.xEnd - 4 do
		i += 1
		Kit.box(pier, `PileS{i}`, x - 0.5, Y.SeaFloor, p.z0, x + 0.5, -6, p.z0 + 1, { color = C.Timber, overlap = true })
		Kit.box(pier, `PileN{i}`, x - 0.5, Y.SeaFloor, p.z1 - 1, x + 0.5, -6, p.z1, { color = C.Timber, overlap = true })
		x += 24
	end
	-- Guards keep players out of the water. Pier 3's south guard stops where the walkway joins.
	local southEnd = if p.name == "Pier3" then 244 else p.xEnd + 0.5
	Kit.guard(pier, "GuardN", QUAY_X, Y.Pier, p.z1, p.xEnd + 0.5, PIER_GUARD_TOP, p.z1 + 0.5)
	Kit.guard(pier, "GuardS", QUAY_X, Y.Pier, p.z0 - 0.5, southEnd, PIER_GUARD_TOP, p.z0)
	Kit.guard(pier, "GuardEnd", p.xEnd, Y.Pier, p.z0, p.xEnd + 0.5, PIER_GUARD_TOP, p.z1)
	-- Number board at the root: petrol, except the exit pier which is rescue orange with the boat symbol.
	local exit = p.name == "Pier3"
	local label = if exit then `{Metrics.BOAT} PIER 3` else `PIER {index}`
	Kit.cyl(pier, "SignPost", QUAY_X - 2.2, Y.Plaza, p.z0 - 2.5, 0.25, 9, S.SteelDecor)
	Kit.sign(pier, "SignBoard", QUAY_X - 2.5, 6, p.z0 - 6, QUAY_X - 2.2, 9, p.z0 + 1, Enum.NormalId.Left, label, if exit then C.Rescue else C.Petrol, C.Ivory)
end

local function buildQuay(model: Model)
	local quay = Kit.model(model, "Quay")
	-- Edge guards between pier roots (the deck itself belongs to PoolDeck).
	for i, z in { { -12, 32 }, { 42, 68 }, { 76, 104 }, { 112, 120 } } do
		Kit.guard(quay, `EdgeGuard{i}`, QUAY_X - 0.5, Y.Plaza, z[1], QUAY_X, Metrics.GUARD_TOP, z[2])
	end
	for i, z in { -6, 6, 24, 50, 62, 82, 96, 116 } do
		Props.bollard(quay, `Bollard{i}`, QUAY_X - 1.5, Y.Plaza, z)
	end
	local office = Kit.model(quay, "HarbourOffice")
	Kit.box(office, "Body", 122, Y.Plaza, 46, 134, 9, 56, S.Wall)
	Kit.box(office, "Roof", 121, 9, 45, 135, 10, 57, S.Petrol)
	Kit.sign(office, "Sign", 121.6, 6, 47, 122, 8.5, 55, Enum.NormalId.Left, "HARBOUR OFFICE", C.Petrol, C.Ivory)
	Props.crate(quay, "CrateStack", 124, 4, 132, 12, Y.Plaza, 7, nil) -- south of the spawn-to-yacht sightline
end

local function buildBoats(model: Model)
	local boats = Kit.model(model, "MooredBoats")
	local function boat(name: string, x0: number, z0: number, x1: number, z1: number, cabinTop: number, mast: boolean)
		local m = Kit.model(boats, name)
		Kit.box(m, "Hull", x0, -11, z0, x1, -4.5, z1, S.Hull)
		local cx0, cx1 = x0 + (x1 - x0) * 0.3, x0 + (x1 - x0) * 0.7
		Kit.box(m, "Cabin", cx0, -4.5, z0 + 1.5, cx1, cabinTop, z1 - 1.5, S.White)
		if mast then
			Kit.cyl(m, "Mast", (cx0 + cx1) / 2, cabinTop, (z0 + z1) / 2, 0.3, 32, S.SteelDecor)
		end
	end
	-- Screens Pier 2 from Pier 3 so the extract is not overwatched across open water.
	boat("Sailboat", 160, 47, 200, 57, 0, true)
	boat("Motorboat", 206, 58, 230, 66, -1, false)
	boat("Cruiser", 160, 82, 190, 92, 0, false)
	boat("WorkBarge", 196, -34, 236, -14, 3, false) -- breaks the quay-to-walkway sightline
end

local function buildYacht(ctx: Kit.Ctx)
	-- Studio contract: workspace.Landmarks.Yacht. Pivot = hull centre; spawn faces it.
	local yacht = Kit.model(ctx.landmarks, "Yacht")
	local hull = Kit.box(yacht, "Hull", 156, -12, 10, 228, -2, 30, S.Hull)
	Kit.cyl(yacht, "Bow", 228, -12, 20, 10, -2, S.Hull)
	Kit.box(yacht, "SwimPlatform", 152, -6, 12, 156, -5, 28, S.White)
	Kit.box(yacht, "Deck", 158, -2, 11, 226, -1.8, 29, { color = C.Timber, collide = false, query = false })
	Kit.box(yacht, "Tier1", 168, -1.8, 13, 214, 6, 27, S.White)
	Kit.box(yacht, "Tier2", 176, 6, 14.5, 210, 13, 25.5, S.White)
	Kit.box(yacht, "Flybridge", 184, 13, 16, 204, 17, 24, S.White)
	Kit.box(yacht, "Mast", 193, 17, 19, 195, 26, 21, S.SteelDecor)
	Kit.box(yacht, "GlassT1N", 170, 1, 27, 212, 4, 27.2, S.Glass)
	Kit.box(yacht, "GlassT1S", 170, 1, 12.8, 212, 4, 13, S.Glass)
	Kit.box(yacht, "GlassT2N", 178, 8, 25.5, 208, 11, 25.7, S.Glass)
	Kit.box(yacht, "GlassT2Bow", 210, 8, 15.5, 210.2, 11, 24.5, S.Glass)
	Kit.box(yacht, "StripeN", 158, -5, 30, 226, -4, 30.15, { color = C.Petrol, collide = false, query = false })
	Kit.box(yacht, "StripeS", 158, -5, 9.85, 226, -4, 10, { color = C.Petrol, collide = false, query = false })
	Kit.box(yacht, "Gangway", 194, -3, 30, 198, -2.6, 32, { color = C.Steel, collide = false, query = false })
	yacht.PrimaryPart = hull
	yacht:SetAttribute(Kit.ATTR, Kit.TAG)
end

local function buildExtract(ctx: Kit.Ctx, marina: Model)
	-- Studio contract: workspace.Extracts.Pier3. RaidService extracts within 14 studs of this pivot.
	local extract = Kit.model(ctx.extracts, "Pier3")
	local pad = Kit.box(extract, "ExtractPad", 188, Y.Pier, 32.2, 204, Y.Pier + 0.2, 41.8, { color = C.Rescue, collide = false, query = false })
	Kit.cyl(extract, "MarkerPost", 196, Y.Pier, 41.2, 0.3, 7, S.Rescue)
	local board = Kit.sign(extract, "MarkerBoard", 195.8, 4, 37.5, 196.2, 7, 41.8, Enum.NormalId.Left, `{Metrics.BOAT} EXTRACT`, C.Rescue, C.Ivory)
	local back = board:FindFirstChildOfClass("SurfaceGui")
	if back then -- readable from both approaches
		local clone = back:Clone()
		clone.Face = Enum.NormalId.Right
		clone.Parent = board
	end
	extract.PrimaryPart = pad
	extract:SetAttribute(Kit.ATTR, Kit.TAG)

	-- Cover on Pier 3 alternates sides: no single box covers both approaches.
	local cover = Kit.model(marina, "Pier3Cover")
	local top = Y.Pier + Metrics.LOW_COVER
	Kit.box(cover, "HoseCabinet", 160, Y.Pier, 32, 163, top, 35.5, S.Petrol)
	Kit.box(cover, "DockBoxN", 170, Y.Pier, 38.5, 174, top, 42, S.White)
	Kit.box(cover, "DockBoxS", 218, Y.Pier, 32, 222, top, 35.5, S.White)
	Kit.box(cover, "FenderStack", 234, Y.Pier, 38.5, 237, top, 42, S.Coral)
end

function Marina.build(ctx: Kit.Ctx)
	local marina = Kit.model(ctx.root, "Marina")
	buildSea(Kit.model(marina, "Sea"))
	for i, p in PIERS do
		buildPier(marina, p, i)
	end
	buildQuay(marina)
	buildBoats(marina)
	buildYacht(ctx)
	buildExtract(ctx, marina)
	Kit.expansion(ctx, "CoastEast", 300, Y.Sea, -60, "East coast district via the breakwater")
	Kit.expansion(ctx, "CoastWest", -334, Y.Beach, 60, "West cove past the headland")
	Kit.expansion(ctx, "OpenSea", 220, Y.Sea, 152, "Offshore yacht or island raids from the marina mouth")
end

return Marina
