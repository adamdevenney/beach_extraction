--!strict
-- HudView.luau: builds the HUD instances (yacht lobby, pouch/board buttons, results panel, Pier 3 marker).
-- Layout and palette only, no game logic. Every button is at least 64px so thumbs can hit it.

local UserInputService = game:GetService("UserInputService")

local Kits = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Configs"):WaitForChild("Kits"))

local IVORY = Color3.fromRGB(244, 239, 227)
local PETROL = Color3.fromRGB(31, 78, 90)
local RESCUE = Color3.fromRGB(255, 90, 31) -- exits only, always with BOAT
local MIN_TOUCH = 64
local DESTINATION = "The evacuated resort"

export type Hud = {
	gui: ScreenGui,
	toast: TextLabel,
	lobby: Frame,
	deployButton: TextButton,
	storeButton: TextButton,
	extractButton: TextButton,
	resultPanel: Frame,
	resultTitle: TextLabel,
	resultBody: TextLabel,
	returnButton: TextButton,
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

local function capText(target: TextLabel | TextButton, maxSize: number)
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxSize
	limit.Parent = target
end

local function buildLobby(gui: ScreenGui): (Frame, TextButton)
	local lobby = Instance.new("Frame")
	lobby.Name, lobby.Size, lobby.BackgroundTransparency, lobby.Visible = "Lobby", UDim2.fromScale(1, 1), 1, false
	lobby.Parent = gui

	local title = text(lobby, "SUN-BLEACHED RESORT", UDim2.new(1, -48, 0.14, 0), UDim2.new(0, 24, 0, 16))
	title.Font, title.TextXAlignment, title.TextColor3 = Enum.Font.GothamBold, Enum.TextXAlignment.Left, IVORY
	capText(title, 48)

	local card = frame(lobby, UDim2.new(1, -32, 0, 184), UDim2.new(0.5, 0, 1, -16))
	card.AnchorPoint, card.Visible = Vector2.new(0.5, 1), true
	local width = Instance.new("UISizeConstraint")
	width.MaxSize = Vector2.new(460, math.huge)
	width.Parent = card

	local kit = Kits.get(Kits.DEFAULT_KIT)
	local details = {
		`Destination: {DESTINATION}`,
		`Loadout: {kit.displayName} ({table.concat(kit.starterGear, ", ")})`,
	}
	for i, detail in details do
		local line = text(card, detail, UDim2.new(1, -32, 0, 28), UDim2.fromOffset(16, 12 + (i - 1) * 32))
		line.TextXAlignment = Enum.TextXAlignment.Left
		capText(line, 20)
	end
	local deployButton = button(card, "", UDim2.new(1, -32, 0, 80), UDim2.fromOffset(16, 88), PETROL)
	deployButton.Name = "Deploy"
	capText(deployButton, 36)
	return lobby, deployButton
end

function HudView.build(playerGui: Instance): Hud
	local gui = Instance.new("ScreenGui")
	gui.Name = "RaidHud"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.Parent = playerGui

	local toast = text(gui, "", UDim2.new(0.5, 0, 0, 36), UDim2.new(0.25, 0, 0, 12))
	toast.TextStrokeColor3, toast.TextStrokeTransparency = IVORY, 0.2

	local lobby, deployButton = buildLobby(gui)

	-- Bottom-right thumb zone. Board sits above Pouch and is the only rescue-orange control.
	local storeButton = button(gui, "", UDim2.fromOffset(150, 72), UDim2.new(1, -170, 1, -100), PETROL)
	local extractButton = button(gui, "", UDim2.fromOffset(150, 72), UDim2.new(1, -170, 1, -184), RESCUE)

	local resultPanel = frame(gui, UDim2.fromScale(0.55, 0.55), UDim2.fromScale(0.5, 0.5))
	local resultTitle = text(resultPanel, "", UDim2.fromScale(0.9, 0.16), UDim2.fromScale(0.05, 0.05))
	resultTitle.Font = Enum.Font.GothamBold
	capText(resultTitle, 40)
	local resultBody = text(resultPanel, "", UDim2.fromScale(0.9, 0.46), UDim2.fromScale(0.05, 0.24))
	capText(resultBody, 24)
	local returnButton = button(resultPanel, `{HudView.key("Enter")}Return to Yacht`,
		UDim2.fromScale(0.5, 0.2), UDim2.fromScale(0.25, 0.76), PETROL)
	capText(returnButton, 28)

	return {
		gui = gui,
		toast = toast,
		lobby = lobby,
		deployButton = deployButton,
		storeButton = storeButton,
		extractButton = extractButton,
		resultPanel = resultPanel,
		resultTitle = resultTitle,
		resultBody = resultBody,
		returnButton = returnButton,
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
