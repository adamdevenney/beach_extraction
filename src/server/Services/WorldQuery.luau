--!strict
-- WorldQuery.luau: read-only lookups for player characters and named workspace landmarks.
-- Shared by the server services. Landmarks may be Parts or Models (anything with a pivot).

local Reach = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Reach"))

local WorldQuery = {}

local function find(names: { string }): PVInstance?
	local node: Instance? = workspace
	for _, name in names do
		if not node then
			return nil
		end
		node = node:FindFirstChild(name)
	end
	return if node and node:IsA("PVInstance") then node :: PVInstance else nil
end

-- WorldQuery.position("Extracts", "Pier3") -> workspace.Extracts.Pier3 pivot position, or nil.
function WorldQuery.position(...: string): Vector3?
	local found = find({ ... })
	return if found then found:GetPivot().Position else nil
end

function WorldQuery.part(...: string): BasePart?
	local found = find({ ... })
	if found and found:IsA("Model") then
		return found.PrimaryPart
	end
	return if found and found:IsA("BasePart") then found else nil
end

function WorldQuery.humanoid(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

function WorldQuery.root(player: Player): BasePart?
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root :: BasePart else nil
end

function WorldQuery.isNear(root: BasePart?, target: Vector3?, radius: number): boolean
	return root ~= nil and target ~= nil and (root.Position - target).Magnitude <= radius
end

-- True inside an upright cylinder around `center`, so a zone does not reach the floors above and below it.
function WorldQuery.isInZone(root: BasePart?, center: Vector3, radius: number, height: number): boolean
	if not root then
		return false
	end
	local offset = root.Position - center
	return math.abs(offset.Y) <= height and Vector3.new(offset.X, 0, offset.Z).Magnitude <= radius
end

-- True when the player is alive and within `radius` studs of `target`.
function WorldQuery.isAliveNear(player: Player, target: Vector3?, radius: number): boolean
	local humanoid = WorldQuery.humanoid(player)
	return humanoid ~= nil and humanoid.Health > 0 and WorldQuery.isNear(WorldQuery.root(player), target, radius)
end

-- False when a wall, floor or terrain is in the way. Check the distance first: this only looks for obstructions.
function WorldQuery.canReach(player: Player, target: Instance?): boolean
	local character = player.Character
	return character ~= nil and target ~= nil and Reach.canReach(character, target)
end

return WorldQuery
