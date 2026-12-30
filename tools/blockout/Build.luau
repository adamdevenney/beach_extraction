--!strict
-- Build.luau: architectural pieces shared by the island districts: rooms, arches, roofs, ramps and curved work.
-- Buildings that need turning are drawn square around the origin, then moved with Build.place.

local Kit = require(script.Parent.Kit)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S

local Build = {}

export type Openings = { { number } } -- { from, to, top above the floor }
export type Room = {
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	y: number,
	h: number,
	north: Openings?,
	south: Openings?,
	east: Openings?,
	west: Openings?,
	roof: string?, -- "flat" (default), "tile" or "none"
	wall: Kit.Style?,
	floor: Kit.Style?,
	depth: number?, -- how far the foundation reaches below the floor
}

local WALL = 1.2
local TILE_RISE = 5

function Build.place(model: Model, x: number, y: number, z: number, deg: number)
	model.WorldPivot = CFrame.identity
	model:PivotTo(CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(deg), 0))
end

local function decor(s: Kit.Style): Kit.Style
	local out = table.clone(s)
	out.collide, out.query, out.overlap = false, false, true
	return out
end

function Build.wedge(parent: Instance, name: string, size: Vector3, cf: CFrame, s: Kit.Style): BasePart
	local block = Kit.block(parent, name, size, cf, s)
	local p = Instance.new("WedgePart")
	for _, prop in
		{ "Name", "Anchored", "CanTouch", "CanCollide", "CanQuery", "Color", "Material", "Transparency", "CastShadow", "Size", "CFrame" }
	do
		(p :: any)[prop] = (block :: any)[prop]
	end
	p:SetAttribute("AllowOverlap", true)
	block:Destroy()
	p.Parent = parent
	return p
end

-- Rounds the top corners of an opening from a to b along `axis`, in a wall between f0 and f1. Decor only.
function Build.arch(
	parent: Instance,
	axis: "x" | "z",
	f0: number,
	f1: number,
	a: number,
	b: number,
	top: number,
	reach: number,
	s: Kit.Style
)
	local style = decor(s)
	local r = math.min((b - a) / 2, reach)
	local along = if axis == "x" then Vector3.xAxis else Vector3.zAxis
	local across = if axis == "x" then Vector3.zAxis else Vector3.xAxis
	local function corner(edge: number, dir: number)
		local function at(u: number, v: number): Vector3
			return along * (edge + dir * u) + across * ((f0 + f1) / 2) + Vector3.new(0, top - r + v, 0)
		end
		local back = along * -dir
		local down = -Vector3.yAxis
		local rot = CFrame.fromMatrix(Vector3.zero, down:Cross(back), down, back)
		local thick = f1 - f0 - 0.1
		Build.wedge(parent, "Haunch", Vector3.new(thick, 0.7 * r, 0.3 * r), rot + at(0.15 * r, 0.35 * r), style)
		Build.wedge(parent, "Crown", Vector3.new(thick, 0.3 * r, 0.7 * r), rot + at(0.65 * r, 0.85 * r), style)
		local size = along * (0.3 * r) + across * thick + Vector3.new(0, 0.3 * r, 0)
		Kit.block(parent, "Spandrel", size, CFrame.new(at(0.15 * r, 0.85 * r)), style)
	end
	corner(a, 1)
	corner(b, -1)
end

function Build.tileRoof(parent: Instance, x0: number, z0: number, x1: number, z1: number, y: number, rise: number)
	local mid, over = (z0 + z1) / 2, 1.2
	local size = Vector3.new(x1 - x0 + over * 2, rise, (z1 - z0) / 2 + over)
	local x = (x0 + x1) / 2
	Build.wedge(parent, "RoofS", size, CFrame.new(x, y + rise / 2, mid - size.Z / 2), S.Terracotta)
	Build.wedge(parent, "RoofN", size, CFrame.new(x, y + rise / 2, mid + size.Z / 2) * CFrame.Angles(0, math.pi, 0), S.Terracotta)
end

-- Floor, four walls with openings, and a roof. Openings 7 studs or wider are arched.
function Build.room(parent: Instance, name: string, r: Room): Model
	local model = Kit.model(parent, name)
	local wall, top = r.wall or S.Wall, r.y + r.h
	Kit.box(model, "Floor", r.x0, r.y - (r.depth or 5), r.z0, r.x1, r.y, r.z1, r.floor or S.Limestone)
	local function side(label: string, axis: "x" | "z", f0: number, f1: number, a: number, b: number, open: Openings?)
		local list = {}
		for _, o in open or {} do
			table.insert(list, { o[1], o[2], r.y + o[3] })
			if o[2] - o[1] >= 7 then
				Build.arch(model, axis, f0, f1, o[1], o[2], r.y + o[3], 5, wall)
			end
		end
		Kit.wall(model, label, axis, f0, f1, a, b, r.y, top, list, wall)
	end
	side("North", "x", r.z1 - WALL, r.z1, r.x0, r.x1, r.north)
	side("South", "x", r.z0, r.z0 + WALL, r.x0, r.x1, r.south)
	side("East", "z", r.x1 - WALL, r.x1, r.z0 + WALL, r.z1 - WALL, r.east)
	side("West", "z", r.x0, r.x0 + WALL, r.z0 + WALL, r.z1 - WALL, r.west)
	if r.roof == "tile" then
		Kit.box(model, "Eaves", r.x0, top, r.z0, r.x1, top + 0.6, r.z1, wall)
		Build.tileRoof(model, r.x0, r.z0, r.x1, r.z1, top + 0.6, TILE_RISE)
	elseif r.roof ~= "none" then
		local slab = Kit.box(model, "Roof", r.x0 - 0.8, top, r.z0 - 0.8, r.x1 + 0.8, top + 1.2, r.z1 + 0.8, wall)
		slab:SetAttribute("AllowOverlap", true)
	end
	return model
end

function Build.pergola(parent: Instance, name: string, x0: number, z0: number, x1: number, z1: number, y: number, h: number)
	local model = Kit.model(parent, name)
	for i, p in { { x0, z0 }, { x1, z0 }, { x0, z1 }, { x1, z1 } } do
		Kit.cyl(model, `Post{i}`, p[1], y, p[2], 0.5, y + h, S.Timber)
	end
	local slats = math.max(3, math.floor((x1 - x0) / 5))
	for i = 0, slats do
		local x = x0 + (x1 - x0) * i / slats
		Kit.box(model, `Slat{i}`, x - 0.3, y + h, z0 - 1.5, x + 0.3, y + h + 0.6, z1 + 1.5, S.TimberDecor)
	end
	Kit.box(model, "Climber", x0 + 1, y + h + 0.6, z0, x1 - 1, y + h + 1.4, z1, S.Foliage)
end

-- A walkable slope whose top runs from p0 to p1, with optional solid rails.
function Build.ramp(parent: Instance, name: string, p0: Vector3, p1: Vector3, width: number, rail: number?, s: Kit.Style)
	local model = Kit.model(parent, name)
	local style = table.clone(s)
	style.overlap = true
	local cf = CFrame.lookAt((p0 + p1) / 2, p1)
	local length = (p1 - p0).Magnitude
	Kit.block(model, "Slope", Vector3.new(width, 1, length + 0.6), cf * CFrame.new(0, -0.5, 0), style)
	if rail then
		for i, side in { -1, 1 } do
			Kit.block(model, `Rail{i}`, Vector3.new(0.5, rail, length), cf * CFrame.new(side * (width / 2 - 0.25), rail / 2, 0), style)
		end
	end
end

local function polar(cx: number, cz: number, radius: number, deg: number): CFrame
	local a = math.rad(deg)
	return CFrame.new(cx + math.cos(a) * radius, 0, cz + math.sin(a) * radius) * CFrame.Angles(0, -a, 0)
end
Build.polar = polar

-- Curved stair around a centre. Angles are in degrees from +X towards +Z.
function Build.arcSteps(
	parent: Instance,
	name: string,
	cx: number,
	cz: number,
	r0: number,
	r1: number,
	a0: number,
	a1: number,
	count: number,
	y0: number,
	rise: number,
	s: Kit.Style
)
	local model = Kit.model(parent, name)
	local style = table.clone(s)
	style.overlap = true
	local each = (a1 - a0) / count
	local width = math.rad(math.abs(each)) * r1 + 0.3
	for i = 1, count do
		local h = i * rise + 1.5
		Kit.block(
			model,
			`Step{i}`,
			Vector3.new(r1 - r0, h, width),
			polar(cx, cz, (r0 + r1) / 2, a0 + each * (i - 0.5)) + Vector3.new(0, y0 - 1.5 + h / 2, 0),
			style
		)
	end
end

function Build.arcWall(
	parent: Instance,
	name: string,
	cx: number,
	cz: number,
	radius: number,
	thick: number,
	a0: number,
	a1: number,
	count: number,
	y0: number,
	y1: number,
	s: Kit.Style
): Model
	local model = Kit.model(parent, name)
	local style = table.clone(s)
	style.overlap = true
	local each = (a1 - a0) / count
	local chord = 2 * (radius + thick / 2) * math.sin(math.rad(math.abs(each)) / 2) + 0.1
	for i = 1, count do
		Kit.block(
			model,
			`Piece{i}`,
			Vector3.new(thick, y1 - y0, chord),
			polar(cx, cz, radius, a0 + each * (i - 0.5)) + Vector3.new(0, (y0 + y1) / 2, 0),
			style
		)
	end
	return model
end

-- Invisible named point for a later milestone. Nothing reads these yet.
function Build.site(ctx: Kit.Ctx, kind: string, name: string, x: number, y: number, z: number)
	local found = ctx.root:FindFirstChild("FutureSites")
	local folder: Instance = if found then found else Kit.model(ctx.root, "FutureSites")
	local p = Kit.box(
		folder,
		name,
		x - 1,
		y,
		z - 1,
		x + 1,
		y + 1,
		z + 1,
		{ color = Metrics.Color.Petrol, collide = false, query = false, transparency = 1, shadow = false, overlap = true }
	)
	p:SetAttribute("FutureSite", kind)
end

return Build
