--!strict
-- Extraction.luau: markers for the extractions other than Pier 3 (Marina.luau), and the checks for all of them.
-- Only signs, a lamp, corner posts and a radio. Nothing here blocks movement.

local CollectionService = game:GetService("CollectionService")

local Kit = require(script.Parent.Kit)
local Metrics = require(script.Parent.Metrics)

local C = Metrics.Color
local Y = Metrics.Y

local Extraction = {}

type Site = {
	name: string,
	x: number,
	y: number,
	z: number,
	radius: number,
	sign: { number }, -- x, z of the lamp post, on the edge of the zone away from the approach
	radio: { number }?,
}

-- Studio contract (ExtractionWorld.luau). Names, centres and radii match Configs/Destinations/Resort.luau.
local SITES: { Site } = {
	{ name = "Rooftop", x = 66, y = 40.7, z = -42, radius = 11, sign = { 66, -31.5 } },
	{ name = "Cove", x = 153, y = -7.7, z = -348, radius = 12, sign = { 143, -343 } },
	{ name = "ServiceDock", x = 176, y = Y.Dock, z = -54, radius = 11, sign = { 180, -46 }, radio = { 142, -48 } },
}
Extraction.NAMES = { "Pier3", "Rooftop", "Cove", "ServiceDock" }

local PIER_RADIUS = 14
local STAND = 3 -- root part above the floor

local LAMP: Kit.Style = { color = C.Steel, collide = false, query = false, shadow = false }
local MARK: Kit.Style = { color = C.Rescue, collide = false, query = false, overlap = true }
local POST: Kit.Style = { color = C.Steel, collide = false, query = false, overlap = true }

local function ground(x: number, y: number, z: number): number
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	ray.IgnoreWater = true
	local hit = workspace:Raycast(Vector3.new(x, y + 5, z), Vector3.new(0, -14, 0), ray)
	return if hit then hit.Position.Y else y
end

-- A coral set on a post, with a dial, handset and aerial, under a sign that faces the dock and the courtyard stair.
local function buildRadio(model: Instance, name: string, x: number, y: number, z: number)
	local decor: Kit.Style = { color = C.Petrol, collide = false, query = false, overlap = true }
	local pale: Kit.Style = { color = C.Ivory, collide = false, query = false, overlap = true }
	Kit.box(model, "RadioPost", x - 0.3, y, z - 0.3, x + 0.3, y + 3, z + 0.3, POST)
	local radio =
		Kit.box(model, "Radio", x - 0.9, y + 3, z - 0.6, x + 0.9, y + 4.6, z + 0.6, { color = C.Coral, collide = false, query = false })
	Kit.box(model, "RadioDial", x - 0.7, y + 3.9, z - 0.68, x + 0.2, y + 4.4, z - 0.6, pale)
	Kit.box(model, "RadioSpeaker", x - 0.7, y + 3.2, z - 0.68, x + 0.2, y + 3.75, z - 0.6, decor)
	Kit.box(model, "RadioHandset", x + 0.4, y + 3.2, z - 0.8, x + 0.7, y + 4.4, z - 0.6, decor)
	Kit.cyl(model, "RadioAerial", x - 0.6, y + 4.6, z + 0.3, 0.06, y + 8.6, POST)
	Kit.cyl(model, "RadioSignPost", x + 0.5, y + 4.6, z + 0.3, 0.12, y + 6.4, POST)
	local sign = Kit.sign(
		model,
		"RadioSign",
		x - 1.7,
		y + 6.4,
		z - 0.1,
		x + 1.7,
		y + 7.8,
		z + 0.1,
		Enum.NormalId.Front,
		"BOAT RADIO",
		C.Petrol,
		C.Ivory
	)
	sign.CFrame *= CFrame.Angles(0, math.rad(-45), 0)
	local back = (sign:FindFirstChildOfClass("SurfaceGui") :: SurfaceGui):Clone()
	back.Face = Enum.NormalId.Back
	back.Parent = sign
	radio:SetAttribute("ExtractId", name)
	CollectionService:AddTag(radio, "ExtractRadio")
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText, prompt.ObjectText = "Call the boat", "Boat radio"
	prompt.HoldDuration, prompt.MaxActivationDistance = 0, 10 -- Reach.RADIO_PROMPT_DISTANCE
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	prompt.RequiresLineOfSight, prompt.Enabled = false, false
	prompt.Parent = radio
end

local function buildSite(extracts: Instance, s: Site)
	local model = Kit.model(extracts, s.name)
	model.PrimaryPart = Kit.box(model, "ExtractPad", s.x - 2, s.y - 0.4, s.z - 2, s.x + 2, s.y + 0.15, s.z + 2, MARK)
	for i = 1, 8 do
		local angle = math.rad(i * 45 + 22.5)
		local x, z = s.x + math.cos(angle) * s.radius, s.z + math.sin(angle) * s.radius
		local y = ground(x, s.y, z)
		if math.abs(y - s.y) < 3 then
			Kit.box(model, `Edge{i}`, x - 0.3, y - 0.3, z - 0.3, x + 0.3, y + 1.2, z + 0.3, MARK)
		end
	end
	local px, pz = s.sign[1], s.sign[2]
	local y = ground(px, s.y, pz)
	Kit.cyl(model, "LampPost", px, y - 0.5, pz, 0.25, y + 9, POST)
	Kit.box(model, "Beacon", px - 0.8, y + 9, pz - 0.8, px + 0.8, y + 10.6, pz + 0.8, LAMP)
	local board = Kit.sign(
		model,
		"StatusBoard",
		px - 3,
		y + 5,
		pz - 0.35,
		px + 3,
		y + 8,
		pz - 0.15,
		Enum.NormalId.Front,
		"OUT OF SERVICE",
		C.Petrol,
		C.Ivory
	)
	local back = (board:FindFirstChildOfClass("SurfaceGui") :: SurfaceGui):Clone()
	back.Face = Enum.NormalId.Back
	back.Parent = board
	local r = s.radio
	if r then
		buildRadio(model, s.name, r[1], ground(r[1], s.y, r[2]), r[2])
	end
	model:SetAttribute(Kit.ATTR, Kit.TAG)
end

-- Runs once the island is in the workspace, because the markers rest on it. Replaces only generated markers.
function Extraction.build(extracts: Instance)
	for _, site in SITES do
		local old = extracts:FindFirstChild(site.name)
		if old and old:GetAttribute(Kit.ATTR) == Kit.TAG then
			old:Destroy()
		end
		buildSite(extracts, site)
	end
end

-- Yields. Every zone must have room to stand, a route from the beach, and a route out to Pier 3 in case it closes.
function Extraction.validate(walkable: (Vector3, Vector3) -> boolean): ({ string }, { string })
	local passed, issues = {}, {}
	local folder = workspace:FindFirstChild("Extracts") or workspace
	local up = Vector3.new(0, STAND, 0)
	local beach = (workspace :: any).Spawns.Beach.Position + up
	local overlap = OverlapParams.new()
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	local spawns = CollectionService:GetTagged("SpawnPoint")
	local pier = folder:FindFirstChild("Pier3")
	for _, name in Extraction.NAMES do
		local model = folder:FindFirstChild(name)
		if not model or not model:IsA("PVInstance") then
			table.insert(issues, `extraction {name} MISSING`)
			continue
		end
		local center = model:GetPivot().Position
		local radius = PIER_RADIUS
		for _, site in SITES do
			radius = if site.name == name then site.radius else radius
		end
		local standable, total = 0, 0
		for ring = 0.3, 0.9, 0.3 do
			for angle = 0, 330, 30 do
				local x, z = center.X + math.cos(math.rad(angle)) * ring * radius, center.Z + math.sin(math.rad(angle)) * ring * radius
				local y = ground(x, center.Y, z)
				total += 1
				if
					math.abs(y - center.Y) < 3
					and #workspace:GetPartBoundsInBox(CFrame.new(x, y + STAND, z), Vector3.new(2, 4, 2), overlap) == 0
				then
					standable += 1
				end
			end
		end
		table.insert(
			if standable >= total * 0.5 then passed else issues,
			`extraction {name}: standing room at {standable}/{total} points of its zone`
		)
		if not walkable(beach, center + up) then
			table.insert(issues, `extraction {name} cannot be reached from the beach`)
		end
		if pier and pier:IsA("PVInstance") and pier ~= model and not walkable(center + up, pier:GetPivot().Position + up) then
			table.insert(issues, `extraction {name} has no route on to Pier 3`)
		end
		local near = {}
		for _, spawn in spawns do
			if ((spawn :: BasePart).Position - center).Magnitude < 120 then -- SpawnConfig.MIN_EXTRACT_DISTANCE
				table.insert(near, spawn.Name)
			end
			if not walkable((spawn :: BasePart).Position + up, center + up) then
				table.insert(issues, `extraction {name} cannot be reached from {spawn.Name}`)
			end
		end
		table.insert(passed, `extraction {name}: rules out {#near} arrival points ({table.concat(near, ", ")})`)
	end
	return passed, issues
end

return Extraction
