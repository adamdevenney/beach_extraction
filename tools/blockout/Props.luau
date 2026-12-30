--!strict
-- Props.luau: simplified furniture and foliage for the blockout (palms, parasols, loungers, planters, cover crates).
-- Small decor never collides or blocks raycasts; anything a player could hide behind does both.

local Kit = require(script.Parent.Kit)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color

local Props = {}

-- Palm: leaning trunk (solid) and a drooping crown (decor). `lean` in degrees, `heading` in degrees from +X.
function Props.palm(parent: Instance, name: string, x: number, y: number, z: number, height: number, lean: number, heading: number)
	local model = Kit.model(parent, name)
	local l, h = math.rad(lean), math.rad(heading)
	local dir = Vector3.new(math.sin(l) * math.cos(h), math.cos(l), math.sin(l) * math.sin(h))
	local base = Vector3.new(x, y, z)
	local top = base + dir * height
	local mid = (base + top) / 2
	local trunk =
		Kit.block(model, "Trunk", Vector3.new(height, 1.4, 1.4), CFrame.lookAt(mid, top) * CFrame.Angles(0, math.rad(90), 0), S.Trunk)
	trunk.Shape = Enum.PartType.Cylinder
	trunk.Size = Vector3.new(height, 1.4, 1.4) -- re-apply after the shape change
	for k = 0, 6 do
		local a = h + math.rad(k * 51.4 + 15)
		local lift, reach = 12 + (k * 37 % 25), 0.17 * height + 2
		local inner = CFrame.new(top) * CFrame.Angles(0, a, 0) * CFrame.Angles(math.rad(lift), 0, 0)
		local outer = inner * CFrame.new(0, 0, -reach * 0.8) * CFrame.Angles(math.rad(-lift - 30), 0, 0)
		local s = if k % 2 == 0 then S.Leaf else S.LeafDark
		Kit.blob(model, `Frond{k}`, Vector3.new(1.7, 0.35, reach * 1.25), inner * CFrame.new(0, 0, -reach / 2), s)
		Kit.blob(model, `Tip{k}`, Vector3.new(1.5, 0.3, reach * 1.6), outer * CFrame.new(0, 0, -reach * 0.5), s)
	end
	Kit.ball(model, "Crown", top, 1.8, S.FoliageDark)
end

function Props.parasol(parent: Instance, name: string, x: number, y: number, z: number, radius: number)
	local model = Kit.model(parent, name)
	Kit.cyl(model, "Pole", x, y, z, 0.2, y + 7, S.SteelDecor)
	Kit.cyl(model, "Canopy", x, y + 7, z, radius, y + 7.4, S.CoralDecor)
	Kit.cyl(model, "Finial", x, y + 7.4, z, radius * 0.35, y + 8, S.CoralDecor)
end

-- Sun lounger, `rot` in degrees about Y. Low frame collides (lying cover only); backrest is decor.
function Props.lounger(parent: Instance, name: string, x: number, y: number, z: number, rot: number)
	local model = Kit.model(parent, name)
	local cf = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(rot), 0)
	local frame = Kit.block(model, "Frame", Vector3.new(2.4, 1.1, 6), cf * CFrame.new(0, 0.55, 0.4), S.White)
	frame:SetAttribute("AllowOverlap", true)
	Kit.block(model, "Back", Vector3.new(2.4, 0.4, 2.4), cf * CFrame.new(0, 1.6, -2.9) * CFrame.Angles(math.rad(50), 0, 0), S.CoralDecor)
end

-- Planter box with a hedge: low cover between `x0..x1`, `z0..z1`, total height 4.
function Props.planter(parent: Instance, name: string, x0: number, z0: number, x1: number, z1: number, y: number)
	local model = Kit.model(parent, name)
	Kit.box(model, "Box", x0, y, z0, x1, y + 3, z1, S.WallShade)
	Kit.box(model, "Hedge", x0 + 0.3, y + 3, z0 + 0.3, x1 - 0.3, y + Metrics.LOW_COVER + 0.5, z1 - 0.3, S.Hedge)
end

function Props.roundPlanter(parent: Instance, name: string, x: number, y: number, z: number, radius: number)
	local model = Kit.model(parent, name)
	Kit.cyl(model, "Bowl", x, y, z, radius, y + 3, S.WallShade)
	Kit.cyl(model, "Soil", x, y + 3, z, radius - 0.6, y + 3.4, S.Hedge)
	Props.palm(model, "Palm", x, y + 3.4, z, 18, 8, 40)
end

function Props.crate(
	parent: Instance,
	name: string,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	y: number,
	height: number,
	color: Color3?
)
	local s = if color then { color = color } :: Kit.Style else S.Timber
	Kit.box(parent, name, x0, y, z0, x1, y + height, z1, s)
end

function Props.table(parent: Instance, name: string, x: number, y: number, z: number)
	local model = Kit.model(parent, name)
	Kit.cyl(model, "Top", x, y + 2.5, z, 1.8, y + 2.8, S.White)
	Kit.cyl(model, "Stem", x, y, z, 0.25, y + 2.5, S.SteelDecor)
end

function Props.lamp(parent: Instance, name: string, x: number, y: number, z: number)
	local model = Kit.model(parent, name)
	Kit.cyl(model, "Post", x, y, z, 0.25, y + 11, { color = C.Petrol, collide = false, query = false })
	Kit.ball(model, "Globe", Vector3.new(x, y + 11.6, z), 1.4, { color = C.Ivory, collide = false, query = false })
end

function Props.bollard(parent: Instance, name: string, x: number, y: number, z: number)
	Kit.cyl(parent, name, x, y, z, 0.6, y + 1.6, S.Petrol)
end

return Props
