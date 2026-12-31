--!strict
-- Matchmaker.spec.luau: searches that go well, who may search, and definite refusals.
-- With 0.09s each way a write takes 0.27s, about what Studio measured.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.MatchHelpers)
local MatchLive = require(script.Parent.MatchLive)
local MatchPolicy = require(Services.MatchPolicy)

local ONE_WAY = 0.09
local PLACE, POOL = Helpers.PLACE, BoardHelpers.POOL

local function played(fake: FakeMemory.Fake, ...: string): { any }
	local list = {}
	for _, raidId in { ... } do
		table.insert(list, { raidId = raidId, expiresAt = fake.now() + 100 })
	end
	return list
end

local cases = {}

function cases.aFirstSoloSearchEndsAsSoonAsTheBoardAnswers()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	local view = lobby.begin(1)
	assert(view.phase == "Searching")
	fake.time.advance(0.3)
	assert(lobby.phases(1) == "Searching>Reserved", lobby.phases(1))
	assert(lobby.matchmaker.metrics.elapsedMax < 0.3 and fake.state.commits == 1)
	local reservation = assert(lobby.matchmaker.take(1, view.id))
	assert(Helpers.seats(fake)[1] == reservation.raidId and reservation.arriveBy == reservation.issuedAt + 45)
	local again, reason = lobby.matchmaker.take(1, view.id)
	assert(not again and reason == "NotReserved", "the same seats were handed over twice")
end

function cases.aSuitableRaidIsJoinedAndAnUnsuitableOneIsNot()
	local fake = Helpers.world(ONE_WAY)
	local first, second = Helpers.lobby(fake), Helpers.lobby(fake)
	first.begin(1)
	fake.time.advance(1)
	second.begin(2)
	fake.time.advance(1)
	local seats = Helpers.seats(fake)
	assert(seats[1] == seats[2] and #fake.read(POOL).raids == 1)
	second.histories[3] = played(fake, seats[1])
	second.begin(3)
	fake.time.advance(1)
	assert(Helpers.seats(fake)[3] ~= seats[1] and #fake.read(POOL).raids == 2)
end

function cases.everyRecentRaidOfEveryMemberIsAvoided()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	lobby.begin(1)
	local a = Helpers.seats(fake)[1]
	lobby.histories[2] = played(fake, a)
	lobby.begin(2)
	local b = Helpers.seats(fake)[2]
	lobby.histories[3], lobby.histories[4], lobby.histories[5] = played(fake, a), played(fake, b), {}
	lobby.begin(5, 4, 3)
	local seats = Helpers.seats(fake)
	assert(seats[3] ~= a and seats[3] ~= b and seats[3] == seats[4] and seats[4] == seats[5])
	lobby.histories[6] = played(fake, a, b, seats[3])
	lobby.begin(6)
	assert(#fake.read(POOL).raids == 4)
end

function cases.repeatedDeployRequestsShareOneSearch()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	for _ = 1, 9 do
		assert(lobby.begin(1).id == id)
		fake.time.advance(0.05)
	end
	assert(#lobby.asks == 1 and fake.state.commits == 1)
	local counts = lobby.matchmaker.metrics.counts
	assert(counts.asked == 10 and counts.requests == 1 and counts.duplicates == 9)
	assert(lobby.matchmaker.take(1, id))
	lobby.refused("Busy", 1)
end

function cases.aPlayerIsInOnePartyAtATime()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	lobby.begin(1, 2)
	lobby.refused("Busy", 2, 3)
	lobby.refused("Busy", 1)
	assert(lobby.begin(2, 1).phase == "Searching", "the order of the party matters")
	assert(not lobby.matchmaker.view(3), "a refused party left something behind")
	fake.time.advance(1)
	lobby.begin(3)
	fake.time.advance(1)
	assert(#lobby.asks == 2)
end

function cases.overlappingPartiesOnTwoServersCannotBothBeSeated()
	local fake = Helpers.world(ONE_WAY)
	local first, second = Helpers.lobby(fake), Helpers.lobby(fake)
	first.begin(1, 2)
	second.begin(2, 3)
	fake.time.advance(10)
	local winner, loser = first, second
	if first.last(2).phase ~= "Reserved" then
		winner, loser = second, first
	end
	assert(winner.last(2).phase == "Reserved")
	assert(loser.last(2).phase == "Failed" and loser.last(2).reason == "HeldElsewhere")
	Helpers.idle(loser)
	assert(#fake.read(POOL).raids[1].tickets == 1)
end

function cases.aPartyIsNeverSplit()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	for userId = 1, 11 do
		lobby.begin(userId)
	end
	assert(#fake.read(POOL).raids == 1)
	lobby.begin(21, 22, 23)
	local seats = Helpers.seats(fake)
	assert(seats[21] == seats[22] and seats[22] == seats[23] and seats[21] ~= seats[1])
	assert(#assert(lobby.matchmaker.take(22, lobby.last(22).id)).users == 3)
end

function cases.oneIneligibleMemberStopsTheParty()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	lobby.histories[2] = false
	assert(lobby.begin(1, 2).phase == "Failed" and lobby.last(1).reason == "HistoryUnavailable")
	assert(fake.state.requests == 0)
	local many = {}
	for number = 1, 16 do
		table.insert(many, BoardHelpers.id("0dd", number))
	end
	lobby.histories[2] = played(fake, table.unpack(many))
	lobby.begin(1, 2)
	assert(lobby.last(1).reason == "TooManyRecentRaids")
	Helpers.idle(lobby)
	Helpers.noSeats(fake)
end

function cases.onlySoundRequestsStart()
	local fake = Helpers.world()
	local matchmaker = Helpers.lobby(fake).matchmaker
	for _, users in { {}, { 1, 1 }, { 1, 2, 3, 4 }, { 0 }, { 1.5 }, { "1" } } :: { any } do
		local _, reason = matchmaker.begin(PLACE, users)
		assert(reason == "BadRequest")
	end
	local _, reason = matchmaker.begin("Elsewhere", { 1 })
	assert(reason == "BadRequest" and fake.state.requests == 0)
end

function cases.separatePoolsNeverMeet()
	local fake = Helpers.world()
	local open, other = Helpers.lobby(fake), Helpers.lobby(fake, { store = fake.server(0, "Other") })
	open.begin(1)
	other.begin(2)
	assert(Helpers.seats(fake)[1] and not Helpers.seats(fake)[2])
	assert(#fake.read("SunBleachedResort:1:Other").raids == 1)
end

function cases.aFullBoardIsReportedWithinTheSearchAndHoldsNothing()
	local fake = Helpers.world(ONE_WAY)
	Helpers.fill(fake)
	local commits = fake.state.commits
	local lobby = Helpers.lobby(fake)
	lobby.begin(1)
	fake.time.advance(MatchPolicy.SEARCH_SECONDS)
	local view = lobby.last(1)
	assert(view.phase == "Failed" and view.reason == "Full" and (view.retryAfter or 0) > 0, `{view.phase} {view.reason} {view.retryAfter}`)
	assert(#lobby.asks == 2 and lobby.asks[1].ask.ticket ~= lobby.asks[2].ask.ticket, "a refused ticket was used again")
	assert(lobby.asks[1].ask.newRaidId ~= lobby.asks[2].ask.newRaidId and fake.state.commits == commits)
	lobby.refused("Full", 1)
	lobby.begin(2)
	fake.time.advance(0.3)
	local requests = fake.state.requests
	local seconds = assert(lobby.refused("Full", 3), "two parties were refused and a third tried at once")
	assert(fake.state.requests == requests)
	fake.time.advance(46)
	assert(seconds < 46 and lobby.begin(3))
	fake.time.advance(1)
	assert(lobby.last(3).phase == "Reserved")
end

function cases.onePartysFailureDoesNotHoldUpTheOthers()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	fake.fail("refuse", "refuse", "refuse")
	lobby.begin(1, 2)
	fake.time.advance(1.6)
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "Unavailable", lobby.phases(1))
	assert(assert(lobby.last(1).retryAfter) <= 2)
	lobby.refused("Unavailable", 2)
	assert(lobby.begin(3).phase == "Reserved", "an unrelated player had to wait although the service works")
	assert(lobby.begin(1, 2).phase == "Reserved", "a success did not end the pause")
end

function cases.anOutageIsReportedAndSlowsNewSearchesDown()
	local fake = Helpers.world(ONE_WAY)
	fake.state.fault = function(): FakeMemory.Fault?
		return "refuse"
	end
	local lobby = Helpers.lobby(fake)
	for userId = 1, 60 do
		lobby.matchmaker.begin(PLACE, { userId })
		fake.time.advance(1)
	end
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "Unavailable")
	assert(#lobby.asks <= 15, `{#lobby.asks} tickets in a minute without a service`)
	assert(not lobby.matchmaker.releases.counts.releases, "seats that never existed were given back")
	fake.time.advance(20)
	Helpers.idle(lobby)
	fake.state.fault = function(): FakeMemory.Fault?
		return nil
	end
	lobby.begin(1)
	fake.time.advance(1)
	assert(lobby.last(1).phase == "Reserved")
	lobby.begin(2)
end

function cases.aDamagedBoardIsLeftAlone()
	local fake = Helpers.world()
	fake.write(POOL, { pool = POOL, raids = "?" })
	local lobby = Helpers.lobby(fake)
	lobby.begin(1)
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "Unavailable")
	assert(fake.read(POOL).raids == "?" and fake.state.commits == 0)
end

function cases.seatsNobodyTakesExpireAndFreeThePlayer()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	fake.time.advance(31)
	local reservation, reason = lobby.matchmaker.take(1, id)
	assert(not reservation and reason == "TooLate", "too little time was left to travel")
	Helpers.noSeats(fake)
	lobby.begin(1)
	fake.time.advance(45)
	assert(lobby.last(1).phase == "Expired" and lobby.matchmaker.releases.counts.releases == 1)
	Helpers.idle(lobby)
	lobby.begin(1)
	assert(lobby.last(1).phase == "Reserved")
end

function cases.aProfileLostAfterTheSearchStopsTheDeployment()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1, 2).id
	lobby.histories[2] = false
	local reservation, reason = lobby.matchmaker.take(1, id)
	assert(not reservation and reason == "HistoryUnavailable")
	Helpers.noSeats(fake)
	Helpers.idle(lobby)
end

-- MatchLive runs by hand on the real service. This keeps it working.
function cases.liveCheckPassesOnTheSimulation()
	local fake = Helpers.world(ONE_WAY)
	local lines: { string } = fake.settle(
		fake.start(function()
			return MatchLive.check(fake.deps())
		end),
		60
	)
	local passed = 0
	for _, line in lines do
		assert(not string.find(line, "FAIL", 1, true), line)
		passed += if string.find(line, "PASS", 1, true) then 1 else 0
	end
	assert(passed == 4)
end

return cases
