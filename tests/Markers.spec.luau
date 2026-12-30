--!strict
-- Markers.spec.luau: which extractions clients are told about, where they lead, and how much each marker shows.

local H = require(script.Parent.ExtractHelpers)
local MarkerConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MarkerConfig)
local PIER, ROOFTOP, COVE, DOCK = H.PIER, H.ROOFTOP, H.COVE, H.DOCK

return {
	["each of the three combinations shows exactly its own extractions"] = function()
		for _, pair in { { ROOFTOP, COVE }, { ROOFTOP, DOCK }, { COVE, DOCK } } do
			local _, server = H.start(pair[1], pair[2])
			local player = server.startRaid("A")
			assert(#assert(player.seen) == 3, `{#assert(player.seen)} shown`)
			for _, id in { PIER, ROOFTOP, COVE, DOCK } do
				local expected = id == PIER or table.find(pair, id) ~= nil
				assert((H.seen(player, id) ~= nil) == expected, `{pair[1]} and {pair[2]}: {id}`)
			end
		end
	end,
	["a drawn cove is open from the start, has its own position and can be boarded"] = function()
		local store, server = H.start(COVE, ROOFTOP)
		local player = server.startRaid("A")
		local view = assert(H.seen(player, COVE))
		assert(view.status == "Open" and view.position == server.places.Cove and view.radio == nil)
		player.zone = COVE
		assert(server.board(player))
		store.advance(18)
		H.ended(server, player, "Extracted")
	end,
	["the service dock leads to its radio until the boat is called, then to the dock"] = function()
		local _, server = H.start(DOCK, COVE)
		local player = server.startRaid("A")
		assert(assert(H.seen(player, DOCK)).radio == server.places.ServiceDock + Vector3.new(0, 0, 30))
		assert(H.call(server, player))
		local view = assert(H.seen(player, DOCK))
		assert(view.radio == nil and view.position == server.places.ServiceDock and view.status == "Incoming")
	end,
	["the radio cannot be used through a wall"] = function()
		local _, server = H.start(DOCK, COVE)
		local player = server.startRaid("A")
		player.walledOff = true
		H.rejects("Obstructed", H.call(server, player))
		assert(assert(H.seen(player, DOCK)).status == "NeedsRadio")
		player.walledOff = false
		assert(H.call(server, player))
		H.rejects("AlreadyCalled", H.call(server, player))
	end,
	["markers show more as the player gets closer"] = function()
		for _, case in { { 10, 1 }, { 30, 1 }, { 31, 2 }, { 100, 2 }, { 101, 3 }, { 200, 3 }, { 201, 4 }, { 5000, 4 } } do
			assert(MarkerConfig.band(case[1]) == case[2], `{case[1]}`)
		end
		for i = 2, #MarkerConfig.BANDS do
			assert(MarkerConfig.BANDS[i].opacity < MarkerConfig.BANDS[i - 1].opacity)
		end
	end,
	["a player standing on a threshold does not make the marker flicker"] = function()
		local band: number? = nil
		local changes = 0
		for i = 1, 100 do
			local new = MarkerConfig.band(if i % 2 == 0 then 99 else 101, band)
			changes += if new ~= band then 1 else 0
			band = new
		end
		assert(changes <= 2, `{changes} changes`)
		assert(MarkerConfig.band(107, 2) == 3 and MarkerConfig.band(106, 2) == 2)
	end,
	["overlapping markers are raised clear of each other and the nearest stays put"] = function()
		local points = {
			{ x = 400, y = 200, depth = 300, width = 40 },
			{ x = 405, y = 204, depth = 20, width = 170 },
			{ x = 398, y = 190, depth = 150, width = 40 },
			{ x = 900, y = 200, depth = 500, width = 40 },
		}
		local lifts = MarkerConfig.lifts(points)
		assert(lifts[2] == 0 and lifts[4] == 0)
		for a = 1, 3 do
			for b = a + 1, 3 do
				local gap = math.abs((points[a].y - lifts[a]) - (points[b].y - lifts[b]))
				assert(gap >= MarkerConfig.HEIGHT - 1, `{a} and {b} are {gap} apart`)
			end
		end
		assert(#MarkerConfig.lifts({}) == 0)
	end,
}
