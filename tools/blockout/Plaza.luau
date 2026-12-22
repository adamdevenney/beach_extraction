--!strict
-- Plaza.luau: exposed pool deck, swimming pool and lagoon, pool bar, beachfront promenade and the quay strip.
-- The pool splits the deck into a south lane (watched from the arcade) and a north lane (screened by the bar).

local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local Y = Metrics.Y

local Plaza = {}

local FLOOR = Y.SeaFloor
local WATER_BOTTOM, WATER_TOP = -0.7, -0.45

local function buildDeck(model: Model)
	-- Deck tiles leave holes for the main pool (x -55..15, z 22..56) and lagoon (x 15..35, z 34..58).
	Kit.box(model, "DeckSouth", -100, FLOOR, -12, 140, Y.Plaza, 22, S.Deck)
	Kit.box(model, "DeckNorth", -100, FLOOR, 58, 140, Y.Plaza, 95, S.Deck)
	Kit.box(model, "DeckWest", -100, FLOOR, 22, -55, Y.Plaza, 58, S.Deck)
	Kit.box(model, "DeckPoolNorth", -55, FLOOR, 56, 15, Y.Plaza, 58, S.Deck)
	Kit.box(model, "DeckLagoonSouth", 15, FLOOR, 22, 35, Y.Plaza, 34, S.Deck)
	Kit.box(model, "DeckEast", 35, FLOOR, 22, 140, Y.Plaza, 58, S.Deck)
	Kit.box(model, "Promenade", -100, FLOOR, 95, 140, Y.Plaza, 120, S.Promenade)
	Kit.box(model, "SeaParapet", -100, Y.Plaza, 118.5, 140, Metrics.LOW_COVER, 120, S.Wall)
	Kit.guard(model, "SeaGuard", -100, Metrics.LOW_COVER, 118.5, 140, Metrics.GUARD_TOP, 120)
end

local function buildPool(model: Model)
	Kit.box(model, "PoolFloor", -55, FLOOR, 22, 15, Y.Pool, 56, S.PoolTile)
	Kit.box(model, "LagoonFloor", 15, FLOOR, 34, 35, Y.Lagoon, 58, S.PoolTile)
	Kit.steps(model, "PoolSteps", "x", -1, -49, 32, 46, { -3, -2, -1 }, 2, Y.Pool, S.PoolTile)
	Kit.steps(model, "LagoonStep", "x", 1, 31, 40, 52, { -0.75 }, 4, Y.Lagoon, S.PoolTile)
	Kit.box(model, "PoolWater", -55, WATER_BOTTOM, 22, 15, WATER_TOP, 56, S.Water)
	Kit.box(model, "LagoonWater", 15, WATER_BOTTOM, 34, 35, WATER_TOP, 58, S.Water)
end

local function buildPoolBar(model: Model)
	-- Open to the pool on the south; the U-shaped counter is the best low cover mid-route.
	Kit.box(model, "CounterNorth", 52, Y.Plaza, 82, 76, Metrics.LOW_COVER, 84, S.White)
	Kit.box(model, "CounterWest", 52, Y.Plaza, 70, 54, Metrics.LOW_COVER, 82, S.White)
	Kit.box(model, "CounterEast", 74, Y.Plaza, 70, 76, Metrics.LOW_COVER, 82, S.White)
	Kit.box(model, "BackBar", 58, Y.Plaza, 77, 70, 6, 78.5, S.Timber)
	for i, p in { { 49, 65 }, { 79, 65 }, { 49, 87 }, { 79, 87 } } do
		Kit.cyl(model, `Column{i}`, p[1], Y.Plaza, p[2], 0.7, 9, S.Wall)
	end
	Kit.box(model, "CanvasRoof", 48, 9, 64, 80, 10.5, 88, S.Coral)
	Kit.sign(model, "Sign", 56, 9, 63.8, 72, 10.5, 64, Enum.NormalId.Front, "POOL BAR", C.Petrol, C.Ivory)
end

local function buildFurniture(model: Model)
	-- South lane: lounger pairs and planters, clear strip along the pool edge (z 16..22).
	for i, p in { { -48, 12 }, { -44, 12 }, { -12, 12 }, { -8, 12 }, { 40, 13 }, { 44, 13 } } do
		Props.lounger(model, `LoungerS{i}`, p[1], Y.Plaza, p[2], 0)
	end
	for i, p in { { -46, 8 }, { -10, 8 }, { 42, 8 } } do
		Props.parasol(model, `ParasolS{i}`, p[1], Y.Plaza, p[2], 4)
	end
	Props.planter(model, "PlanterS1", -84, 4, -76, 10, Y.Plaza)
	Props.planter(model, "PlanterS2", -36, 8, -26, 13, Y.Plaza)
	Props.planter(model, "PlanterS3", 20, 4, 28, 12, Y.Plaza)
	Props.planter(model, "PlanterS4", 56, 6, 68, 10, Y.Plaza)
	Props.roundPlanter(model, "PlazaPlanter", 80, Y.Plaza, 12, 6)

	-- North lane: loungers, parasols and the lifeguard chair landmark.
	for i, p in { { -48, 64 }, { -44, 64 }, { -4, 64 }, { 0, 64 } } do
		Props.lounger(model, `LoungerN{i}`, p[1], Y.Plaza, p[2], 180)
	end
	Props.parasol(model, "ParasolN1", -46, Y.Plaza, 69, 4)
	Props.parasol(model, "ParasolN2", -2, Y.Plaza, 69, 4)
	Props.planter(model, "PlanterN1", -70, 66, -62, 72, Y.Plaza)
	Props.planter(model, "PlanterN2", 6, 74, 14, 80, Y.Plaza)
	Props.planter(model, "PlanterN3", 28, 70, 36, 74, Y.Plaza)
	Props.planter(model, "PlanterE1", 90, 30, 100, 38, Y.Plaza)
	local chair = Kit.model(model, "LifeguardChair")
	Kit.box(chair, "Post", -22.8, Y.Plaza, 60.2, -21.2, 9.5, 61.8, S.White) -- taller than a jump: no perch
	Kit.box(chair, "Seat", -24, 9.5, 59, -20, 10, 63, { color = C.White, collide = false, query = false })
	Props.parasol(chair, "Shade", -22, 10, 61, 2.5)

	-- Promenade edge: broken planter line, gaps every 14-16 studs.
	for i, x in { { -92, -64 }, { -50, -22 }, { -6, 22 }, { 84, 110 } } do
		Props.planter(model, `PromenadePlanter{i}`, x[1], 91, x[2], 95, Y.Plaza)
	end
	for i, x in { -70, -20, 30, 80 } do
		Props.palm(model, `PromenadePalm{i}`, x, Y.Plaza, 113, 20 + (i % 2) * 3, 8, 70 + i * 25)
	end
	for i = 0, 8 do
		Props.lamp(model, `PromenadeLamp{i}`, -90 + i * 26, Y.Plaza, 116.5)
	end
	-- Tall hedge closes the view along the promenade from the north beach.
	Kit.box(model, "PromenadeHedge", -87, Y.Plaza, 100, -84, Metrics.FULL_COVER, 113, S.Hedge)
	Props.palm(model, "DeckPalmW", -90, Y.Plaza, 62, 22, 10, 100)
	Props.palm(model, "DeckPalmE", 110, Y.Plaza, 72, 19, 7, 220)

	-- Wayfinding: petrol signs only; rescue orange is kept for the extraction point itself.
	local sign = Kit.model(model, "MarinaSign")
	Kit.cyl(sign, "Post", 96.5, Y.Plaza, 44, 0.25, 9, S.SteelDecor)
	Kit.sign(sign, "Panel", 96, 6, 40, 96.3, 9, 48, Enum.NormalId.Left, "MARINA · PIERS 1-3  →", C.Petrol, C.Ivory)
end

function Plaza.build(ctx: Kit.Ctx)
	local deck = Kit.model(ctx.root, "PoolDeck")
	buildDeck(deck)
	buildPool(Kit.model(deck, "Pool"))
	buildPoolBar(Kit.model(ctx.root, "PoolBar"))
	buildFurniture(Kit.model(deck, "Furniture"))
end

return Plaza
