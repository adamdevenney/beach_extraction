--!strict
-- PromptReach.luau: hides loot and radio prompts that are only near through a wall or floor. The server checks again.
-- Changes only the activation distance. The server owns Enabled, so the two never overwrite each other.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Reach = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Reach"))

local REFRESH_SECONDS = 0.15
local CHECK_DISTANCE = 16 -- beyond every prompt's own distance, so walking up to one never waits for a check

local PromptReach = {}

local running = false
local active = false

-- Looks targets up each time, so one that streams out and back in needs no registration.
local function refresh(character: Model, root: BasePart)
	for _, tag in Reach.TAGS do
		for _, target in CollectionService:GetTagged(tag) do
			local prompt, body = Reach.prompt(target), Reach.body(target)
			if not prompt or not body or (body.Position - root.Position).Magnitude > CHECK_DISTANCE then
				continue
			end
			local distance = if Reach.canReach(character, target) then Reach.promptDistance(target) else 0
			if prompt.MaxActivationDistance ~= distance then
				prompt.MaxActivationDistance = distance
			end
		end
	end
end

function PromptReach.update(inRaid: boolean)
	active = inRaid
	if running or not inRaid then
		return
	end
	running = true
	task.spawn(function()
		while active do
			local character = Players.LocalPlayer.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if character and root and root:IsA("BasePart") then
				refresh(character, root)
			end
			task.wait(REFRESH_SECONDS)
		end
		running = false
	end)
end

return PromptReach
