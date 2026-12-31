--!strict
-- MatchUncertain.spec.luau: slow, lost and contradictory answers. A ticket in doubt is repeated unchanged or given back.
-- A call that starts "lost" or "dropped" and is then refused twice ends as Unknown after 1.5s, written or not.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.MatchHelpers)
local MatchCooldown = require(Services.MatchCooldown)
local MatchPolicy = require(Services.MatchPolicy)
local MatchRequest = require(Services.MatchRequest)

local UNKNOWN = { kind = "Unknown", cause = "TimedOut" }
local UNAVAILABLE = { kind = "Unavailable", cause = "Throttled" }
local SEATED = {
	kind = "Answered",
	recovered = false,
	outcome = { kind = "Reserved", raidId = "raid", created = true, repeated = false, users = { 1 }, arriveBy = 1798675245, live = true },
}

local cases = {}

function cases.aLateAnswerWithinTheLimitStillCounts()
	local fake = Helpers.world(1.2)
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	fake.time.advance(MatchPolicy.SEARCH_SECONDS)
	assert(lobby.last(1).phase == "Searching", "slowness was taken for failure")
	fake.time.advance(1)
	assert(lobby.last(1).phase == "Reserved" and #lobby.asks == 1)
	assert(lobby.matchmaker.metrics.counts["reserved.late"] == 1)
	assert(lobby.matchmaker.take(1, id))
end

function cases.aLostAnswerIsFoundAgainWithTheSameTicket()
	for _, first in { "lost", "dropped" } :: { FakeMemory.Fault } do
		local fake = Helpers.world(0.05)
		local lobby = Helpers.lobby(fake)
		fake.fail(first, "refuse", "refuse")
		local id = lobby.begin(1, 2).id
		fake.time.advance(10)
		assert(lobby.phases(1) == "Searching>Resolving>Reserved", `{first}: {lobby.phases(1)}`)
		local a, b = lobby.asks[1], lobby.asks[2]
		assert(#lobby.asks == 2 and b.at - a.at >= MatchPolicy.REPEAT_SECONDS)
		assert(a.ask.ticket == b.ask.ticket and a.ask.issuedAt == b.ask.issuedAt and a.ask.newRaidId == b.ask.newRaidId)
		assert(#b.ask.members == 2 and a.ask.members[1] == b.ask.members[1] and a.ask.members[2] == b.ask.members[2])
		assert(fake.state.commits == 1 and assert(lobby.matchmaker.take(1, id)).issuedAt == a.ask.issuedAt)
		if first == "dropped" then
			assert(not fake.land(), "the first write landed on top of the second")
		end
	end
end

function cases.aFullBoardAfterADoubtProvesNothing()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	fake.fail("dropped", "refuse", "refuse")
	lobby.begin(1)
	fake.time.advance(2)
	assert(lobby.last(1).phase == "Resolving")
	Helpers.fill(fake)
	fake.time.advance(4)
	assert(lobby.last(1).phase == "Resolving" and #lobby.asks == 2, "a full board was taken for an answer")
	for _, sent in lobby.asks do
		assert(sent.ask.ticket == lobby.asks[1].ask.ticket, "a second ticket was made while the first was in doubt")
	end
	fake.time.advance(6)
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "TimedOut")
	assert(not fake.land())
	Helpers.noSeats(fake)
end

function cases.aMissingTicketAfterADoubtIsBlockedBeforeMovingOn()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	fake.fail("dropped", "refuse", "refuse")
	local id = lobby.begin(1).id
	fake.time.advance(2)
	assert(not Helpers.seats(fake)[1] and lobby.matchmaker.cancel(1, id))
	assert(lobby.last(1).phase == "Cancelled")
	assert(fake.read(BoardHelpers.POOL).spent[lobby.asks[1].ask.ticket], "the ticket was not blocked")
	assert(not fake.land(), "the lost reservation arrived after its cancellation")
	Helpers.noSeats(fake)
end

function cases.givingUpIsBoundedAndCleansUp()
	local fake = Helpers.world()
	local store = Helpers.scripted({ UNKNOWN })
	local lobby = Helpers.lobby(fake, { store = store })
	local id = lobby.begin(1).id
	fake.time.advance(MatchPolicy.GIVE_UP_SECONDS)
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "TimedOut")
	assert(store.allocations >= 2 and store.allocations <= 4, `{store.allocations} calls`)
	assert(#store.cancellations == 1 and store.cancellations[1].ticket == lobby.asks[1].ask.ticket)
	assert(store.cancellations[1].users == nil, "only part of an unseen ticket was cancelled")
	fake.time.advance(100)
	assert(store.allocations <= 4 and not lobby.matchmaker.take(1, id))
	Helpers.idle(lobby)
end

function cases.everyCallGetsOnlyTheTimeThatIsLeft()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	fake.state.fault = function(): FakeMemory.Fault?
		return "middle"
	end
	local startedAt = fake.time.now()
	lobby.begin(1)
	fake.time.advance(40)
	assert(#lobby.asks >= 2)
	for _, sent in lobby.asks do
		assert(sent.seconds > 0 and sent.seconds <= MatchPolicy.OPERATION_SECONDS)
		assert(sent.at + sent.seconds <= startedAt + MatchPolicy.GIVE_UP_SECONDS, "a call may outlast the request")
	end
end

function cases.anAnswerAfterGivingUpStartsNothing()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	fake.fail("answered", "refuse", "refuse", "refuse", "refuse", "refuse", "refuse")
	local id = lobby.begin(1).id
	fake.time.advance(30)
	assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "TimedOut", lobby.phases(1))
	fake.release()
	fake.time.advance(1)
	assert(lobby.last(1).phase == "Failed" and not lobby.matchmaker.take(1, id))
	Helpers.noSeats(fake)
end

function cases.anOldAnswerCannotChangeANewerRequest()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	fake.fail("answered")
	local old = lobby.begin(1).id
	lobby.matchmaker.leave(1)
	local new = lobby.begin(1).id
	assert(new ~= old and lobby.last(1).phase == "Reserved")
	local raidId = Helpers.seats(fake)[1]
	fake.release()
	fake.time.advance(1)
	assert(lobby.last(1).id == new and lobby.last(1).phase == "Reserved" and Helpers.seats(fake)[1] == raidId)
	assert(assert(lobby.matchmaker.take(1, new)).requestId == new)
end

function cases.aDoubtThatEndsBadlyStartsOverWithinTheSearch()
	for reason, repeats in { Spent = true, Expired = true, AlreadyReserved = true, BoardFull = false } :: { [string]: boolean } do
		local fake = Helpers.world()
		local store = Helpers.scripted({ UNKNOWN, Helpers.refusal(reason), SEATED })
		local lobby = Helpers.lobby(fake, { store = store })
		lobby.begin(1)
		fake.time.advance(2)
		local first, second = lobby.asks[1].ask, lobby.asks[2].ask
		assert(first.ticket == second.ticket)
		fake.time.advance(20)
		if repeats then
			assert(lobby.last(1).phase == "Failed" and #store.cancellations == 0, `{reason}: {lobby.phases(1)}`)
		else
			assert(lobby.last(1).phase == "Expired" or lobby.last(1).phase == "Reserved")
			assert(lobby.asks[3].ask.ticket == first.ticket, "BoardFull ended the doubt")
		end
	end
end

function cases.anUnavailableRepeatDoesNotEndTheDoubt()
	local fake = Helpers.world()
	local store = Helpers.scripted({ UNKNOWN, UNAVAILABLE, SEATED })
	local lobby = Helpers.lobby(fake, { store = store })
	lobby.begin(1)
	fake.time.advance(8)
	assert(lobby.last(1).phase == "Reserved" and lobby.asks[3].ask.ticket == lobby.asks[1].ask.ticket)
end

function cases.faultsStopAtOnceAndOnlyGiveBackWhatIsInDoubt()
	for _, uncertain in { false, true } do
		local fake = Helpers.world()
		local store = Helpers.scripted({ { kind = "Fault", message = "a bug", uncertain = uncertain } })
		local lobby = Helpers.lobby(fake, { store = store })
		lobby.begin(1)
		fake.time.advance(1)
		assert(lobby.last(1).phase == "Failed" and lobby.last(1).reason == "Internal" and store.allocations == 1)
		assert(#store.cancellations == (if uncertain then 1 else 0))
	end
	for _, reason in { "BadRequest", "Contradictory", "RaidIdInUse" } do
		local store = Helpers.scripted({ Helpers.refusal(reason) })
		local lobby = Helpers.lobby(Helpers.world(), { store = store })
		assert(lobby.begin(1).reason == "Internal" and store.allocations == 1)
	end
end

function cases.aRaidWhoseServerIsGoneIsGivenBack()
	local fake = Helpers.world()
	local gone = table.clone(SEATED)
	gone.outcome = table.clone(SEATED.outcome)
	gone.outcome.live = false
	local store = Helpers.scripted({ gone })
	local lobby = Helpers.lobby(fake, { store = store })
	lobby.begin(1)
	assert(lobby.phases(1) == "Searching>Cancelling>Failed" and lobby.last(1).reason == "RaidGone" and #store.cancellations == 1)
end

function cases.phasesOnlyFollowTheRules()
	local request = MatchRequest.new("id", "place", { 1 }, 0)
	assert(not pcall(MatchRequest.move, request, "HandedOff"))
	MatchRequest.move(request, "Reserved")
	assert(request.generation == 2 and not pcall(MatchRequest.move, request, "Searching"))
	MatchRequest.move(request, "HandedOff")
	assert(not pcall(MatchRequest.move, request, "Reserved") and not pcall(MatchRequest.move, request, "Cancelling"))
	MatchRequest.move(request, "Expired")
	for _, phase in { "Searching", "Reserved", "HandedOff", "Cancelled", "Failed" } :: { MatchRequest.Phase } do
		assert(not pcall(MatchRequest.move, request, phase))
	end
end

function cases.waitsAreSpreadOutAndCapped()
	for failures = 1, 40 do
		for _, random in { 0, 0.5, 0.999 } do
			local back, again = MatchPolicy.backoff(failures, random), MatchPolicy.repeatAfter(failures, random)
			assert(back >= 1 and back <= MatchPolicy.BACKOFF_CAP_SECONDS)
			assert(again >= MatchPolicy.REPEAT_SECONDS and again <= MatchPolicy.RELEASE_CAP_SECONDS * 1.5)
		end
	end
	assert(MatchPolicy.backoff(1, 0) ~= MatchPolicy.backoff(1, 0.5) and MatchPolicy.backoff(3, 0) == 8)
end

local function newCooldown(): (MatchCooldown.Cooldown, (number) -> ())
	local now = 0
	return MatchCooldown.new(function()
		return now
	end, function()
		return 0
	end), function(seconds)
		now += seconds
	end
end

function cases.unrelatedPartiesRefusedTogetherCountAsOneFailure()
	local cooldown, pass = newCooldown()
	for _, expected in { 2, 4, 8, 15, 15 } do
		for userId = 1, 10 do
			cooldown.refused("place", { userId }, "Full")
		end
		local reason, seconds = cooldown.check("place", { 99 })
		assert(reason == "Full" and seconds == expected, `{seconds}s instead of {expected}s`)
		assert(cooldown.check("elsewhere", { 1 }) == nil)
		pass(expected)
		assert(cooldown.check("place", { 99 }) == nil)
	end
	cooldown.worked("place")
	cooldown.refused("place", { 1 }, "Unavailable")
	assert(select(2, cooldown.check("place", { 1 })) == 2 and cooldown.check("place", { 99 }) == nil, "a success was not a fresh start")
end

function cases.aPartyThatKeepsFailingOnlyHoldsItselfBack()
	local cooldown, pass = newCooldown()
	for _, expected in { 2, 4, 8, 15 } do
		cooldown.refused("place", { 1, 2 }, "Unavailable")
		cooldown.refused("place", { 2 }, "Unavailable") -- part of the same party is no second opinion
		local reason, seconds = cooldown.check("place", { 2, 3 })
		assert(reason == "Unavailable" and seconds == expected)
		assert(cooldown.check("place", { 3 }) == nil, "somebody else was held back")
		pass(expected)
	end
	cooldown.refused("place", { 1 }, "HeldElsewhere")
	assert(cooldown.check("place", { 1 }) == nil)
end

function cases.oldFailuresAreForgotten()
	local cooldown, pass = newCooldown()
	for _ = 1, 4 do
		cooldown.refused("place", { 1 }, "Unavailable")
		cooldown.refused("place", { 2 }, "Unavailable")
		pass(15)
	end
	pass(15)
	cooldown.refused("place", { 1 }, "Unavailable")
	assert(select(2, cooldown.check("place", { 1 })) == 2 and cooldown.check("place", { 2 }) == nil)
	pass(17)
	assert(cooldown.check("place", { 1 }) == nil and cooldown.size() == 0)
end

return cases
