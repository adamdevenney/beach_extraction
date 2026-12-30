--!strict
-- Survey.luau: measures the island: size, instance counts, and walking distance from every district to Pier 3.
-- Distances come from Studio pathfinding. Times assume WALK_SPEED with no stops, so real play takes longer.

local PathfindingService = game:GetService("PathfindingService")

local Ground = require(script.Parent.Ground)
local Metrics = require(script.Parent.Metrics)
local Shape = require(script.Parent.Shape)

local Survey = {}

local PLACES: { { any } } = {
	{ "BeachSpawn", -250, 30 },
	{ "ShoppingStreetWest", -309, -124 },
	{ "ArcadeVilla", -196, -232 },
	{ "TowerVilla", -284, -264 },
	{ "CourtVilla", -210, -302 },
	{ "RoofVilla", -96, -362 },
	{ "CliffLookout", -4, -426 },
	{ "UpperTerrace", 40, -258 },
	{ "Courtyard", -45, -165 },
	{ "StaffQuarters", 116, -150 },
	{ "Spa", 190, -300 },
	{ "Cove", 160, -350 },
	{ "HotelRoof", 65, -57 },
}

-- Standing point on the highest walkable surface, ignoring plants and guards.
local function stand(x: number, z: number): Vector3
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	local hit = workspace:Raycast(Vector3.new(x, 70, z), Vector3.new(0, -110, 0), params)
	return if hit then hit.Position + Vector3.new(0, 2.5, 0) else Vector3.new(x, Shape.height(x, z) + 2.5, z)
end

function Survey.walk(from: Vector3, to: Vector3): number?
	local path = PathfindingService:CreatePath({ AgentRadius = 1.5, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 8 })
	local ok = pcall(function()
		path:ComputeAsync(from, to)
	end)
	if not ok or path.Status ~= Enum.PathStatus.Success then
		return nil
	end
	local length, last = 0, from
	for _, w in path:GetWaypoints() do
		length += (w.Position - last).Magnitude
		last = w.Position
	end
	return length
end

-- Yields. Returns readable lines, and one issue per place with no route to Pier 3.
function Survey.run(root: Instance): ({ string }, { string })
	local lines, issues = {}, {}
	local xMin, xMax, zMin, zMax = math.huge, -math.huge, math.huge, -math.huge
	for x = -480, 400, 4 do
		for z = -560, 240, 4 do
			if Shape.coast(x, z) > 0 then
				xMin, xMax, zMin, zMax = math.min(xMin, x), math.max(xMax, x), math.min(zMin, z), math.max(zMax, z)
			end
		end
	end
	table.insert(lines, `island: {xMax - xMin} x {zMax - zMin} studs, {math.floor(Ground.area() / 1000)}k square studs of land`)
	local pier = (workspace :: any).Extracts.Pier3:GetPivot().Position + Vector3.new(0, 2.5, 0)
	local function measure(label: string, from: Vector3, to: Vector3)
		local length = Survey.walk(from, to)
		if length then
			table.insert(lines, `{label}: {math.floor(length)} studs, {string.format("%.0f", length / Metrics.WALK_SPEED)}s`)
		else
			table.insert(issues, `{label}: no walking route`)
		end
	end
	for _, p in PLACES do
		measure(`{p[1]} to Pier 3`, stand(p[2], p[3]), pier)
	end
	measure("across, west to east (Tower villa to Spa)", stand(-284, -264), stand(190, -300))
	measure("across, north to south (Beach to Cliff lookout)", stand(-250, 30), stand(-4, -426))
	local sites = root:FindFirstChild("FutureSites")
	for _, site in if sites then sites:GetChildren() else {} do
		if not Survey.walk(pier, (site :: BasePart).Position + Vector3.new(0, 2, 0)) then
			table.insert(issues, `future site {site.Name}: no walking route`)
		end
	end
	return lines, issues
end

return Survey
