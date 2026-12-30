--!strict
-- Flora.luau: low-cost plants. Every model says whether it matters to play, so graphics presets can thin the rest.
-- VegetationRole "Concealment" must be kept on every preset. "Decor" may be reduced.

local Kit = require(script.Parent.Kit)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local LEAVES = { S.Foliage, S.FoliageDark, S.FoliagePale }
local SPRIGS = { S.Leaf, S.LeafDark, S.LeafPale }

local Flora = {}

local function plant(parent: Instance, name: string, role: string): Model
	local model = Kit.model(parent, name)
	model:SetAttribute("VegetationRole", role)
	return model
end

local function around(rng: Random, reach: number): Vector3
	local a = rng:NextNumber(0, math.pi * 2)
	return Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(reach * 0.5, reach)
end

function Flora.palm(parent: Instance, at: Vector3, rng: Random)
	local height = rng:NextNumber(13, 30)
	Props.palm(parent, "Palm", at.X, at.Y - 0.5, at.Z, height, rng:NextNumber(3, 17), rng:NextNumber(0, 360));
	(parent:FindFirstChild("Palm") :: Model).Name = `Palm{#parent:GetChildren()}`
end

-- Flattened crowns in overlapping layers, wider than tall.
local function crown(model: Model, name: string, at: Vector3, width: number, style: Kit.Style, rng: Random)
	local size = Vector3.new(width * rng:NextNumber(0.95, 1.2), width * rng:NextNumber(0.45, 0.6), width * rng:NextNumber(0.85, 1.05))
	Kit.blob(
		model,
		name,
		size,
		CFrame.new(at) * CFrame.Angles(rng:NextNumber(-0.18, 0.18), rng:NextNumber(0, 3), rng:NextNumber(-0.18, 0.18)),
		style
	)
end
Flora.crown = crown

-- Spreading broadleaf crown on a solid trunk.
function Flora.tree(parent: Instance, at: Vector3, rng: Random)
	local model = plant(parent, "Tree", "Decor")
	local h, spread = rng:NextNumber(9, 16), rng:NextNumber(9, 15)
	Kit.cyl(model, "Trunk", at.X, at.Y - 1, at.Z, rng:NextNumber(0.6, 1.1), at.Y + h, S.Bark)
	local top = at + Vector3.new(0, h, 0)
	crown(model, "Crown", top + Vector3.new(0, 1.5, 0), spread, LEAVES[rng:NextInteger(1, 2)], rng)
	for i = 1, 3 do
		crown(
			model,
			`Bough{i}`,
			top + around(rng, spread * 0.5) + Vector3.new(0, rng:NextNumber(-2.5, 1.5), 0),
			spread * rng:NextNumber(0.6, 0.85),
			LEAVES[rng:NextInteger(1, 3)],
			rng
		)
	end
end

function Flora.cypress(parent: Instance, at: Vector3, rng: Random)
	local model = plant(parent, "Cypress", "Decor")
	local h = rng:NextNumber(18, 28)
	Kit.cyl(model, "Foot", at.X, at.Y - 1, at.Z, 0.6, at.Y + 3, S.Bark)
	Kit.cyl(model, "Lower", at.X, at.Y + 2, at.Z, 2.1, at.Y + h * 0.6, S.FoliageDark)
	Kit.cyl(model, "Upper", at.X, at.Y + h * 0.6, at.Z, 1.4, at.Y + h * 0.85, S.FoliageDark)
	Kit.cyl(model, "Tip", at.X, at.Y + h * 0.85, at.Z, 0.7, at.Y + h, S.FoliageDark)
end

local function clump(parent: Instance, name: string, role: string, at: Vector3, size: number, styles: { Kit.Style }, rng: Random)
	local model = plant(parent, name, role)
	crown(model, "Heart", at + Vector3.new(0, size * 0.3, 0), size * 1.15, styles[1], rng)
	for i = 1, 2 do
		crown(
			model,
			`Mass{i}`,
			at + around(rng, size * 0.6) + Vector3.new(0, size * 0.15, 0),
			size * rng:NextNumber(0.7, 0.95),
			styles[rng:NextInteger(1, #styles)],
			rng
		)
	end
end

function Flora.bougainvillea(parent: Instance, at: Vector3, rng: Random)
	clump(parent, "Bougainvillea", "Decor", at, rng:NextNumber(3.2, 5), { S.Foliage, S.Bougainvillea, S.Bougainvillea }, rng)
end

-- Taller than a crouched player and passable: gameplay concealment.
function Flora.hide(parent: Instance, at: Vector3, rng: Random)
	clump(parent, "HidingBush", "Concealment", at, rng:NextNumber(6.5, 8), { S.Foliage, S.FoliageDark }, rng)
end

-- Broad tropical leaves fanned from one root.
function Flora.tropical(parent: Instance, at: Vector3, rng: Random)
	local model = plant(parent, "Tropical", "Decor")
	local turn = rng:NextNumber(0, 360)
	for i = 0, 4 do
		local cf = CFrame.new(at) * CFrame.Angles(0, math.rad(turn + i * 72), 0) * CFrame.Angles(math.rad(rng:NextNumber(38, 62)), 0, 0)
		Kit.blob(model, `Leaf{i}`, Vector3.new(1.7, 0.3, 5.5), cf * CFrame.new(0, 0, -2.8), SPRIGS[i % 3 + 1])
	end
end

-- Growth spilling over an edge: a low cushion with uneven trailing strands. `edge` has +X along it and +Z outwards.
function Flora.creeper(parent: Instance, edge: CFrame, width: number, longest: number, rng: Random)
	local flowering = rng:NextNumber() < 0.3
	local base = rng:NextInteger(1, 3)
	Kit.blob(
		parent,
		"Cushion",
		Vector3.new(width * 1.15, 1.2, 1.6),
		edge * CFrame.new(0, 0, 0.2),
		if flowering then S.Bougainvillea else SPRIGS[base]
	)
	local strands = math.max(2, math.floor(width / 1.25))
	for i = 1, strands do
		local drop, w = longest * rng:NextNumber(0.25, 1), rng:NextNumber(1.2, 2)
		local x = width * ((i - 0.5) / strands - 0.5) + rng:NextNumber(-0.4, 0.4)
		local style = if flowering and i % 2 == 0 then S.Bougainvillea else SPRIGS[(base + i) % 3 + 1]
		Kit.block(
			parent,
			"Strand",
			Vector3.new(w, drop, 0.5),
			edge * CFrame.new(x, -drop / 2, 0.35 + i % 3 * 0.12) * CFrame.Angles(0, 0, rng:NextNumber(-0.05, 0.05)),
			style
		)
	end
end

-- Creepers along an edge parallel to X. `out` is the direction the face looks along Z.
function Flora.vines(parent: Instance, x0: number, x1: number, z: number, out: number, y: number, longest: number, rng: Random)
	local x = x0
	while x < x1 - 2 do
		local w = math.min(rng:NextNumber(3, 8), x1 - x)
		Flora.creeper(parent, CFrame.new(x + w / 2, y, z) * CFrame.Angles(0, if out > 0 then 0 else math.pi, 0), w, longest, rng)
		x += w + rng:NextNumber(1.5, 9)
	end
end

-- Half the size of the world-aligned box around a part.
function Flora.extents(part: BasePart): Vector3
	local cf, half = part.CFrame, part.Size / 2
	local x, y, z = cf.XVector * half.X, cf.YVector * half.Y, cf.ZVector * half.Z
	return Vector3.new(
		math.abs(x.X) + math.abs(y.X) + math.abs(z.X),
		math.abs(x.Y) + math.abs(y.Y) + math.abs(z.Y),
		math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z)
	)
end

-- The lowest point of a part that stands over or under a level box, or nil when it is clear of its footprint.
function Flora.lowestOver(part: BasePart, roof: BasePart): number?
	local half, over = Flora.extents(part), Flora.extents(roof)
	local apart = part.Position - roof.Position
	if math.abs(apart.X) < half.X + over.X and math.abs(apart.Z) < half.Z + over.Z then
		return part.Position.Y - half.Y
	end
	return nil
end

-- Vines longer than the drop to a roof below are cut to lie on it. Trimming afterwards leaves the seeded planting as it was.
function Flora.restOn(planting: Instance, top: number, lowestOver: (BasePart) -> number?)
	for _, part in planting:GetDescendants() do
		if not part:IsA("BasePart") or part.Name ~= "Strand" then
			continue
		end
		local low = lowestOver(part)
		if low and low < top and part.Position.Y + Flora.extents(part).Y > top then
			local up = part.CFrame.UpVector
			local cut = (top - low) / up.Y
			part.Size -= Vector3.new(0, cut, 0)
			part.CFrame += up * (cut / 2)
		end
	end
end

function Flora.balcony(parent: Instance, x0: number, x1: number, z: number, out: number, y: number, rng: Random)
	local model = plant(parent, "BalconyPlanting", "Decor")
	Flora.vines(model, x0, x1, z, out, y, 9, rng)
	local x = x0 + rng:NextNumber(0, 10)
	while x < x1 do
		crown(model, "Shrub", Vector3.new(x, y + 0.4, z - out * 1.2), rng:NextNumber(4, 7), LEAVES[rng:NextInteger(1, 3)], rng)
		x += rng:NextNumber(9, 18)
	end
end

-- Terracotta or limestone urn with a small palm, as in the arcade.
function Flora.urn(parent: Instance, x: number, y: number, z: number, rng: Random)
	local model = plant(parent, "Urn", "Decor")
	Kit.cyl(model, "Pot", x, y, z, 1.7, y + Metrics.LOW_COVER, S.Limestone)
	Flora.tropical(model, Vector3.new(x, y + Metrics.LOW_COVER, z), rng)
end

return Flora
