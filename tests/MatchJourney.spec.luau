--!strict
-- MatchJourney.spec.luau: one player from yacht to raid and back, again and again, with the real matchmaker, board, profile
-- handoff and history. Failures strike at every step. Items must always add up, and no raid may be entered twice.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)
local FakeStore = require(script.Parent.FakeStore)
local Inventory = require(Services.Inventory)
local MatchHelpers = require(script.Parent.MatchHelpers)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local RaidHistory = require(Services.RaidHistory)
local Transfer = require(script.Parent.TransferHelpers)

local USER, KEY = FakeStore.USER_ID, Transfer.KEY
local JOURNEYS = 25
local ENDS = { "extracted", "died", "teleport", "spawn", "crashBefore", "crashAfter", "unconfirmed", "cancelled" }

type World = {
	fake: FakeMemory.Fake,
	random: Random,
	uids: { string },
	entered: { [string]: number },
	counts: { [string]: number },
	next: number,
}

local function newWorld(seed: number): World
	local fake = MatchHelpers.world(0.09)
	local store = fake.time
	local session = store.mustOpen(KEY)
	local uids = {}
	for _, itemId in { "BasicKnife", "Bandage", "GoldWatch" } do
		local item = Inventory.create(itemId, "Personal")
		table.insert(session.profile.holdings.stash, item)
		table.insert(uids, item.uid)
	end
	assert(Inventory.selectLoadout(session.profile.holdings, { uids[1], uids[2] }))
	assert(ProfileSession.save(store.deps, session, true))
	return { fake = fake, random = Random.new(seed), uids = uids, entered = {}, counts = {}, next = 0 }
end

local function count(world: World, name: string)
	world.counts[name] = (world.counts[name] or 0) + 1
end

-- The raid server: reports, accepts the profile and lets the player in. `ending` decides where it goes wrong.
local function play(world: World, reservation: any, raidId: string, ending: string, packed: { string })
	local fake, store = world.fake, world.fake.time
	local session = assert((ProfileTransfer.accept(store.deps, KEY, {
		role = "Raid",
		userId = USER,
		sessionId = `server-{raidId}`,
		placeId = 500,
		cycleId = reservation.raidId,
		jobId = "job",
		cycleOwner = "job",
		transferId = reservation.ticket,
		raidId = raidId,
	})))
	if ending == "spawn" then
		Transfer.settle(store, session, raidId, "DeployFailed")
		return
	elseif ending == "crashBefore" then
		store.advance(ProfileSession.LOCK_EXPIRY_SECONDS)
		return
	elseif ending == "unconfirmed" then
		store.fail(6, "refuse")
		assert(not ProfileTransfer.enter(store.deps, session, fake.now()))
		Transfer.settle(store, session, raidId, "DeployFailed")
		return
	end
	local raid = BoardHelpers.raid({ value = fake.read(BoardHelpers.POOL), name = "" }, reservation.raidId)
	local startedAt = raid.startedAt or fake.now()
	if world.random:NextNumber() < 0.3 then
		store.fail(1, "ambiguous")
	end
	assert(ProfileTransfer.enter(store.deps, session, startedAt))
	assert(not world.entered[reservation.raidId], "the same raid was entered twice")
	world.entered[reservation.raidId] = startedAt
	local result: any = fake.settle(
		fake.start(function()
			local report = FakeMemory.report(reservation.raidId, raid.revision + 1, fake.now(), {
				startedAt = startedAt,
				mix = { 1, 0, 0 },
				settled = { { ticket = reservation.ticket, userId = USER } },
			})
			return fake.server().report(report)
		end),
		1
	)
	assert(result.outcome.kind == "Reported", result.outcome.reason)
	store.advance(world.random:NextNumber(1, 20))
	if ending == "crashAfter" then
		assert(ProfileSession.unlock(store.deps, KEY, session.id)) -- a lock left alone would outlast the history
		return
	elseif ending == "extracted" then
		table.insert(world.uids, Transfer.insuredFind(store, session))
	else
		for _, uid in packed do
			table.remove(world.uids, assert(table.find(world.uids, uid)))
		end
	end
	Transfer.settle(store, session, raidId, if ending == "died" then "Died" else "Extracted")
end

local function journey(world: World)
	local fake, store = world.fake, world.fake.time
	local ending = ENDS[world.random:NextInteger(1, #ENDS)]
	count(world, ending)
	world.next += 1
	local lobby = MatchHelpers.lobby(fake) -- another yacht every time
	local session = store.mustOpen(KEY)
	Transfer.conserved(store, world.uids, {})
	local spare = Inventory.create("Bandage", "Personal") -- so that there is always something to lose
	table.insert(session.profile.holdings.stash, spare)
	table.insert(world.uids, spare.uid)
	local played = assert(RaidHistory.known(session.history, store.now()))
	for raidId, startedAt in world.entered do
		local listed = false
		for _, entry in played do
			listed = listed or entry.raidId == raidId
		end
		assert(listed == (store.now() < startedAt + 105), "the history is wrong")
	end
	lobby.histories[USER] = played
	local id = lobby.begin(USER).id
	store.advance(world.random:NextNumber(0, 1))
	if ending == "cancelled" then
		assert(lobby.matchmaker.cancel(USER, id))
		store.advance(5)
		assert(ProfileSession.save(store.deps, session, true))
		return
	end
	store.advance(2)
	local reservation = assert(lobby.matchmaker.take(USER, id), lobby.phases(USER))
	assert(not world.entered[reservation.raidId], "seats in a raid that was already played")
	local holdings = session.profile.holdings
	local packed = {}
	for _, item in holdings.stash do
		if item.itemId == "BasicKnife" or item.itemId == "Bandage" then
			table.insert(packed, item.uid)
		end
	end
	assert(Inventory.selectLoadout(holdings, packed))
	local raidId = BoardHelpers.id("0a1d", world.next)
	assert(Inventory.beginRaid(holdings, raidId))
	assert(ProfileTransfer.offer(store.deps, session, {
		id = reservation.ticket,
		raidId = raidId,
		placeId = 500,
		cycleId = reservation.raidId,
		lifetimeSeconds = reservation.arriveBy - fake.now(),
	}))
	if ending == "teleport" then
		assert(lobby.matchmaker.failed(id, { USER }))
		store.advance(2)
		local back = assert((ProfileTransfer.cancel(store.deps, KEY, `back-{raidId}`, USER, reservation.ticket)))
		assert(ProfileSession.save(store.deps, back, true))
		return
	end
	lobby.matchmaker.leave(USER)
	store.advance(world.random:NextNumber(3, 15))
	play(world, reservation, raidId, ending, packed)
	-- A seat nobody used would hold up the next search until it ends.
	if ending == "spawn" or ending == "unconfirmed" then
		store.advance(45)
	end
end

local cases = {}

function cases.itemsAndHistoryAddUpWhateverFails()
	local totals: { [string]: number } = {}
	for seed = 1, 8 do
		local world = newWorld(seed)
		for number = 1, JOURNEYS do
			local ok, problem = pcall(journey, world)
			assert(ok, `seed {seed}, journey {number}: {problem}`)
			world.fake.time.advance(world.random:NextNumber(1, 10))
		end
		for name, value in world.counts do
			totals[name] = (totals[name] or 0) + value
		end
		world.fake.time.mustOpen(KEY) -- the last journey may have ended in a crash
		Transfer.conserved(world.fake.time, world.uids, {})
	end
	for _, ending in ENDS do
		assert((totals[ending] or 0) >= 3, `hardly covered: {ending} {totals[ending]}`)
	end
end

function cases.aFailedDeploymentMayGoBackToTheSameRaidAndAnEntryMayNot()
	local fake = MatchHelpers.world()
	local lobby = MatchHelpers.lobby(fake)
	lobby.begin(50)
	local shared = MatchHelpers.seats(fake)[50]
	local view = lobby.begin(USER)
	assert(assert(lobby.matchmaker.take(USER, view.id)).raidId == shared and lobby.matchmaker.failed(view.id, { USER }))
	local again = lobby.begin(USER)
	assert(assert(lobby.matchmaker.take(USER, again.id)).raidId == shared, "a failed teleport counted as a visit")
	lobby.matchmaker.failed(again.id, { USER })
	local other = MatchHelpers.lobby(fake)
	other.histories[USER] = RaidHistory.record({}, shared, fake.now(), fake.now())
	other.begin(USER)
	assert(MatchHelpers.seats(fake)[USER] ~= shared)
	assert(other.last(USER).phase == "Reserved")
end

return cases
