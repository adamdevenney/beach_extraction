--!strict
--!native
-- Ground.luau: writes the island and the ocean as terrain, and walls the open coast with invisible guards.
-- Owns the whole Terrain. Refuses to run over terrain it did not make.

local Kit = require(script.Parent.Kit)
local Land = require(script.Parent.Land)
local Shape = require(script.Parent.Shape)

local Ground = {}

local OWNED = "ResortIsland" -- not GeneratedBy: clear() destroys anything carrying that
local SLOTS_OWNED = "ResortIslandSlots" -- outlives clear(), because material slots do too
local CELL = 4
local REGION = { x0 = -480, x1 = 400, z0 = -560, z1 = 240, y0 = -48, y1 = 80 }
local OCEAN = 1536
local SEA, SEABED = -9, -26
-- For smooth materials the surface sits this far above the height a voxel's occupancy describes (measured in Studio). Water sits exactly on it.
local SURFACE_OFFSET = 2

-- Private material slots, so the default terrain materials keep their colours.
local FIRST_SLOT = 40
local MATERIALS: { { any } } = {
	{ "Path", Enum.Material.Limestone, Color3.fromRGB(192, 169, 130) },
	{ "Lawn", Enum.Material.LeafyGrass, Color3.fromRGB(104, 124, 62) },
	{ "Jungle", Enum.Material.LeafyGrass, Color3.fromRGB(66, 92, 42) },
	{ "Cliff", Enum.Material.Rock, Color3.fromRGB(178, 168, 150) },
	{ "Sand", Enum.Material.Sand, Color3.fromRGB(232, 206, 158) },
	{ "WetSand", Enum.Material.Sand, Color3.fromRGB(206, 182, 138) },
	{ "Reef", Enum.Material.Rock, Color3.fromRGB(92, 110, 98) },
}

-- The builder owns the ocean, so it also sets how it looks. LeafyGrass keeps blades of grass off the paths.
local WATER: { [string]: Color3 | number } =
	{ WaterColor = Color3.fromRGB(12, 96, 110), WaterTransparency = 0.7, WaterReflectance = 0.6, WaterWaveSize = 0.12 }

local terrain = workspace.Terrain

function Ground.clear()
	if terrain:GetAttribute(OWNED) then
		terrain:Clear()
		terrain:SetAttribute(OWNED, nil)
	end
end

local function prepareSlots(): { [string]: number }
	local slots = {}
	for i, m in MATERIALS do
		local slot = FIRST_SLOT + i - 1
		local found = terrain:GetMaterialSlot(slot)
		assert(
			found == nil or terrain:GetAttribute(SLOTS_OWNED),
			`[ResortBlockout] terrain slot {slot} is already used by another material`
		)
		terrain:SetMaterialSlot(slot, m[2], "", m[3])
		slots[m[1]] = slot
	end
	terrain:SetAttribute(SLOTS_OWNED, true)
	return slots
end

local function fillOcean()
	local tile = 512
	for x = -OCEAN, OCEAN - tile, tile do
		for z = -OCEAN, OCEAN - tile, tile do
			local cx, cz = x + tile / 2, z + tile / 2
			terrain:FillBlock(CFrame.new(cx, -46, cz), Vector3.new(tile, 36, tile), Enum.Material.Sand)
			terrain:FillBlock(CFrame.new(cx, (SEABED + SEA) / 2, cz), Vector3.new(tile, SEA - SEABED, tile), Enum.Material.Water)
		end
		task.wait()
	end
end

local CORE = 2.5
-- The surface bulges SURFACE_OFFSET past the last solid cell sideways too, so cells this far out would show through a wall.
local BESIDE = CELL / 2 + SURFACE_OFFSET + 0.5

-- The ground level under the floor and the roof height when this column passes through a void, and whether it is only
-- beside one. Rock is uneven by up to a stud, so it is kept deeper under the slab than at the mouths.
local function voidAt(x: number, z: number): (number?, number?, boolean)
	for _, margin in { CORE, BESIDE } do
		for _, v in Land.VOIDS do
			if x > v[1] - margin and x < v[4] + margin and z > v[3] - margin and z < v[6] + margin then
				local inside = x > v[1] and x < v[4] and z > v[3] and z < v[6]
				return v[2] - (if inside then 2 else 1), v[5], margin == BESIDE
			end
		end
	end
	return nil, nil, false
end

local function writeStrip(x0: number, x1: number, slots: { [string]: number })
	local nx, ny, nz = (x1 - x0) / CELL, (REGION.y1 - REGION.y0) / CELL, (REGION.z1 - REGION.z0) / CELL
	type Column = { { number } }
	type Strip = { Column }
	local material, solid, liquid = table.create(nx) :: Strip, table.create(nx) :: Strip, table.create(nx) :: Strip
	for i = 1, nx do
		local x = x0 + (i - 0.5) * CELL
		local mi, si, li = table.create(ny) :: Column, table.create(ny) :: Column, table.create(ny) :: Column
		for j = 1, ny do
			mi[j], si[j], li[j] = table.create(nz, 0), table.create(nz, 0), table.create(nz, 0)
		end
		for k = 1, nz do
			local z = REGION.z0 + (k - 0.5) * CELL
			local h, mat = Shape.sample(x, z)
			local slope = math.max(math.abs(Shape.height(x + 3, z) - h), math.abs(Shape.height(x, z + 3) - h)) / 3
			if slope > 1.15 and mat ~= "Path" and h > SEA then
				mat = "Cliff"
			end
			local slot, under = slots[mat], if h > SEA and mat ~= "Sand" then slots.Cliff else slots.Sand
			local floorY, roofY, beside = voidAt(x, z)
			if floorY and beside and h <= floorY + 2 then
				floorY, roofY = nil, nil -- open ground at a mouth
			end
			for j = 1, ny do
				local base = REGION.y0 + (j - 1) * CELL
				local top = h
				local ceiling = if beside then base + CELL / 2 else base
				if floorY and roofY and base + CELL / 2 > floorY and ceiling < roofY + 2.5 then
					top = floorY
				elseif floorY and base + CELL / 2 <= floorY then
					top = math.min(h, floorY)
				end
				local full = math.clamp((top - SURFACE_OFFSET - base) / CELL, 0, 1)
				si[j][k] = full
				mi[j][k] = if full <= 0 then 0 elseif h - base < 12 then slot else under
				li[j][k] = if top < SEA then math.clamp((SEA - base) / CELL, 0, 1) else 0
			end
		end
		material[i], solid[i], liquid[i] = mi, si, li
	end
	terrain:WriteVoxelChannels(Region3.new(Vector3.new(x0, REGION.y0, REGION.z0), Vector3.new(x1, REGION.y1, REGION.z1)), CELL, {
		SolidMaterialIndex = material,
		SolidOccupancy = solid,
		LiquidOccupancy = liquid,
	})
end

function Ground.write()
	if not terrain:GetAttribute(OWNED) then
		assert(terrain:CountCells() == 0, "[ResortBlockout] the place has terrain this builder did not make. Clear or move it first")
	end
	terrain:Clear()
	terrain:SetAttribute(OWNED, true)
	local slots = prepareSlots()
	for property, value in WATER do
		(terrain :: any)[property] = value
	end
	fillOcean()
	for x = REGION.x0, REGION.x1 - 1, 40 do
		writeStrip(x, x + 40, slots)
		task.wait()
	end
end

-- Along cliffs the guard stands just inside the edge. Along beaches it stands out in the shallows.
function Ground.buildGuards(root: Instance)
	local model = Kit.model(root, "CoastGuards")
	local open = Land.OPEN_COAST
	local line: { Vector3 } = {}
	local span = Shape.curve(Land.COAST, true, 3)
	for i = (open.first - 1) * 3 + 1, (open.last - 1) * 3 + 1 do
		local a, b = span[i - 1], span[i + 1]
		local dir = Vector3.new(b[1] - a[1], 0, b[2] - a[2]).Unit
		local inland = Vector3.new(dir.Z, 0, -dir.X)
		local p = Vector3.new(span[i][1], 0, span[i][2])
		if Shape.coast(p.X + inland.X * 2, p.Z + inland.Z * 2) < 0 then
			inland = -inland
		end
		local shift = -9 + 18 * math.clamp(span[i][3], 0, 1)
		table.insert(line, p + inland * shift)
	end
	table.insert(line, 1, Vector3.new(open.from[1], 0, open.from[2]))
	table.insert(line, Vector3.new(open.to[1], 0, open.to[2]))
	for i = 1, #line - 1 do
		local a, b = line[i], line[i + 1]
		local mid = (a + b) / 2
		local y = math.max(Shape.height(a.X, a.Z), Shape.height(b.X, b.Z), Shape.height(mid.X, mid.Z))
		Kit.block(
			model,
			`Guard{i}`,
			Vector3.new(1.5, y + 54, (b - a).Magnitude + 1.5),
			CFrame.lookAt(mid, b) + Vector3.new(0, (y + 26) / 2 - 1, 0),
			Kit.S.Guard
		)
	end
end

-- Land above water inside the coast, in square studs.
function Ground.area(): number
	local cells = 0
	for x = REGION.x0, REGION.x1, 8 do
		for z = REGION.z0, REGION.z1, 8 do
			cells += if Shape.coast(x, z) > 0 then 1 else 0
		end
	end
	return cells * 64
end

return Ground
