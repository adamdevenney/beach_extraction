--!strict
-- Clearance.luau: finds terrain showing through floors and tunnels, and faults in the hotel roofs. Changes nothing.
-- Terrain reaches about 2 studs past its last solid voxel, so a height that looks right in Land.luau can still intrude.

local Arrival = require(script.Parent.Arrival)
local Flora = require(script.Parent.Flora)
local Land = require(script.Parent.Land)

local Clearance = {}

local SPACING = 1.5
local HEADROOM = 5
local TOLERANCE = 0.3 -- soil over an outdoor edge
local MIN_WIDTH = 1.6

local terrain = workspace.Terrain
local ray = RaycastParams.new()
ray.FilterType = Enum.RaycastFilterType.Include
ray.FilterDescendantsInstances = { terrain }
ray.IgnoreWater = true

local function isSolid(at: Vector3): boolean
	local cell = Vector3.new(math.floor(at.X / 4), math.floor(at.Y / 4), math.floor(at.Z / 4)) * 4
	local _, occupancy = terrain:ReadVoxels(Region3.new(cell, cell + Vector3.one * 4), 4)
	return occupancy[1][1][1] > 0.6
end

-- How far terrain rises above a walkable point. HEADROOM when the point is buried.
local function rise(at: Vector3): number
	local up = Vector3.new(0, HEADROOM, 0)
	local hit = workspace:Raycast(at + up, -up, ray)
	if hit then
		return hit.Position.Y - at.Y
	end
	return if isSolid(at + Vector3.new(0, 2, 0)) then HEADROOM else 0
end

local function floors(root: Instance): { { part: Part, half: Vector3, frame: CFrame } }
	local found = {}
	for _, d in root:GetDescendants() do
		if not d:IsA("Part") or not d.CanCollide or d.Transparency >= 1 or d.Material == Enum.Material.Rock then
			continue
		end
		local size = d.Size
		if d.Shape == Enum.PartType.Cylinder and math.abs(d.CFrame.RightVector.Y) > 0.99 and size.Y >= 6 then
			table.insert(found, { part = d, half = Vector3.new(size.Y, size.X, size.Y) / 2, frame = CFrame.new(d.Position) })
		elseif d.Shape == Enum.PartType.Block and d.CFrame.UpVector.Y > 0.99 and math.min(size.X, size.Z) >= MIN_WIDTH then
			table.insert(found, { part = d, half = size / 2, frame = d.CFrame })
		end
	end
	return found
end

local function checkFloors(root: Instance, issues: { string }): number
	local list = floors(root)
	for n, floor in list do
		local worst, where = 0, Vector3.zero
		local half, round = floor.half, floor.part.Shape == Enum.PartType.Cylinder
		for x = -half.X + 0.3, half.X - 0.3, SPACING do
			for z = -half.Z + 0.3, half.Z - 0.3, SPACING do
				if round and x * x + z * z > (half.X - 0.3) ^ 2 then
					continue
				end
				local at = floor.frame * Vector3.new(x, half.Y, z)
				local height = rise(at)
				if height > worst then
					worst, where = height, at
				end
			end
		end
		if worst > TOLERANCE then
			table.insert(
				issues,
				`terrain rises {string.format("%.1f", worst)} through {floor.part:GetFullName()} near ({math.floor(where.X)}, {math.floor(
					where.Z
				)})`
			)
		end
		if n % 100 == 0 then
			task.wait()
		end
	end
	return #list
end

-- Inside a tunnel nothing is tolerated: every sideways, upward and downward view must meet the shell before terrain.
local function checkVoids(issues: { string }): number
	local probes = 0
	for name, v in Land.VOIDS do
		local seen = 0
		for x = v[1] + 1, v[4] - 1, 2 do
			for z = v[3] + 1, v[6] - 1, 2 do
				for y = v[2] + 1, v[5] - 1, 3 do
					local at = Vector3.new(x, y, z)
					probes += 1
					for _, reach in
						{
							Vector3.new(v[1] - 0.05 - x, 0, 0),
							Vector3.new(v[4] + 0.05 - x, 0, 0),
							Vector3.new(0, 0, v[3] - 0.05 - z),
							Vector3.new(0, 0, v[6] + 0.05 - z),
							Vector3.new(0, v[2] - 0.05 - y, 0),
							Vector3.new(0, v[5] + 0.05 - y, 0),
						}
					do
						if workspace:Raycast(at, reach, ray) then
							seen += 1
						end
					end
					if isSolid(at) then
						seen += 1
					end
				end
			end
		end
		if seen > 0 then
			table.insert(issues, `terrain shows inside {name} from {seen} probes`)
		end
		task.wait()
	end
	return probes
end

-- The canopy's two pieces must not share a face, and nothing hanging above it or the level-2 slab may show underneath.
local function checkRoofs(root: Instance, passed: { string }, issues: { string })
	local forecourt, hotel = root:FindFirstChild("Forecourt"), root:FindFirstChild("Hotel")
	local canopy = forecourt and forecourt:FindFirstChild("Canopy") -- tree crowns are also named Canopy
	local slab, front = canopy and canopy:FindFirstChild("Slab"), canopy and canopy:FindFirstChild("RoundFront")
	local level2 = hotel and hotel:FindFirstChild("Level2Slab", true)
	if not canopy or not slab or not front or not level2 then
		table.insert(issues, "hotel roofs MISSING")
		return
	end
	assert(slab:IsA("BasePart") and front:IsA("BasePart") and level2:IsA("BasePart"))
	-- The front is a cylinder on its side, so its height is its X size.
	local top, under = front.Position.Y + front.Size.X / 2, front.Position.Y - front.Size.X / 2
	if slab.Position.Y + slab.Size.Y / 2 > top - 0.01 or slab.Position.Y - slab.Size.Y / 2 < under + 0.01 then
		table.insert(issues, "reception canopy: slab and rounded front share a face and will flicker")
	end
	local ceiling = level2.Position.Y - level2.Size.Y / 2
	local floor = level2.Position.Y + level2.Size.Y / 2
	local throughCanopy, throughSlab = 0, 0
	for _, part in root:GetDescendants() do
		if not part:IsA("BasePart") or part:IsDescendantOf(canopy) then
			continue
		end
		local high = part.Position.Y + Flora.extents(part).Y
		local low = Arrival.lowestOverCanopy(part)
		if low and low < Arrival.CANOPY_UNDERSIDE and high > Arrival.CANOPY_TOP then
			throughCanopy += 1
		end
		local below = if part.Name == "Strand" then Flora.lowestOver(part, level2) else nil
		if below and below < ceiling - 0.05 and high > floor + 0.05 then
			throughSlab += 1
		end
	end
	table.insert(if throughCanopy == 0 then passed else issues, `reception canopy: {throughCanopy} parts pass through it`)
	table.insert(if throughSlab == 0 then passed else issues, `arcade and hotel ceiling: {throughSlab} vines pass through them`)
end

-- Yields.
function Clearance.run(root: Instance): ({ string }, { string })
	local issues: { string } = {}
	local checked = checkFloors(root, issues)
	local probes = checkVoids(issues)
	local passed = { `terrain clearance: {checked} floors and {probes} points inside covered routes checked` }
	checkRoofs(root, passed, issues)
	return passed, issues
end

return Clearance
