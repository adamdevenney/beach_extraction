--!strict
-- Lifecycle.spec.luau: the real services working together through outages, slow saves, departures and shutdown.
-- Outcomes are checked in the saved record, not in memory.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local KEY = "Test"
local EXPIRY = 150

local function start()
	local store = FakeStore.new()
	return store, FakeServer.new(store)
end

local function check(store: FakeStore.Store, uids: { string }, message: string)
	local record = store.read(KEY)
	assert(FakeServer.stashIs(record, uids), `{message}: {#record.data.stash} saved items`)
	assert(record.data.raid == nil, `{message}: the raid is still active`)
end

-- Plays departure events 0.3s apart and returns whether the reserved knife came back.
local function depart(events: { string }, reason: Enum.CloseReason?): boolean
	local store, server = start()
	local player, knife = server.startRaid(KEY)
	for _, event in events do
		if event == "character" then
			player.alive = false
			player.CharacterRemoving.fire()
		elseif event == "leave" then
			server.leave(player)
		else
			task.spawn(server.exit.close, assert(reason))
		end
		store.advance(0.3)
	end
	store.advance(10)
	assert(server.profiles.isIdle() and store.read(KEY).lock == nil, "the profile was not released")
	check(store, if #store.read(KEY).data.stash > 0 then { knife } else {}, "departure")
	return #store.read(KEY).data.stash == 1
end

return {
	["leaving while the profile loads releases its lock"] = function()
		local store, server = start()
		store.state.hold = true
		local player = server.join(KEY)
		server.leave(player)
		assert(not server.profiles.isIdle())
		store.resume()
		assert(server.profiles.isIdle() and store.read(KEY).lock == nil)
	end,
	["leaving after a claim that never answered releases its lock"] = function()
		local store, server = start()
		store.fail(1, "ambiguous")
		store.fail(4, "refuse")
		local player = server.join(KEY)
		store.advance(20)
		assert(server.profiles.status(player) == "Failed" and store.read(KEY).lock ~= nil)
		server.leave(player)
		assert(server.profiles.isIdle() and store.read(KEY).lock == nil)
	end,
	["an extraction is reported as saved only once it is"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		local watch = server.find(player, "GoldWatch")
		store.advance(50)
		assert(server.board(player))
		store.state.down = true
		store.advance(30)
		assert(#server.results > 0 and not server.results[#server.results].saved)
		assert(server.raids.returnToYacht(player))
		assert(assert(server.state(player).lastRaid).saved == false, "the lobby hides the pending save")
		assert(store.read(KEY).data.raid ~= nil)
		store.state.down = false
		store.advance(20)
		assert(assert(server.state(player).lastRaid).saved == true, "the lobby never saw the confirmation")
		check(store, { knife, watch }, "extraction")
	end,
	["an extraction whose response was lost is applied once"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		local watch = server.find(player, "GoldWatch")
		store.advance(50)
		assert(server.board(player))
		store.advance(11.9)
		store.fail(1, "ambiguous")
		store.advance(10)
		assert(#server.results == 1 and server.results[1].saved)
		check(store, { knife, watch }, "extraction")
		assert(store.read(KEY).data.successfulExtracts == 1)
	end,
	["repeated and conflicting settlements give one result"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		local state = server.state(player)
		server.extract(player)
		server.exit.finish(player, state, "Extracted")
		server.exit.finish(player, state, "Died", "Knocked out")
		player.Died.fire()
		store.advance(5)
		assert(#server.results == 1 and server.results[1].outcome == "Extracted")
		check(store, { knife }, "extraction")
		assert(store.read(KEY).data.successfulExtracts == 1)
	end,
	["a deployment that times out while saving gives the equipment back"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		server.extract(player)
		assert(server.raids.returnToYacht(player))
		store.state.hold = true
		assert(server.raids.deploy(player))
		store.advance(20)
		assert(server.state(player).phase == "Yacht", "the deployment did not time out")
		store.resume()
		store.advance(5)
		assert(server.state(player).phase == "Yacht", "a late save started the raid anyway")
		check(store, { knife }, "timeout")
		assert(server.raids.deploy(player), "could not deploy again")
	end,
	["a failed final save keeps retrying after the player leaves"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		local watch = server.find(player, "GoldWatch")
		store.advance(50)
		assert(server.board(player))
		store.state.down = true
		store.advance(15)
		server.leave(player)
		store.advance(60)
		assert(not server.profiles.isIdle(), "the profile was abandoned")
		store.state.down = false
		store.advance(50)
		assert(server.profiles.isIdle() and store.read(KEY).lock == nil)
		check(store, { knife, watch }, "final save")
	end,
	["a final save gives up after a bounded time and recovery still works"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		store.state.down = true
		server.leave(player)
		store.advance(400)
		assert(server.profiles.isIdle(), "still retrying")
		store.state.down = false
		store.mustOpen(KEY)
		check(store, { knife }, "recovery")
	end,
	["a final save never overwrites the next server"] = function()
		local store, server = start()
		local player = server.startRaid(KEY)
		store.state.down = true
		server.leave(player)
		store.advance(EXPIRY + 5)
		store.state.down = false
		local nextServer = store.mustOpen(KEY)
		store.advance(60)
		assert(server.profiles.isIdle() and store.read(KEY).writer == nextServer.id)
	end,
	["a quick rejoin waits for the final save"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		local watch = server.find(player, "GoldWatch")
		server.extract(player)
		store.state.down = true
		server.leave(player)
		store.advance(EXPIRY + 5)
		local again = server.join(KEY)
		assert(server.profiles.status(again) == "Waiting")
		store.state.down = false
		store.advance(60)
		assert(server.profiles.status(again) == "Ready")
		check(store, { knife, watch }, "rejoin")
	end,
	["shutdown finishes within its deadline while the store is down"] = function()
		local store, server = start()
		server.startRaid(KEY)
		server.startRaid("Other")
		store.state.down = true
		local closed = false
		task.spawn(function()
			server.exit.close(Enum.CloseReason.DeveloperShutdown)
			closed = true
		end)
		store.advance(24)
		assert(not closed)
		store.advance(1.5)
		assert(closed)
	end,
	["shutdown wakes a final save that is waiting to retry"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		store.state.down = true
		server.leave(player)
		store.advance(100)
		task.spawn(server.exit.close, Enum.CloseReason.DeveloperShutdown)
		store.advance(5)
		store.state.down = false
		store.advance(10)
		assert(server.profiles.isIdle() and store.read(KEY).lock == nil, "the retry slept through shutdown")
		check(store, {}, `the disconnect settled as a death, so {knife} is lost`)
	end,
	["shutdown gives equipment back in every event order"] = function()
		for _, events in
			{
				{ "character", "leave", "close" },
				{ "character", "close", "leave" },
				{ "leave", "character", "close" },
				{ "leave", "close" },
				{ "close", "character", "leave" },
				{ "close", "leave", "character" },
			}
		do
			assert(depart(events, Enum.CloseReason.DeveloperUpdate), `lost equipment: {table.concat(events, ", ")}`)
		end
	end,
	["a disconnect costs equipment in every event order"] = function()
		assert(not depart({ "character", "leave" }))
		assert(not depart({ "leave", "character" }))
		assert(not depart({ "character", "leave", "close" }, Enum.CloseReason.ServerEmpty))
	end,
	["dying and falling out of the world still count as death"] = function()
		for _, event in { "Died", "CharacterRemoving" } do
			local store, server = start()
			local player = server.startRaid(KEY)
			player.alive = false
			local signal = if event == "Died" then player.Died else player.CharacterRemoving
			signal.fire()
			store.advance(1)
			assert(#server.results == 1 and server.results[1].outcome == "Died", `{event} did not end the raid`)
			check(store, {}, event)
		end
	end,
	["a profile that turns invalid stops, keeps its last save and unlocks"] = function()
		local store, server = start()
		local player, knife = server.startRaid(KEY)
		local profile = assert(server.profiles.get(player))
		profile.currency = -1
		player.Died.fire()
		store.advance(60)
		assert(player.kicked and server.profiles.get(player) == nil)
		local requests = store.state.requests
		store.advance(120)
		assert(store.state.requests == requests, "kept retrying")
		assert(#server.results == 0, "an unsaved result was shown")
		server.leave(player)
		store.advance(10)
		assert(store.read(KEY).lock == nil and store.read(KEY).data.currency == 0)
		store.mustOpen(KEY)
		check(store, { knife }, "recovery")
	end,
	["unreadable saved data blocks deployment and is left alone"] = function()
		local store, server = start()
		store.write(KEY, { revision = 7, data = { version = 1 } })
		local player = server.join(KEY)
		assert(server.profiles.status(player) == "Invalid")
		local requests = store.state.requests
		local ok = server.raids.deploy(player)
		store.advance(60)
		assert(not ok and store.state.requests == requests, "retried data that cannot load")
		server.leave(player)
		store.advance(10)
		assert(server.profiles.isIdle() and store.read(KEY).revision == 7)
	end,
}
