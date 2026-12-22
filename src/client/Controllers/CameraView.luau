--!strict
-- CameraView.luau: temporary fixed yacht shot while the player is out of a raid, and the handover to gameplay.
-- The yacht model streams as Persistent, so the shot is framed from its pivot.

local SHOT_FROM = Vector3.new(70, 21, 72)
local SHOT_TOWARDS = Vector3.new(-42, 19, -15)
local CHASE_DISTANCE = 12

local CameraView = {}

local function yachtPosition(): Vector3?
	local landmarks = workspace:WaitForChild("Landmarks", 10)
	local yacht = if landmarks then landmarks:WaitForChild("Yacht", 10) else nil
	return if yacht and yacht:IsA("PVInstance") then (yacht :: PVInstance):GetPivot().Position else nil
end

function CameraView.showYacht()
	local camera = workspace.CurrentCamera
	local yacht = yachtPosition()
	camera.CameraType = Enum.CameraType.Scriptable
	if yacht then
		camera.CFrame = CFrame.lookAt(yacht + SHOT_FROM, yacht + SHOT_TOWARDS)
	end
end

-- The default camera keeps whatever heading it inherits, so point it at the yacht before handing over.
function CameraView.follow(character: Model)
	local camera = workspace.CurrentCamera
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local yacht = yachtPosition()
	if not character.Parent then
		return -- the raid ended while waiting
	end
	if humanoid and humanoid:IsA("Humanoid") then
		camera.CameraSubject = humanoid
	end
	if root and root:IsA("BasePart") and yacht then
		local head = root.Position + Vector3.new(0, 2, 0)
		local towards = Vector3.new(yacht.X - head.X, 0, yacht.Z - head.Z).Unit
		camera.CFrame = CFrame.lookAt(head - towards * CHASE_DISTANCE + Vector3.new(0, 3, 0), head)
	end
	camera.CameraType = Enum.CameraType.Custom
end

return CameraView
