--!strict
-- ExitMarker.luau: one extraction's marker in the world. It shows less the further away it is.
-- Client-only, so it still shows the way while the place itself is not streamed in.

local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MarkerConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MarkerConfig"))
local HudView = require(script.Parent:WaitForChild("HudView"))

local FADE = TweenInfo.new(MarkerConfig.FADE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local ICON = MarkerConfig.ICON_SIZE
local STROKE_FADE = 0.25 -- outlines stay lighter than what they surround
local ANCHOR_HEIGHT = 8
local MIN_LIFT_CHANGE = 2

export type Look = { title: string, status: string, usable: boolean }

export type ExitMarker = {
	place: (position: Vector3) -> (),
	show: (shown: boolean) -> (),
	draw: (distance: number, look: Look) -> (),
	point: () -> MarkerConfig.Point?, -- where it is on screen, or nil when it is not on screen
	lift: (pixels: number) -> (),
	destroy: () -> (),
}

local ExitMarker = {}

local function outline(parent: Instance): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color, stroke.Thickness = HudView.PETROL, 1.5
	stroke.Parent = parent
	return stroke
end

function ExitMarker.build(id: string): ExitMarker
	local anchor = Instance.new("Part")
	anchor.Name = "ExitMarker"
	anchor.Anchored, anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = true, false, false, false
	anchor.Transparency, anchor.Size = 1, Vector3.one
	anchor:SetAttribute("ExtractId", id)

	local billboard = Instance.new("BillboardGui")
	billboard.Size, billboard.AlwaysOnTop = UDim2.fromOffset(MarkerConfig.WIDTH, MarkerConfig.HEIGHT), true
	billboard.Parent = anchor

	local icon = HudView.text(billboard, HudView.BOAT, UDim2.fromOffset(ICON, ICON), UDim2.new(0.5, 0, 1, -1))
	icon.Name, icon.AnchorPoint = "Icon", Vector2.new(0.5, 1)
	icon.BackgroundColor3, icon.TextColor3 = HudView.PETROL, HudView.IVORY
	HudView.capText(icon, 18)
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(1, 0)
	round.Parent = icon

	local label = HudView.text(billboard, "", UDim2.new(1, 0, 1, -ICON - 3), UDim2.new())
	label.Name, label.TextScaled, label.TextWrapped, label.TextSize = "Label", false, false, 13
	label.TextColor3, label.TextYAlignment = HudView.IVORY, Enum.TextYAlignment.Bottom
	local stroke = outline(label)

	for _, item in { icon, label } do
		item.TextTransparency = 1
	end
	icon.BackgroundTransparency, stroke.Transparency = 1, 1

	local band: number? = nil
	local lifted = 0

	local function fade(opacity: number, labelled: boolean)
		local labelTransparency = if labelled then 1 - opacity else 1
		TweenService:Create(icon, FADE, { TextTransparency = 1 - opacity, BackgroundTransparency = 1 - opacity }):Play()
		TweenService:Create(label, FADE, { TextTransparency = labelTransparency }):Play()
		TweenService:Create(stroke, FADE, { Transparency = math.min(labelTransparency + STROKE_FADE, 1) }):Play()
	end

	return {
		place = function(position)
			anchor.Position = position + Vector3.new(0, ANCHOR_HEIGHT, 0)
		end,
		show = function(shown)
			anchor.Parent = if shown then workspace else nil
		end,
		draw = function(distance, look)
			local now = MarkerConfig.band(distance, band)
			local rules = MarkerConfig.BANDS[now]
			local lines = {}
			if rules.name then
				table.insert(lines, look.title)
			end
			if rules.status then
				table.insert(lines, look.status)
			elseif rules.distance then
				table.insert(lines, tostring(math.floor(distance)))
			end
			if #lines > 0 then
				label.Text = table.concat(lines, "\n") -- otherwise the old text fades out
			end
			icon.BackgroundColor3 = if look.usable then HudView.RESCUE else HudView.PETROL
			if now ~= band then
				band = now
				fade(rules.opacity, #lines > 0)
			end
		end,
		point = function()
			local camera = workspace.CurrentCamera
			local at, visible = camera:WorldToViewportPoint(anchor.Position)
			if not visible or not anchor.Parent then
				return nil
			end
			local rules = MarkerConfig.BANDS[band or #MarkerConfig.BANDS]
			return { x = at.X, y = at.Y, depth = at.Z, width = if rules.name then MarkerConfig.WIDTH else ICON * 1.5 }
		end,
		lift = function(pixels)
			if math.abs(pixels - lifted) >= MIN_LIFT_CHANGE then
				lifted = pixels
				TweenService:Create(billboard, FADE, { SizeOffset = Vector2.new(0, pixels / MarkerConfig.HEIGHT) }):Play()
			end
		end,
		destroy = function()
			anchor:Destroy()
		end,
	}
end

return ExitMarker
