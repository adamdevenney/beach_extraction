--!strict
-- SpawnWorld.luau: reads deployment positions from the map and tests them against real geometry.
-- Holds no rules. SpawnService decides what is safe.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local WorldQuery = require(script.Parent.WorldQuery)

-- Studio contract: parts tagged "SpawnPoint" resting on the ground, with string attributes SpawnId and Area. The front
-- face is where the player looks. workspace.Spawns.Beach is always included and looks at the yacht.
export type Spot = {
	id: string,
	area: string,
	cframe: CFrame, -- where the root part goes
}

local SPAWN_TAG = "SpawnPoint"
local STAND_HEIGHT = 3
local EYE_HEIGHT = 2
local MAX_DROP = 5
local CLEAR_SIZE = Vector3.new(5, 4.5, 5)
local MAX_GUARDS = 16

local SpawnWorld = {}

SpawnWorld.CURATED = "Beach"

local function facing(from: Vector3, to: Vector3): CFrame
	local flat = Vector3.new(to.X, from.Y, to.Z)
	return if (flat - from).Magnitude < 0.1 then CFrame.new(from) else CFrame.lookAt(from, flat)
end

function SpawnWorld.spots(): { Spot }
	local spots: { Spot } = {}
	local up = Vector3.new(0, STAND_HEIGHT, 0)
	local beach = WorldQuery.position("Spawns", "Beach")
	if beach then
		local at = beach + up
		table.insert(spots, { id = SpawnWorld.CURATED, area = "Beach", cframe = facing(at, WorldQuery.position("Landmarks", "Yacht") or at) })
	end
	for _, part in CollectionService:GetTagged(SPAWN_TAG) do
		local id, area = part:GetAttribute("SpawnId"), part:GetAttribute("Area")
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) and type(id) == "string" and type(area) == "string" then
			local at = part.Position + up
			table.insert(spots, { id = id, area = area, cframe = facing(at, at + part.CFrame.LookVector) })
		end
	end
	return spots
end

local function characters(): { Instance }
	local found = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(found, player.Character)
		end
	end
	return found
end

-- Solid ground underneath and nothing solid, including other characters, where the player would stand.
function SpawnWorld.isClear(spot: Spot): boolean
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	ray.FilterDescendantsInstances = characters()
	if not workspace:Raycast(spot.cframe.Position, Vector3.new(0, -MAX_DROP, 0), ray) then
		return false
	end
	local overlap = OverlapParams.new()
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	return #workspace:GetPartBoundsInBox(spot.cframe, CLEAR_SIZE, overlap) == 0
end

-- Invisible edge guards are solid but do not hide anyone.
function SpawnWorld.canSee(from: Vector3, to: Vector3): boolean
	local eye = Vector3.new(0, EYE_HEIGHT, 0)
	local start, finish = from + eye, to + eye
	local ignored = characters()
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	for _ = 1, MAX_GUARDS do
		ray.FilterDescendantsInstances = ignored
		local hit = workspace:Raycast(start, finish - start, ray)
		if not hit then
			return true
		elseif hit.Instance.Transparency < 1 then
			return false
		end
		table.insert(ignored, hit.Instance)
	end
	return true
end

return SpawnWorld
