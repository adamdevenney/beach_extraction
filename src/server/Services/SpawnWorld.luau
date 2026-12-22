--!strict
-- SpawnWorld.luau: reads deployment positions from the map and tests them against real geometry.
-- Holds no rules. SpawnService decides what is safe.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Configs = game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Configs")
local Destination = require(Configs:WaitForChild("Destination"))
local WorldQuery = require(script.Parent.WorldQuery)

-- Studio contract: parts tagged "SpawnPoint" resting on the ground, with string attributes SpawnId and Area. The front
-- face is where the player looks. The destination's curated spawn is always included and looks at its arrival landmark.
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
local COVER_REACH = 12
local COVER_DIRECTIONS = 8

local SpawnWorld = {}

SpawnWorld.CURATED = Destination.curatedSpawn

local coverById: { [string]: number } = {} -- the map does not change during a session

local function facing(from: Vector3, to: Vector3): CFrame
	local flat = Vector3.new(to.X, from.Y, to.Z)
	return if (flat - from).Magnitude < 0.1 then CFrame.new(from) else CFrame.lookAt(from, flat)
end

function SpawnWorld.spots(): { Spot }
	local spots: { Spot } = {}
	local up = Vector3.new(0, STAND_HEIGHT, 0)
	local curated = WorldQuery.position("Spawns", SpawnWorld.CURATED)
	if curated then
		local at = curated + up
		local landmark = WorldQuery.position("Landmarks", Destination.arrivalLandmark)
		table.insert(spots, { id = SpawnWorld.CURATED, area = SpawnWorld.CURATED, cframe = facing(at, landmark or at) })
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

-- The share of directions with something solid within reach at chest height, from 0 (open) to 1 (enclosed).
function SpawnWorld.cover(spot: Spot): number
	local known = coverById[spot.id]
	if known then
		return known
	end
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	ray.FilterDescendantsInstances = characters()
	local covered = 0
	for i = 1, COVER_DIRECTIONS do
		local direction = CFrame.Angles(0, 2 * math.pi * i / COVER_DIRECTIONS, 0).LookVector
		local hit = workspace:Raycast(spot.cframe.Position, direction * COVER_REACH, ray)
		covered += if hit and hit.Instance.Transparency < 1 then 1 else 0
	end
	coverById[spot.id] = covered / COVER_DIRECTIONS
	return covered / COVER_DIRECTIONS
end

-- Invisible edge guards are solid but do not hide anyone.
local function isOpen(start: Vector3, finish: Vector3): boolean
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

-- True when either the head or the chest at `to` is in view, so low cover does not count as hidden.
function SpawnWorld.canSee(from: Vector3, to: Vector3): boolean
	local eye = Vector3.new(0, EYE_HEIGHT, 0)
	return isOpen(from + eye, to + eye) or isOpen(from + eye, to)
end

return SpawnWorld
