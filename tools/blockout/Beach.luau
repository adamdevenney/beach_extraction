--!strict
-- Beach.luau: west beach spawn and the beach-club terrace with the coral suitcase. The sand itself is terrain (Land.luau).
-- Spawn faces the yacht across the pool deck; the terrace parasols sit just left of that view as the first goal.

local CollectionService = game:GetService("CollectionService")

local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Beach = {}

local SUITCASE_ID = "BeachTerrace"
local SUITCASE_AT = Vector3.new(-125, Y.Terrace, 45) -- table base; players stand at x = -129

local function buildSand(model: Model)
	Kit.steps(model, "ForecourtStair", "z", -1, -2, -168, -156, { -5, -4, -3, -2, -1 }, 2, Y.Beach, S.WallShade)
end

local function buildBeachProps(model: Model)
	local groups = { { -292, 14, 15 }, { -212, 90, -20 }, { -186, 6, 30 } }
	for i, g in groups do
		Props.parasol(model, `Parasol{i}`, g[1], Y.Beach, g[2], 4.5)
		Props.lounger(model, `LoungerA{i}`, g[1] - 3, Y.Beach, g[2] + 3, g[3])
		Props.lounger(model, `LoungerB{i}`, g[1] + 3, Y.Beach, g[2] + 3, g[3] + 8)
	end
	-- Beached catamaran: the only hard cover on the open sand.
	local cat = Kit.model(model, "Catamaran")
	Kit.box(cat, "HullW", -296, Y.Beach, 97, -268, -3.5, 100.5, S.White)
	Kit.box(cat, "HullE", -296, Y.Beach, 107.5, -268, -3.5, 111, S.White)
	Kit.box(cat, "Trampoline", -292, -3.5, 100.5, -272, -3.1, 107.5, S.SteelDecor)
	Kit.cyl(cat, "Mast", -282, -3.1, 104, 0.3, 22, S.SteelDecor)
	-- Surf hut: separates the two beach arrival points.
	local hut = Kit.model(model, "SurfHut")
	Kit.box(hut, "Body", -262, Y.Beach - 1, 60, -240, 3, 67, S.Timber)
	Kit.box(hut, "Roof", -264, 3, 58, -238, 3.8, 69, S.CoralDecor)
	for i, x in { -258, -255.5, -253 } do
		Kit.blob(
			hut,
			`Board{i}`,
			Vector3.new(1.9, 8, 0.4),
			CFrame.new(x, -2.2, 59.3) * CFrame.Angles(math.rad(12), 0, 0),
			if i == 2 then S.CoralDecor else S.Canvas
		)
	end
	-- Palms frame the spawn view on the right and soften the garden wall.
	Props.palm(model, "PalmBank1", -318, Y.Plaza, -30, 20, 6, 80)
	Props.palm(model, "PalmBank2", -288, Y.Plaza, -40, 24, 10, 60)
	Props.palm(model, "PalmBank3", -252, Y.Plaza, -26, 19, 7, 120)
	Props.palm(model, "PalmBank4", -205, Y.Plaza, -38, 22, 9, 70)
	Props.palm(model, "PalmBeach1", -300, Y.Beach, 42, 21, 14, 30)
	Props.palm(model, "PalmBeach2", -176, Y.Beach, 72, 18, 12, 200)
end

local function buildSuitcase(model: Model)
	Props.table(model, "SuitcaseTable", SUITCASE_AT.X, SUITCASE_AT.Y, SUITCASE_AT.Z)
	local top = SUITCASE_AT.Y + 2.8
	local suitcase = Kit.model(model, "CoralSuitcase")
	local body = Kit.box(
		suitcase,
		"Body",
		SUITCASE_AT.X - 1.2,
		top,
		SUITCASE_AT.Z - 0.45,
		SUITCASE_AT.X + 1.2,
		top + 1.8,
		SUITCASE_AT.Z + 0.45,
		S.Coral
	)
	Kit.box(
		suitcase,
		"Handle",
		SUITCASE_AT.X - 0.4,
		top + 1.8,
		SUITCASE_AT.Z - 0.15,
		SUITCASE_AT.X + 0.4,
		top + 2.1,
		SUITCASE_AT.Z + 0.15,
		S.Petrol
	)
	Kit.box(
		suitcase,
		"Clasp",
		SUITCASE_AT.X - 0.6,
		top + 1.2,
		SUITCASE_AT.Z - 0.5,
		SUITCASE_AT.X + 0.6,
		top + 1.4,
		SUITCASE_AT.Z - 0.45,
		{ color = Color3.fromRGB(212, 175, 90), collide = false, query = false }
	)
	suitcase.PrimaryPart = body
	-- Studio contract (LootWorld.luau): tag, SuitcaseId, ProximityPrompt inside.
	suitcase:SetAttribute("SuitcaseId", SUITCASE_ID)
	CollectionService:AddTag(suitcase, "CoralSuitcase")
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Open"
	prompt.ObjectText = "Coral suitcase"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10 -- server allows 12 from the pivot
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
end

local function buildTerrace(model: Model)
	Kit.box(model, "Deck", -150, Y.SeaFloor, -12, -100, Y.Terrace, 120, S.Timber)
	Kit.steps(model, "BeachStairSouth", "x", 1, -154, 30, 60, { -5, -4 }, 2, Y.Beach, S.WallShade)
	Kit.steps(model, "BeachStairNorth", "x", 1, -154, 92, 106, { -5, -4 }, 2, Y.Beach, S.WallShade)
	Kit.steps(model, "PoolDeckStair", "x", 1, -104, 25, 55, { -2, -1 }, 2, Y.Terrace, S.WallShade)
	Kit.steps(model, "PromenadeStair", "x", 1, -104, 98, 112, { -2, -1 }, 2, Y.Terrace, S.WallShade)
	Kit.steps(model, "ForecourtStair", "z", -1, -8, -140, -120, { -2, -1 }, 2, Y.Terrace, S.WallShade)
	Kit.box(model, "SeaParapet", -150, Y.Terrace, 118.5, -100, Y.Terrace + Metrics.LOW_COVER, 120, S.Wall)
	Kit.guard(model, "SeaGuard", -150, Y.Terrace + Metrics.LOW_COVER, 118.5, -100, Metrics.GUARD_TOP, 120)

	-- Beach-club kiosk: hard cover and the terrace's back wall.
	local kiosk = Kit.model(model, "BeachClubKiosk")
	Kit.box(kiosk, "Body", -148, Y.Terrace, 0, -136, 6, 14, S.Wall)
	Kit.box(kiosk, "Awning", -149, 6, -1, -135, 6.6, 15, S.Coral)
	Kit.sign(kiosk, "Sign", -148.4, 2, 2, -148, 5, 12, Enum.NormalId.Left, "BEACH CLUB", C.Petrol, C.Ivory)

	-- Pergola over the beach stair: the landmark players walk towards from spawn.
	local pergola = Kit.model(model, "Pergola")
	for i, p in { { -149, 28.5 }, { -149, 61.5 }, { -141, 28.5 }, { -141, 61.5 } } do
		Kit.cyl(pergola, `Post{i}`, p[1], Y.Terrace, p[2], 0.4, 8, S.SteelDecor)
	end
	Kit.box(pergola, "Canvas", -150, 8, 28, -140, 8.5, 62, S.CoralDecor)
	Kit.sign(pergola, "Sign", -150.4, 5.5, 38, -150, 8, 52, Enum.NormalId.Left, "BEACH CLUB", C.Petrol, C.Ivory)

	-- Trellis on the pool side hides the promenade from the sand.
	Kit.box(model, "Trellis", -101.6, Y.Terrace, 57, -100.6, 5.5, 97, S.Timber)
	Kit.box(model, "TrellisClimber", -102, 2, 58, -100.2, 6.2, 96, S.Foliage)
	buildSuitcase(model)
	Props.parasol(model, "SuitcaseParasol", -121, Y.Terrace, 48, 4.5)
	Props.lounger(model, "SuitcaseLounger", -134, Y.Terrace, 53, 10)
	Props.lounger(model, "LoungerNorth1", -141, Y.Terrace, 78, -10)
	Props.lounger(model, "LoungerNorth2", -134, Y.Terrace, 84, -4)
	Props.parasol(model, "ParasolNorth", -137, Y.Terrace, 74, 4.5)
	Props.parasol(model, "ParasolPromenade", -116, Y.Terrace, 92, 4.5)
	Props.planter(model, "PlanterSouth", -118, 8, -106, 12, Y.Terrace)
	Props.planter(model, "PlanterMid", -146, 66, -142, 72, Y.Terrace)
	Props.palm(model, "PalmTerrace", -112, Y.Terrace, 70, 20, 9, 150)
end

function Beach.build(ctx: Kit.Ctx)
	local beach = Kit.model(ctx.root, "Beach")
	buildSand(beach)
	buildBeachProps(beach)

	buildTerrace(Kit.model(ctx.root, "Terrace"))

	-- Studio contract: workspace.Spawns.Beach. RaidService stands players 3 studs above this pivot.
	local spawnPart = Kit.box(ctx.spawns, "Beach", -254, Y.Beach, 26, -246, Y.Beach + 1, 34, Kit.S.Guard)
	spawnPart.CanCollide = false
	spawnPart:SetAttribute(Kit.ATTR, Kit.TAG)
end

Beach.SUITCASE_ID = SUITCASE_ID

return Beach
