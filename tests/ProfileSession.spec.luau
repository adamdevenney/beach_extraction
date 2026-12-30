--!strict
-- ProfileSession.spec.luau: locking, retries, write order and raid recovery against a simulated store.
-- A "server" is one session. Rejoining is a close (or a crash) followed by another open.

local Services = game:GetService("ServerScriptService").Server.Services
local Inventory = require(Services.Inventory)
local Profile = require(Services.Profile)
local ProfileSession = require(Services.ProfileSession)
local FakeStore = require(script.Parent.FakeStore)

type Session = ProfileSession.Session

local KEY = "Test"
local EXPIRY = ProfileSession.LOCK_EXPIRY_SECONDS

local function has(session: Session, uid: string): boolean
	for _, item in session.profile.holdings.stash do
		if item.uid == uid then
			return true
		end
	end
	return false
end

-- A saved raid carrying a personal knife and an insured watch that was found in it.
local function raiding(store: FakeStore.Store): (Session, string, string)
	local session = store.mustOpen(KEY)
	local holdings = session.profile.holdings
	local knife = Inventory.create("BasicKnife", "Personal")
	table.insert(holdings.stash, knife)
	assert(Inventory.selectLoadout(holdings, { knife.uid }))
	assert(Inventory.beginRaid(holdings, "raid"))
	assert(ProfileSession.save(store.deps, session))
	local watch = Inventory.create("GoldWatch", "Scavenged")
	assert(Inventory.addFind(holdings, watch))
	assert(Inventory.insure(holdings, watch.uid))
	return session, knife.uid, watch.uid
end

local function rejoin(store: FakeStore.Store, session: Session): Session
	assert(ProfileSession.save(store.deps, session, true))
	return store.mustOpen(KEY)
end

return {
	["a new player gets an empty profile and holds its lock"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		assert(#session.profile.holdings.stash == 0 and session.profile.currency == 0)
		assert(store.read(KEY).lock.id == session.id)
	end,
	["an existing profile loads what was saved"] = function()
		local store = FakeStore.new()
		local first = store.mustOpen(KEY)
		first.profile.currency = 40
		assert(rejoin(store, first).profile.currency == 40)
	end,
	["a failed load is bounded, backs off and leaves the data alone"] = function()
		local store = FakeStore.new()
		local first = store.mustOpen(KEY)
		first.profile.currency = 40
		assert(ProfileSession.save(store.deps, first, true))
		local requests = store.state.requests
		store.fail(5, "refuse")
		local session = store.open(KEY)
		assert(session == nil, "a failed load returned a profile")
		assert(store.state.requests - requests == 5, "expected five attempts")
		assert(table.concat(store.state.sleeps, ",") == "0.5,1,2,4", table.concat(store.state.sleeps, ","))
		assert(store.read(KEY).data.currency == 40)
		assert(store.mustOpen(KEY).profile.currency == 40)
	end,
	["damaged data is neither opened nor overwritten"] = function()
		local store = FakeStore.new()
		store.write(KEY, { revision = 1, data = { version = 1 } })
		assert(store.open(KEY) == nil)
		assert(store.read(KEY).revision == 1 and store.read(KEY).lock == nil)
	end,
	["a second server is refused while the lock is live"] = function()
		local store = FakeStore.new()
		local first = store.mustOpen(KEY)
		store.state.clock += EXPIRY - 1
		local second, reason = store.open(KEY)
		assert(second == nil and reason == "Locked", `expected Locked, got {reason}`)
		assert(ProfileSession.save(store.deps, first), "the owner lost its lock")
		store.state.clock += EXPIRY - 1
		assert(store.open(KEY) == nil, "saving did not renew the lock")
	end,
	["a stale lock is taken over and the old server cannot write"] = function()
		local store = FakeStore.new()
		local old = store.mustOpen(KEY)
		store.state.clock += EXPIRY
		local new = store.mustOpen(KEY)
		new.profile.currency = 10
		assert(ProfileSession.save(store.deps, new))
		old.profile.currency = 999
		local saved, reason = ProfileSession.save(store.deps, old)
		assert(not saved and reason == "Lost" and old.status == "Lost")
		assert(not ProfileSession.save(store.deps, old, true), "an obsolete server closed the profile")
		assert(store.read(KEY).data.currency == 10 and store.read(KEY).lock.id == new.id)
	end,
	["a claim whose response was lost is recognised as its own"] = function()
		local store = FakeStore.new()
		store.fail(1, "ambiguous")
		local session = store.mustOpen(KEY)
		assert(ProfileSession.save(store.deps, session))
	end,
	["a save or close whose response was lost is confirmed on retry"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		session.profile.currency = 5
		store.fail(1, "ambiguous")
		assert(ProfileSession.save(store.deps, session))
		local revision = store.read(KEY).revision
		assert(revision == 2, `written more than once, revision {revision}`)
		store.fail(1, "ambiguous")
		assert(ProfileSession.save(store.deps, session, true))
		assert(store.read(KEY).lock == nil)
	end,
	["a failed autosave is reported and the next one saves everything"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		session.profile.currency = 5
		store.fail(5, "refuse")
		assert(not ProfileSession.save(store.deps, session))
		assert(session.status == "Open" and store.read(KEY).data.currency == 0)
		assert(ProfileSession.save(store.deps, session))
		assert(store.read(KEY).data.currency == 5)
	end,
	["invalid data is never written"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		session.profile.currency = -1
		assert(not ProfileSession.save(store.deps, session))
		assert(store.read(KEY).data.currency == 0)
	end,
	["writes run one at a time in call order"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		local finished = {}
		store.state.hold = true
		for i = 1, 3 do
			session.profile.currency = i
			task.spawn(function()
				assert(ProfileSession.save(store.deps, session, i == 3))
				table.insert(finished, i)
			end)
		end
		assert(#finished == 0 and store.state.requests == 2, "a write started before the previous one ended")
		task.spawn(store.state.held :: thread)
		assert(table.find(finished, 1) and table.find(finished, 2) and table.find(finished, 3), "a write never finished")
		local record = store.read(KEY)
		assert(record.data.currency == 3 and record.revision == 4 and record.lock == nil)
	end,
	["extraction then rejoin keeps the finds exactly once"] = function()
		local store = FakeStore.new()
		local session, knife, watch = raiding(store)
		assert(Profile.settle(session.profile, "raid", "Extracted"))
		assert(Profile.settle(session.profile, "raid", "Extracted") == nil)
		local again = rejoin(store, session)
		assert(has(again, knife) and has(again, watch) and #again.profile.holdings.stash == 2)
		assert(again.profile.successfulExtracts == 1)
		assert(Profile.settle(again.profile, "raid", "Extracted") == nil, "settled again after rejoining")
		local reused, reason = Inventory.beginRaid(again.profile.holdings, "raid")
		assert(not reused and reason == "AlreadySettled")
	end,
	["death then rejoin keeps only the insured item"] = function()
		local store = FakeStore.new()
		local session, knife, watch = raiding(store)
		assert(Profile.settle(session.profile, "raid", "Died"))
		local again = rejoin(store, session)
		assert(has(again, watch) and not has(again, knife) and #again.profile.holdings.stash == 1)
		assert(again.profile.successfulExtracts == 0)
	end,
	["a crash mid-raid returns equipment and the insured find only"] = function()
		local store = FakeStore.new()
		local session, knife, watch = raiding(store)
		assert(Inventory.addFind(session.profile.holdings, Inventory.create("SignetRing", "Scavenged")))
		assert(ProfileSession.save(store.deps, session))
		store.state.clock += EXPIRY
		local again = store.mustOpen(KEY)
		assert(has(again, knife) and has(again, watch) and #again.profile.holdings.stash == 2)
		assert(again.profile.holdings.raid == nil and store.read(KEY).data.raid == nil)
		store.state.clock += EXPIRY
		assert(#store.mustOpen(KEY).profile.holdings.stash == 2, "recovered twice")
	end,
	["a settlement that was never saved is recovered as a crash"] = function()
		local store = FakeStore.new()
		local session, knife, watch = raiding(store)
		assert(Profile.settle(session.profile, "raid", "Extracted"))
		store.fail(5, "refuse")
		assert(not ProfileSession.save(store.deps, session), "an unsaved extraction was confirmed")
		store.state.clock += EXPIRY
		local again = store.mustOpen(KEY)
		assert(has(again, knife) and not has(again, watch) and again.profile.successfulExtracts == 0)
	end,
	["a settlement saved without a response is not applied twice"] = function()
		local store = FakeStore.new()
		local session, knife, watch = raiding(store)
		assert(Profile.settle(session.profile, "raid", "Extracted"))
		store.fail(1, "ambiguous")
		store.fail(4, "refuse")
		assert(not ProfileSession.save(store.deps, session))
		store.state.clock += EXPIRY
		local again = store.mustOpen(KEY)
		assert(has(again, knife) and has(again, watch) and #again.profile.holdings.stash == 2)
		assert(again.profile.successfulExtracts == 1)
	end,
	["an interrupted deployment gives the equipment back"] = function()
		for _, fault in { "refuse", "ambiguous" } do
			local store = FakeStore.new()
			local session = store.mustOpen(KEY)
			local holdings = session.profile.holdings
			local knife = Inventory.create("BasicKnife", "Personal")
			table.insert(holdings.stash, knife)
			assert(Inventory.selectLoadout(holdings, { knife.uid }))
			assert(ProfileSession.save(store.deps, session))
			assert(Inventory.beginRaid(holdings, "raid"))
			store.fail(1, fault :: any)
			store.fail(4, "refuse")
			assert(not ProfileSession.save(store.deps, session), "an unsaved reservation was confirmed")

			assert(Profile.settle(session.profile, "raid", "DeployFailed"))
			assert(ProfileSession.save(store.deps, session))
			assert(store.read(KEY).data.raid == nil and #store.read(KEY).data.stash == 1)

			assert(Inventory.beginRaid(holdings, "second"))
			assert(ProfileSession.save(store.deps, session))
			store.state.clock += EXPIRY
			local again = store.mustOpen(KEY)
			assert(has(again, knife.uid) and #again.profile.holdings.stash == 1)
		end
	end,
}
