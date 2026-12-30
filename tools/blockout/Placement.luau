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

-- Studio contract (SpawnWorld.luau). workspace.Spawns.Beach is one more point, built by Beach.luau.
-- { SpawnId, Area, x, ground, z, look towards x, z }. Chosen by searching the map for cover without a view of each other,
-- so run validate() after moving anything: it lists the pairs that can see each other. Ground is approximate.
local SPAWNS: { { any } } = {
	{ "BeachNorth", "Beach", -271, Y.Beach, 87, -241, 87 },
	{ "Forecourt", "Reception", -152, Y.Plaza, -36, -122, -36 },
	{ "TownRoad", "Reception", -125, Y.Plaza, -95, -125, -65 },
	{ "ReceptionDesk", "Reception", -75, Y.Plaza, -61, -45, -61 },
	{ "BreakfastHall", "Hotel", 3, Y.Plaza, -38, -8, -10 },
	{ "PumpHouse", "Maintenance", 75, Y.Plaza, -77, 75, -47 },
	{ "PromenadeWest", "BeachClub", -80, Y.Plaza, 112, -50, 112 },
	{ "PromenadeEast", "Marina", 50, Y.Plaza, 113, 50, 83 },
	{ "StreetWest", "Shops", -308, 1.5, -154, -280, -143 },
	{ "RearAlley", "Shops", -194, 0, -131, -164, -131 },
	{ "VillaArcadeDrive", "Villas", -164, 9.4, -230, -136, -219 },
	{ "VillaTowerDrive", "Villas", -289, 21.9, -232, -261, -221 },
	{ "VillaCourtDrive", "Villas", -215, 28, -330, -204, -302 },
	{ "VillaRoofDrive", "Villas", -128, 21.8, -382, -98, -382 },
	{ "UpperTerraceWest", "Garden", -60, 13.8, -275, -30, -275 },
	{ "CourtyardWest", "Garden", -65, -0.4, -184, -37, -173 },
	{ "RidgeEast", "Garden", 68, 13.9, -319, 57, -291 },
	{ "CliffLookout", "Garden", -34, 21, -403, -62, -414 },
	{ "StaffDormitory", "Staff", 94, -0.4, -134, 66, -145 },
	{ "StaffYardEast", "Staff", 190, 0.1, -209, 190, -179 },
	{ "SpaTerrace", "Spa", 180, 20, -311, 152, -322 },
	{ "CoveEast", "Spa", 230, 8.2, -346, 209, -367 },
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
	{ "HotelRoof1", "Hotel", "Trunk", 60, 40.5, -56, 0 },
	{ "Jeweller1", "Shops", "Suitcase", -219, 0.2, -111, 171 },
	{ "Tailor1", "Shops", "Trunk", -280, 0.2, -71, -24 },
	{ "Bakery1", "Shops", "Cooler", -249, 0.2, -119, 167 },
	{ "Perfumery1", "Shops", "Suitcase", -255, 0.2, -60, -9 },
	{ "Cafe1", "Shops", "Cooler", -325, -0.4, -113, 30 },
	{ "VillaArcade1", "Villas", "Suitcase", -190, 12.3, -202, 10 },
	{ "VillaArcade2", "Villas", "Trunk", -218, 12.3, -202, 90 },
	{ "VillaTower1", "Villas", "Suitcase", -308, 24.3, -258, 0 },
	{ "VillaTower2", "Villas", "Trunk", -308, 36.5, -268, 90 },
	{ "VillaCourt1", "Villas", "Suitcase", -192, 28.3, -326, 15 },
	{ "VillaCourt2", "Villas", "Trunk", -232, 28.3, -319, 0 },
	{ "VillaRoof1", "Villas", "Suitcase", -86, 22.3, -380, 0 },
	{ "VillaRoof2", "Villas", "Cooler", -98, 34.5, -384, 0 },
	{ "Garden1", "Gardens", "Suitcase", 28, 14.1, -261, 0 },
	{ "Garden2", "Gardens", "Cooler", 26, Y.Plaza, -147, 45 },
	{ "Garden3", "Gardens", "Cooler", -22, 0.1, -150, 20 },
	{ "Garden4", "Gardens", "Suitcase", -70, 14, -256, 60 },
	{ "Lookout1", "Gardens", "Suitcase", -1, 18.2, -427, 0 },
	{ "Spa1", "Gardens", "Cooler", 146, 20, -282, 0 },
	{ "Spa2", "Gardens", "Suitcase", 185, 20, -280, 45 },
	{ "Grotto1", "Gardens", "Trunk", 156, -5, -318, 0 },
	{ "Cove1", "Beach", "Cooler", 170, -6.9, -341, 25 },
	{ "Laundry1", "Maintenance", "Toolbox", 98, Y.Plaza, -108, 0 },
	{ "Dormitory1", "Maintenance", "Suitcase", 90, Y.Plaza, -188, 90 },
	{ "Dormitory2", "Maintenance", "Trunk", 90, 11.7, -180, 0 },
	{ "PrepKitchen1", "Maintenance", "Cooler", 155, Y.Plaza, -104, 0 },
	{ "Deliveries1", "Maintenance", "Toolbox", 174, Metrics.LOW_COVER, -130, 0 },
	{ "Shuttle1", "Maintenance", "Toolbox", 146, -0.4, -180, 90 },
	{ "TunnelHub1", "Tunnels", "Toolbox", 0, Y.Plaza, -259, 0 },
	{ "TunnelWest1", "Tunnels", "Toolbox", -46, Y.Plaza, -260, 0 },
	{ "TunnelEast1", "Tunnels", "Trunk", 48, Y.Plaza, -248, 0 },
}

local KINDS: { [string]: { label: string, size: Vector3, color: Color3 } } = {
	Suitcase = { label = "Suitcase", size = Vector3.new(2.6, 1, 1.8), color = Color3.fromRGB(120, 86, 68) },
	Trunk = { label = "Luggage trunk", size = Vector3.new(3.2, 1.8, 1.8), color = C.Petrol },
	Cooler = { label = "Cool box", size = Vector3.new(2.4, 1.6, 1.6), color = C.White },
	Toolbox = { label = "Maintenance box", size = Vector3.new(2.8, 1.6, 1.4), color = C.Steel },
}

local INTERIOR: Kit.Style = { color = Color3.fromRGB(38, 34, 32), collide = false, query = false }
local LID_HEIGHT = 0.3
local MIN_SEPARATION = 45 -- SpawnConfig.MIN_ENEMY_DISTANCE

-- Terrain is only known to within a stud, so everything is set down on what is really there.
local function grounded(x: number, y: number, z: number): number
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	local hit = workspace:Raycast(Vector3.new(x, y + 2, z), Vector3.new(0, -4, 0), ray)
	return if hit then hit.Position.Y else y
end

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
		buildContainer(loot, c[1], c[2], c[3], CFrame.new(c[4], grounded(c[4], c[5], c[6]), c[6]) * CFrame.Angles(0, math.rad(c[7]), 0))
	end
	for _, s in SPAWNS do
		local at = Vector3.new(s[3], grounded(s[3], s[4], s[5]) + 0.5, s[5])
		local marker = Kit.block(spawns, s[1], Vector3.new(4, 1, 4), CFrame.lookAt(at, Vector3.new(s[6], at.Y, s[7])), Kit.S.Guard)
		marker.CanCollide = false
		marker:SetAttribute(Kit.ATTR, Kit.TAG)
		marker:SetAttribute("SpawnId", s[1])
		marker:SetAttribute("Area", s[2])
		CollectionService:AddTag(marker, "SpawnPoint")
	end
end

-- Head to head or chest, as in SpawnWorld.canSee. Invisible guards hide nobody.
local function canSee(from: Vector3, to: Vector3): boolean
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	local eye = from + Vector3.new(0, 2, 0)
	for _, height in { 2, 0 } do
		local ignored: { Instance } = {}
		local target = to + Vector3.new(0, height, 0)
		local hit: RaycastResult?
		repeat
			ray.FilterDescendantsInstances = ignored
			hit = workspace:Raycast(eye, target - eye, ray)
			if hit then
				table.insert(ignored, hit.Instance)
			end
		until not hit or hit.Instance.Transparency < 1 or #ignored > 16
		if not hit then
			return true
		end
	end
	return false
end

-- Whether a character can walk from `from` to within reach of `to`.
function Placement.walkable(from: Vector3, to: Vector3): boolean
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
		if not Placement.walkable(beach, body.Position) then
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
		if not Placement.walkable(at, extract) then
			table.insert(issues, `spawn {marker.Name} has no route to the extraction`)
		end
	end
	local stands: { [string]: Vector3 } = { Beach = beach + Vector3.new(0, 1, 0) }
	for _, marker in markers do
		stands[marker.Name] = (marker :: BasePart).Position + Vector3.new(0, 3, 0)
	end
	local views, close = {}, 0
	for a, from in stands do
		for b, to in stands do
			if a < b and (from - to).Magnitude < MIN_SEPARATION then
				close += 1
				table.insert(issues, `spawns {a} and {b} are too close to use together`)
			end
			if a < b and (canSee(from, to) or canSee(to, from)) then
				table.insert(views, `{a}-{b} {math.floor((from - to).Magnitude)}`)
			end
		end
	end
	table.sort(views)
	table.insert(passed, `spawns in view of each other: {if #views > 0 then table.concat(views, ", ") else "none"}`)
	table.insert(passed, `placement: {#containers} containers and {#markers + 1} arrival points checked`)
	return passed, issues
end

return Placement
