--!strict
-- Contention.spec.luau: two servers changing one record at the same moment, and writes that throw.
-- The fake store runs each transform twice, as UpdateAsync does when a record changes underneath it.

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

return {
	["a contended claim gives one server the profile"] = function()
		local store = FakeStore.new()
		local winner: Session? = nil
		store.fail(1, "contend")
		store.state.intervene = function()
			winner = store.mustOpen(KEY)
		end
		local loser, reason = store.open(KEY)
		assert(winner and loser == nil and reason == "Locked", `expected Locked, got {reason}`)
		assert(store.read(KEY).lock.id == winner.id and store.read(KEY).revision == 1)
	end,
	["a contended claim uses the newest data"] = function()
		local store = FakeStore.new()
		local session, knife = raiding(store)
		store.state.clock += EXPIRY
		store.fail(1, "contend")
		store.state.intervene = function()
			assert(Profile.settle(session.profile, "raid", "Extracted"))
			assert(ProfileSession.save(store.deps, session, true))
		end
		local again = store.mustOpen(KEY)
		assert(has(again, knife) and #again.profile.holdings.stash == 2, "recovered from the outdated record")
		assert(again.profile.successfulExtracts == 1)
	end,
	["a contended save that loses its lock writes nothing"] = function()
		local store = FakeStore.new()
		local old = store.mustOpen(KEY)
		old.profile.currency = 999
		store.state.clock += EXPIRY
		store.fail(1, "contend")
		store.state.intervene = function()
			store.mustOpen(KEY)
		end
		local saved, reason = ProfileSession.save(store.deps, old)
		assert(not saved and reason == "Lost" and store.read(KEY).data.currency == 0)
	end,
	["a write that throws does not block the queue"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		local broken = table.clone(store.deps)
		broken.sleep = function(_: number): ()
			error("simulated bug")
		end
		store.fail(1, "refuse")
		store.state.hold = true
		local first: boolean?, reason: string?, second: boolean?
		task.spawn(function()
			first, reason = ProfileSession.save(broken, session)
		end)
		session.profile.currency = 5
		task.spawn(function()
			second = ProfileSession.save(store.deps, session)
		end)
		store.resume()
		assert(first == false and string.find(reason or "", "simulated bug"), `unexpected result: {reason}`)
		assert(second == true and not session.busy, "the waiting save never ran")
		assert(ProfileSession.save(store.deps, session) and store.read(KEY).data.currency == 5)
	end,
	["unlocking keeps the data and ignores other sessions' locks"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		assert(ProfileSession.unlock(store.deps, KEY, "someone else"))
		assert(store.read(KEY).lock.id == session.id)
		assert(ProfileSession.unlock(store.deps, KEY, session.id))
		assert(store.read(KEY).lock == nil and store.read(KEY).data.version == 1)
	end,
}
