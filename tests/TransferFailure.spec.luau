--!strict
-- TransferFailure.spec.luau: lost responses, contention, crashes, stale servers and damaged records during a handoff.
-- Whatever happens, one server at most may write, and every item exists exactly once.

local Services = game:GetService("ServerScriptService").Server.Services
local HttpService = game:GetService("HttpService")
local Inventory = require(Services.Inventory)
local Profile = require(Services.Profile)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local Helpers = require(script.Parent.TransferHelpers)

local KEY = Helpers.KEY
local EXPIRY = ProfileSession.LOCK_EXPIRY_SECONDS

local function split(uids: { string }): ({ string }, { string })
	return { uids[3], uids[4] }, { uids[1], uids[2] }
end

return {
	["accept and cancel racing for one record: whoever lands first wins"] = function()
		local store, uids = Helpers.offered("T1")
		store.fail(1, "contend")
		store.state.intervene = function()
			assert(Helpers.cancel(store, "T1"))
		end
		local raid, reason = Helpers.accept(store, "T1")
		assert(raid == nil and reason == "Locked", `got {reason}`)
		Helpers.conserved(store, uids, {})

		local second, others = Helpers.offered("T1")
		second.fail(1, "contend")
		second.state.intervene = function()
			assert(Helpers.accept(second, "T1"))
		end
		local lobby, refusal = Helpers.cancel(second, "T1")
		assert(lobby == nil and refusal == "Locked", `got {refusal}`)
		Helpers.conserved(second, split(others))
		assert(second.read(KEY).admission.id == "T1")
	end,
	["every step whose response was lost is recognised on retry"] = function()
		local store, uids = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		local revision = store.read(KEY).revision
		store.fail(1, "ambiguous")
		assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")))
		assert(store.read(KEY).revision == revision + 1, "the offer was written twice")
		store.fail(1, "ambiguous")
		local raid = assert(Helpers.accept(store, "T1"))
		assert(#assert(raid.profile.holdings.raid).committed == 2)
		store.fail(1, "ambiguous")
		assert(ProfileTransfer.enter(store.deps, raid) and store.read(KEY).admission.entered)
		Helpers.conserved(store, split(uids))
		local second, others = Helpers.offered("T1")
		second.fail(1, "ambiguous")
		assert(Helpers.cancel(second, "T1"))
		Helpers.conserved(second, others, {})
	end,
	["an offer that fails every attempt is checked before it is reported"] = function()
		local store, uids = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		store.fail(4, "refuse")
		store.fail(1, "ambiguous")
		local requests = store.state.requests
		assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")), "a landed offer was reported as failed")
		assert(store.state.requests - requests == 6 and lobby.status == "Closed")
		Helpers.conserved(store, split(uids))
	end,
	["an offer known only to have landed later closes the lobby and is taken back once"] = function()
		local store, uids = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		store.fail(1, "ambiguous")
		store.fail(5, "refuse")
		assert(not ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")) and lobby.status == "Open")
		assert(Profile.settle(lobby.profile, "raid-T1", "DeployFailed") == nil, "settled equipment that a raid may own")
		local saved, reason = ProfileSession.save(store.deps, lobby)
		assert(not saved and reason == "HandedOff" and lobby.status == "Closed", "a save overwrote the offer")
		Helpers.conserved(store, split(uids))
		assert(Helpers.cancel(store, "T1"))
		Helpers.conserved(store, uids, {})
	end,
	["an offer that never landed can be repeated or given up"] = function()
		for _, repeats in { true, false } do
			local store, uids = Helpers.newPlayer()
			local lobby = Helpers.deploying(store, "T1")
			store.fail(6, "refuse")
			assert(not ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")))
			if repeats then
				assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")))
				Helpers.conserved(store, split(uids))
			else
				Helpers.settle(store, lobby, "raid-T1", "DeployFailed")
				Helpers.conserved(store, uids, {})
			end
		end
	end,
	["a repeated offer succeeds even after the raid server has accepted it"] = function()
		local store, uids = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		store.fail(1, "ambiguous")
		store.fail(5, "refuse")
		assert(not ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")))
		store.state.clock += 1
		local raid = assert(Helpers.accept(store, "T1"))
		assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")))
		assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")), "a third offer failed")
		assert(store.read(KEY).lock.id == raid.id and store.read(KEY).transfer == nil)
		Helpers.conserved(store, split(uids))
	end,
	["requests from an old transfer leave a newer one alone"] = function()
		local store, uids = Helpers.offered("T1")
		local lobby = assert(Helpers.cancel(store, "T1"))
		assert(Inventory.beginRaid(lobby.profile.holdings, "raid-T2"))
		assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T2")))
		local before = HttpService:JSONEncode(store.read(KEY))
		assert(not Helpers.accept(store, "T1") and not Helpers.cancel(store, "T1"))
		local load, reason = store.open(KEY) -- began in the same second as the offer
		assert(load == nil and reason == "Locked")
		assert(HttpService:JSONEncode(store.read(KEY)) == before)
		store.state.clock += 1
		assert(Helpers.accept(store, "T2"))
		Helpers.conserved(store, split(uids))
	end,
	["a repeated acceptance cannot fork a raid the player has entered"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		local other, reason = Helpers.accept(store, "T1", "another session")
		assert(other == nil and reason == "Locked")
		assert(ProfileTransfer.enter(store.deps, raid))
		local again, stale = Helpers.accept(store, "T1")
		assert(again == nil and stale == "StaleOperation", `got {stale}`)
		assert(ProfileSession.save(store.deps, raid))
		Helpers.conserved(store, split(uids))
	end,
	["a lobby crash before the offer lands is an ordinary recovery"] = function()
		local store, uids = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		assert(ProfileSession.save(store.deps, lobby))
		assert(store.open(KEY) == nil)
		store.state.clock += EXPIRY
		store.mustOpen(KEY)
		Helpers.conserved(store, uids, {})
		assert(not ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")) and lobby.status == "Lost")
		Helpers.conserved(store, uids, {})
	end,
	["the old lobby and the old raid server cannot write after losing the profile"] = function()
		local store, uids, lobby = Helpers.offered("T1")
		lobby.status = "Open" -- as if this server had missed the answer
		assert(not ProfileSession.save(store.deps, lobby) and lobby.status == "Closed")
		local raid = assert(Helpers.accept(store, "T1"))
		lobby.status = "Open"
		assert(not ProfileSession.save(store.deps, lobby, true) and lobby.status == "Lost")
		assert(ProfileSession.unlock(store.deps, KEY, lobby.id) and store.read(KEY).lock.id == raid.id)
		store.state.clock += EXPIRY
		store.mustOpen(KEY)
		assert(not ProfileTransfer.enter(store.deps, raid) and raid.status == "Lost")
		Helpers.conserved(store, uids, {})
	end,
	["an unlocked acceptance is recovered at once as a failed deployment"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		assert(ProfileSession.unlock(store.deps, KEY, raid.id) and store.read(KEY).admission.id == "T1")
		store.mustOpen(KEY)
		Helpers.conserved(store, uids, {})
	end,
	["damaged ownership data is never overwritten"] = function()
		local store = Helpers.offered("T1")
		local record = store.read(KEY)
		record.transfer.userId = nil
		store.write(KEY, record)
		local before = HttpService:JSONEncode(store.read(KEY))
		assert(not store.open(KEY) and not Helpers.cancel(store, "T1") and not Helpers.accept(store, "T1"))
		assert(HttpService:JSONEncode(store.read(KEY)) == before)
		local second, _, raid = Helpers.accepted("T1")
		record = second.read(KEY)
		record.admission.entered = nil
		second.write(KEY, record)
		assert(not ProfileSession.save(second.deps, raid) and raid.status == "Invalid")
		assert(second.read(KEY).revision == record.revision)
	end,
	["autosaves and release behind an offer change nothing and finish at once"] = function()
		local store, uids = Helpers.newPlayer()
		local server = FakeServer.new(store)
		local player = server.join(KEY)
		local profiles = server.profiles :: any
		assert(Inventory.beginRaid(profiles.get(player).holdings, "raid-T1"))
		store.state.hold = true
		local offered, saved = nil :: boolean?, nil :: boolean?
		task.spawn(function()
			offered = profiles.offer(player, Helpers.offerOf("T1"))
		end)
		task.spawn(function()
			saved = profiles.commit(player)
		end)
		store.resume()
		assert(offered == true and saved == false and profiles.get(player) == nil)
		local before = HttpService:JSONEncode(store.read(KEY))
		store.advance(100)
		server.leave(player)
		store.advance(0)
		assert(server.profiles.isIdle() and player.kicked == nil, "the closing save kept retrying")
		assert(HttpService:JSONEncode(store.read(KEY)) == before)
		Helpers.conserved(store, split(uids))
	end,
	["release discovers an offer that landed without an answer and stops"] = function()
		local store, uids = Helpers.newPlayer()
		local server = FakeServer.new(store)
		local player = server.join(KEY)
		local profiles = server.profiles :: any
		assert(Inventory.beginRaid(profiles.get(player).holdings, "raid-T1"))
		store.fail(1, "ambiguous")
		store.fail(5, "refuse")
		local offered: boolean? = nil
		task.spawn(function()
			offered = profiles.offer(player, Helpers.offerOf("T1"))
		end)
		store.advance(20)
		assert(offered == false)
		server.leave(player)
		store.advance(6)
		assert(server.profiles.isIdle(), "the closing save kept retrying")
		Helpers.conserved(store, split(uids))
		assert(store.read(KEY).transfer.id == "T1" and FakeStore.USER_ID ~= player.UserId)
	end,
}
