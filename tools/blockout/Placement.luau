--!strict
-- Placement.luau: arrival points and loot containers on top of the finished resort. Adds nothing to the level geometry.
-- Can be rebuilt alone with ResortBlockout.place(), which leaves everything else untouched.

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")

local Kit = require(script.Parent.Kit)
local Metrics = require(script.Parent.Metrics)

local C = Metrics.Color
local Y = Metrics.Y

local Placement = {}

-- Studio contract (SpawnWorld.luau). workspace.Spawns.Beach is the ninth point and is built by Beach.luau.
-- { SpawnId, Area, x, ground, z, look towards x, z }
local SPAWNS: { { any } } = {
	{ "BeachNorth", "Beach", -240, Y.Beach, 100, -150, 98 },
	{ "Forecourt", "Reception", -164, Y.Plaza, -24, -120, -31 },
	{ "TownRoad", "Reception", -136, Y.Plaza, -106, -136, -60 },
	{ "ReceptionDesk", "Reception", -82, Y.Plaza, -62, -70, -40 },
	{ "BreakfastHall", "Hotel", 2, Y.Plaza, -36, -24, -20 },
	{ "PumpHouse", "Maintenance", 75, Y.Plaza, -71, 75, -40 },
	{ "PromenadeWest", "BeachClub", -60, Y.Plaza, 105, 30, 108 },
	{ "PromenadeEast", "Marina", 48, Y.Plaza, 104, 100, 80 },
}

-- Studio contract (LootWorld.luau). { ContainerId, Location, kind, x, ground, z, degrees }
local CONTAINERS: { { any } } = {
	{ "Beach1", "Beach", "Cooler", -285, Y.Beach, 12, 20 },
	{ "Beach2", "Beach", "Suitcase", -264, Y.Beach, 103, 75 },
	{ "Beach3", "Beach", "Cooler", -205, Y.Beach, 88, -15 },
	{ "Beach4", "Beach", "Suitcase", -178, Y.Beach, 4, 40 },
	{ "Club1", "BeachClub", "Cooler", -144, Y.Terrace, 18, 0 },
	{ "Club2", "BeachClub", "Suitcase", -128, Y.Terrace, 87, 25 },
	{ "Club3", "BeachClub", "Trunk", -107, Y.Terrace, 84, 90 },
	{ "Club4", "BeachClub", "Cooler", -104, Y.Terrace, 65, 90 },
	{ "Club5", "BeachClub", "Cooler", 64, Y.Plaza, 80.3, 0 },
	{ "Reception1", "Reception", "Trunk", -108, Y.Plaza, -66, 8 },
	{ "Reception2", "Reception", "Suitcase", -94, Y.Plaza, -55, 70 },
	{ "Reception3", "Reception", "Suitcase", -46, Y.Plaza, -34, 100 },
	{ "Reception4", "Reception", "Trunk", -68, Y.Plaza, -61, 0 },
	{ "Hotel1", "Hotel", "Suitcase", -37, Y.Plaza, -27, 15 },
	{ "Hotel2", "Hotel", "Trunk", 1, Y.Plaza, -54, 0 },
	{ "Hotel3", "Hotel", "Toolbox", 13, Y.Plaza, -17, 0 },
	{ "Hotel4", "Hotel", "Trunk", -38, Y.Plaza, -49, 90 },
	{ "Hotel5", "Hotel", "Suitcase", 40, Y.Plaza, -9, 20 },
	{ "Service1", "Maintenance", "Toolbox", -32, Y.Plaza, -67.2, 0 },
	{ "Service2", "Maintenance", "Toolbox", 24.5, Y.Plaza, -41.2, 0 },
	{ "Service3", "Maintenance", "Toolbox", 95, Y.Plaza, -24, 90 },
	{ "Service4", "Maintenance", "Toolbox", 108.5, Y.Plaza, -77, 0 },
	{ "Service5", "Maintenance", "Toolbox", 169, Y.Dock, -76, 90 },
	{ "Marina1", "Marina", "Toolbox", 128, Y.Plaza, 14.5, 0 },
	{ "Marina2", "Marina", "Suitcase", 128, Y.Plaza, 58.5, 0 },
	{ "Marina3", "Marina", "Trunk", 208, Y.Pier, 110, 0 },
	{ "Marina4", "Marina", "Suitcase", 226, Y.Pier, 74, 15 },
	{ "Marina5", "Marina", "Toolbox", 231, Y.Walkway, -55, 0 },
}

local KINDS: { [string]: { label: string, size: Vector3, color: Color3 } } = {
	Suitcase = { label = "Suitcase", size = Vector3.new(2.6, 1, 1.8), color = Color3.fromRGB(120, 86, 68) },
	Trunk = { label = "Luggage trunk", size = Vector3.new(3.2, 1.8, 1.8), color = C.Petrol },
	Cooler = { label = "Cool box", size = Vector3.new(2.4, 1.6, 1.6), color = C.White },
	Toolbox = { label = "Maintenance box", size = Vector3.new(2.8, 1.6, 1.4), color = C.Steel },
}

local INTERIOR: Kit.Style = { color = Color3.fromRGB(38, 34, 32), collide = false, query = false }
local LID_HEIGHT = 0.3

local function buildContainer(parent: Instance, id: string, location: string, kindName: string, at: CFrame)
	local kind = KINDS[kindName]
	local model = Kit.model(parent, id)
	local body = Kit.block(model, "Body", kind.size, at * CFrame.new(0, kind.size.Y / 2, 0), { color = kind.color })
	local top = at * CFrame.new(0, kind.size.Y, 0)
	Kit.block(model, "Interior", Vector3.new(kind.size.X - 0.4, 0.06, kind.size.Z - 0.4), top * CFrame.new(0, 0.03, 0), INTERIOR)
	Kit.block(model, "Lid", Vector3.new(kind.size.X + 0.1, LID_HEIGHT, kind.size.Z + 0.1), top * CFrame.new(0, LID_HEIGHT / 2, 0), {
		color = kind.color:Lerp(Color3.new(), 0.2),
		collide = false,
		query = false,
	})
	model.PrimaryPart = body
	model:SetAttribute("ContainerId", id)
	model:SetAttribute("Location", location)
	CollectionService:AddTag(model, "LootContainer")
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText, prompt.ObjectText = "Open", kind.label
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8 -- server allows 12 from the pivot
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
end

function Placement.clear(spawns: Instance, root: Instance?)
	local loot = if root then root:FindFirstChild("Loot") else nil
	if loot then
		loot:Destroy()
	end
	for _, child in spawns:GetChildren() do
		if child:GetAttribute(Kit.ATTR) == Kit.TAG and CollectionService:HasTag(child, "SpawnPoint") then
			child:Destroy()
		end
	end
end

function Placement.build(spawns: Instance, root: Instance)
	Placement.clear(spawns, root)
	local loot = Kit.model(root, "Loot")
	for _, c in CONTAINERS do
		buildContainer(loot, c[1], c[2], c[3], CFrame.new(c[4], c[5], c[6]) * CFrame.Angles(0, math.rad(c[7]), 0))
	end
	for _, s in SPAWNS do
		local at = Vector3.new(s[3], s[4] + 0.5, s[5])
		local marker = Kit.block(spawns, s[1], Vector3.new(4, 1, 4), CFrame.lookAt(at, Vector3.new(s[6], at.Y, s[7])), Kit.S.Guard)
		marker.CanCollide = false
		marker:SetAttribute(Kit.ATTR, Kit.TAG)
		marker:SetAttribute("SpawnId", s[1])
		marker:SetAttribute("Area", s[2])
		CollectionService:AddTag(marker, "SpawnPoint")
	end
end

-- Whether a character can walk from `from` to within reach of `to`.
local function walkable(from: Vector3, to: Vector3): boolean
	local path = PathfindingService:CreatePath({ AgentRadius = 1.5, AgentHeight = 5, AgentCanJump = true })
	for _, o in { Vector3.new(4, 0, 0), Vector3.new(-4, 0, 0), Vector3.new(0, 0, 4), Vector3.new(0, 0, -4) } do
		local ok = pcall(function()
			path:ComputeAsync(from, to + o)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			return true
		end
	end
	return false
end

-- Yields. Containers must sit on the ground without touching anything, and every place must be reachable on foot.
function Placement.validate(): ({ string }, { string })
	local passed, issues = {}, {}
	local solid = OverlapParams.new()
	solid.RespectCanCollide = true
	local beach = (workspace :: any).Spawns.Beach.Position + Vector3.new(0, 2, 0)
	local extract = (workspace :: any).Extracts.Pier3:GetPivot().Position + Vector3.new(0, 2, 0)

	local containers = CollectionService:GetTagged("LootContainer")
	for _, model in containers do
		local body = (model :: Model).PrimaryPart :: BasePart
		solid.FilterDescendantsInstances = { model }
		local ray = RaycastParams.new()
		ray.RespectCanCollide = true
		ray.FilterDescendantsInstances = { model }
		local foot = body.Position - Vector3.new(0, body.Size.Y / 2, 0)
		local ground = workspace:Raycast(foot + Vector3.new(0, 0.5, 0), Vector3.new(0, -1, 0), ray)
		if not ground or math.abs(ground.Position.Y - foot.Y) > 0.05 then
			table.insert(issues, `container {model.Name} is not resting on the ground`)
		end
		for _, part in workspace:GetPartBoundsInBox(body.CFrame * CFrame.new(0, 0.1, 0), body.Size, solid) do
			table.insert(issues, `container {model.Name} overlaps {part:GetFullName()}`)
		end
		if not walkable(beach, body.Position) then
			table.insert(issues, `container {model.Name} cannot be reached on foot`)
		end
	end
	local markers = CollectionService:GetTagged("SpawnPoint")
	solid.FilterDescendantsInstances = {}
	for _, marker in markers do
		local at = (marker :: BasePart).Position + Vector3.new(0, 3, 0) -- SpawnWorld.STAND_HEIGHT
		for _, part in workspace:GetPartBoundsInBox(CFrame.new(at) * (marker :: BasePart).CFrame.Rotation, Vector3.new(5, 4.5, 5), solid) do
			table.insert(issues, `spawn {marker.Name} is blocked by {part:GetFullName()}`)
		end
		if not walkable(at, extract) then
			table.insert(issues, `spawn {marker.Name} has no route to the extraction`)
		end
	end
	table.insert(passed, `placement: {#containers} containers and {#markers + 1} arrival points checked`)
	return passed, issues
end

return Placement
