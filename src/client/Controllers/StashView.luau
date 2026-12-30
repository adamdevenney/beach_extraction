--!strict
-- StashView.luau: the yacht's read-only stash. Shows only what the server says is saved, and asks for it when opened.

local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Items = require(Shared:WaitForChild("Configs"):WaitForChild("Items"))
local HudView = require(script.Parent:WaitForChild("HudView"))

local ROW_HEIGHT = 48
local SCROLL_STEP = 96
local RARITY_ORDER: { [string]: number } = { Legendary = 1, Epic = 2, Rare = 3, Uncommon = 4, Common = 5 }

export type Stash = {
	toggle: () -> (),
	update: (state: Types.PlayerRaidState?) -> (),
}

local StashView = {}

local function rank(stack: Types.StashStack): number
	return RARITY_ORDER[Items.get(stack.itemId).rarity or ""] or 6
end

-- Best finds first, then by name. Equipment has no rarity and comes last.
function StashView.sorted(stacks: { Types.StashStack }): { Types.StashStack }
	local list = table.clone(stacks)
	table.sort(list, function(a, b)
		if rank(a) ~= rank(b) then
			return rank(a) < rank(b)
		end
		return Items.get(a.itemId).displayName < Items.get(b.itemId).displayName
	end)
	return list
end

function StashView.details(stack: Types.StashStack): string
	local def = Items.get(stack.itemId)
	local text = if def.rarity then `{def.rarity} · {def.category}` else def.category
	return if stack.packed > 0 then `{text} · {stack.packed} packed for the next raid` else text
end

function StashView.build(hud: HudView.Hud, request: () -> ()): Stash
	local panel = HudView.frame(hud.gui, UDim2.new(1, -32, 1, -24), UDim2.fromScale(0.5, 0.5))
	panel.Name, panel.Active = "Stash", true -- taps must not reach the lobby behind it
	local size = Instance.new("UISizeConstraint")
	size.MaxSize = Vector2.new(520, 620)
	size.Parent = panel

	local title = HudView.text(panel, "Your stash", UDim2.new(1, -104, 0, 32), UDim2.fromOffset(16, 8))
	title.Font, title.TextXAlignment = Enum.Font.GothamBold, Enum.TextXAlignment.Left
	HudView.capText(title, 24)
	local note = HudView.text(panel, "", UDim2.new(1, -104, 0, 32), UDim2.fromOffset(16, 40))
	note.TextXAlignment = Enum.TextXAlignment.Left
	HudView.capText(note, 14)
	local closeButton = HudView.button(panel, "×", UDim2.fromOffset(64, 64), UDim2.new(1, -72, 0, 8), HudView.PETROL)
	closeButton.Name = "Close"
	HudView.capText(closeButton, 32)

	local list = Instance.new("ScrollingFrame")
	list.Name, list.Size, list.Position = "Items", UDim2.new(1, -24, 1, -92), UDim2.fromOffset(12, 80)
	list.BackgroundTransparency, list.BorderSizePixel, list.ScrollBarThickness = 1, 0, 6
	list.ScrollBarImageColor3, list.ScrollingDirection = HudView.PETROL, Enum.ScrollingDirection.Y
	list.CanvasSize, list.AutomaticCanvasSize = UDim2.new(), Enum.AutomaticSize.Y
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local view: Types.StashView? = nil
	local pendingSave = false

	local function cell(row: Instance, value: string, width: UDim2, position: UDim2, textSize: number): TextLabel
		local label = HudView.text(row, value, width, position)
		label.TextScaled, label.TextWrapped, label.TextSize = false, false, textSize
		label.TextTruncate, label.TextXAlignment = Enum.TextTruncate.AtEnd, Enum.TextXAlignment.Left
		return label
	end

	local function addRow(stack: Types.StashStack, order: number)
		local row = Instance.new("Frame")
		row.Name, row.LayoutOrder, row.Size = stack.itemId, order, UDim2.new(1, -10, 0, ROW_HEIGHT)
		row.BackgroundColor3, row.BorderSizePixel = HudView.PETROL, 0
		row.BackgroundTransparency = if order % 2 == 0 then 1 else 0.92
		local name = cell(row, Items.get(stack.itemId).displayName, UDim2.new(1, -72, 0, 24), UDim2.fromOffset(8, 3), 17)
		name.Font = Enum.Font.GothamBold
		cell(row, StashView.details(stack), UDim2.new(1, -72, 0, 18), UDim2.fromOffset(8, 26), 13)
		local count = cell(row, `×{stack.count}`, UDim2.fromOffset(52, ROW_HEIGHT), UDim2.new(1, -60, 0, 0), 18)
		count.TextXAlignment = Enum.TextXAlignment.Right
		row.Parent = list
	end

	local function draw()
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		title.Text = if view then `Your stash · {view.total} {if view.total == 1 then "item" else "items"}` else "Your stash"
		note.Text = if pendingSave
			then "Your last raid is still being saved. Its items appear here once confirmed."
			elseif not view then "Loading…"
			elseif view.total == 0 then "Nothing here yet. Extract with a find to keep it."
			else "Saved and safe on the yacht."
		for i, stack in if view then StashView.sorted(view.stacks) else {} do
			addRow(stack, i)
		end
	end

	local function toggle()
		if panel.Visible then
			panel.Visible = false
		elseif hud.lobby.Visible and hud.stashButton.Visible then
			view, panel.Visible = nil, true
			draw()
			request()
		end
	end

	Remotes.StashUpdated.OnClientEvent:Connect(function(newView: Types.StashView)
		view = newView
		draw()
	end)
	closeButton.Activated:Connect(toggle)
	hud.stashButton.Activated:Connect(toggle)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local step = if input.KeyCode == Enum.KeyCode.Down or input.KeyCode == Enum.KeyCode.DPadDown
			then SCROLL_STEP
			elseif input.KeyCode == Enum.KeyCode.Up or input.KeyCode == Enum.KeyCode.DPadUp then -SCROLL_STEP
			else nil
		if step and panel.Visible and not processed then
			local last = math.max(list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y, 0)
			list.CanvasPosition = Vector2.new(0, math.clamp(list.CanvasPosition.Y + step, 0, last))
		end
	end)

	return {
		toggle = toggle,
		update = function(state)
			local onYacht = state ~= nil and state.phase == "Yacht"
			hud.stashButton.Visible = onYacht and state ~= nil and state.profile == "Ready"
			hud.stashButton.Text = `{HudView.key("I", "X")}STASH`
			if not hud.stashButton.Visible then
				panel.Visible = false
			end
			local lastRaid = if state then state.lastRaid else nil
			local wasPending = pendingSave
			pendingSave = lastRaid ~= nil and not lastRaid.saved
			if panel.Visible and wasPending ~= pendingSave then
				draw()
				request()
			end
		end,
	}
end

return StashView
