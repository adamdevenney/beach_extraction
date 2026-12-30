--!strict
-- TransferHelpers.luau: a player with known items, and the servers that pass their profile around.
-- `conserved` compares item identities, so a lost, duplicated or invented item cannot hide behind a matching count.

local Services = game:GetService("ServerScriptService").Server.Services
local Inventory = require(Services.Inventory)
local Profile = require(Services.Profile)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local TransferRules = require(Services.TransferRules)
local FakeStore = require(script.Parent.FakeStore)

type Session = ProfileSession.Session

local TransferHelpers = {}

TransferHelpers.KEY = "Test"
TransferHelpers.LIFETIME = 45

-- Ends with a closed profile: a knife and a bandage packed, a watch and a ring in the stash.
function TransferHelpers.newPlayer(): (FakeStore.Store, { string })
	local store = FakeStore.new()
	local session = store.mustOpen(TransferHelpers.KEY)
	local uids = {}
	for _, itemId in { "BasicKnife", "Bandage", "GoldWatch", "SignetRing" } do
		local item = Inventory.create(itemId, "Personal")
		table.insert(session.profile.holdings.stash, item)
		table.insert(uids, item.uid)
	end
	assert(Inventory.selectLoadout(session.profile.holdings, { uids[1], uids[2] }))
	assert(ProfileSession.save(store.deps, session, true))
	return store, uids
end

function TransferHelpers.offerOf(id: string): ProfileTransfer.Offer
	return { id = id, raidId = `raid-{id}`, placeId = 500, cycleId = "cycle", lifetimeSeconds = TransferHelpers.LIFETIME }
end

-- A lobby that has begun raid-<id> in memory only.
function TransferHelpers.deploying(store: FakeStore.Store, id: string): Session
	local session = store.mustOpen(TransferHelpers.KEY)
	assert(Inventory.beginRaid(session.profile.holdings, `raid-{id}`))
	return session
end

function TransferHelpers.offered(id: string): (FakeStore.Store, { string }, Session)
	local store, uids = TransferHelpers.newPlayer()
	local lobby = TransferHelpers.deploying(store, id)
	assert(ProfileTransfer.offer(store.deps, lobby, TransferHelpers.offerOf(id)))
	store.state.clock += 1
	return store, uids, lobby
end

function TransferHelpers.accept(store: FakeStore.Store, id: string, sessionId: string?): (Session?, string?)
	local claimant: TransferRules.RaidClaimant = {
		role = "Raid",
		userId = FakeStore.USER_ID,
		sessionId = sessionId or `server-{id}`,
		placeId = 500,
		cycleId = "cycle",
		jobId = "job",
		cycleOwner = "job",
		transferId = id,
		raidId = `raid-{id}`,
	}
	local session, reason = ProfileTransfer.accept(store.deps, TransferHelpers.KEY, claimant)
	return session, reason
end

function TransferHelpers.accepted(id: string): (FakeStore.Store, { string }, Session)
	local store, uids = TransferHelpers.offered(id)
	return store, uids, assert(TransferHelpers.accept(store, id))
end

function TransferHelpers.cancel(store: FakeStore.Store, id: string): (Session?, string?)
	local session, reason = ProfileTransfer.cancel(store.deps, TransferHelpers.KEY, `cancel-{id}`, FakeStore.USER_ID, id)
	return session, reason
end

-- Adds a find the way looting does and insures it with a confirmed save.
function TransferHelpers.insuredFind(store: FakeStore.Store, session: Session): string
	local find = Inventory.create("SatellitePhone", "Scavenged")
	assert(Inventory.addFind(session.profile.holdings, find))
	assert(Inventory.insure(session.profile.holdings, find.uid, function()
		return (ProfileSession.save(store.deps, session))
	end))
	return find.uid
end

function TransferHelpers.settle(store: FakeStore.Store, session: Session, raidId: string, outcome: any)
	assert(Profile.settle(session.profile, raidId, outcome))
	assert(ProfileSession.save(store.deps, session, true))
end

local function matches(items: { any }, uids: { string }): boolean
	local seen: { [string]: boolean } = {}
	for _, item in items do
		if seen[item.uid] or not table.find(uids, item.uid) then
			return false
		end
		seen[item.uid] = true
	end
	return #items == #uids
end

-- The saved record is sound, and holds exactly these items in the stash and these reserved for a raid.
function TransferHelpers.conserved(store: FakeStore.Store, stash: { string }, reserved: { string })
	local record = store.read(TransferHelpers.KEY)
	assert(TransferRules.problem(record) == nil, `the record is {TransferRules.problem(record)}`)
	assert(matches(record.data.stash, stash), "the stash holds the wrong items")
	local raid = record.data.raid
	assert(matches(if raid then raid.committed else {}, reserved), "the wrong equipment is reserved")
end

return TransferHelpers
