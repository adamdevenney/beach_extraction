--!strict
-- ProfileTransfer.spec.luau: offering, accepting, cancelling and entering, through the real session on a simulated store.
-- Item 1 and 2 of `uids` are packed for the raid. Items 3 and 4 stay in the stash.

local Services = game:GetService("ServerScriptService").Server.Services
local Inventory = require(Services.Inventory)
local Items = require(game:GetService("ReplicatedStorage").Shared.Configs.Items)
local Profile = require(Services.Profile)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local FakeStore = require(script.Parent.FakeStore)
local Helpers = require(script.Parent.TransferHelpers)

local KEY = Helpers.KEY
local EXPIRY = ProfileSession.LOCK_EXPIRY_SECONDS

local function split(uids: { string }): ({ string }, { string })
	return { uids[3], uids[4] }, { uids[1], uids[2] }
end

return {
	["a deployment moves the profile from lobby to raid and back with every item once"] = function()
		local store, uids, lobby = Helpers.offered("T1")
		local stash, packed = split(uids)
		Helpers.conserved(store, stash, packed)
		local record = store.read(KEY)
		assert(record.lock == nil and record.transfer.id == "T1" and lobby.status == "Closed")
		local raid = assert(Helpers.accept(store, "T1"))
		Helpers.conserved(store, stash, packed)
		record = store.read(KEY)
		assert(record.transfer == nil and record.lock.id == raid.id and record.admission.entered == false)
		assert(ProfileTransfer.enter(store.deps, raid))
		assert(store.read(KEY).admission.entered == true)
		local find = Helpers.insuredFind(store, raid)
		Helpers.settle(store, raid, "raid-T1", "Extracted")
		Helpers.conserved(store, { uids[1], uids[2], uids[3], uids[4], find }, {})
		record = store.read(KEY)
		assert(record.admission == nil and record.lock == nil, "the settled raid left something behind")
		assert(#store.mustOpen(KEY).profile.holdings.stash == 5)
	end,
	["an accepted raid is rebuilt with its equipment, a fresh free kit and a working bag"] = function()
		local _, uids, raid = Helpers.accepted("T1")
		local active = assert(raid.profile.holdings.raid)
		assert(active.raidId == "raid-T1" and #active.committed == 2)
		local personal: { any }, loaned: { any } = {}, {}
		for _, item in active.inventory.items do
			table.insert(if item.ownership == "Personal" then personal else loaned, item)
			assert(item.ownership ~= "Scavenged", "an item was invented")
		end
		assert(#personal == 2 and personal[1].uid == uids[1] and personal[2].uid == uids[2])
		assert(#loaned == #Items.RECOVERY_LOADOUT and active.inventory.bagSlots == 6)
		local insured, reason = Inventory.insure(raid.profile.holdings, loaned[1].uid)
		assert(not insured and reason == "LoanerItem")
	end,
	["a raid that has begun, ended or changed cannot be offered"] = function()
		local store = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		local _, wrong = ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T2"))
		assert(wrong == "NoRaid", `got {wrong}`)
		assert(Inventory.addFind(lobby.profile.holdings, Inventory.create("SignetRing", "Scavenged")))
		local _, started = ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1"))
		assert(started == "RaidStarted", `got {started}`)
		assert(Profile.settle(lobby.profile, "raid-T1", "DeployFailed"))
		local _, ended = ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1"))
		assert(ended == "NoRaid" and lobby.status == "Open" and store.read(KEY).transfer == nil)
	end,
	["an admitted raid cannot be offered on to another server"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		local again = Helpers.offerOf("T2")
		again.raidId = "raid-T1"
		local ok, reason = ProfileTransfer.offer(store.deps, raid, again)
		assert(not ok and reason == "NotOwned" and raid.status == "Open")
		Helpers.conserved(store, split(uids))
	end,
	["an offer without a usable lifetime is not written"] = function()
		local store = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		local offer = Helpers.offerOf("T1")
		offer.lifetimeSeconds = 0
		assert(not ProfileTransfer.offer(store.deps, lobby, offer))
		assert(store.read(KEY).transfer == nil and lobby.status == "Open")
	end,
	["cancelling restores the equipment exactly once and allows a new deployment"] = function()
		local store, uids = Helpers.offered("T1")
		local lobby = assert(Helpers.cancel(store, "T1"))
		assert(lobby.profile.holdings.raid == nil and store.read(KEY).cancelled == "T1")
		Helpers.conserved(store, uids, {})
		assert(ProfileSession.save(store.deps, lobby) and store.read(KEY).cancelled == "T1", "a save dropped the evidence")
		assert(#lobby.profile.holdings.loadout == 2, "the packed loadout was forgotten")
		assert(Inventory.beginRaid(lobby.profile.holdings, "raid-T2"))
		assert(ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T2")))
		Helpers.conserved(store, split(uids))
	end,
	["a cancelled transfer id cannot be offered again"] = function()
		local store = Helpers.offered("T1")
		local lobby = assert(Helpers.cancel(store, "T1"))
		assert(Inventory.beginRaid(lobby.profile.holdings, "another"))
		local offer = Helpers.offerOf("T1")
		offer.raidId = "another"
		assert(not ProfileTransfer.offer(store.deps, lobby, offer))
		assert(store.read(KEY).transfer == nil)
	end,
	["loading on another yacht takes back an unclaimed transfer without waiting"] = function()
		local store, uids = Helpers.offered("T1")
		assert(store.open(KEY))
		Helpers.conserved(store, uids, {})
		local raid, reason = Helpers.accept(store, "T1")
		assert(raid == nil and reason == "Locked")
	end,
	["an expired transfer cannot be accepted, only taken back"] = function()
		local store, uids = Helpers.offered("T1")
		store.state.clock += Helpers.LIFETIME
		local raid, reason = Helpers.accept(store, "T1")
		assert(raid == nil and reason == "Expired")
		Helpers.conserved(store, split(uids))
		assert(Helpers.cancel(store, "T1"))
		Helpers.conserved(store, uids, {})
	end,
	["nothing can be insured before entry is confirmed, and the refusal is not saved"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		local ok, reason = Inventory.insure(raid.profile.holdings, uids[1], function()
			return (ProfileSession.save(store.deps, raid))
		end)
		assert(not ok and reason == "NotSaved" and raid.status == "Open")
		assert(store.read(KEY).data.raid.insured == nil)
		assert(ProfileTransfer.enter(store.deps, raid))
		Helpers.insuredFind(store, raid)
	end,
	["entry is refused without an acceptance or after settlement"] = function()
		local store, uids = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		local ok, reason = ProfileTransfer.enter(store.deps, lobby)
		assert(not ok and reason == "StaleOperation")
		local second, _, raid = Helpers.accepted("T1")
		assert(Profile.settle(raid.profile, "raid-T1", "DeployFailed"))
		assert(not ProfileTransfer.enter(second.deps, raid))
		assert(ProfileSession.save(store.deps, lobby))
		Helpers.conserved(store, split(uids))
	end,
	["entry is refused when the saved admission belongs to another server"] = function()
		local store, _, raid = Helpers.accepted("T1")
		local record = store.read(KEY)
		record.admission.jobId = "restarted"
		store.write(KEY, record)
		local ok, reason = ProfileTransfer.enter(store.deps, raid)
		assert(not ok and reason == "StaleOperation" and store.read(KEY).admission.entered == false)
	end,
	["recovering a failed deployment never keeps a find, unlike a shutdown"] = function()
		for outcome, kept in { DeployFailed = 0, Shutdown = 1 } :: { [any]: number } do
			local profile = Profile.new()
			assert(Inventory.beginRaid(profile.holdings, "raid"))
			local find = Inventory.create("GoldWatch", "Scavenged")
			assert(Inventory.addFind(profile.holdings, find) and Inventory.insure(profile.holdings, find.uid))
			Profile.recover(profile, outcome)
			assert(#profile.holdings.stash == kept, `{outcome} kept {#profile.holdings.stash}`)
		end
	end,
	["a spawn that fails after acceptance returns the equipment"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		Helpers.settle(store, raid, "raid-T1", "DeployFailed")
		Helpers.conserved(store, uids, {})
	end,
	["a raid settles once after a handoff, with the usual losses"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		assert(ProfileTransfer.enter(store.deps, raid))
		local find = Helpers.insuredFind(store, raid)
		Helpers.settle(store, raid, "raid-T1", "Died")
		assert(Profile.settle(raid.profile, "raid-T1", "Extracted") == nil)
		Helpers.conserved(store, { uids[3], uids[4], find }, {})
		local lobby = store.mustOpen(KEY)
		assert(Profile.settle(lobby.profile, "raid-T1", "Extracted") == nil)
		local again, reason = Inventory.beginRaid(lobby.profile.holdings, "raid-T1")
		assert(not again and reason == "AlreadySettled")
	end,
	["a crash before entry is a failed deployment, after it a shutdown"] = function()
		local store, uids = Helpers.accepted("T1")
		assert(store.open(KEY) == nil, "the raid server's lock was ignored")
		store.state.clock += EXPIRY
		store.mustOpen(KEY)
		Helpers.conserved(store, uids, {})
		local second, others, raid = Helpers.accepted("T1")
		assert(ProfileTransfer.enter(second.deps, raid))
		local find = Helpers.insuredFind(second, raid)
		assert(Inventory.addFind(raid.profile.holdings, Inventory.create("PumpValve", "Scavenged")))
		second.state.clock += EXPIRY
		second.mustOpen(KEY)
		table.insert(others, find)
		Helpers.conserved(second, others, {})
		assert(second.read(KEY).admission == nil)
	end,
	["a multi-client Studio player, whose id is negative, can load"] = function()
		local store = FakeStore.new()
		assert((ProfileSession.open(store.deps, KEY, "studio", -1)))
	end,
}
