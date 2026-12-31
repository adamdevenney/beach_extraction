--!strict
-- MatchHistory.spec.luau: the raids a player entered, saved in the write that confirms the entry and carried by every other.
-- The shared raid is "cycle" in all of these. Its entry ends 105s after the raid began.

local Services = game:GetService("ServerScriptService").Server.Services
local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.TransferHelpers)
local MatchHelpers = require(script.Parent.MatchHelpers)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local RaidHistory = require(Services.RaidHistory)

local KEY = Helpers.KEY
local EXPIRY = ProfileSession.LOCK_EXPIRY_SECONDS

local function known(store: FakeStore.Store, session: ProfileSession.Session): { RaidHistory.Played }
	return assert(RaidHistory.known(session.history, store.now()), "the history is not known")
end

local function entered(id: string): (FakeStore.Store, { string }, ProfileSession.Session)
	local store, uids, raid = Helpers.accepted(id)
	assert(ProfileTransfer.enter(store.deps, raid, store.now()))
	return store, uids, raid
end

local cases = {}

function cases.entryIsSavedOnceInTheWriteThatConfirmsIt()
	local store, uids, raid = Helpers.accepted("T1")
	local requests, commits = store.state.requests, store.state.commits
	assert(ProfileTransfer.enter(store.deps, raid, store.now() - 5))
	assert(store.state.requests == requests + 1 and store.state.commits == commits + 1, "entering cost another request")
	local record = store.read(KEY)
	assert(record.admission.entered and #record.played == 1 and record.played[1].raidId == "cycle")
	assert(record.played[1].expiresAt == store.now() + 100 and known(store, raid)[1].raidId == "cycle")
	Helpers.conserved(store, { uids[3], uids[4] }, { uids[1], uids[2] })
end

function cases.repeatedEntryExtendsAndNeverDoubles()
	local store, _, raid = entered("T1")
	local first = store.read(KEY).played[1].expiresAt
	store.state.clock += 8
	assert(ProfileTransfer.enter(store.deps, raid, store.now()))
	local list = store.read(KEY).played
	assert(#list == 1 and list[1].expiresAt == first + 8)
	assert(ProfileTransfer.enter(store.deps, raid, store.now() - 8))
	assert(store.read(KEY).played[1].expiresAt == first + 8, "an older start shortened the entry")
end

function cases.anEntryWithoutAnAnswerIsStillThere()
	local store, _, raid = Helpers.accepted("T1")
	store.fail(1, "ambiguous")
	assert(ProfileTransfer.enter(store.deps, raid, store.now()))
	assert(#store.read(KEY).played == 1 and #known(store, raid) == 1)
	local second, _, unsure = Helpers.accepted("T1")
	second.fail(1, "ambiguous")
	second.fail(4, "refuse")
	assert(not ProfileTransfer.enter(second.deps, unsure, second.now()))
	assert(ProfileSession.save(second.deps, unsure))
	assert(#second.read(KEY).played == 1, "a later save dropped the entry")
end

function cases.nothingBeforeEntryCounts()
	local store = Helpers.offered("T1")
	assert(store.read(KEY).played == nil, "an offer counted")
	local raid = assert(Helpers.accept(store, "T1"))
	assert(store.read(KEY).played == nil, "an acceptance counted")
	Helpers.settle(store, raid, "raid-T1", "DeployFailed")
	assert(store.read(KEY).played == nil and #known(store, store.mustOpen(KEY)) == 0)
	local cancelled = Helpers.offered("T1")
	local lobby = assert(Helpers.cancel(cancelled, "T1"))
	assert(cancelled.read(KEY).played == nil and #known(cancelled, lobby) == 0)
	local refused, _, late = Helpers.accepted("T1")
	refused.fail(6, "refuse")
	assert(not ProfileTransfer.enter(refused.deps, late, refused.now()))
	assert(refused.read(KEY).played == nil and #late.history.entries == 0)
	refused.fail(5, "dropped")
	assert(not ProfileTransfer.enter(refused.deps, late, refused.now()))
	assert(refused.read(KEY).played == nil and #late.history.entries == 0, "an unconfirmed entry was believed")
end

function cases.savesSettlementAndOtherServersKeepIt()
	local store, _, raid = entered("T1")
	Helpers.insuredFind(store, raid)
	Helpers.settle(store, raid, "raid-T1", "Extracted")
	assert(#store.read(KEY).played == 1)
	for _ = 1, 3 do
		local lobby = store.mustOpen(KEY)
		assert(known(store, lobby)[1].raidId == "cycle", "another yacht does not know the raid")
		assert(ProfileSession.save(store.deps, lobby))
		assert(ProfileSession.save(store.deps, lobby, true))
	end
	store.state.clock += 105
	assert(#known(store, store.mustOpen(KEY)) == 0, "the raid was remembered for too long")
end

function cases.recoveryKeepsAnEntryAndInventsNone()
	local store, _, raid = entered("T1")
	store.state.clock += 60
	assert(ProfileSession.save(store.deps, raid)) -- the lock would otherwise outlive the entry
	assert(ProfileSession.unlock(store.deps, KEY, raid.id))
	local lobby = store.mustOpen(KEY)
	assert(lobby.profile.holdings.raid == nil and #known(store, lobby) == 1 and #store.read(KEY).played == 1)
	local crashed = Helpers.accepted("T1")
	crashed.state.clock += EXPIRY
	assert(#known(crashed, crashed.mustOpen(KEY)) == 0 and crashed.read(KEY).played == nil)
end

function cases.aLaterDeploymentCarriesAndPrunesIt()
	local store, _, raid = entered("T1")
	local startedAt = store.now()
	Helpers.settle(store, raid, "raid-T1", "Extracted")
	for number, shared in { "second", "third" } do
		store.state.clock = startedAt + number * 60
		local id = `N{number}`
		local lobby = Helpers.deploying(store, id)
		local offer = Helpers.offerOf(id)
		offer.cycleId = shared
		assert(ProfileTransfer.offer(store.deps, lobby, offer))
		local nextRaid = assert((ProfileTransfer.accept(store.deps, KEY, {
			role = "Raid",
			userId = FakeStore.USER_ID,
			sessionId = `server-{id}`,
			placeId = 500,
			cycleId = shared,
			jobId = "job",
			cycleOwner = "job",
			transferId = id,
			raidId = `raid-{id}`,
		})))
		assert(ProfileTransfer.enter(store.deps, nextRaid, store.now()))
		Helpers.settle(store, nextRaid, `raid-{id}`, "Died")
	end
	local names = {}
	for _, entry in store.read(KEY).played do
		table.insert(names, entry.raidId)
	end
	assert(table.concat(names, ",") == "second,third", table.concat(names, ","))
end

function cases.aFullHistoryRefusesEntryInsteadOfForgetting()
	local store, uids, raid = Helpers.accepted("T1")
	local record = store.read(KEY)
	record.played = {}
	for number = 1, 16 do
		table.insert(record.played, { raidId = `old-{number}`, expiresAt = store.now() + 50 })
	end
	store.write(KEY, record)
	local ok, reason = ProfileTransfer.enter(store.deps, raid, store.now())
	assert(not ok and reason == "TooManyRecentRaids" and raid.status == "Open")
	assert(#store.read(KEY).played == 16 and not store.read(KEY).admission.entered)
	Helpers.settle(store, raid, "raid-T1", "DeployFailed")
	Helpers.conserved(store, uids, {})
end

function cases.oldProfilesLoadWithoutOne()
	local store = Helpers.newPlayer()
	local before = store.read(KEY)
	assert(before.played == nil and before.data.version == 1)
	local lobby = store.mustOpen(KEY)
	assert(#known(store, lobby) == 0)
	assert(ProfileSession.save(store.deps, lobby) and store.read(KEY).played == nil)
end

function cases.anUnreadableHistoryBlocksMatchingForAWhileButNotTheProfile()
	local function entry(raidId: any, expiresAt: any): any
		return { raidId = raidId, expiresAt = expiresAt }
	end
	local long = {}
	for number = 1, 17 do
		table.insert(long, entry(`r{number}`, 1010))
	end
	local damaged: { any } =
		{ "x", 5, { a = 1 }, { "x" }, { entry(5, 5) }, { entry("a b", 5) }, { entry("r", "5") }, { entry("r", -1) }, long }
	for number, value in damaged do
		local store, uids = Helpers.newPlayer()
		local record = store.read(KEY)
		record.played = value
		store.write(KEY, record)
		local lobby = store.mustOpen(KEY)
		assert(#lobby.profile.holdings.stash == #uids, "a damaged history cost the player their profile")
		assert(RaidHistory.known(lobby.history, store.now()) == nil, `value {number} was taken for a history`)
		assert(ProfileSession.save(store.deps, lobby))
		store.state.clock += 105
		assert(#known(store, lobby) == 0, "matching stayed blocked")
	end
	local future = RaidHistory.read({ entry("r", 9e9) }, 1000)
	assert(#assert(RaidHistory.known(future, 1104)) == 1 and #assert(RaidHistory.known(future, 1105)) == 0)
end

function cases.entryReplacesAnUnreadableHistory()
	local store, _, raid = Helpers.accepted("T1")
	local record = store.read(KEY)
	record.played = "damaged"
	store.write(KEY, record)
	assert(ProfileTransfer.enter(store.deps, raid, store.now()))
	assert(#store.read(KEY).played == 1 and store.read(KEY).played[1].raidId == "cycle")
end

function cases.theProfileServiceOffersItOnlyWhileItOwnsTheProfile()
	local store, _, raid = entered("T1")
	Helpers.settle(store, raid, "raid-T1", "Extracted")
	local server = FakeServer.new(store)
	local profiles = server.profiles :: any
	assert(profiles.played(FakeServer.player("nobody")) == nil)
	local player = server.join(KEY)
	store.advance(1)
	assert(#profiles.played(player) == 1 and profiles.played(player)[1].raidId == "cycle")
	profiles.get(player).holdings.sealed = true
	assert(profiles.played(player) == nil, "a profile on its way elsewhere was still used")
end

function cases.combinedRaidsStillLeaveTheRecordAsItWas()
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	server.startRaid(KEY)
	store.advance(60)
	local record = store.read(KEY)
	assert(record.data.raid and record.played == nil and record.admission == nil and record.transfer == nil)
end

-- The entry ends long before the raid does. By then the raid must have stopped being offered, and never come back.
function cases.aRunningRaidIsNeverOfferedAfterItsEntryHasEnded()
	local fake = MatchHelpers.world()
	local lobby, raid = MatchHelpers.lobby(fake), fake.server()
	assert(lobby.matchmaker.take(1, lobby.begin(1).id))
	lobby.matchmaker.leave(1)
	local raidId, startedAt = MatchHelpers.seats(fake)[1], fake.now()
	lobby.histories[1] = RaidHistory.record({}, raidId, startedAt, startedAt)
	local settled = { { ticket = lobby.asks[1].ask.ticket, userId = 1 } }
	local wasListedAfter = false
	for second = 0, 479 do
		if second % 15 == 0 then
			local changes = { startedAt = startedAt, mix = { 1, 0, 0 }, settled = settled }
			raid.report(FakeMemory.report(raidId, second // 15 + 1, fake.now(), changes))
		end
		if second == 74 then
			lobby.begin(2)
			assert(MatchHelpers.seats(fake)[2] == raidId, "the raid was not offered until the end")
		elseif second >= 105 then
			assert(#RaidHistory.live(lobby.histories[1], fake.now()) == 0)
			wasListedAfter = wasListedAfter or MatchHelpers.seats(fake)[2] == raidId
			if not lobby.matchmaker.view(1) then
				lobby.begin(1)
				assert(assert(MatchHelpers.seats(fake)[1]) ~= raidId, `sent back after {second}s`)
			end
		end
		fake.time.advance(1)
	end
	assert(wasListedAfter, "the raid was gone from the board before the entry ended, so this proved nothing")
end

return cases
