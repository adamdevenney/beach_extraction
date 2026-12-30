--!strict
-- Greenery.luau: plants the island. Clusters follow the land: palms by the shore, broadleaf inland, cypress on the ridge.
-- Seeded, and kept off paths and building sites by Shape's clearance.

local Kit = require(script.Parent.Kit)
local Flora = require(script.Parent.Flora)
local Land = require(script.Parent.Land)
local Shape = require(script.Parent.Shape)

local Greenery = {}

type Cluster = { x: number, z: number, r: number, palm: number?, tree: number?, cypress: number?, flower: number?, leaf: number? }

local CLUSTERS: { Cluster } = {
	-- Above the beach and behind the shops.
	{ x = -262, z = -30, r = 16, palm = 2, flower = 2, leaf = 4 },
	{ x = -204, z = -32, r = 14, palm = 2, flower = 2, leaf = 3 },
	{ x = -345, z = -70, r = 24, palm = 4, tree = 2, flower = 2, leaf = 3 },
	{ x = -360, z = -140, r = 26, tree = 5, cypress = 2, flower = 2 },
	{ x = -290, z = -190, r = 30, tree = 6, palm = 2, flower = 2 },
	{ x = -245, z = -165, r = 20, tree = 4, flower = 2, leaf = 3 },
	{ x = -168, z = -160, r = 22, tree = 4, palm = 2, flower = 2, leaf = 2 },
	{ x = -102, z = -130, r = 22, tree = 3, palm = 3, flower = 3, leaf = 4 },
	-- Around the courtyard.
	{ x = -88, z = -190, r = 20, tree = 4, palm = 2, flower = 3, leaf = 4 },
	{ x = -8, z = -108, r = 16, palm = 3, flower = 3, leaf = 4 },
	{ x = 52, z = -120, r = 16, tree = 2, palm = 2, flower = 2, leaf = 3 },
	{ x = 52, z = -190, r = 14, palm = 2, flower = 2, leaf = 3 },
	{ x = -72, z = -238, r = 14, cypress = 2, flower = 2, leaf = 3 },
	{ x = 44, z = -232, r = 12, cypress = 2, flower = 1, leaf = 2 },
	-- Ridge and villas.
	{ x = -160, z = -270, r = 26, tree = 7, cypress = 3, flower = 1 },
	{ x = -40, z = -312, r = 30, tree = 9, cypress = 3, flower = 2 },
	{ x = -268, z = -330, r = 24, tree = 5, cypress = 2, flower = 2 },
	{ x = -355, z = -240, r = 20, tree = 4, cypress = 2, flower = 2 },
	{ x = -162, z = -376, r = 28, tree = 7, palm = 2, flower = 2 },
	{ x = -250, z = -212, r = 16, tree = 3, flower = 2 },
	{ x = -38, z = -388, r = 14, tree = 3, flower = 2, leaf = 2 },
	{ x = 48, z = -372, r = 26, tree = 6, palm = 2, flower = 2 },
	-- Spa, cove and the staff edge.
	{ x = 88, z = -302, r = 20, tree = 5, cypress = 2, flower = 2 },
	{ x = 128, z = -246, r = 14, tree = 3, flower = 2 },
	{ x = 222, z = -268, r = 14, tree = 2, palm = 2, flower = 2 },
	{ x = 232, z = -376, r = 14, palm = 3, leaf = 2 },
	{ x = 206, z = -190, r = 14, tree = 3, palm = 1, flower = 1 },
	{ x = 200, z = -120, r = 10, palm = 3, leaf = 2 },
}

-- Beside a path at the foot of planting, where a player might wait or slip through.
local HIDES = {
	{ -150, -140 },
	{ -118, -176 },
	{ -160, -238 },
	{ -262, -224 },
	{ -350, -196 },
	{ -300, -176 },
	{ -240, -312 },
	{ -182, -322 },
	{ -140, -334 },
	{ -70, -352 },
	{ -18, -348 },
	{ 26, -342 },
	{ 62, -302 },
	{ -118, -302 },
	{ 98, -272 },
	{ 122, -260 },
	{ 170, -218 },
	{ 92, -324 },
	{ 214, -314 },
	{ -30, -396 },
	{ -58, -122 },
	{ 36, -128 },
	{ -84, -150 },
	{ 58, -164 },
	{ -236, -20 },
	{ -302, -34 },
	{ -332, -44 },
	{ -212, -20 },
}

local function plantAt(model: Model, kind: string, x: number, z: number, rng: Random)
	local at = Vector3.new(x, Shape.height(x, z), z)
	if kind == "palm" then
		Flora.palm(model, at, rng)
	elseif kind == "tree" then
		Flora.tree(model, at, rng)
	elseif kind == "cypress" then
		Flora.cypress(model, at, rng)
	elseif kind == "flower" then
		Flora.bougainvillea(model, at, rng)
	else
		Flora.tropical(model, at, rng)
	end
end

local ROOM = { palm = 3, tree = 4, cypress = 3, flower = 1.5, leaf = 1.5 } -- distance kept from paths and sites
local KINDS = { "tree", "palm", "cypress", "flower", "leaf" }

function Greenery.build(ctx: Kit.Ctx)
	local root = Kit.model(ctx.root, "Vegetation")
	local rng = Random.new(Land.SEED)
	for i, c in CLUSTERS do
		local model = Kit.model(root, `Cluster{i}`)
		for _, kind in KINDS do
			for _ = 1, (c :: any)[kind] or 0 do
				for _ = 1, 12 do -- a few tries, then leave the plant out
					local a, r = rng:NextNumber(0, math.pi * 2), c.r * math.sqrt(rng:NextNumber())
					local x, z = c.x + math.cos(a) * r, c.z + math.sin(a) * r
					local h, _, clear, inland = Shape.sample(x, z)
					if clear > ROOM[kind] and inland > 7 and h > -5.5 then
						plantAt(model, kind, x, z, rng)
						break
					end
				end
			end
		end
	end
	local hides = Kit.model(root, "Concealment")
	for _, p in HIDES do
		local h, _, clear = Shape.sample(p[1], p[2])
		if clear > 0.5 then
			Flora.hide(hides, Vector3.new(p[1], h, p[2]), rng)
		end
	end
	-- A few palms lean out over the sand, clear of the spawn's view of the yacht.
	for _, p in { { -322, 56 }, { -312, 88 }, { -196, 118 }, { -168, 128 }, { -330, 6 } } do
		Flora.palm(hides.Parent :: Instance, Vector3.new(p[1], Shape.height(p[1], p[2]), p[2]), rng)
	end
end

return Greenery
