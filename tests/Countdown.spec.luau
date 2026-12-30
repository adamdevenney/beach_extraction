--!strict
-- Countdown.spec.luau: the refresh loops behind the raid clock and the Board button, on real time and detached UI.
-- A loop must follow the newest state, and stop when that state or its UI is gone.

local Controllers = game:GetService("StarterPlayer").StarterPlayerScripts.Client.Controllers
local BoardButton = require(Controllers.BoardButton)
local RaidClock = require(Controllers.RaidClock)
local RaidStates = require(game:GetService("ServerScriptService").Server.Services.RaidStates)
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local SEVERAL_REFRESHES = 0.35

local function clock(): (ScreenGui, TextLabel, (number?) -> ())
	local gui = Instance.new("ScreenGui")
	local show = RaidClock.build(gui)
	return gui, gui:FindFirstChild("RaidClock") :: TextLabel, show
end

local function remaining(label: TextLabel): number
	local minutes, seconds = string.match(label.Text, "^(%d+):(%d+)$")
	return assert(tonumber(minutes)) * 60 + assert(tonumber(seconds))
end

local function board()
	local button = Instance.new("TextButton")
	local calls = { zone = 0 }
	local update = BoardButton.build(button, {
		update = function() end,
		zone = function(): string?
			calls.zone += 1
			return "Pier3"
		end,
	})
	return button, update, calls
end

local function raidState(phase: Types.RaidPhase): Types.PlayerRaidState
	local state = RaidStates.new(phase)
	state.extracts = {}
	if phase == "Boarding" then
		local now = workspace:GetServerTimeNow()
		state.boarding = { extractId = "Pier3", startedAt = now, endsAt = now + 60 }
	end
	return state
end

return {
	["the clock moves to the next raid's deadline and never shows the old one again"] = function()
		local gui, label, show = clock()
		show(workspace:GetServerTimeNow() + 30)
		assert(label.Visible and remaining(label) <= 30)
		show(nil)
		assert(not label.Visible)
		show(workspace:GetServerTimeNow() + 300)
		for _ = 1, 10 do
			assert(label.Visible and remaining(label) > 290, `showed {label.Text}`)
			task.wait()
		end
		task.wait(SEVERAL_REFRESHES)
		assert(remaining(label) > 290)
		show(nil)
		gui:Destroy()
	end,
	["the clock stops drawing once the raid is over, and starts again for another"] = function()
		local gui, label, show = clock()
		show(workspace:GetServerTimeNow() + 30)
		show(nil)
		label.Text = "untouched"
		task.wait(SEVERAL_REFRESHES)
		assert(label.Text == "untouched" and not label.Visible, "the clock kept running")
		show(workspace:GetServerTimeNow() + 30)
		label.Text = "stale"
		task.wait(SEVERAL_REFRESHES)
		assert(string.find(label.Text, ":", 1, true), "the clock did not restart")
		show(nil)
		gui:Destroy()
	end,
	["the clock stops when its UI is destroyed during a raid"] = function()
		local gui, label, show = clock()
		show(workspace:GetServerTimeNow() + 30)
		gui:Destroy()
		label.Text = "untouched"
		task.wait(SEVERAL_REFRESHES)
		assert(label.Text == "untouched", "a destroyed clock was updated")
		show(nil)
	end,
	["boarding controls never come back after the raid ends"] = function()
		local button, update = board()
		button.Parent = Instance.new("ScreenGui")
		update(raidState("Boarding"))
		assert(button.Visible and string.find(button.Text, "Boarding", 1, true))
		update(nil)
		button.Text = "untouched"
		task.wait(SEVERAL_REFRESHES)
		local bar = button:FindFirstChild("Progress") :: Frame
		assert(not button.Visible and not bar.Visible)
		assert(button.Text == "untouched", "the button was still being drawn")
	end,
	["a new raid replaces the old boarding progress"] = function()
		local button, update = board()
		button.Parent = Instance.new("ScreenGui")
		update(raidState("Boarding"))
		update(nil)
		update(raidState("Looting"))
		task.wait(SEVERAL_REFRESHES)
		local bar = button:FindFirstChild("Progress") :: Frame
		assert(button.Visible and not bar.Visible and not string.find(button.Text, "Boarding", 1, true), button.Text)
		update(nil)
	end,
	["the Board button stops refreshing when its UI is destroyed"] = function()
		local button, update, calls = board()
		button.Parent = Instance.new("ScreenGui")
		update(raidState("Looting"))
		task.wait(SEVERAL_REFRESHES)
		assert(calls.zone > 2, "the button was not refreshing")
		button:Destroy()
		local after = calls.zone
		task.wait(SEVERAL_REFRESHES)
		assert(calls.zone == after, "a destroyed button was still refreshed")
		update(nil)
	end,
}
