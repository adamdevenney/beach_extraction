--!strict
-- Garden.luau: the botanical courtyard behind the hotel: landmark tree, fountain, twin curved stairs, upper terrace.
-- Angles run from +X (east) towards +Z (north), so 270 faces inland.

local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Flora = require(script.Parent.Flora)
local Land = require(script.Parent.Land)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local X, Z = Land.GARDEN.x, Land.GARDEN.z
local TERRACE = 14

local Garden = {}

local function buildFloor(model: Model)
	Kit.cyl(model, "Court", X, -3, Z, 48, 0, S.Limestone)
	Kit.cyl(model, "Band", X, -1, Z, 35, 0.06, S.Promenade)
	Kit.cyl(model, "Centre", X, -1, Z, 31, 0.12, S.Limestone)
end

local function buildFountain(model: Model)
	local z = Z + 24
	Build.arcWall(model, "Basin", X, z, 8.5, 1.4, 0, 360, 14, 0, 2.4, S.Limestone)
	Kit.cyl(model, "Water", X, 0.2, z, 8, 1.5, S.Water)
	Kit.cyl(model, "Stem", X, 0, z, 1.3, 7, S.Limestone)
	Kit.cyl(model, "Bowl", X, 5, z, 3.8, 5.8, S.Limestone)
	Kit.cyl(model, "BowlTop", X, 8, z, 2, 8.6, S.Limestone)
	Kit.cyl(model, "Finial", X, 7, z, 0.6, 10.5, S.Limestone)
end

-- A branch or root as a tapering solid between two points.
local function limb(model: Model, name: string, a: Vector3, b: Vector3, thick: number, solid: boolean)
	local style = table.clone(S.Bark)
	style.collide, style.query = solid, solid
	Kit.block(model, name, Vector3.new(thick, thick, (b - a).Magnitude + thick * 0.5), CFrame.lookAt((a + b) / 2, b), style)
end

local function buildTree(model: Model)
	local z = Z - 13
	local rng = Random.new(77)
	model:SetAttribute("VegetationRole", "Landmark")
	Build.arcWall(model, "PlanterS", X, z, 16, 1.6, 200, 340, 9, 0, 2.2, S.Limestone)
	Build.arcWall(model, "PlanterN", X, z, 16, 1.6, 20, 160, 9, 0, 2.2, S.Limestone)
	Kit.cyl(model, "Soil", X, 0, z, 15.2, 1, S.Hedge)
	Kit.cyl(model, "Trunk", X, 0, z, 6, 19, S.Bark)
	Kit.block(model, "TrunkFlare", Vector3.new(12, 11, 10), CFrame.new(X, 5, z) * CFrame.Angles(0, 0.6, 0.08), S.Bark)
	for i = 0, 7 do
		local a = math.rad(i * 45 + rng:NextNumber(-12, 12))
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		limb(
			model,
			`Root{i}`,
			Vector3.new(X, 8, z) + dir * 2.5,
			Vector3.new(X, 0.6, z) + dir * rng:NextNumber(11, 14.5),
			rng:NextNumber(1.8, 2.8),
			true
		)
	end
	for i = 0, 7 do
		local a = math.rad(i * 45 + rng:NextNumber(-14, 14))
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local elbow = Vector3.new(X, rng:NextNumber(20, 25), z) + dir * 12
		local tip = Vector3.new(X, rng:NextNumber(27, 34), z) + dir * rng:NextNumber(22, 31)
		limb(model, `BranchLow{i}`, Vector3.new(X, 15, z) + dir * 2, elbow, 3, false)
		limb(model, `BranchHigh{i}`, elbow, tip, 1.8, false)
		Flora.crown(
			model,
			`Canopy{i}`,
			tip + Vector3.new(0, 2, 0),
			rng:NextNumber(26, 34),
			if i % 2 == 0 then S.Foliage else S.FoliageDark,
			rng
		)
		Flora.crown(
			model,
			`CanopyInner{i}`,
			elbow + Vector3.new(0, 13, 0) + dir * 4,
			rng:NextNumber(22, 28),
			if i % 3 == 0 then S.FoliagePale else S.Foliage,
			rng
		)
	end
	Flora.crown(model, "CanopyTop", Vector3.new(X, 41, z), 36, S.FoliageDark, rng)
end

-- One stair climbs clockwise and one anticlockwise, meeting the terrace on either side of the grotto.
local function buildStairs(model: Model)
	local stairs: { [string]: { number } } = { StairWest = { 200, 232, 238 }, StairEast = { 340, 308, 302 } }
	for name, a in stairs do
		Build.arcSteps(model, name, X, Z, 49, 59, a[1], a[2], TERRACE + 1, -0.4, (TERRACE + 0.4) / (TERRACE + 1), S.Limestone)
		Kit.block(
			model,
			`{name}Landing`,
			Vector3.new(22, TERRACE + 1, 12.5),
			Build.polar(X, Z, 60, a[3]) + Vector3.new(0, TERRACE / 2 - 0.5, 0),
			S.Limestone
		)
		-- Balustrade steps up with the flight on the open side.
		local each = (a[2] - a[1]) / 4
		for i = 1, 4 do
			local top = i * TERRACE / 4 + 3
			Build.arcWall(model, `{name}Rail{i}`, X, Z, 48.6, 0.8, a[1] + each * (i - 1), a[1] + each * i, 1, 0, top, S.Wall)
		end
		local out = if a[2] > a[1] then 1 else -1
		Kit.block(
			model,
			`{name}LandingRail`,
			Vector3.new(0.8, 3.2, 12.5),
			Build.polar(X, Z, 48.9, a[3]) + Vector3.new(0, TERRACE + 1.6, 0),
			S.Wall
		)
		Kit.block(
			model,
			`{name}LandingSide`,
			Vector3.new(14, 3.2, 0.8),
			Build.polar(X, Z, 55.5, a[3] + out * 6.4) + Vector3.new(0, TERRACE + 1.6, 0),
			S.Wall
		)
	end
end

local function buildRetaining(model: Model)
	local top = TERRACE + Metrics.LOW_COVER
	for i, a in { { 197, 231, 6 }, { 245, 261, 3 }, { 279, 295, 3 }, { 309, 343, 6 } } do
		Build.arcWall(model, `Wall{i}`, X, Z, 63, 2, a[1], a[2], a[3], -2, top, S.WallShade)
	end
	-- Grotto mouth under the terrace: the way into the service tunnels.
	Kit.box(model, "GrottoLintel", X - 12, 10, -240, X + 12, top, -235.5, S.Limestone)
	Kit.box(model, "GrottoJambW", X - 12, -2, -240, X - 5, 10, -235.5, S.Limestone)
	Kit.box(model, "GrottoJambE", X + 5, -2, -240, X + 12, 10, -235.5, S.Limestone)
	Build.arch(model, "x", -240, -235.4, X - 5, X + 5, 10, 5, S.Limestone)
	local rng = Random.new(12)
	Flora.vines(Kit.model(model, "GrottoVines"), X - 12, X + 12, -235.5, 1, top, 7, rng)
	for _, deg in { 203, 214, 225, 250, 257, 283, 290, 314, 325, 336 } do
		local edge = Build.polar(X, Z, 62, deg) * CFrame.Angles(0, math.rad(-90), 0) + Vector3.new(0, top, 0)
		Flora.creeper(model, edge, rng:NextNumber(4, 7), 12, rng)
	end
end

local function buildCover(model: Model)
	-- Curved benches and planters interrupt the crossing between the four entrances.
	for i, a in { { 20, 50 }, { 128, 158 }, { 82, 98 } } do
		Build.arcWall(model, `Bench{i}`, X, Z, 40, 2.2, a[1], a[2], 4, 0, Metrics.LOW_COVER, S.Limestone)
	end
	local rng = Random.new(31)
	for _, deg in { 5, 62, 115, 176 } do
		local p = Build.polar(X, Z, 43, deg).Position
		Flora.urn(model, p.X, 0, p.Z, rng)
	end
	-- Upper terrace: a garden pavilion that hides the ridge walk from the villas.
	local pavilion = Kit.model(model, "TeaPavilion")
	for i = 0, 5 do
		local p = Build.polar(28, -266, 8, i * 60).Position
		Kit.cyl(pavilion, `Column{i}`, p.X, 13, p.Z, 0.8, 23, S.Wall)
	end
	Kit.cyl(pavilion, "Base", 28, 12, -266, 10, 14.1, S.Limestone)
	Kit.cyl(pavilion, "Dome", 28, 23, -266, 10, 24.5, S.Wall)
	Kit.cyl(pavilion, "DomeTop", 28, 24.5, -266, 6.5, 26.5, S.Terracotta)
	Kit.cyl(pavilion, "Table", 28, 14, -266, 2.2, 16.6, S.Limestone)
	Kit.box(model, "TerraceWallW", -64, TERRACE, -264, -50, TERRACE + Metrics.LOW_COVER, -262, S.Wall)
end

function Garden.build(ctx: Kit.Ctx)
	local garden = Kit.model(ctx.root, "BotanicalCourtyard")
	buildFloor(Kit.model(garden, "Paving"))
	buildFountain(Kit.model(garden, "Fountain"))
	buildTree(Kit.model(garden, "LandmarkTree"))
	buildStairs(garden)
	buildRetaining(Kit.model(garden, "RetainingWall"))
	buildCover(Kit.model(garden, "Cover"))
end

return Garden
