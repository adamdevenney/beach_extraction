--!strict
-- MarkerConfig.luau: how much an extraction marker shows at each distance, and how overlapping markers move apart.
-- Every number is a provisional tuning value.

export type Band = {
	within: number, -- studs
	opacity: number,
	name: boolean,
	distance: boolean,
	status: boolean,
}

export type Point = { x: number, y: number, depth: number, width: number }

local MarkerConfig = {}

MarkerConfig.FADE_SECONDS = 0.25
MarkerConfig.HYSTERESIS = 6 -- studs past the edge before a marker shows less again, so it cannot flicker
MarkerConfig.HEIGHT = 58 -- pixels, icon and text
MarkerConfig.ICON_SIZE = 26
MarkerConfig.WIDTH = 170

MarkerConfig.BANDS = {
	{ within = 30, opacity = 1, name = true, distance = false, status = true },
	{ within = 100, opacity = 0.85, name = true, distance = true, status = false },
	{ within = 200, opacity = 0.65, name = false, distance = true, status = false },
	{ within = math.huge, opacity = 0.45, name = false, distance = false, status = false },
} :: { Band }

-- `current` is the band shown now, if any.
function MarkerConfig.band(distance: number, current: number?): number
	for i, band in MarkerConfig.BANDS do
		local limit = if i == current then band.within + MarkerConfig.HYSTERESIS else band.within
		if distance <= limit then
			return i
		end
	end
	return #MarkerConfig.BANDS
end

-- Pixels to raise each marker so that none covers another. The nearest keeps its place.
function MarkerConfig.lifts(points: { Point }): { number }
	local order, lifts = {}, table.create(#points, 0)
	for i in points do
		table.insert(order, i)
	end
	table.sort(order, function(a, b)
		return points[a].depth < points[b].depth
	end)
	for rank, i in order do
		local moved = true
		while moved do
			moved = false
			for above = 1, rank - 1 do
				local other = order[above]
				local gapX = math.abs(points[i].x - points[other].x)
				local gapY = (points[other].y - lifts[other]) - (points[i].y - lifts[i])
				if gapX < (points[i].width + points[other].width) / 2 and math.abs(gapY) < MarkerConfig.HEIGHT - 0.5 then
					lifts[i] += MarkerConfig.HEIGHT - gapY
					moved = true
				end
			end
		end
	end
	return lifts
end

return MarkerConfig
