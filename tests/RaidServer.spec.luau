--!strict
-- RaidServer.spec.luau: one dedicated raid from registration to retirement, on the real board rules.

local RaidHelpers = require(script.Parent.RaidHelpers)

local function counts(raid: any): (number, number)
	local seats = 0
	for _, ticket in raid.tickets do
		seats += #ticket.users - #(ticket.gone or {})
	end
	return raid.mix[1] + raid.mix[2] + raid.mix[3], seats
end

return {
	["one raid runs its whole course and no other follows"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		world.start(party.raidId)
		assert(world.phase() == "AwaitingArrivals" and world.raid().jobId == RaidHelpers.JOB)
		assert(world.server.cycle.snapshot().id == party.raidId and world.server.cycle.snapshot().startedAt == nil)
		world.advance(5)
		world.enter(party)
		assert(world.phase() == "Active" and world.raid().startedAt == world.fake.now())
		assert(world.server.cycle.snapshot().endsAt == world.fake.time.now() + 480)
		world.advance(89)
		assert(world.phase() == "Active")
		world.advance(2)
		assert(world.phase() == "AdmissionClosed")
		world.advance(388)
		assert(world.phase() == "AdmissionClosed")
		world.advance(2)
		assert(world.why() == "Expired" and world.phase() == "Retired")
		world.advance(2000)
		assert(world.phase() == "Retired" and world.server.cycle.snapshot().id == party.raidId and world.raid() == nil)
	end,
	["steps run in order and control comes last"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		local player = party.players[1]
		local startedAt = nil
		world.gateway.enter = function(_, _, at)
			assert(not world.server.cycle.isActive(player.UserId, party.raidId), "active before the entry was saved")
			startedAt = at
			table.insert(world.calls, "enter")
			return true
		end
		world.start(party.raidId)
		world.enter(party)
		assert(table.concat(world.calls, ",") == "accept,prepare,enter,play")
		assert(startedAt == world.raid().startedAt, "the profile and the board disagree about the start")
	end,
	["a seat reserved at second 74 is good at 94 and gone at 119"] = function()
		local world = RaidHelpers.new()
		local first = world.reserve(1)
		world.start(first.raidId)
		world.enter(first)
		world.advance(74)
		local late = world.reserve(3)
		assert(late.raidId == first.raidId)
		world.advance(20)
		world.arrive(late.players[1])
		assert(world.server.cycle.isActive(late.players[1].UserId, late.raidId) and world.phase() == "AdmissionClosed")
		world.advance(24)
		world.arrive(late.players[2])
		assert(world.server.cycle.isActive(late.players[2].UserId, late.raidId), "refused at second 118")
		world.advance(1)
		world.arrive(late.players[3])
		assert(world.server.host.dismissed[late.players[3]] and world.called("accept") == 3, "admitted at second 119")
	end,
	["nobody is offered the raid after 75 seconds"] = function()
		local world = RaidHelpers.new()
		local first = world.reserve(1)
		world.start(first.raidId)
		world.enter(first)
		world.advance(75)
		assert(world.reserve(1).raidId ~= first.raidId)
	end,
	["an empty raid waits for a party member still travelling"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		world.start(party.raidId)
		world.arrive(party.players[1])
		world.advance(20)
		world.leave(party.players[1])
		world.advance(20)
		assert(world.phase() == "Active" and world.server.cycle.snapshot().participants == 0)
		world.arrive(party.players[2])
		assert(world.server.cycle.isActive(party.players[2].UserId, party.raidId))
	end,
	["an empty raid ends once the board says nobody is coming"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		world.start(party.raidId)
		world.enter(party)
		world.advance(10)
		world.leave(party.players[1])
		world.advance(60)
		assert(world.phase() == "Active", "the raid could still be offered")
		world.advance(25)
		assert(world.phase() == "Retired" and world.why() == "Empty")
		assert(world.reserve(1).raidId ~= party.raidId, "the board still sends players there")
	end,
	["the last reservation expiring ends a raid nobody is in"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		world.start(party.raidId)
		world.enter(party)
		world.advance(74)
		world.reserve(1)
		world.leave(party.players[1])
		world.advance(44)
		assert(world.phase() == "AdmissionClosed", "a valid reservation was abandoned")
		world.advance(20)
		assert(world.phase() == "Retired" and world.why() == "Empty")
	end,
	["a raid nobody ever reaches ends by itself"] = function()
		for _, down in { false, true } do
			local world = RaidHelpers.new()
			local party = world.reserve(1)
			world.start(party.raidId)
			if down then
				world.fake.state.fault = function(): any
					return "refuse"
				end
			end
			world.advance(75)
			assert(world.phase() == "AwaitingArrivals")
			world.advance(110)
			assert(world.phase() == "Retired" and world.why() == "Abandoned", `down = {down}: {world.phase()}`)
			assert(world.server.cycle.snapshot().startedAt == nil, "the clock started without anyone")
		end
	end,
	["seats become occupants without being counted twice"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(3)
		world.start(party.raidId)
		for arrived = 0, 3 do
			if arrived > 0 then
				world.arrive(party.players[arrived])
			end
			local occupants, seats = counts(world.raid())
			assert(occupants == arrived and seats == 3 - arrived, `{occupants} inside, {seats} reserved`)
		end
		assert(world.raid().mix[3] == 3, "the party size was lost")
	end,
	["twelve play and nobody else gets in"] = function()
		local world = RaidHelpers.new()
		local parties = {}
		for i = 1, 4 do
			parties[i] = world.reserve(3)
			assert(parties[i].raidId == parties[1].raidId)
		end
		world.start(parties[1].raidId)
		for _, party in parties do
			world.enter(party)
		end
		assert(world.server.cycle.snapshot().participants == 12)
		local extra = world.reserve(1)
		assert(extra.raidId ~= parties[1].raidId, "the board sent a thirteenth player")
		-- Even with a good answer from the board, the server counts for itself.
		world.evidence[extra.players[1]].cycleId = parties[1].raidId
		world.gateway.board.verify = function(): any
			return { kind = "Answered", outcome = { kind = "Admissible", arriveBy = extra.arriveBy, late = false }, recovered = false }
		end
		world.arrive(extra.players[1])
		assert(world.server.host.dismissed[extra.players[1]] and world.server.cycle.snapshot().participants == 12)
		assert(world.called("accept") == 12)
	end,
	["nobody enters the same raid twice"] = function()
		local world = RaidHelpers.new()
		local party, others = world.reserve(1), world.reserve(1)
		world.start(party.raidId)
		world.enter(party)
		world.enter(others)
		world.leave(party.players[1])
		world.advance(1)
		world.gateway.board.verify = function(): any
			return { kind = "Answered", outcome = { kind = "Admissible", arriveBy = party.arriveBy, late = false }, recovered = false }
		end
		party.players[1].Parent = true
		world.arrive(party.players[1])
		assert(world.server.host.dismissed[party.players[1]] and world.called("accept") == 2)
	end,
	["reports are numbered upwards and a lost one is made up for"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		local revisions = {}
		local report = world.gateway.board.report
		world.gateway.board.report = function(value: any): any
			table.insert(revisions, value.revision)
			return report(value)
		end
		world.start(party.raidId)
		world.fake.state.fault = function(): any
			return "refuse"
		end
		world.gateway.board.verify = function(): any
			return { kind = "Unavailable", cause = "Unavailable" }
		end
		world.arrive(party.players[1])
		world.advance(5)
		assert(world.server.cycle.isActive(party.players[1].UserId, party.raidId), "the saved transfer was not enough")
		assert(select(1, counts(world.raid())) == 0)
		world.fake.state.fault = function(): any
			return nil
		end
		world.advance(20)
		local occupants, seats = counts(world.raid())
		assert(occupants == 1 and seats == 1 and world.raid().startedAt)
		for i, revision in revisions do
			assert(revision == i, "a report number was reused or skipped")
		end
	end,
}
