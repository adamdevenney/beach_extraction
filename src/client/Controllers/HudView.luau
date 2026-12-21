--!strict
-- HudView.luau: builds the raid HUD instances (kit panel, pouch/board buttons, result panel, Pier 3 marker).
-- Layout and palette only, no game logic. Every button is at least 64px so thumbs can hit it.

local UserInputService = game:GetService("UserInputService")

local Kits = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Configs"):WaitForChild("Kits"))

local IVORY = Color3.fromRGB(244, 239, 227)
local PETROL = Color3.fromRGB(31, 78, 90)
local CORAL = Color3.fromRGB(214, 140, 120) -- faded canvas
local RESCUE = Color3.fromRGB(255, 90, 31) -- exits only, always with BOAT
local MIN_TOUCH = 64

export type Hud = {
	gui: ScreenGui,
	toast: TextLabel,
	kitPanel: Frame,
	kitTitle: TextLabel,
	kitButtons: { TextButton },
	riskButton: TextButton,
	storeButton: TextButton,
	extractButton: TextButton,
	resultPanel: Frame,
	resultBody: TextLabel,
	retryButton: TextButton,
}

local HudView = {}

HudView.BOAT = "⛴"

-- Shows "[F] " style hints only when a keyboard is present.
function HudView.key(k: string): string
	return if UserInputService.KeyboardEnabled then `[{k}] ` else ""
end

local function frame(parent: Instance, size: UDim2, position: UDim2): Frame
	local f = Instance.new("Frame")
	f.Size, f.Position, f.AnchorPoint = size, position, Vector2.new(0.5, 0.5)
	f.BackgroundColor3 = IVORY
	f.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Color, stroke.Thickness = PETROL, 2
	stroke.Parent = f
	Instance.new("UICorner").Parent = f
	f.Parent = parent
	return f
end

local function text(parent: Instance, value: string, size: UDim2, position: UDim2): TextLabel
	local l = Instance.new("TextLabel")
	l.Text, l.Size, l.Position = value, size, position
	l.BackgroundTransparency = 1
	l.TextColor3, l.Font, l.TextScaled, l.TextWrapped = PETROL, Enum.Font.GothamMedium, true, true
	l.Parent = parent
	return l
end

local function button(parent: Instance, value: string, size: UDim2, position: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Text, b.Size, b.Position = value, size, position
	b.BackgroundColor3, b.TextColor3 = color, IVORY
	b.Font, b.TextScaled, b.TextWrapped = Enum.Font.GothamBold, true, true
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(MIN_TOUCH, MIN_TOUCH)
	limit.Parent = b
	Instance.new("UICorner").Parent = b
	b.Parent = parent
	return b
end

function HudView.build(playerGui: Instance): Hud
	local gui = Instance.new("ScreenGui")
	gui.Name = "RaidHud"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.Parent = playerGui

	local toast = text(gui, "", UDim2.new(0.5, 0, 0, 36), UDim2.new(0.25, 0, 0, 12))
	toast.TextStrokeColor3, toast.TextStrokeTransparency = IVORY, 0.2

	local kitPanel = frame(gui, UDim2.fromScale(0.6, 0.5), UDim2.fromScale(0.5, 0.45))
	local kitTitle = text(kitPanel, "Choose your kit", UDim2.fromScale(0.9, 0.14), UDim2.fromScale(0.05, 0.03))
	local kitButtons: { TextButton } = {}
	for i, kitId in Kits.ORDER do
		local kit = Kits.get(kitId)
		local label = `{HudView.key(tostring(i))}{kit.displayName}\n{kit.blurb}`
		kitButtons[i] = button(kitPanel, label, UDim2.fromScale(0.29, 0.5), UDim2.fromScale(0.035 + (i - 1) * 0.32, 0.2), PETROL)
	end
	local riskButton = button(kitPanel, "", UDim2.fromScale(0.6, 0.18), UDim2.fromScale(0.2, 0.77), CORAL)

	-- Bottom-right thumb zone. Board sits above Pouch and is the only rescue-orange control.
	local storeButton = button(gui, "", UDim2.fromOffset(150, 72), UDim2.new(1, -170, 1, -100), PETROL)
	local extractButton = button(gui, "", UDim2.fromOffset(150, 72), UDim2.new(1, -170, 1, -184), RESCUE)

	local resultPanel = frame(gui, UDim2.fromScale(0.55, 0.55), UDim2.fromScale(0.5, 0.5))
	local resultBody = text(resultPanel, "", UDim2.fromScale(0.9, 0.68), UDim2.fromScale(0.05, 0.04))
	local retryButton = button(resultPanel, `{HudView.key("Enter")}Raid again`,
		UDim2.fromScale(0.5, 0.2), UDim2.fromScale(0.25, 0.76), PETROL)

	return {
		gui = gui,
		toast = toast,
		kitPanel = kitPanel,
		kitTitle = kitTitle,
		kitButtons = kitButtons,
		riskButton = riskButton,
		storeButton = storeButton,
		extractButton = extractButton,
		resultPanel = resultPanel,
		resultBody = resultBody,
		retryButton = retryButton,
	}
end

-- A client-only, non-colliding anchor with a rescue-orange "⛴ PIER 3" tag above the exit.
function HudView.pierMarker(position: Vector3): Part
	local anchor = Instance.new("Part")
	anchor.Anchored, anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = true, false, false, false
	anchor.Transparency, anchor.Size = 1, Vector3.one
	anchor.Position = position + Vector3.new(0, 8, 0)
	local billboard = Instance.new("BillboardGui")
	billboard.Size, billboard.AlwaysOnTop = UDim2.fromOffset(140, 44), true
	billboard.Parent = anchor
	local tag = text(billboard, `{HudView.BOAT} PIER 3`, UDim2.fromScale(1, 1), UDim2.new())
	tag.BackgroundTransparency, tag.BackgroundColor3, tag.TextColor3 = 0, RESCUE, IVORY
	anchor.Parent = workspace
	return anchor
end

return HudView
