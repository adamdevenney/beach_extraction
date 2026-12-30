--!strict
-- Insurance.spec.luau: insurance is confirmed only once it would survive a crash.
-- A crash is simulated by letting the lock expire and opening the profile elsewhere.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local ProfileSchema = require(game:GetService("ServerScriptService").Server.Services.ProfileSchema)

local KEY = "Test"

local function start()
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	local player, knife = server.startRaid(KEY)
	return store, server, player, knife
end

local function crash(store: FakeStore.Store)
	store.state.clock += 150
	store.mustOpen(KEY)
	assert(store.read(KEY).data.raid == nil)
end

local function saved(store: FakeStore.Store, uids: { string }, message: string)
	assert(FakeServer.stashIs(store.read(KEY), uids), `{message}: {#store.read(KEY).data.stash} saved items`)
end

local function rejects(reason: string, ok: boolean?, actual: string?)
	assert(not ok and actual == reason, `expected {reason}, got {ok} {actual}`)
end

return {
	["a confirmed insured find survives a crash, other finds do not"] = function()
		local store, server, player, knife = start()
		local watch = server.find(player, "GoldWatch")
		server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		crash(store)
		saved(store, { knife, watch }, "crash")
		crash(store)
		saved(store, { knife, watch }, "second recovery")
	end,
	["insured personal equipment is recovered once"] = function()
		local store, server, player, knife = start()
		assert(server.insure(player, knife))
		crash(store)
		saved(store, { knife }, "crash")
	end,
	["shutdown keeps an insured find"] = function()
		local store, server, player, knife = start()
		local watch = server.find(player, "GoldWatch")
		server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		task.spawn(server.exit.close, Enum.CloseReason.DeveloperUpdate)
		store.advance(5)
		saved(store, { knife, watch }, "shutdown")
	end,
	["a failed write protects nothing and says so"] = function()
		local store, server, player = start()
		local watch = server.find(player, "GoldWatch")
		store.state.down = true
		local ok: boolean?, reason: string?
		task.spawn(function()
			ok, reason = server.insure(player, watch)
		end)
		store.advance(20)
		rejects("NotSaved", ok, reason)
		store.state.down = false
		player.Died.fire()
		store.advance(5)
		saved(store, {}, "death")
	end,
	["replacing protects only the new item"] = function()
		local store, server, player, knife = start()
		local watch, ring = server.find(player, "GoldWatch"), server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		store.advance(3)
		assert(server.insure(player, ring))
		crash(store)
		saved(store, { knife, ring }, "crash")
	end,
	["an interrupted replacement goes back to the confirmed item"] = function()
		local store, server, player, knife = start()
		local watch, ring = server.find(player, "GoldWatch"), server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		store.advance(3)
		store.fail(1, "ambiguous")
		store.fail(4, "refuse")
		local ok: boolean?, reason: string?
		task.spawn(function()
			ok, reason = server.insure(player, ring)
		end)
		assert(store.read(KEY).data.raid.insured.uid == ring, "expected the unanswered write to have landed")
		store.advance(20)
		rejects("NotSaved", ok, reason)
		assert(store.read(KEY).data.raid.insured.uid == watch, "the confirmed item was not saved again")
		crash(store)
		saved(store, { knife, watch }, "crash")
	end,
	["a crash during a replacement keeps exactly one insured item"] = function()
		local store, server, player, knife = start()
		local watch, ring = server.find(player, "GoldWatch"), server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		store.advance(3)
		store.fail(1, "ambiguous")
		task.spawn(server.insure, player, ring)
		crash(store)
		saved(store, { knife, ring }, "crash")
	end,
	["dying before the write is confirmed keeps the earlier item"] = function()
		local store, server, player = start()
		local watch, ring = server.find(player, "GoldWatch"), server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		store.advance(3)
		store.state.hold = true
		local ok: boolean?, reason: string?
		task.spawn(function()
			ok, reason = server.insure(player, ring)
		end)
		player.alive = false
		player.Died.fire()
		store.advance(0)
		store.resume()
		store.advance(5)
		rejects("NotInRaid", ok, reason)
		saved(store, { watch }, "death")
		assert(server.results[#server.results].saved)
	end,
	["disconnecting keeps the insured item"] = function()
		local store, server, player = start()
		local watch = server.find(player, "GoldWatch")
		assert(server.insure(player, watch))
		server.leave(player)
		store.advance(10)
		saved(store, { watch }, "disconnect")
	end,
	["unchanged choices write nothing and changes are rate limited"] = function()
		local store, server, player = start()
		local watch, ring = server.find(player, "GoldWatch"), server.find(player, "SignetRing")
		assert(server.insure(player, watch))
		local requests = store.state.requests
		for _ = 1, 5 do
			local ok, reason = server.insure(player, watch)
			assert(ok and reason == "AlreadyInsured")
			rejects("TooSoon", server.insure(player, ring))
		end
		assert(store.state.requests == requests, "a repeated request wrote again")
		store.advance(2)
		assert(server.insure(player, ring))
	end,
	["a resent request runs once while its save is slow"] = function()
		local store, server, player = start()
		local watch = server.find(player, "GoldWatch")
		local runs, answers = 0, 0
		local function request()
			task.spawn(server.guard.run, player, "request", "InsureItem", function()
				answers += 1
			end, function()
				runs += 1
				return server.insure(player, watch)
			end)
		end
		store.state.hold = true
		request()
		request()
		assert(runs == 1 and answers == 0, "answered before the save was confirmed")
		store.resume()
		assert(answers == 1)
		request()
		assert(runs == 1 and answers == 2, "the stored answer was not replayed")
	end,
	["loaned items and dead players cannot insure"] = function()
		local store, server, player = start()
		local requests = store.state.requests
		for _, item in assert(assert(server.profiles.get(player)).holdings.raid).inventory.items do
			if item.ownership == "Loaner" then
				rejects("LoanerItem", server.insure(player, item.uid))
			end
		end
		player.alive = false
		rejects("NotInRaid", server.insure(player, nil))
		assert(store.state.requests == requests)
	end,
	["saved insurance that conflicts with other items is refused"] = function()
		local store, server, player, knife = start()
		assert(server.insure(player, server.find(player, "GoldWatch")))
		local function refused(change: (any) -> ())
			local data = store.read(KEY).data
			change(data)
			assert(ProfileSchema.decode(data) == nil, "conflicting insurance was accepted")
		end
		refused(function(data)
			data.stash = { data.raid.insured }
		end)
		refused(function(data)
			data.raid.insured = { uid = knife, itemId = "GoldWatch" }
		end)
		refused(function(data)
			data.raid.insured = "text"
		end)
	end,
}
