--!strict
-- LootView.luau: opening loot containers. Prompts already handle touch taps and the E key.
-- The server closes shared containers for everyone. Only a player's own starter suitcase is shown or hidden here.

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local STARTER_TAG = "CoralSuitcase"

local LootView = {}

local starterAvailable = false

local function applyStarter(suitcase: Instance)
	local prompt = suitcase:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt then
		prompt.Enabled = starterAvailable
	end
end

function LootView.showStarter(available: boolean)
	starterAvailable = available
	for _, suitcase in CollectionService:GetTagged(STARTER_TAG) do
		applyStarter(suitcase)
	end
end

function LootView.start(open: (containerId: string) -> ())
	-- It can stream in at any time. Its prompt may arrive a moment after it.
	CollectionService:GetInstanceAddedSignal(STARTER_TAG):Connect(function(suitcase)
		applyStarter(suitcase)
		suitcase.DescendantAdded:Connect(function()
			applyStarter(suitcase)
		end)
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		local node: Instance? = prompt.Parent
		while node and node ~= workspace do
			local id = node:GetAttribute("ContainerId") or node:GetAttribute("SuitcaseId")
			if type(id) == "string" then
				open(id)
				return
			end
			node = node.Parent
		end
	end)
end

return LootView
