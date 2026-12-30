--!strict
--!native
-- Shape.luau: pure height and surface function for the island. Same input, same island, with no Studio state.
-- Ground.luau writes it as terrain, and Flora uses it to stand plants on the ground.

local Land = require(script.Parent.Land)

local Shape = {}

local SEA = -9
local noise = math.noise

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Catmull-Rom through every component of the points.
function Shape.curve(points: { { number } }, closed: boolean, pieces: number): { { number } }
	local n, out = #points, {}
	local function at(i: number): { number }
		return if closed then points[(i - 1) % n + 1] else points[math.clamp(i, 1, n)]
	end
	for i = 1, if closed then n else n - 1 do
		local a, b, c, d = at(i - 1), at(i), at(i + 1), at(i + 2)
		for k = 0, pieces - 1 do
			local t, p = k / pieces, {}
			for j = 1, #b do
				p[j] = 0.5
					* (
						2 * b[j]
						+ (c[j] - a[j]) * t
						+ (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * t * t
						+ (3 * b[j] - a[j] - 3 * c[j] + d[j]) * t * t * t
					)
			end
			table.insert(out, p)
		end
	end
	if not closed then
		table.insert(out, table.clone(points[n]))
	end
	return out
end

local coast = Shape.curve(Land.COAST, true, 3)

-- Squared distance to a segment, and how far along it the nearest point is.
local function toSegment(x: number, z: number, a: { number }, b: { number }): (number, number)
	local dx, dz = b[1] - a[1], b[2] - a[2]
	local t = math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / math.max(dx * dx + dz * dz, 1e-6), 0, 1)
	local ex, ez = x - a[1] - dx * t, z - a[2] - dz * t
	return ex * ex + ez * ez, t
end

-- Distance inland (negative at sea) and how cliff-like the nearest coast is.
function Shape.coast(x: number, z: number): (number, number)
	local best, cliff, inside = math.huge, 1, false
	local a = coast[#coast]
	for _, b in coast do
		local d2, t = toSegment(x, z, a, b)
		if d2 < best then
			-- Separate statements: luau-lsp types a paired assignment from a call as number?.
			best = d2
			cliff = lerp(a[3], b[3], t)
		end
		if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
			inside = not inside
		end
		a = b
	end
	local d = math.sqrt(best)
	return if inside then d else -d, math.clamp(cliff, 0, 1)
end

type Track = { path: Land.Path, line: { { number } }, x0: number, x1: number, z0: number, z1: number }
local tracks: { Track } = {}
for _, path in Land.PATHS do
	local track: Track =
		{ path = path, line = Shape.curve(path.points, false, 5), x0 = math.huge, x1 = -math.huge, z0 = math.huge, z1 = -math.huge }
	for _, p in track.line do
		track.x0, track.x1 = math.min(track.x0, p[1] - 30), math.max(track.x1, p[1] + 30)
		track.z0, track.z1 = math.min(track.z0, p[2] - 30), math.max(track.z1, p[2] + 30)
	end
	table.insert(tracks, track)
end
local breakwater = Shape.curve(Land.BREAKWATER, false, 5)

local function padDistance(p: Land.Pad, x: number, z: number): number
	local dx, dz = x - p.x, z - p.z
	if p.round then
		return math.sqrt(dx * dx + dz * dz) - p.hx
	end
	if p.deg then
		local c, s = math.cos(math.rad(p.deg)), math.sin(math.rad(p.deg))
		dx, dz = dx * c - dz * s, dx * s + dz * c
	end
	local ox, oz = math.abs(dx) - p.hx, math.abs(dz) - p.hz
	return math.sqrt(math.max(ox, 0) ^ 2 + math.max(oz, 0) ^ 2) + math.min(math.max(ox, oz), 0)
end

local function seaFloor(d: number, cliff: number, x: number, z: number): number
	local out = -d
	local shelf = lerp(math.max(SEA - 0.8 - out * 0.08, -14), -13 - math.min(out * 0.05, 2), cliff)
	local deep = smooth((out - 45) / 90) * 11
	return shelf - deep + noise(x / 21, z / 21, 3.7) * 1.4 * smooth((out - 12) / 25)
end

-- Height, surface name, distance to the nearest path or site, and distance inland.
function Shape.sample(x: number, z: number): (number, string, number, number)
	local d, cliff = Shape.coast(x, z)
	d += cliff * (noise(x / 23, z / 23, 1.3) * 9 + noise(x / 9, z / 9, 5.1) * 3)

	local h, mat, clear = 0, "Lawn", math.huge
	if d <= -1 then
		h = seaFloor(d, cliff, x, z)
		mat = if cliff > 0.4 and d > -12
			then "Cliff"
			elseif noise(x / 17, z / 17, 9.2) > 0.12 - cliff * 0.1 and d < -16 then "Reef"
			else "WetSand"
	else
		local sum, total = 0, 0
		for _, p in Land.HILLS do
			local dx, dz = x - p[1], z - p[2]
			local w = 1 / (dx * dx + dz * dz + 500) ^ 1.5
			sum += p[3] * w
			total += w
		end
		h = sum / total
		for _, p in Land.PADS do
			local dist = padDistance(p, x, z)
			clear = math.min(clear, dist)
			if dist < p.blend then
				h = lerp(h, p.y, smooth(1 - math.max(dist, 0) / p.blend))
				if p.mat and dist <= 1 then
					mat = p.mat
				end
			end
		end
		for _, t in tracks do
			if x < t.x0 or x > t.x1 or z < t.z0 or z > t.z1 then
				continue
			end
			local best, y = math.huge, 0
			for i = 1, #t.line - 1 do
				local d2, along = toSegment(x, z, t.line[i], t.line[i + 1])
				if d2 < best then
					best = d2
					y = lerp(t.line[i][3], t.line[i + 1][3], along)
				end
			end
			local edge = math.sqrt(best) - t.path.width / 2
			clear = math.min(clear, edge)
			if edge < 9 then
				h = lerp(h, y, smooth(1 - math.max(edge - 1, 0) / 8))
				if edge <= 1.8 then
					mat = t.path.mat
				end
			end
		end
		-- Dense undergrowth as raised ground: fills wild areas and breaks long views without any parts.
		local wild = smooth((clear - 5) / 9) * smooth((d - 6) / 10) * cliff
		local growth = math.max(noise(x / 27, z / 27, 7.3) + 0.2, 0) * 13 * wild
		h += growth
		if wild > 0.35 and (growth > 0.8 or noise(x / 14, z / 14, 2.2) > 0) then
			mat = "Jungle"
		end
		local beachLimit = if d < 20 then SEA + d * 0.15 else SEA + 3 + (d - 20) * 3
		local limit = lerp(beachLimit, SEA - 2 + d * 2.8, cliff)
		if h > limit then
			h = limit
			mat = if cliff > 0.4 then "Cliff" else "Sand"
		end
		if cliff <= 0.4 and h < -7.9 then
			mat = "WetSand"
		end
	end

	for _, r in Land.ROCKS do
		local dx, dz = x - r[1], z - r[2]
		local dist = math.sqrt(dx * dx + dz * dz) / (r[3] * (1 + noise(x / 8, z / 8, r[1]) * 0.7))
		if dist < 2 and r[4] - dist * dist * 9 > h then
			h, mat = r[4] - dist * dist * 9, "Cliff"
		end
	end
	if x > 139 and x < 330 and z > -79 and z < 150 then
		h, mat = math.min(h, -15), "WetSand" -- the marina basin keeps its depth right up to the quay
	end
	if x > 180 then
		local best = math.huge
		for i = 1, #breakwater - 1 do
			best = math.min(best, (toSegment(x, z, breakwater[i], breakwater[i + 1])))
		end
		local crest = -2.5 + noise(x / 6, z / 6, 4.4) * 2.5 - math.max(math.sqrt(best) - 5, 0) * 0.95
		if crest > h then
			h, mat = crest, "Cliff"
		end
	end
	return h, mat, clear, d
end

function Shape.height(x: number, z: number): number
	return (Shape.sample(x, z))
end

return Shape
