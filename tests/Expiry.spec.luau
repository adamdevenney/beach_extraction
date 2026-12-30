--!strict
-- Expiry.spec.luau: the deadline against boarding, death, departures and saves.
-- Moving `store.state.clock` without `advance` makes every waiting callback late.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local DURATION = 480

local function start()
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	local player, knife = server.startRaid("A")
	return store, server, player, knife
end

local function saved(store: FakeStore.Store, key: string, uids: { string })
	local record = store.read(key)
	assert(FakeServer.stashIs(record, uids), `{key} has {#record.data.stash} saved items`)
	assert(record.data.raid == nil, `{key} still has an active raid`)
end

local function outcome(player: FakeServer.Player, expected: string)
	assert(player.result and player.result.outcome == expected, `expected {expected}, got {player.result and player.result.outcome}`)
end

return {
	["everyone left behind is settled on their own terms"] = function()
		local store, server, a = start()
		local b, knifeB = server.startRaid("B")
		local watch = server.find(a, "GoldWatch")
		server.find(a, "SignetRing")
		server.find(b, "GoldWatch")
		assert(server.insure(a, watch) and server.insure(b, knifeB))
		store.advance(DURATION - 0.1)
		assert(#server.results == 0)
		store.advance(0.1)
		outcome(a, "MissedExtraction")
		outcome(b, "MissedExtraction")
		assert(#server.results == 2 and assert(a.result).saved)
		saved(store, "A", { watch })
		saved(store, "B", { knifeB })
		assert(server.cycle.snapshot().phase == "Waiting")
	end,
	["boarding must be able to finish by the deadline"] = function()
		local store, server, player, knife = start()
		local late = server.startRaid("B")
		store.advance(DURATION - 12)
		assert(server.board(player), "boarding that ends exactly on the deadline was refused")
		store.advance(0.1)
		local ok, reason = server.board(late)
		assert(not ok and reason == "TooLate" and server.state(late).phase == "Looting", reason)
		store.advance(12)
		outcome(player, "Extracted")
		outcome(late, "MissedExtraction")
		saved(store, "A", { knife })
		saved(store, "B", {})
	end,
	["boarding that finished in time counts when its callback is late"] = function()
		local store, server, player, knife = start()
		store.advance(DURATION - 13)
		assert(server.board(player))
		store.state.clock += 60
		server.cycle.admit(-1) -- processes the deadline before any waiting timer
		outcome(player, "Extracted")
		store.advance(60)
		assert(#server.results == 1)
		saved(store, "A", { knife })
	end,
	["leaving the pier while boarding misses the boat"] = function()
		local store, server, player = start()
		store.advance(DURATION - 13)
		assert(server.board(player))
		player.atPier = false
		store.state.clock += 60
		server.cycle.admit(-1)
		store.advance(60)
		assert(#server.results == 1)
		outcome(player, "MissedExtraction")
	end,
	["dying before boarding finishes is a death, after it is an extraction"] = function()
		for _, case in { { at = 11.9, outcome = "Died" }, { at = 12, outcome = "Extracted" } } do
			local store, server, player = start()
			store.advance(DURATION - 12)
			assert(server.board(player))
			store.state.clock += case.at
			player.alive = false
			player.Died.fire()
			store.advance(60)
			assert(#server.results == 1)
			outcome(player, case.outcome)
		end
	end,
	["a death just before the deadline stays a death"] = function()
		local store, server, player = start()
		store.advance(DURATION - 0.1)
		player.alive = false
		player.Died.fire()
		store.state.clock += 0.1
		server.cycle.admit(-1)
		store.advance(10)
		assert(#server.results == 1)
		outcome(player, "Died")
	end,
	["leaving at the deadline settles once"] = function()
		for _, leavesFirst in { true, false } do
			local store, server, player = start()
			local watch = server.find(player, "GoldWatch")
			assert(server.insure(player, watch))
			store.advance(DURATION - 0.1)
			if leavesFirst then
				server.leave(player)
			end
			store.advance(0.1)
			if not leavesFirst then
				server.leave(player)
			end
			store.advance(10)
			saved(store, "A", { watch })
			assert(server.profiles.isIdle() and server.cycle.snapshot().phase == "Waiting")
		end
	end,
	["an earlier extraction is never replaced"] = function()
		local store, server, player, knife = start()
		server.startRaid("B")
		server.extract(player)
		store.advance(DURATION)
		assert(#server.results == 2)
		outcome(player, "Extracted")
		saved(store, "A", { knife })
		assert(store.read("A").data.successfulExtracts == 1)
	end,
	["a repeated expiry changes nothing"] = function()
		local store, server, player = start()
		store.advance(DURATION)
		local id = server.cycle.snapshot().id
		local revision = store.read("A").revision
		server.exit.finish(player, server.state(player), "MissedExtraction")
		server.cycle.admit(-1)
		server.cycle.leave(-1, id)
		store.advance(5)
		assert(#server.results == 1 and store.read("A").revision == revision)
		assert(server.cycle.snapshot().id == id)
	end,
	["a deployment still running at the deadline is refunded"] = function()
		local store, server = start()
		local slow = server.join("B")
		store.advance(89)
		store.state.hold = true
		assert(server.raids.deploy(slow))
		store.state.clock = 1000 + DURATION
		server.cycle.admit(-1)
		store.resume()
		store.advance(1)
		assert(server.state(slow).phase == "Yacht" and slow.result == nil)
		assert(assert(server.profiles.get(slow)).holdings.raid == nil)
	end,
	["expiry during an outage keeps retrying and does not hold up the next raid"] = function()
		local store, server, player = start()
		local watch = server.find(player, "GoldWatch")
		assert(server.insure(player, watch))
		local other = server.join("B")
		store.advance(DURATION - 1)
		store.state.down = true
		store.advance(20)
		assert(assert(player.result).outcome == "MissedExtraction" and not assert(player.result).saved)
		assert(server.cycle.snapshot().phase == "Waiting", "an unsaved result kept the raid open")
		store.state.down = false
		assert(server.raids.deploy(other))
		store.advance(20)
		assert(player.result.saved and server.state(other).phase == "Looting")
		saved(store, "A", { watch })
	end,
	["insurance still saving at the deadline protects nothing new"] = function()
		local store, server, player = start()
		local watch, ring = server.find(player, "GoldWatch"), server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		store.advance(DURATION - 1)
		store.state.hold = true
		local ok
		task.spawn(function()
			ok = server.insure(player, ring)
		end)
		store.advance(1)
		store.resume()
		store.advance(5)
		assert(ok == false)
		outcome(player, "MissedExtraction")
		saved(store, "A", { watch })
	end,
}
