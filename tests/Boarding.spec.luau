--!strict
-- Boarding.spec.luau: a finished boarding against disconnects, removed characters, deaths and expiry.
-- Moving `store.state.clock` without `advance` leaves the boarding timer waiting, as a busy server would.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local DURATION = 480
local BOARDING = 12

-- Starts boarding so that it finishes `spare` seconds before the deadline.
local function board(spare: number)
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	local player, knife = server.startRaid("A")
	store.advance(DURATION - BOARDING - spare)
	assert(server.board(player))
	return store, server, player, knife
end

local function check(store: FakeStore.Store, server: FakeServer.Server, expected: string, knife: string)
	store.advance(DURATION)
	local record = store.read("A")
	local extracted = expected == "Extracted"
	assert(FakeServer.stashIs(record, if extracted then { knife } else {}), `expected {expected}`)
	assert(record.data.successfulExtracts == (if extracted then 1 else 0), `wrong extract count for {expected}`)
	assert(record.data.raid == nil and server.cycle.snapshot().phase == "Waiting", "the raid did not end")
	assert(#server.results <= 1, "settled more than once")
	for _, result in server.results do
		assert(result.outcome == expected, `expected {expected}, got {result.outcome}`)
	end
end

return {
	["disconnecting right after boarding finished is an extraction"] = function()
		for _, removal in { "none", "unreported", "reported" } do
			local store, server, player, knife = board(60)
			store.state.clock += BOARDING
			if removal == "unreported" then
				player.characterGone = true
			elseif removal == "reported" then
				server.removeCharacter(player)
			end
			server.leave(player)
			check(store, server, "Extracted", knife)
			assert(server.profiles.isIdle())
		end
	end,
	["losing the character after boarding finished is an extraction"] = function()
		local store, server, player, knife = board(60)
		store.state.clock += BOARDING
		server.removeCharacter(player)
		check(store, server, "Extracted", knife)
	end,
	["disconnecting before boarding finishes is a death"] = function()
		for _, order in { "leave", "character" } do
			local store, server, player, knife = board(60)
			store.advance(BOARDING - 0.1)
			if order == "character" then
				server.removeCharacter(player)
				store.state.clock += 0.2 -- the boarding time passes before the departure is handled
			end
			server.leave(player)
			check(store, server, "Died", knife)
		end
	end,
	["losing the character before boarding finishes is a death"] = function()
		local store, server, player, knife = board(60)
		store.advance(BOARDING - 0.1)
		server.removeCharacter(player)
		check(store, server, "Died", knife)
	end,
	["dying before boarding finishes is a death, even if the player then leaves"] = function()
		for _, leaves in { true, false } do
			local store, server, player, knife = board(60)
			store.state.clock += BOARDING - 0.1
			player.alive = false
			player.Died.fire()
			store.state.clock += 0.2
			if leaves then
				server.removeCharacter(player)
				server.leave(player)
			end
			check(store, server, "Died", knife)
		end
	end,
	["being away from the pier when boarding ends cancels it"] = function()
		local store, server, player, knife = board(60)
		player.atPier = false
		store.advance(BOARDING)
		assert(server.state(player).phase == "Looting" and #server.results == 0)
		check(store, server, "MissedExtraction", knife)
	end,
	["leaving the pier and disconnecting is not an extraction"] = function()
		local store, server, player, knife = board(60)
		player.atPier = false
		store.state.clock += BOARDING
		server.removeCharacter(player)
		server.leave(player)
		check(store, server, "Died", knife)
	end,
	["finishing exactly at the deadline is an extraction, with or without a character"] = function()
		for _, gone in { true, false } do
			local store, server, player, knife = board(0)
			store.state.clock += BOARDING
			player.characterGone = gone
			server.cycle.admit(-1) -- processes the deadline before the boarding timer
			check(store, server, "Extracted", knife)
		end
	end,
	["a late boarding timer still extracts, and an early one waits"] = function()
		local store, server, player, knife = board(60)
		store.state.clock += 30
		store.advance(0)
		assert(#server.results == 1)
		check(store, server, "Extracted", knife)

		store, server, player, knife = board(60)
		local boarding = assert(server.state(player).boarding)
		boarding.endsAt += 0.5
		store.advance(BOARDING)
		assert(server.state(player).phase == "Boarding", "the timer ran early and cancelled boarding")
		store.advance(0.5)
		check(store, server, "Extracted", knife)
	end,
	["every ending arriving at once settles one extraction"] = function()
		local store, server, player, knife = board(0)
		local state = server.state(player)
		store.state.clock += BOARDING
		player.alive = false
		player.Died.fire()
		player.Died.fire()
		server.removeCharacter(player)
		server.cycle.admit(-1)
		server.exit.finish(player, state, "Died")
		server.exit.finish(player, state, "MissedExtraction")
		server.leave(player)
		server.leave(player)
		check(store, server, "Extracted", knife)
	end,
}
