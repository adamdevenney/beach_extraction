--!strict
-- Extraction.spec.luau: the shared extractions played through the real services: draw, timetable, radio and refusals.
-- Moving `store.state.clock` without `advance` leaves every timer waiting, as a busy server would.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local H = require(script.Parent.ExtractHelpers)

local DURATION, PIER, ROOFTOP, COVE, DOCK, BOARDING = H.DURATION, H.PIER, H.ROOFTOP, H.COVE, H.DOCK, H.BOARDING
local start, rejects, seen, call, open, ended = H.start, H.rejects, H.seen, H.call, H.open, H.ended

return {
	["every extraction can be boarded, and takes its own time"] = function()
		for id, seconds in BOARDING do
			local store, server = start(if id == PIER then COVE else id, ROOFTOP)
			local player, knife = server.startRaid("A")
			local watch = server.find(player, "GoldWatch")
			open(store, server, player, id)
			player.zone = id
			assert(server.board(player))
			store.advance(seconds - 0.1)
			assert(server.state(player).phase == "Boarding" and #server.results == 0, `{id} finished early`)
			store.advance(0.1)
			ended(server, player, "Extracted")
			assert(#server.results == 1 and FakeServer.stashIs(store.read("A"), { knife, watch }), id)
			assert(store.read("A").data.successfulExtracts == 1)
		end
	end,
	["everyone in a raid sees the same extractions, including late arrivals"] = function()
		local store = FakeStore.new()
		local server = FakeServer.new(store)
		local a = server.startRaid("A")
		store.advance(80)
		local b = server.startRaid("B")
		assert(#assert(a.seen) == 3 and #assert(b.seen) == 3)
		for i, view in assert(a.seen) do
			assert(view.id == assert(b.seen)[i].id and view.position == assert(b.seen)[i].position)
		end
		assert(assert(seen(a, PIER)).status == "Open")
	end,
	["a raid keeps its draw through deaths, exits and new arrivals, and the next one starts afresh"] = function()
		local store, server = start(DOCK, ROOFTOP)
		local a, b = server.startRaid("A"), server.startRaid("B")
		local function ids(): string
			local list = {}
			for _, view in assert(server.extraction.views(server.cycle.snapshot().id)) do
				table.insert(list, view.id)
			end
			return table.concat(list, ",")
		end
		local first, cycleId = ids(), server.cycle.snapshot().id
		assert(call(server, a))
		a.alive = false
		a.Died.fire()
		store.advance(1)
		server.overrides.alternatives = { COVE }
		server.startRaid("C")
		assert(ids() == first and assert(seen(b, DOCK)).status == "Incoming")
		store.advance(DURATION)
		assert(server.cycle.snapshot().id ~= cycleId and server.extraction.views(cycleId) == nil)
		assert(server.shown.ServiceDock == "Closed" and server.shown.Rooftop == "Closed")
		server.overrides.alternatives = { DOCK, COVE }
		assert(server.raids.returnToYacht(b) and server.raids.deploy(b))
		store.advance(0)
		assert(assert(seen(b, DOCK)).status == "NeedsRadio" and assert(seen(b, COVE)).status == "Open", "the radio call carried over")
	end,
	["the rooftop is announced a minute ahead, opens and leaves on time"] = function()
		local store, server = start(ROOFTOP)
		local player = server.startRaid("A")
		local startedAt = assert(server.cycle.snapshot().startedAt)
		assert(assert(seen(player, ROOFTOP)).status == "Later" and assert(seen(player, ROOFTOP)).opensAt == nil)
		store.advance(139.9)
		assert(assert(seen(player, ROOFTOP)).status == "Later")
		store.advance(0.2)
		assert(assert(seen(player, ROOFTOP)).status == "Incoming" and assert(seen(player, ROOFTOP)).opensAt == startedAt + 200)
		player.zone = ROOFTOP
		rejects("NotReady", server.board(player))
		store.advance(60)
		assert(assert(seen(player, ROOFTOP)).status == "Open" and assert(seen(player, ROOFTOP)).closesAt == startedAt + 290)
		assert(server.shown.Rooftop == "Open")
		store.advance(90)
		assert(assert(seen(player, ROOFTOP)).status == "Closed" and server.shown.Rooftop == "Closed")
		rejects("ExtractClosed", server.board(player))
		player.zone = PIER
		assert(server.board(player), "Pier 3 was not left as a way out")
	end,
	["boarding may finish exactly when the extraction leaves, but not after"] = function()
		for _, case in { { at = 282, ok = true }, { at = 282.1, ok = false } } do
			local store, server = start(ROOFTOP)
			local player = server.startRaid("A")
			store.advance(case.at)
			player.zone = ROOFTOP
			local ok, reason = server.board(player)
			assert(ok == case.ok and (ok or reason == "TooLate"), `{case.at}: {ok} {reason}`)
			store.advance(8)
			assert(#server.results == (if case.ok then 1 else 0))
		end
	end,
	["Pier 3 is open to everyone from the first second to the last boarding"] = function()
		local store, server = start(COVE)
		local a, b = server.startRaid("A"), server.startRaid("B")
		assert(server.board(a), "a first raid was kept waiting")
		store.advance(DURATION - 12)
		assert(server.board(b))
		store.advance(12)
		ended(server, a, "Extracted")
		ended(server, b, "Extracted")
	end,
	["a radio call brings the boat once, however often it is made"] = function()
		local store, server = start(DOCK)
		local a, b = server.startRaid("A"), server.startRaid("B")
		assert(assert(seen(a, DOCK)).status == "NeedsRadio")
		a.zone = DOCK
		rejects("NotReady", server.board(a))
		assert(call(server, a))
		local opensAt = assert(seen(b, DOCK)).opensAt
		assert(opensAt == store.now() + 30 and server.shown.ServiceDock == "Incoming")
		store.advance(20)
		rejects("AlreadyCalled", call(server, a))
		rejects("AlreadyCalled", call(server, b))
		assert(assert(seen(b, DOCK)).opensAt == opensAt, "a second call moved the arrival")
		store.advance(10)
		assert(assert(seen(a, DOCK)).status == "Open")
		rejects("AlreadyCalled", call(server, b))
		b.zone = DOCK
		assert(server.board(a) and server.board(b))
		store.advance(12)
		ended(server, a, "Extracted")
		ended(server, b, "Extracted")
	end,
	["a call needs time to arrive and board"] = function()
		for _, case in { { at = DURATION - 42, ok = true }, { at = DURATION - 41.9, ok = false } } do
			local store, server = start(DOCK)
			local player = server.startRaid("A")
			store.advance(case.at)
			local ok, reason = call(server, player)
			assert(ok == case.ok and (ok or reason == "TooLateToCall"), `{case.at}: {ok} {reason}`)
			if ok then
				store.advance(30)
				player.zone = DOCK
				assert(server.board(player))
				store.advance(12)
				ended(server, player, "Extracted")
			end
		end
	end,
	["a call is refused from afar, for other extractions, when dead or from an old raid"] = function()
		local store, server = start(DOCK, COVE)
		local player = server.startRaid("A")
		local raidId = server.state(player).raidId
		for _, id in { PIER, COVE, ROOFTOP, "Nowhere", 5, {}, false } :: { any } do
			rejects("BadExtract", call(server, player, id))
		end
		player.Position = server.places.ServiceDock + Vector3.new(0, 0, 45)
		rejects("TooFar", server.raids.callExtract(player, DOCK, raidId))
		player.Position = server.places.ServiceDock + Vector3.new(0, 0, 30)
		rejects("OldRaid", server.raids.callExtract(player, DOCK, "earlier"))
		rejects("OldRaid", server.raids.callExtract(player, DOCK, nil))
		player.alive = false
		rejects("TooFar", server.raids.callExtract(player, DOCK, raidId))
		assert(server.shown.ServiceDock == "NeedsRadio" and store ~= nil)
	end,
	["boarding is refused for unknown, absent and distant extractions, and for an old raid"] = function()
		local _, server = start(COVE)
		local player = server.startRaid("A")
		for _, id in { ROOFTOP, DOCK, "Nowhere", "", 5, {}, false } :: { any } do
			rejects("BadExtract", server.raids.startExtract(player, id, server.state(player).raidId))
		end
		rejects("BadExtract", server.raids.startExtract(player, nil, server.state(player).raidId))
		rejects("TooFar", server.board(player, COVE))
		rejects("OldRaid", server.raids.startExtract(player, PIER, "earlier"))
		player.alive = false
		rejects("NotReady", server.board(player))
		local idle = server.join("B")
		rejects("NotReady", server.raids.startExtract(idle, PIER, server.state(idle).raidId))
		assert(server.state(player).phase == "Looting")
	end,
	["a first raid still starts on the beach and is shown its extractions after 50 seconds"] = function()
		local store, server = start(COVE)
		table.insert(server.spots, { id = "Beach", area = "Beach", cframe = CFrame.new(-250, 0, 0), clear = true })
		local player = server.startRaid("A")
		assert(player.Position.X == -250 and server.state(player).starterAvailable)
		store.advance(49)
		assert(not server.state(player).extractsRevealed)
		store.advance(1)
		assert(server.state(player).extractsRevealed)
		server.extract(player)
		store.advance(1)
		assert(server.raids.returnToYacht(player) and server.raids.deploy(player))
		store.advance(0)
		assert(server.state(player).extractsRevealed and not server.state(player).starterAvailable)
	end,
	["arrivals avoid only the extractions this raid has"] = function()
		for _, id in { COVE, DOCK } do
			local _, server = start(id)
			server.places.Cove = Vector3.new(300, 0, 0)
			table.clear(server.spots)
			table.insert(server.spots, { id = "BesideCove", area = "Test", cframe = CFrame.new(350, 0, 0), clear = true })
			local spot = server.spawns.reserve({ userId = 1, enemies = {}, beginner = false })
			assert((spot == nil) == (id == COVE), `{id}: {spot and spot.id}`)
		end
	end,
	["repeated and malformed requests run once, and floods are dropped"] = function()
		local store, server = start(COVE)
		local player = server.startRaid("A")
		local runs, answers = 0, 0
		local function request(id: unknown)
			server.guard.run(player, id, "StartExtract", function()
				answers += 1
			end, function()
				runs += 1
				return server.board(player)
			end)
		end
		for _, bad in { 5, {}, "", string.rep("x", 65), false } :: { any } do
			request(bad)
		end
		assert(runs == 0 and answers == 0)
		for _ = 1, 3 do
			request("one")
		end
		assert(runs == 1 and answers == 3 and server.state(player).phase == "Boarding")
		for i = 1, 200 do
			request(`flood{i}`)
		end
		assert(runs <= 12 and answers <= 14, `{runs} of 200 requests ran`)
		local before = runs
		store.advance(1)
		for i = 1, 200 do
			request(`again{i}`)
		end
		assert(runs - before == 4, "the budget did not refill at its set rate")
	end,
}
