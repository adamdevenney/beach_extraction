--!strict
-- BagView.luau: the carried-items panel. Each eligible item is one tap or one number key from being insured.
-- The insured item is marked with a filled row, a border and the word INSURED, never by colour alone.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Items = require(Shared:WaitForChild("Configs"):WaitForChild("Items"))
local HudView = require(script.Parent:WaitForChild("HudView"))

local PANEL_TOP = 96 -- below the raid clock and notifications
local GAP = 16
local MAX_WIDTH = 420
local MIN_WIDTH = 240
local ROW_HEIGHT = 64
local LOANED_ROW_HEIGHT = 32

export type Bag = {
	panel: Frame,
	closeButton: TextButton,
	render: (inventory: Types.RaidInventory) -> (),
	eligible: { string }, -- uids in the order shown, matching the number keys
}

local BagView = {}

function BagView.used(inventory: Types.RaidInventory): number
	local used = 0
	for _, item in inventory.items do
		used += if item.ownership == "Scavenged" then 1 else 0
	end
	return used
end

function BagView.build(hud: HudView.Hud, insure: (uid: string) -> ()): Bag
	local panel = HudView.frame(hud.gui, UDim2.new(), UDim2.new())
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Name = "Bag"
	local width = Instance.new("UISizeConstraint")
	width.MaxSize = Vector2.new(MAX_WIDTH, 560)
	width.Parent = panel
	-- Centred when that clears the action buttons, otherwise beside them, or above them on narrow screens.
	local function place()
		local size = hud.gui.AbsoluteSize
		local buttons, topButton = hud.bagButton.Position, hud.extractButton.Position
		local buttonsLeft = size.X + buttons.X.Offset
		local centredRight = (size.X + math.min(MAX_WIDTH, size.X - 2 * GAP)) / 2
		local besideWidth = math.min(MAX_WIDTH, buttonsLeft - 2 * GAP)
		if centredRight + GAP <= buttonsLeft then
			panel.Position, panel.Size = UDim2.new(0.5, 0, 0, PANEL_TOP), UDim2.new(1, -2 * GAP, 0.8, -PANEL_TOP)
		elseif besideWidth >= MIN_WIDTH then
			panel.Position = UDim2.fromOffset(buttonsLeft - GAP - besideWidth / 2, PANEL_TOP)
			panel.Size = UDim2.new(0, besideWidth, 0.8, -PANEL_TOP)
		else
			panel.Position = UDim2.new(0.5, 0, 0, PANEL_TOP)
			panel.Size = UDim2.new(1, -2 * GAP, 1, topButton.Y.Offset - GAP - PANEL_TOP)
		end
	end
	place()
	hud.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	hud.bagButton:GetPropertyChangedSignal("Position"):Connect(place)

	local title = HudView.text(panel, "", UDim2.new(1, -104, 0, 56), UDim2.fromOffset(16, 12))
	title.TextXAlignment = Enum.TextXAlignment.Left
	HudView.capText(title, 20)
	local closeButton = HudView.button(panel, "×", UDim2.fromOffset(64, 64), UDim2.new(1, -72, 0, 8), HudView.PETROL)
	HudView.capText(closeButton, 32)

	local list = Instance.new("ScrollingFrame")
	list.Size, list.Position = UDim2.new(1, -24, 1, -92), UDim2.fromOffset(12, 80)
	list.BackgroundTransparency, list.BorderSizePixel, list.ScrollBarThickness = 1, 0, 6
	list.ScrollBarImageColor3 = HudView.PETROL
	list.CanvasSize, list.AutomaticCanvasSize = UDim2.new(), Enum.AutomaticSize.Y
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding, layout.SortOrder = UDim.new(0, 6), Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local inset = Instance.new("UIPadding") -- keeps row borders inside the clipped list
	inset.PaddingTop, inset.PaddingLeft, inset.PaddingBottom = UDim.new(0, 4), UDim.new(0, 4), UDim.new(0, 4)
	inset.Parent = list

	local bag: Bag
	local function addRow(item: Types.ItemInstance, order: number, insured: boolean, pending: boolean)
		local name = Items.get(item.itemId).displayName
		if item.ownership == "Loaner" then
			local row = HudView.text(list, `{name} · on loan`, UDim2.new(1, -12, 0, LOANED_ROW_HEIGHT), UDim2.new())
			row.TextXAlignment, row.LayoutOrder, row.TextTransparency = Enum.TextXAlignment.Left, 100 + order, 0.3
			HudView.capText(row, 16)
			return
		end
		table.insert(bag.eligible, item.uid)
		local status = if pending then "insuring…" elseif insured then "INSURED" else "tap to insure"
		local label = `{HudView.key(tostring(#bag.eligible))}{name} · {status}`
		local row = HudView.button(list, label, UDim2.new(1, -12, 0, ROW_HEIGHT), UDim2.new(), HudView.PETROL)
		row.LayoutOrder = order
		HudView.capText(row, 20)
		if not insured then
			row.BackgroundColor3, row.TextColor3 = HudView.IVORY, HudView.PETROL
		end
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color, stroke.Thickness = HudView.PETROL, if insured then 4 else 1
		stroke.Parent = row
		row.Activated:Connect(function()
			insure(item.uid)
		end)
	end

	bag = {
		panel = panel,
		closeButton = closeButton,
		eligible = {},
		render = function(inventory: Types.RaidInventory)
			for _, child in list:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			table.clear(bag.eligible)
			title.Text = `Bag {BagView.used(inventory)}/{inventory.bagSlots} · one item can be insured`
			for i, item in inventory.items do
				addRow(item, i, item.uid == inventory.insuredUid, item.uid == inventory.pendingInsuredUid)
			end
		end,
	}
	return bag
end

return BagView
