--!strict
-- RaidClock.luau: the raid countdown. Reads the server's deadline, so it needs no per-second messages.
-- Orange stays reserved for exits, so urgency is shown with ivory, amber and red.

local RaidConfig = require(
	game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Configs"):WaitForChild("RaidConfig")
)
local HudView = require(script.Parent.HudView)

local AMBER = Color3.fromRGB(242, 190, 84)
local RED = Color3.fromRGB(158, 42, 43)
local REFRESH_SECONDS = 0.1

local RaidClock = {}

function RaidClock.format(remaining: number): string
	local seconds = math.max(0, math.ceil(remaining))
	return string.format("%02d:%02d", seconds // 60, seconds % 60)
end

local function colors(remaining: number): (Color3, Color3)
	if remaining <= RaidConfig.CRITICAL_REMAINING then
		return RED, HudView.IVORY
	elseif remaining <= RaidConfig.FINAL_REMAINING then
		return AMBER, HudView.PETROL
	elseif remaining <= RaidConfig.WARNING_REMAINING then
		return HudView.IVORY, HudView.PETROL
	end
	return HudView.PETROL, HudView.IVORY
end

-- Returns a function that shows the countdown to a deadline, or hides it when given nil.
function RaidClock.build(gui: ScreenGui): (endsAt: number?) -> ()
	local label = HudView.text(gui, "", UDim2.fromOffset(112, 40), UDim2.new(0.5, 0, 0, 8))
	label.Name, label.AnchorPoint, label.Visible = "RaidClock", Vector2.new(0.5, 0), false
	label.BackgroundTransparency, label.Font = 0.1, Enum.Font.GothamBold
	HudView.capText(label, 28)
	Instance.new("UICorner").Parent = label

	local deadline: number? = nil
	local running = false

	local function draw(endsAt: number)
		local remaining = endsAt - workspace:GetServerTimeNow()
		label.Text = RaidClock.format(remaining)
		label.BackgroundColor3, label.TextColor3 = colors(remaining)
	end

	return function(endsAt: number?)
		deadline = endsAt
		label.Visible = endsAt ~= nil
		if not endsAt then
			return
		end
		draw(endsAt)
		if running then
			return
		end
		running = true
		task.spawn(function()
			local current = deadline
			while current and label.Parent do
				draw(current)
				task.wait(REFRESH_SECONDS)
				current = deadline
			end
			running = false
		end)
	end
end

return RaidClock
