--!strict
-- WorldQuery.luau: read-only lookups for player characters and named workspace landmarks.
-- Shared by the server services. Landmarks may be Parts or Models (anything with a pivot).

local WorldQuery = {}

-- WorldQuery.position("Extracts", "Pier3") -> workspace.Extracts.Pier3 pivot position, or nil.
function WorldQuery.position(...: string): Vector3?
	local node: Instance? = workspace
	for _, name in { ... } do
		if not node then
			return nil
		end
		node = node:FindFirstChild(name)
	end
	if node and node:IsA("PVInstance") then
		return (node :: PVInstance):GetPivot().Position
	end
	return nil
end

function WorldQuery.humanoid(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

function WorldQuery.rootPosition(player: Player): Vector3?
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then (root :: BasePart).Position else nil
end

-- True when the player is alive and within `radius` studs of `target`.
function WorldQuery.isAliveNear(player: Player, target: Vector3?, radius: number): boolean
	local root, humanoid = WorldQuery.rootPosition(player), WorldQuery.humanoid(player)
	if not (root and target and humanoid) or humanoid.Health <= 0 then
		return false
	end
	return (root - target).Magnitude <= radius
end

return WorldQuery
