--!strict
-- BoardButton.luau: the Board button. It appears inside an open extraction and shows progress while boarding.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))
local ExtractView = require(script.Parent:WaitForChild("ExtractView"))
local HudView = require(script.Parent:WaitForChild("HudView"))

local REFRESH_SECONDS = 0.1

local BoardButton = {}

-- Returns the function that takes each new state.
function BoardButton.build(button: TextButton, extracts: ExtractView.Extracts): (Types.PlayerRaidState?) -> ()
	local bar = Instance.new("Frame")
	bar.AnchorPoint, bar.Position = Vector2.new(0, 1), UDim2.fromScale(0, 1)
	bar.BackgroundColor3, bar.BorderSizePixel, bar.Visible = HudView.IVORY, 0, false
	bar.Name, bar.Parent = "Progress", button

	local state: Types.PlayerRaidState? = nil
	local running = false

	local function draw()
		local boarding = if state and state.phase == "Boarding" then state.boarding else nil
		bar.Visible = boarding ~= nil
		if boarding then
			local left = math.max(boarding.endsAt - workspace:GetServerTimeNow(), 0)
			button.Visible = true
			button.Text = `Boarding {math.ceil(left)}s\nStay close`
			bar.Size = UDim2.new(1 - left / (boarding.endsAt - boarding.startedAt), 0, 0, 8)
		else
			button.Visible = state ~= nil and state.phase == "Looting" and extracts.zone() ~= nil
			button.Text = `{HudView.BOAT} {HudView.key("G", "Y")}Board`
		end
	end

	return function(newState: Types.PlayerRaidState?)
		state = newState
		draw()
		if running or not state or not state.extracts then
			return
		end
		running = true
		task.spawn(function()
			local current = state
			while current and current.extracts and bar.Parent do
				draw()
				task.wait(REFRESH_SECONDS)
				current = state
			end
			running = false
		end)
	end
end

return BoardButton
