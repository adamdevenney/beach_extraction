--!strict
-- ExtractView.luau: the list of this raid's extractions, their world markers, and which one the player stands in.
-- Reads fixed times from the server, so it counts down locally. The server checks every request again.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Destination = require(Shared:WaitForChild("Configs"):WaitForChild("Destination"))
local MarkerConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MarkerConfig"))
local ExitMarker = require(script.Parent:WaitForChild("ExitMarker"))
local HudView = require(script.Parent:WaitForChild("HudView"))
local RaidClock = require(script.Parent:WaitForChild("RaidClock"))

type Row = { view: Types.ExtractView, config: Destination.Extract, name: TextLabel, status: TextLabel, marker: ExitMarker.ExitMarker }

export type Extracts = {
	update: (state: Types.PlayerRaidState?) -> (),
	zone: () -> string?, -- the open extraction the player is standing in, if boarding there can still finish
}

local REFRESH_SECONDS = 0.2
local RADIO_TAG = "ExtractRadio"
local ROW_HEIGHT = 24
local HEADER_HEIGHT = 20
local PANEL_WIDTH = 272
local ARROWS = { "↑", "↗", "→", "↘", "↓", "↙", "←", "↖" }

local ExtractView = {}

local configs: { [string]: Destination.Extract } = {}
for _, config in Destination.extracts do
	configs[config.id] = config
end

function ExtractView.name(id: string): string
	local config = configs[id]
	return if config then config.displayName else id
end

local function rootPosition(): Vector3?
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root.Position else nil
end

-- Which way to turn from where the camera looks.
local function arrow(from: Vector3, to: Vector3): string
	local look = workspace.CurrentCamera.CFrame.LookVector
	local turn = math.atan2(to.X - from.X, -(to.Z - from.Z)) - math.atan2(look.X, -look.Z)
	return ARROWS[math.round(turn / (math.pi / 4)) % 8 + 1]
end

local function closing(view: Types.ExtractView, config: Destination.Extract, now: number): boolean
	return view.status == "Open" and view.closesAt ~= nil and now + config.boardingSeconds > view.closesAt
end

local function describe(view: Types.ExtractView, config: Destination.Extract, now: number, raidEndsAt: number): string
	if closing(view, config, now) then
		return "TOO LATE"
	elseif view.status == "Open" then
		local timed = view.closesAt and view.closesAt < raidEndsAt
		return if timed then `OPEN {RaidClock.format((view.closesAt :: number) - now)}` else "OPEN"
	elseif view.status == "Incoming" and view.opensAt then
		return `ARRIVES {RaidClock.format(view.opensAt - now)}`
	elseif view.status == "NeedsRadio" then
		return "USE RADIO"
	end
	return if view.status == "Later" then "LATER" else "CLOSED"
end

-- What to do at the marker itself, once the player is close enough to do it.
local function instruction(view: Types.ExtractView, status: string): string
	if view.status == "NeedsRadio" then
		return "Call the boat here"
	end
	return if view.status == "Open" and status ~= "TOO LATE" then `Board here · {status}` else status
end

-- Until its boat is called, an extraction with a radio leads to the radio, which stands apart from the boarding area.
local function goal(view: Types.ExtractView): Vector3
	return view.radio or view.position
end

-- What just changed, for a notification. Nil when it is not news.
local function news(view: Types.ExtractView, config: Destination.Extract, before: Types.ExtractStatus, now: number): string?
	if view.status == "Incoming" and view.opensAt then
		return `{config.displayName}: {config.vehicle:lower()} arrives in {math.ceil(view.opensAt - now)}s`
	elseif view.status == "Open" and before ~= "Open" then
		return `{HudView.BOAT} {config.displayName} is open. Board now`
	elseif view.status == "Closed" and before == "Open" then
		return `{config.displayName} has closed`
	end
	return nil
end

function ExtractView.build(gui: ScreenGui, notify: (string) -> ()): Extracts
	local panel = Instance.new("Frame")
	panel.Name, panel.Visible, panel.ZIndex = "Extractions", false, 0 -- below the bag
	panel.BackgroundColor3, panel.BackgroundTransparency = HudView.PETROL, 0.25
	Instance.new("UICorner").Parent = panel
	panel.Parent = gui
	local function place()
		-- Below the notifications on touch screens. Desktop keeps the corner free for chat.
		panel.Position = if UserInputService.TouchEnabled then UDim2.fromOffset(8, 96) else UDim2.new(0, 8, 0.42, 0)
	end
	place()
	UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(place)

	local rows: { [string]: Row } = {}
	local raidId: string? = nil
	local raidEndsAt = math.huge
	local running = false

	local function clear()
		for id, row in rows do
			row.name:Destroy()
			row.status:Destroy()
			row.marker.destroy()
			rows[id] = nil
		end
	end

	local function label(alignment: Enum.TextXAlignment, size: UDim2, position: UDim2): TextLabel
		local text = HudView.text(panel, "", size, position)
		text.TextXAlignment, text.TextColor3, text.ZIndex = alignment, HudView.IVORY, 0
		text.TextScaled, text.TextWrapped, text.TextSize = false, false, 15
		return text
	end

	local header = label(Enum.TextXAlignment.Left, UDim2.new(1, -16, 0, HEADER_HEIGHT), UDim2.fromOffset(8, 3))
	header.Text, header.TextSize = "THIS RAID'S WAYS OUT", 12

	local function draw()
		local now, from = workspace:GetServerTimeNow(), rootPosition()
		local points: { MarkerConfig.Point }, visible: { Row } = {}, {}
		for _, row in rows do
			local view, status = row.view, describe(row.view, row.config, now, raidEndsAt)
			local usable, target = view.status == "Open" and status ~= "TOO LATE", goal(view)
			row.name.Text = if from then `{arrow(from, target)} {row.config.displayName}` else row.config.displayName
			row.status.Text = status
			row.name.TextTransparency = if usable or view.status == "Incoming" then 0 else 0.25
			row.status.TextTransparency = row.name.TextTransparency
			row.status.Font = if view.status == "Incoming" then Enum.Font.GothamBold else Enum.Font.GothamMedium
			row.marker.place(target)
			row.marker.draw(if from then (target - from).Magnitude else math.huge, {
				title = if view.radio then `{row.config.displayName} radio` else row.config.displayName,
				status = instruction(view, status),
				usable = usable,
			})
			local point = row.marker.point()
			if point then
				table.insert(points, point)
				table.insert(visible, row)
			end
		end
		for i, pixels in MarkerConfig.lifts(points) do
			visible[i].marker.lift(pixels)
		end
	end

	local function run()
		if running then
			return
		end
		running = true
		task.spawn(function()
			while next(rows) do
				draw()
				task.wait(REFRESH_SECONDS)
			end
			running = false
		end)
	end

	local function update(state: Types.PlayerRaidState?)
		local views = if state then state.extracts else nil
		local endsAt = if state and state.cycle then state.cycle.endsAt else nil
		local shown = state ~= nil and state.extractsRevealed and views ~= nil
		panel.Visible = shown
		if not state or not views or not endsAt or state.raidId ~= raidId then
			clear()
		end
		if not state or not views or not endsAt then
			raidId = nil
			return
		end
		raidId, raidEndsAt = state.raidId, endsAt
		for i, view in views do
			local config, row = configs[view.id], rows[view.id]
			if not config then
				continue
			elseif row then
				local message = if row.view.status ~= view.status
					then news(view, config, row.view.status, workspace:GetServerTimeNow())
					else nil
				if message and shown then
					notify(message)
				end
				row.view = view
			else
				local y = HEADER_HEIGHT + 4 + (i - 1) * ROW_HEIGHT
				row = {
					view = view,
					config = config,
					name = label(Enum.TextXAlignment.Left, UDim2.new(0.56, -8, 0, ROW_HEIGHT), UDim2.fromOffset(8, y)),
					status = label(Enum.TextXAlignment.Right, UDim2.new(0.44, -8, 0, ROW_HEIGHT), UDim2.new(0.56, 0, 0, y)),
					marker = ExitMarker.build(view.id),
				}
				rows[view.id] = row
			end
			row.marker.show(shown and view.status ~= "Closed")
		end
		panel.Size = UDim2.fromOffset(PANEL_WIDTH, HEADER_HEIGHT + 8 + #views * ROW_HEIGHT)
		draw()
		run()
	end

	return {
		update = update,
		zone = function(): string?
			local from, now = rootPosition(), workspace:GetServerTimeNow()
			for id, row in rows do
				local offset = if from then from - row.view.position else nil
				if
					offset
					and row.view.status == "Open"
					and not closing(row.view, row.config, now)
					and math.abs(offset.Y) <= row.config.height
					and Vector3.new(offset.X, 0, offset.Z).Magnitude <= row.config.radius
				then
					return id
				end
			end
			return nil
		end,
	}
end

function ExtractView.onRadio(call: (extractId: string) -> ())
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		local radio = prompt.Parent
		local id = if radio and CollectionService:HasTag(radio, RADIO_TAG) then radio:GetAttribute("ExtractId") else nil
		if type(id) == "string" then
			call(id)
		end
	end)
end

return ExtractView
