--!strict
-- MatchCancel.spec.luau: giving up at every point of a search, and after the hand-over.
-- "early", "middle" and "answered" hold a call before the board is read, before it is written and after.

local Services = game:GetService("ServerScriptService").Server.Services
local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.MatchHelpers)
local MatchPolicy = require(Services.MatchPolicy)

local ONE_WAY = 0.09

local function outage(fake: FakeMemory.Fake)
	fake.state.fault = function(): FakeMemory.Fault?
		return "refuse"
	end
end

local cases = {}

function cases.leavingBeforeAnyTicketIsInDoubtNeedsNoCall()
	local fake = Helpers.world()
	Helpers.fill(fake)
	local lobby = Helpers.lobby(fake)
	assert(lobby.begin(1).phase == "Searching")
	local requests = fake.state.requests
	lobby.matchmaker.leave(1)
	assert(lobby.phases(1) == "Searching>Cancelled" and lobby.last(1).reason == "MemberLeft")
	fake.time.advance(20)
	assert(fake.state.requests == requests and #lobby.asks == 1, "the search went on without the player")
	Helpers.idle(lobby)
end

function cases.leavingDuringTheCallNeverLeavesASeat()
	for _, moment in { "early", "middle", "answered" } :: { FakeMemory.Fault } do
		local fake = Helpers.world(ONE_WAY)
		local lobby = Helpers.lobby(fake)
		fake.fail(moment)
		lobby.begin(1, 2)
		fake.time.advance(1)
		lobby.matchmaker.leave(2)
		assert(lobby.last(1).phase == "Cancelling")
		lobby.refused("Busy", 1)
		fake.time.advance(1)
		fake.release()
		fake.time.advance(10)
		assert(lobby.phases(1) == "Searching>Cancelling>Cancelled", `{moment}: {lobby.phases(1)}`)
		assert(lobby.matchmaker.metrics.counts["answer.superseded"] == 1)
		Helpers.noSeats(fake)
		Helpers.idle(lobby)
		lobby.begin(1)
		fake.time.advance(1)
		assert(lobby.last(1).phase == "Reserved", "the rest of the party cannot deploy")
	end
end

function cases.cancellingWhileTheAnswerTravelsWins()
	for step = 1, 30 do
		local fake = Helpers.world(ONE_WAY)
		local lobby = Helpers.lobby(fake)
		local id = lobby.begin(1).id
		fake.time.advance(step / 100)
		local reserved = lobby.last(1).phase == "Reserved"
		assert(lobby.matchmaker.cancel(1, id))
		assert(not lobby.matchmaker.take(1, id), "cancelled seats were handed over")
		fake.time.advance(5)
		assert(lobby.last(1).phase == "Cancelled" and lobby.last(1).reason == "Requested")
		assert(reserved == (string.find(lobby.phases(1), "Reserved", 1, true) ~= nil), "a late answer counted")
		Helpers.noSeats(fake)
		Helpers.idle(lobby)
	end
end

function cases.cancellingTwiceDoesItOnce()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	fake.time.advance(1)
	for _ = 1, 2 do
		assert(lobby.matchmaker.cancel(1, id))
	end
	lobby.matchmaker.leave(1)
	fake.time.advance(1)
	local ok, reason = lobby.matchmaker.cancel(1, id)
	assert(not ok and reason == "Stale")
	assert(lobby.matchmaker.releases.counts.releases == 1 and lobby.phases(1) == "Searching>Reserved>Cancelling>Cancelled")
end

function cases.anOldCancellationCannotTouchANewerRequestOrAnotherPlayer()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local old = lobby.begin(1).id
	local other = lobby.begin(2).id
	assert(lobby.matchmaker.cancel(1, old))
	fake.time.advance(MatchPolicy.CANCEL_COOLDOWN_SECONDS)
	local new = lobby.begin(1).id
	assert(not lobby.matchmaker.cancel(1, old) and not lobby.matchmaker.cancel(1, other))
	assert(not lobby.matchmaker.revoked(old) and not lobby.matchmaker.failed(other, { 2 }))
	local seats = Helpers.seats(fake)
	assert(seats[1] and seats[2])
	assert(lobby.matchmaker.take(1, new) and lobby.matchmaker.take(2, other))
end

function cases.cancellingAgainAndAgainIsSlowedDown()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local started = 0
	for _ = 1, 45 do
		local view = lobby.matchmaker.begin(Helpers.PLACE, { 1 })
		if view then
			started += 1
			lobby.matchmaker.cancel(1, view.id)
		end
		fake.time.advance(1)
	end
	assert(started <= 9, `{started} tickets in 45s`)
	lobby.begin(2)
	assert(lobby.last(2).phase == "Reserved", "another player had to wait")
end

function cases.cancellingFromTheNoticeIsSafe()
	for _, phase in { "Searching", "Resolving", "Reserved" } do
		local fake = Helpers.world()
		local lobby = Helpers.lobby(fake)
		lobby.onChanged = function(view)
			if view.phase == phase then
				assert(lobby.matchmaker.cancel(1, view.id))
			end
		end
		fake.fail("lost", "refuse", "refuse")
		lobby.begin(1)
		fake.time.advance(20)
		assert(lobby.last(1).phase == "Cancelled", `{phase}: {lobby.phases(1)}`)
		assert(#lobby.asks == (if phase == "Searching" then 0 elseif phase == "Resolving" then 1 else 2), phase)
		Helpers.noSeats(fake)
		Helpers.idle(lobby)
	end
end

function cases.travellersKeepTheirSeats()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1, 2).id
	assert(lobby.matchmaker.take(1, id))
	assert(not lobby.matchmaker.cancel(1, id), "seats that were handed over were cancelled from the lobby")
	lobby.matchmaker.leave(1)
	lobby.matchmaker.leave(2)
	fake.time.advance(5)
	local seats = Helpers.seats(fake)
	assert(seats[1] and seats[2] and not lobby.matchmaker.releases.counts.releases)
	Helpers.idle(lobby)
end

function cases.onlyTheSeatsOfThoseWhoStayedAreGivenBack()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1, 2, 3).id
	fake.time.advance(1)
	assert(lobby.matchmaker.take(1, id))
	lobby.matchmaker.leave(1)
	for _ = 1, 2 do
		assert(lobby.matchmaker.failed(id, { 2 }))
	end
	lobby.refused("Busy", 2)
	fake.time.advance(1)
	local seats = Helpers.seats(fake)
	assert(seats[1] and not seats[2] and seats[3], "the wrong seat was given back")
	assert(lobby.matchmaker.releases.counts.releases == 1)
	assert(not lobby.matchmaker.failed(id, { 1 }) and not lobby.matchmaker.failed(id, { 2, 3 }))
	lobby.begin(2)
	fake.time.advance(1)
	assert(lobby.last(2).phase == "Reserved")
	assert(lobby.matchmaker.failed(id, { 3 }))
	fake.time.advance(1)
	assert(Helpers.seats(fake)[1] and lobby.last(3).phase == "HandedOff", "a party with a traveller was called cancelled")
	fake.time.advance(60)
	Helpers.idle(lobby)
end

function cases.aTeleportThatFailsForAllEndsTheRequest()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1, 2).id
	fake.time.advance(1)
	assert(lobby.matchmaker.take(1, id) and lobby.matchmaker.failed(id, { 1, 2 }))
	fake.time.advance(1)
	assert(lobby.last(1).phase == "Cancelled" and lobby.last(1).reason == "TeleportFailed")
	Helpers.noSeats(fake)
	Helpers.idle(lobby)
	lobby.begin(1, 2)
end

function cases.revokedSeatsAreNeverDeployed()
	local fake = Helpers.world(ONE_WAY)
	local lobby, raid = Helpers.lobby(fake), fake.server()
	local id = lobby.begin(1).id
	fake.time.advance(1)
	local raidId = Helpers.seats(fake)[1]
	local changes = { startedAt = fake.now(), mix = { 12, 0, 0 } }
	local result: any = fake.settle(
		fake.start(function()
			return raid.report(FakeMemory.report(raidId, 1, fake.now(), changes))
		end),
		1
	)
	assert(#result.outcome.revoked == 1 and lobby.matchmaker.revoked(id))
	assert(not lobby.matchmaker.take(1, id))
	fake.time.advance(1)
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "Revoked")
	lobby.begin(1)
	fake.time.advance(1)
	assert(lobby.last(1).phase == "Reserved" and Helpers.seats(fake)[1] ~= raidId)
end

function cases.anOutageEndsWithTheSeatsAtTheLatest()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	fake.time.advance(1)
	outage(fake)
	assert(lobby.matchmaker.cancel(1, id))
	fake.time.advance(40)
	assert(lobby.last(1).phase == "Cancelling", "the doubt was dropped too early")
	lobby.refused("Busy", 1)
	fake.time.advance(MatchPolicy.RELEASE_SECONDS - 40)
	assert(lobby.last(1).phase == "Cancelled")
	local counts = lobby.matchmaker.releases.counts
	assert(counts["ending.Expired"] == 1 and counts.tries <= 10, `{counts.tries} tries`)
	Helpers.noSeats(fake)
	Helpers.idle(lobby)
end

function cases.aRefusedCancellationIsNotTakenForAnAnswer()
	local fake = Helpers.world()
	local unknown = { kind = "Unknown", cause = "TimedOut" }
	local store = Helpers.scripted({ unknown }, { Helpers.refusal("BoardFull"), Helpers.refusal("NoTicket"), unknown })
	local lobby = Helpers.lobby(fake, { store = store })
	local id = lobby.begin(1).id
	assert(lobby.matchmaker.cancel(1, id) and lobby.last(1).phase == "Cancelling")
	fake.time.advance(40)
	assert(#store.cancellations == 4 and lobby.last(1).phase == "Cancelled", `{#store.cancellations} cancellations`)
end

function cases.aReleaseThatEndsLateLeavesANewerRequestAlone()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	assert(lobby.matchmaker.take(1, id))
	outage(fake)
	assert(lobby.matchmaker.failed(id, { 1 }))
	fake.time.advance(45)
	assert(lobby.last(1).phase == "Expired" and lobby.matchmaker.outstanding().releases == 1)
	fake.state.fault = function(): FakeMemory.Fault?
		return nil
	end
	local new = lobby.begin(1).id
	fake.time.advance(10)
	assert(lobby.matchmaker.outstanding().releases == 0)
	assert(assert(lobby.matchmaker.view(1), "the newer request was forgotten").id == new and lobby.matchmaker.take(1, new))
end

return cases
