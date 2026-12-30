--!strict
-- ExtractBoarding.spec.luau: boarding attempts played through the real services: cancelling, stalls, deaths and settlement.
-- Moving `store.state.clock` without `advance` leaves every timer waiting, as a busy server would.

local FakeServer = require(script.Parent.FakeServer)
local H = require(script.Parent.ExtractHelpers)

local PIER, COVE, DOCK = H.PIER, H.COVE, H.DOCK
local start, rejects, seen, call, ended = H.start, H.rejects, H.seen, H.call, H.ended

return {
	["any number of players board together without affecting each other"] = function()
		local store, server = start(COVE)
		local players = {}
		for i = 1, 12 do
			players[i] = server.startRaid(`P{i}`)
		end
		for i, player in players do
			player.zone = if i % 2 == 0 then COVE else PIER
			assert(server.board(player))
		end
		store.advance(6)
		players[1].atPier = false
		store.advance(12)
		assert(#server.results == 11 and server.state(players[1]).phase == "Looting")
		players[1].atPier = true
		assert(server.board(players[1]))
		store.advance(12)
		for i, player in players do
			ended(server, player, "Extracted")
			assert(store.read(`P{i}`).data.successfulExtracts == 1)
		end
		assert(server.cycle.snapshot().phase == "Waiting")
	end,
	["leaving the zone cancels at once, and coming back starts from the beginning"] = function()
		local store, server = start(COVE)
		local player = server.startRaid("A")
		assert(server.board(player))
		rejects("NotReady", server.board(player))
		store.advance(10)
		player.atPier = false
		store.advance(0.3)
		assert(server.state(player).phase == "Looting" and server.state(player).boarding == nil)
		player.atPier = true
		store.advance(5)
		assert(#server.results == 0, "the cancelled attempt still finished")
		assert(server.board(player))
		store.advance(11.9)
		assert(#server.results == 0, "the second attempt kept time from the first")
		store.advance(0.1)
		ended(server, player, "Extracted")
	end,
	["a stall across the end of boarding is judged by the last check before it"] = function()
		for _, case in { { checkedFor = 11.75, outcome = "Extracted" }, { checkedFor = 8, outcome = nil } } do
			local store, server = start(COVE)
			local player = server.startRaid("A")
			assert(server.board(player))
			store.advance(case.checkedFor)
			player.atPier = false
			store.state.clock += 20
			store.advance(0)
			local outcome = player.result and player.result.outcome
			assert(outcome == case.outcome, `last seen after {case.checkedFor}s: {outcome}`)
		end
	end,
	["dying, being removed or leaving while boarding loses the find"] = function()
		for _, ending in { "Died", "Removed", "Left" } do
			local store, server = start(COVE)
			local player = server.startRaid("A")
			server.find(player, "GoldWatch")
			assert(server.board(player))
			store.advance(6)
			if ending == "Died" then
				player.alive = false
				player.Died.fire()
			elseif ending == "Removed" then
				server.removeCharacter(player)
			else
				server.leave(player)
			end
			store.advance(20)
			assert(FakeServer.stashIs(store.read("A"), {}) and store.read("A").data.successfulExtracts == 0, ending)
			assert(#server.results <= 1)
		end
	end,
	["a different character cannot start or finish a boarding"] = function()
		local store, server = start(COVE)
		local player = server.startRaid("A")
		player.humanoid = { Health = 100, Died = player.Died }
		rejects("NotReady", server.board(player))

		local b = server.startRaid("B")
		assert(server.board(b))
		store.advance(6)
		server.removeCharacter(b)
		b.characterGone, b.humanoid = false, { Health = 100, Died = b.Died }
		store.advance(20)
		ended(server, b, "Died")
	end,
	["a timer from an earlier raid cannot finish the next one"] = function()
		local store, server = start(DOCK)
		local player = server.startRaid("A")
		assert(call(server, player))
		player.atPier = true
		assert(server.board(player, PIER))
		store.advance(3)
		player.alive = false
		player.Died.fire()
		store.advance(1)
		assert(server.raids.returnToYacht(player) and server.raids.deploy(player))
		store.advance(0)
		store.advance(60)
		assert(server.state(player).phase == "Looting" and #server.results == 1)
		assert(assert(seen(player, DOCK)).status == "NeedsRadio", "the earlier call arrived in this raid")
	end,
	["loaned gear and insurance follow the same rules at every exit"] = function()
		local store, server = start(COVE)
		local player, knife = server.startRaid("A")
		local watch = server.find(player, "GoldWatch")
		assert(server.insure(player, watch))
		player.zone = COVE
		assert(server.board(player))
		store.advance(18)
		assert(FakeServer.stashIs(store.read("A"), { knife, watch }), "loaned gear was kept or a find was lost")
		local state = server.state(player)
		server.exit.finish(player, state, "Extracted")
		server.exit.finish(player, state, "Died")
		assert(#server.results == 1 and store.read("A").data.successfulExtracts == 1)
	end,
}
