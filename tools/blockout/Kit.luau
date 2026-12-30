--!strict
-- Kit.luau: part factory for the resort blockout. Parts are anchored, never touch-tested and marked as generated.
-- Shapes are authored as axis-aligned min/max boxes so zone modules read like a floor plan.

local Metrics = require(script.Parent.Metrics)

local Kit = {}

Kit.ATTR = "GeneratedBy"
Kit.TAG = "ResortBlockout"

export type Style = {
	color: Color3,
	material: Enum.Material?,
	collide: boolean?, -- default true
	query: boolean?, -- default: same as collide (decor never blocks raycasts)
	transparency: number?,
	shadow: boolean?, -- default true
	overlap: boolean?, -- intended interpenetration; Validate skips it
}

export type Ctx = {
	root: Model,
	spawns: Instance, -- workspace.Spawns
	landmarks: Instance, -- workspace.Landmarks
	extracts: Instance, -- workspace.Extracts
}

local C = Metrics.Color

local function style(color: Color3, extra: { [string]: any }?): Style
	local s: Style = { color = color }
	if extra then
		s.material = extra.material
		s.collide = extra.collide
		s.query = extra.query
		s.transparency = extra.transparency
		s.shadow = extra.shadow
		s.overlap = extra.overlap
	end
	return s
end

local DECOR = { collide = false, query = false }
local M = Enum.Material
local LEAF = { material = M.LeafyGrass, collide = false, query = false, overlap = true }
local SPRIG = { material = M.LeafyGrass, collide = false, query = false, shadow = false, overlap = true }

Kit.S = {
	Wall = style(C.Ivory, { material = M.Plaster }),
	WallShade = style(C.IvoryShade, { material = M.Plaster }),
	Deck = style(C.Deck, { material = M.Limestone }),
	Promenade = style(C.Promenade, { material = M.Limestone }),
	Sand = style(C.Sand, { material = Enum.Material.Sand }),
	WetSand = style(C.WetSand, { material = Enum.Material.Sand }),
	Timber = style(C.Timber, { material = M.WoodPlanks }),
	Concrete = style(C.Concrete, { material = M.Concrete }),
	Asphalt = style(C.Asphalt),
	PoolTile = style(C.PoolTile),
	Water = style(C.Pool, { collide = false, query = false, transparency = 0.35, shadow = false }),
	Sea = style(C.Sea, { collide = false, query = false, transparency = 0.15, shadow = false, overlap = true }),
	SeaFloor = style(C.SeaFloor, { material = Enum.Material.Sand }),
	Glass = style(C.Glass, { collide = false, query = false, shadow = false }),
	Coral = style(C.Coral),
	CoralDecor = style(C.Coral, { collide = false, query = false, overlap = true }),
	Petrol = style(C.Petrol),
	Rescue = style(C.Rescue),
	Hedge = style(C.Foliage, { material = M.LeafyGrass }),
	Foliage = style(C.Leaf, LEAF),
	FoliagePale = style(C.LeafPale, LEAF),
	Leaf = style(C.Leaf, SPRIG), -- small leaves cast no shadow
	LeafDark = style(C.LeafDeep, SPRIG),
	LeafPale = style(C.LeafPale, SPRIG),
	FoliageDark = style(C.LeafDeep, LEAF),
	Bougainvillea = style(C.Bougainvillea, SPRIG),
	Trunk = style(C.Trunk, { material = M.Wood, overlap = true }),
	Bark = style(C.Bark, { material = M.Wood, overlap = true }),
	Rock = style(C.Rock, { material = Enum.Material.Slate, overlap = true }),
	Limestone = style(C.Limestone, { material = M.Limestone, overlap = true }),
	Terracotta = style(C.Terracotta, { material = M.ClayRoofTiles, overlap = true }),
	Shutter = style(C.Shutter, { material = M.WoodPlanks, collide = false, query = false, overlap = true }),
	TimberDecor = style(C.Timber, { material = M.WoodPlanks, collide = false, query = false, overlap = true }),
	TimberScreen = style(C.Shutter, { material = M.WoodPlanks, overlap = true }),
	CaveRock = style(Color3.fromRGB(150, 141, 124), { material = M.Rock, overlap = true }),
	Canvas = style(C.Canvas, { material = M.Fabric, collide = false, query = false, overlap = true }),
	Steel = style(C.Steel),
	SteelDecor = style(C.Steel, DECOR),
	White = style(C.White),
	Hull = style(C.White, { overlap = true }),
	Guard = style(C.Rescue, { collide = true, query = false, transparency = 1, shadow = false }),
}

local function apply(p: BasePart, name: string, s: Style, parent: Instance)
	local collide = if s.collide == nil then true else s.collide
	p.Name = name
	p.Anchored = true
	p.CanTouch = false
	p.CanCollide = collide
	p.CanQuery = if s.query == nil then collide else s.query
	p.Color = s.color
	p.Material = s.material or Enum.Material.SmoothPlastic
	p.Transparency = s.transparency or 0
	p.CastShadow = if s.shadow == nil then true else s.shadow
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if s.overlap then
		p:SetAttribute("AllowOverlap", true)
	end
	p.Parent = parent
end

function Kit.model(parent: Instance, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

function Kit.box(parent: Instance, name: string, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, s: Style): Part
	if x1 <= x0 or y1 <= y0 or z1 <= z0 then
		warn(`[ResortBlockout] degenerate box {parent.Name}.{name}`)
	end
	local p = Instance.new("Part")
	p.Size = Vector3.new(math.abs(x1 - x0), math.abs(y1 - y0), math.abs(z1 - z0))
	p.CFrame = CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
	apply(p, name, s, parent)
	return p
end

function Kit.block(parent: Instance, name: string, size: Vector3, cf: CFrame, s: Style): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	apply(p, name, s, parent)
	return p
end

function Kit.cyl(parent: Instance, name: string, x: number, y0: number, z: number, radius: number, y1: number, s: Style): Part
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(y1 - y0, radius * 2, radius * 2)
	p.CFrame = CFrame.new(x, (y0 + y1) / 2, z) * CFrame.Angles(0, 0, math.rad(90))
	apply(p, name, s, parent)
	return p
end

function Kit.ball(parent: Instance, name: string, center: Vector3, diameter: number, s: Style): Part
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * diameter
	p.CFrame = CFrame.new(center)
	apply(p, name, s, parent)
	return p
end

-- Ellipsoid of the given size: crowns, leaves and hanging creepers. The part itself stays a plain box.
function Kit.blob(parent: Instance, name: string, size: Vector3, cf: CFrame, s: Style): Part
	local p = Kit.block(parent, name, size, cf, s)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- Rounded slab: straight along X with semicircular ends (balconies, canopies, counters).
function Kit.pill(parent: Instance, name: string, x0: number, x1: number, z0: number, z1: number, y0: number, y1: number, s: Style)
	local r = (z1 - z0) / 2
	local model = Kit.model(parent, name)
	local mid = (z0 + z1) / 2
	local endStyle = table.clone(s)
	endStyle.overlap = true
	Kit.box(model, "Body", x0 + r, y0, z0, x1 - r, y1, z1, s)
	Kit.cyl(model, "EndW", x0 + r, y0, mid, r, y1, endStyle)
	Kit.cyl(model, "EndE", x1 - r, y0, mid, r, y1, endStyle)
end

-- Stair or ramp of tiles along an axis. Tile i spans [start + sign*(i-1)*tread, start + sign*i*tread]
-- along `axis`, [a0, a1] across it, and from `bottom` up to tops[i].
function Kit.steps(
	parent: Instance,
	name: string,
	axis: "x" | "z",
	sign: number,
	start: number,
	a0: number,
	a1: number,
	tops: { number },
	tread: number,
	bottom: number,
	s: Style
)
	local model = Kit.model(parent, name)
	for i, top in tops do
		local p0 = start + sign * (i - 1) * tread
		local p1 = start + sign * i * tread
		local lo, hi = math.min(p0, p1), math.max(p0, p1)
		if axis == "x" then
			Kit.box(model, `Step{i}`, lo, bottom, a0, hi, top, a1, s)
		else
			Kit.box(model, `Step{i}`, a0, bottom, lo, a1, top, hi, s)
		end
	end
end

-- Wall along `axis` occupying [f0, f1] on the other horizontal axis, from `from` to `to`.
-- Openings are {from, to, top}; a lintel fills each opening above `top`.
function Kit.wall(
	parent: Instance,
	name: string,
	axis: "x" | "z",
	f0: number,
	f1: number,
	from: number,
	to: number,
	y0: number,
	y1: number,
	openings: { { number } }?,
	s: Style
)
	local model = Kit.model(parent, name)
	local function seg(label: string, a: number, b: number, lo: number, hi: number)
		if b - a <= 0.01 or hi - lo <= 0.01 then
			return
		end
		if axis == "x" then
			Kit.box(model, label, a, lo, f0, b, hi, f1, s)
		else
			Kit.box(model, label, f0, lo, a, f1, hi, b, s)
		end
	end
	local cursor = from
	local list: { { number } } = openings or {}
	table.sort(list, function(a: { number }, b: { number })
		return a[1] < b[1]
	end)
	for i, o in list do
		seg(`Pier{i}`, cursor, o[1], y0, y1)
		seg(`Lintel{i}`, o[1], o[2], o[3], y1)
		cursor = o[2]
	end
	seg("PierEnd", cursor, to, y0, y1)
end

-- Invisible collision that stops players leaving the playable area. Still hit by raycasts: the engine
-- ignores CanQuery=false while CanCollide is true, so hit-scan code should exclude transparent guards.
function Kit.guard(parent: Instance, name: string, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number): Part
	return Kit.box(parent, name, x0, y0, z0, x1, y1, z1, Kit.S.Guard)
end

-- Invisible marker where a future district connects. Blocked today by in-world barriers and guards.
function Kit.expansion(ctx: Ctx, name: string, x: number, y: number, z: number, leadsTo: string): Part
	local found = ctx.root:FindFirstChild("Expansion")
	local folder: Instance = if found then found else Kit.model(ctx.root, "Expansion")
	local p = Kit.box(
		folder,
		name,
		x - 2,
		y,
		z - 2,
		x + 2,
		y + 4,
		z + 2,
		style(C.Rescue, { collide = false, query = false, transparency = 1, shadow = false, overlap = true })
	)
	p:SetAttribute("ExpansionConnection", leadsTo)
	return p
end

function Kit.sign(
	parent: Instance,
	name: string,
	x0: number,
	y0: number,
	z0: number,
	x1: number,
	y1: number,
	z1: number,
	face: Enum.NormalId,
	label: string,
	bg: Color3,
	fg: Color3
): Part
	local p = Kit.box(parent, name, x0, y0, z0, x1, y1, z1, style(bg, { collide = false, query = false }))
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 24
	gui.LightInfluence = 1
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextScaled = true
	text.Font = Enum.Font.GothamBold
	text.TextColor3 = fg
	text.Text = label
	text.Parent = gui
	gui.Parent = p
	return p
end

return Kit
