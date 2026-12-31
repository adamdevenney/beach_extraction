--!strict
-- MatchClose.spec.luau: a lobby server that shuts down with searches, doubts and seats still open.

local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.MatchHelpers)

local ONE_WAY = 0.09

local cases = {}

function cases.closingGivesBackWhatIsHeldAndStopsTheRest()
	local fake = Helpers.world(ONE_WAY)
	local lobby = Helpers.lobby(fake)
	lobby.begin(1, 2)
	fake.time.advance(1)
	local travelling = lobby.begin(3).id
	fake.time.advance(1)
	assert(lobby.matchmaker.take(3, travelling))
	fake.fail("middle")
	lobby.begin(4)
	fake.time.advance(0.1)
	local box = lobby.close(5)
	lobby.refused("Closing", 5)
	fake.time.advance(1)
	fake.release()
	fake.time.advance(5)
	assert(box.done and not box.problem, box.problem)
	for _, userId in { 1, 4 } do
		assert(lobby.last(userId).phase == "Cancelled" and lobby.last(userId).reason == "Closing")
	end
	local seats = Helpers.seats(fake)
	assert(seats[3] and not seats[1] and not seats[2] and not seats[4], "closing touched the wrong seats")
end

function cases.closingWhileInDoubtIsBoundedAndKeepsWorkingUntilThen()
	for _, down in { false, true } do
		local fake = Helpers.world(ONE_WAY)
		local lobby = Helpers.lobby(fake)
		fake.fail("lost", "refuse", "refuse")
		lobby.begin(1)
		fake.time.advance(3)
		assert(lobby.last(1).phase == "Resolving")
		if down then
			fake.state.fault = function(): FakeMemory.Fault?
				return "refuse"
			end
		end
		local requests = fake.state.requests
		local box = lobby.close(5)
		fake.time.advance(5.2)
		assert(fake.state.requests == requests + 1, "a closing server repeated a call")
		assert(box.done and not box.problem, "closing took too long")
		fake.time.advance(15)
		assert(#lobby.asks == 1, "a closing server went on searching")
		assert(lobby.matchmaker.releases.counts.tries == 1)
		Helpers.idle(lobby)
		assert(next(Helpers.seats(fake)) == nil or down)
	end
end

function cases.closingWakesAReleaseThatIsWaiting()
	local fake = Helpers.world()
	local lobby = Helpers.lobby(fake)
	local id = lobby.begin(1).id
	fake.fail("refuse", "refuse", "refuse")
	lobby.matchmaker.cancel(1, id)
	fake.time.advance(2)
	assert(Helpers.seats(fake)[1] and lobby.matchmaker.outstanding().releases == 1)
	lobby.close(5)
	Helpers.noSeats(fake)
	fake.time.advance(1)
	Helpers.idle(lobby)
end

return cases
