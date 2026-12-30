--!strict
-- Reach.luau: whether a character can really reach a container or radio, or is only close to it through a wall or floor.
-- The server decides with it. Clients use the same rule only to hide prompts that would be refused.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local EYE_HEIGHT = 1.5 -- above the root part
local INSET = 0.9 -- aims just inside the target's faces
local MAX_INVISIBLE = 8 -- edge guards passed in one line before giving up
local RADIO_TAG = "ExtractRadio"

local Reach = {}

Reach.LOOT_PROMPT_DISTANCE = 8
Reach.RADIO_PROMPT_DISTANCE = 10
Reach.SERVER_DISTANCE = 12 -- allows for movement while the request travels

Reach.TAGS = { "LootContainer", "CoralSuitcase", RADIO_TAG }

function Reach.prompt(target: Instance): ProximityPrompt?
	return target:FindFirstChildWhichIsA("ProximityPrompt", true)
end

function Reach.promptDistance(target: Instance): number
	return if CollectionService:HasTag(target, RADIO_TAG) then Reach.RADIO_PROMPT_DISTANCE else Reach.LOOT_PROMPT_DISTANCE
end

-- The solid body of a target is the part that holds its prompt.
function Reach.body(target: Instance): BasePart?
	local prompt = Reach.prompt(target)
	local part = if prompt then prompt.Parent else nil
	return if part and part:IsA("BasePart") then part else nil
end

local function isOpen(from: Vector3, to: Vector3, ignored: { Instance }): boolean
	local skipped = table.clone(ignored)
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	ray.IgnoreWater = true
	for _ = 1, MAX_INVISIBLE do
		ray.FilterDescendantsInstances = skipped
		local hit = workspace:Raycast(from, to - from, ray)
		if not hit then
			return true
		elseif hit.Instance:IsA("Terrain") or hit.Instance.Transparency < 1 then
			return false
		end
		table.insert(skipped, hit.Instance)
	end
	return false
end

-- `root` is where the character's root part is. `ignored` must include the character and the target itself.
function Reach.isClear(root: Vector3, body: BasePart, ignored: { Instance }): boolean
	local half = body.Size / 2 * INSET
	local points = {
		Vector3.new(0, half.Y, 0),
		Vector3.new(half.X, half.Y, 0),
		Vector3.new(-half.X, half.Y, 0),
		Vector3.new(0, half.Y, half.Z),
		Vector3.new(0, half.Y, -half.Z),
		Vector3.zero,
	}
	local origins = { root }
	local eye = root + Vector3.new(0, EYE_HEIGHT, 0)
	if isOpen(root, eye, ignored) then
		table.insert(origins, eye)
	end
	for _, origin in origins do
		for _, point in points do
			if isOpen(origin, body.CFrame * point, ignored) then
				return true
			end
		end
	end
	-- Over a counter or low wall: across at eye height, then straight down.
	local above = Vector3.new(body.Position.X, eye.Y, body.Position.Z)
	return #origins == 2 and eye.Y > body.Position.Y and isOpen(eye, above, ignored) and isOpen(above, body.Position, ignored)
end

function Reach.canReach(character: Model, target: Instance): boolean
	local root, body = character:FindFirstChild("HumanoidRootPart"), Reach.body(target)
	if not body or not root or not root:IsA("BasePart") then
		return false
	end
	local ignored: { Instance } = { character, target }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignored, player.Character)
		end
	end
	return Reach.isClear(root.Position, body, ignored)
end

return Reach
