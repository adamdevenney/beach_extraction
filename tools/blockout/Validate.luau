--!strict
-- Validate.luau: static QA for the generated blockout, run in edit mode straight after a build.
-- Checks the Studio contract, spawn/suitcase/extract reachability, reference routes, sightlines and solid overlaps.

local CollectionService = game:GetService("CollectionService")

local Metrics = require(script.Parent.Metrics)

local Validate = {}

export type Report = { passed: { string }, issues: { string }, routes: { [string]: number } }

local SUITCASE_REACH = 12 -- LootService.MAX_LOOT_DISTANCE
local EXTRACT_RADIUS = 14 -- Pier3 radius in Configs/Destinations/Resort.luau
local HRP_HEIGHT = 3 -- HumanoidRootPart centre above the floor (R15)

local solidRay = RaycastParams.new()
solidRay.RespectCanCollide = true
local solidBox = OverlapParams.new()
solidBox.RespectCanCollide = true

local function floorBelow(x: number, fromY: number, z: number, depth: number): RaycastResult?
	return workspace:Raycast(Vector3.new(x, fromY, z), Vector3.new(0, -depth, 0), solidRay)
end

-- Box queries test bounding boxes, which overstate upright cylinders.
local function besideCylinder(part: BasePart, center: Vector3, reach: number): boolean
	if not part:IsA("Part") or part.Shape ~= Enum.PartType.Cylinder or math.abs(part.CFrame.RightVector.Y) < 0.99 then
		return false
	end
	local offset = (part.Position - center) * Vector3.new(1, 0, 1)
	return offset.Magnitude > part.Size.Y / 2 + reach
end

-- Collidable parts (invisible guards included) inside a box.
local function blockers(center: Vector3, size: Vector3): { BasePart }
	return workspace:GetPartBoundsInBox(CFrame.new(center), size, solidBox)
end

local function contract(container: string, name: string): PVInstance?
	local folder = workspace:FindFirstChild(container)
	local node = if folder then folder:FindFirstChild(name) else nil
	return if node and node:IsA("PVInstance") then node else nil
end

local function checkContract(r: Report): (PVInstance?, PVInstance?, PVInstance?)
	local spawnAt, yacht, pier = contract("Spawns", "Beach"), contract("Landmarks", "Yacht"), contract("Extracts", "Pier3")
	local function report(label: string, node: PVInstance?)
		table.insert(if node then r.passed else r.issues, `contract workspace.{label} {if node then "resolves" else "MISSING"}`)
	end
	report("Spawns.Beach", spawnAt)
	report("Landmarks.Yacht", yacht)
	report("Extracts.Pier3", pier)
	for _, pair in { { "Spawns", "Beach" }, { "Landmarks", "Yacht" }, { "Extracts", "Pier3" } } do
		local folder = workspace:FindFirstChild(pair[1])
		local count = 0
		for _, child in (if folder then folder:GetChildren() else {}) do
			count += if child.Name == pair[2] then 1 else 0
		end
		if count > 1 then
			table.insert(r.issues, `{count} instances named {pair[1]}.{pair[2]}: WorldQuery picks an arbitrary one`)
		end
	end
	return spawnAt, yacht, pier
end

local function checkSpawn(r: Report, spawnAt: PVInstance, yacht: PVInstance?)
	local p = spawnAt:GetPivot().Position
	local worst = 0
	for _, o in { Vector3.zero, Vector3.new(4, 0, 4), Vector3.new(-4, 0, 4), Vector3.new(4, 0, -4), Vector3.new(-4, 0, -4) } do
		local stand = p + o + Vector3.new(0, 3, 0) -- RaidService.placeOnBeach offset
		local hit = floorBelow(stand.X, stand.Y, stand.Z, 12)
		local drop = if hit then stand.Y - hit.Position.Y - HRP_HEIGHT else math.huge
		worst = math.max(worst, drop)
	end
	table.insert(if worst < 2 then r.passed else r.issues, `spawn floor: worst drop {string.format("%.1f", worst)} studs after placement`)
	local clutter = blockers(p + Vector3.new(0, 3.5, 0), Vector3.new(10, 5, 10))
	table.insert(if #clutter == 0 then r.passed else r.issues, `spawn clearance (10x5x10): {#clutter} solid parts`)
	if yacht then
		local height = 10
		if yacht:IsA("Model") then
			local _, size = yacht:GetBoundingBox()
			height = size.Y
		end
		local target = yacht:GetPivot().Position + Vector3.new(0, height * 0.35, 0) -- superstructure, not hull
		local eye = p + Vector3.new(0, 8, 0) -- third-person camera height
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		-- Collidable guards stay queryable (the engine ignores CanQuery=false on colliding parts); skip invisible ones.
		local ignore: { Instance } = { yacht }
		params.FilterDescendantsInstances = ignore
		local hit = workspace:Raycast(eye, target - eye, params)
		while hit and hit.Instance.Transparency >= 1 and #ignore < 32 do
			table.insert(ignore, hit.Instance)
			params.FilterDescendantsInstances = ignore
			hit = workspace:Raycast(eye, target - eye, params)
		end
		table.insert(
			if hit then r.issues else r.passed,
			`yacht sightline from spawn camera: {if hit then "blocked by " .. hit.Instance:GetFullName() else "clear"}`
		)
	end
end

local function checkSuitcases(r: Report)
	local seen: { [string]: number } = {}
	for _, inst in CollectionService:GetTagged("CoralSuitcase") do
		local id = inst:GetAttribute("SuitcaseId")
		if type(id) ~= "string" or not inst:IsA("PVInstance") then
			table.insert(r.issues, `CoralSuitcase {inst:GetFullName()} lacks a string SuitcaseId or a pivot`)
			continue
		end
		seen[id] = (seen[id] or 0) + 1
		if not inst:FindFirstChildWhichIsA("ProximityPrompt", true) then
			table.insert(r.issues, `suitcase {id} has no ProximityPrompt`)
		end
		local pivot = (inst :: PVInstance):GetPivot().Position
		local best = math.huge
		for _, o in { Vector3.new(4, 0, 0), Vector3.new(-4, 0, 0), Vector3.new(0, 0, 4), Vector3.new(0, 0, -4) } do
			local hit = floorBelow(pivot.X + o.X, pivot.Y + 2, pivot.Z + o.Z, 10)
			if hit then
				best = math.min(best, (hit.Position + Vector3.new(0, HRP_HEIGHT, 0) - pivot).Magnitude)
			end
		end
		table.insert(
			if best <= SUITCASE_REACH - 2 then r.passed else r.issues,
			`suitcase {id}: nearest stand point {string.format("%.1f", best)} studs (server max {SUITCASE_REACH})`
		)
	end
	for id, count in seen do
		if count > 1 then
			table.insert(r.issues, `{count} suitcases share SuitcaseId {id}: LootService uses the first it finds`)
		end
	end
end

local function checkExtract(r: Report, pier: PVInstance)
	local p = pier:GetPivot().Position
	local reachable, total = 0, 0
	for ring = 4, 12, 4 do
		for a = 0, 330, 30 do
			total += 1
			local x, z = p.X + math.cos(math.rad(a)) * ring, p.Z + math.sin(math.rad(a)) * ring
			local hit = floorBelow(x, p.Y + 4, z, 8)
			if hit and (hit.Position + Vector3.new(0, HRP_HEIGHT, 0) - p).Magnitude <= EXTRACT_RADIUS then
				reachable += 1
			end
		end
	end
	table.insert(
		if reachable >= total / 3 then r.passed else r.issues,
		`extract Pier3: {reachable}/{total} sample points inside the {EXTRACT_RADIUS}-stud radius stand on solid deck`
	)
end

-- Walks a waypoint route: floor continuity, step heights and headroom for a 2x4.2x2 character box.
local function walkRoute(r: Report, name: string, points: { { number } })
	local length, floorY = 0, nil :: number?
	local problems: { [string]: boolean } = {}
	local jumps, lastJump = 0, ""
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local segment = math.sqrt(dx * dx + dz * dz)
		local steps = math.max(1, math.ceil(segment / 1.5))
		length += segment
		for s = 0, steps do
			local x, z = a[1] + dx * s / steps, a[2] + dz * s / steps
			local hit = floorBelow(x, if floorY then floorY + 4 else 12, z, 40)
			if not hit then
				problems[`no floor near ({math.floor(x)}, {math.floor(z)})`] = true
				continue
			end
			local y = hit.Position.Y
			if floorY and y - floorY > Metrics.JUMP_HEIGHT - 1 then
				problems[`unclimbable rise {string.format("%.1f", y - floorY)} near ({math.floor(x)}, {math.floor(z)})`] = true
			elseif floorY and y - floorY > 1.25 then
				jumps += 1
				lastJump = ` (last near {math.floor(x)}, {math.floor(z)})`
			end
			floorY = y
			-- Box spans floor+1.3 .. floor+5.5: 1-stud stair risers (walk-up limit 1.25) must not read as blockers.
			for _, part in blockers(Vector3.new(x, y + 3.4, z), Vector3.new(2, 4.2, 2)) do
				if besideCylinder(part, Vector3.new(x, y, z), 1) then
					continue
				end
				problems[`blocked by {part:GetFullName()} near ({math.floor(x)}, {math.floor(z)})`] = true
			end
		end
	end
	r.routes[name] = length
	local seconds = length / Metrics.WALK_SPEED
	local summary =
		`route {name}: {math.floor(length)} studs, {string.format("%.1f", seconds)}s at {Metrics.WALK_SPEED} studs/s, {jumps} jump-up steps{lastJump}`
	local list = {}
	for p in problems do
		table.insert(list, p)
	end
	table.sort(list)
	if #list == 0 then
		table.insert(r.passed, summary)
	else
		table.insert(r.issues, `{summary}; {#list} problems: {table.concat(list, "; ", 1, math.min(#list, 6))}`)
	end
end

local function axisAligned(part: BasePart): boolean
	local cf = part.CFrame
	return cf.RightVector:FuzzyEq(Vector3.xAxis, 1e-3) and cf.UpVector:FuzzyEq(Vector3.yAxis, 1e-3)
end

-- Solid, visible, axis-aligned blocks that interpenetrate (z-fighting and wasted collision).
local function checkOverlaps(r: Report, roots: { Instance })
	local boxes: { { part: BasePart, lo: Vector3, hi: Vector3 } } = {}
	for _, root in roots do
		for _, d in root:GetDescendants() do
			if
				d:IsA("Part")
				and d.Shape == Enum.PartType.Block
				and d.CanCollide
				and d.Transparency < 1
				and d:GetAttribute("AllowOverlap") ~= true
				and axisAligned(d)
			then
				local half = d.Size / 2
				table.insert(boxes, { part = d, lo = d.Position - half, hi = d.Position + half })
			end
		end
	end
	local hits = {}
	local eps = 0.05
	for i = 1, #boxes do
		local a = boxes[i]
		for j = i + 1, #boxes do
			local b = boxes[j]
			if
				a.lo.X < b.hi.X - eps
				and b.lo.X < a.hi.X - eps
				and a.lo.Y < b.hi.Y - eps
				and b.lo.Y < a.hi.Y - eps
				and a.lo.Z < b.hi.Z - eps
				and b.lo.Z < a.hi.Z - eps
			then
				table.insert(hits, `{a.part:GetFullName()} x {b.part:GetFullName()}`)
			end
		end
	end
	local summary = `solid overlaps among {#boxes} axis-aligned blocks: {#hits}`
	if #hits == 0 then
		table.insert(r.passed, summary)
	else
		table.insert(r.issues, `{summary}: {table.concat(hits, "; ", 1, math.min(#hits, 8))}`)
	end
end

function Validate.run(roots: { Instance }): Report
	local r: Report = { passed = {}, issues = {}, routes = {} }
	local spawnAt, yacht, pier = checkContract(r)
	if spawnAt then
		checkSpawn(r, spawnAt, yacht)
	end
	checkSuitcases(r)
	if pier then
		checkExtract(r, pier)
	end
	for name, points in Metrics.Routes :: { [string]: { { number } } } do
		walkRoute(r, name, points)
	end
	checkOverlaps(r, roots)
	return r
end

return Validate
