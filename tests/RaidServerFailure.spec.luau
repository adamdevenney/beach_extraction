--!strict
-- RaidServerFailure.spec.luau: a dedicated raid server without proof, with failing arrivals, and shutting down at any moment.

local RaidHelpers = require(script.Parent.RaidHelpers)

local function hold(world: RaidHelpers.World, step: string): { release: (any) -> () }
	local waiting: thread? = nil
	world.gateway[step] = function()
		waiting = coroutine.running()
		table.insert(world.calls, step)
		return coroutine.yield()
	end
	return {
		release = function(result: any)
			task.spawn(assert(waiting, `{step} was never reached`), result)
		end,
	}
end

local function proof(party: RaidHelpers.Party): any
	return { cycleId = party.raidId, destination = "SunBleachedResort", jobId = RaidHelpers.JOB, cycleOwner = RaidHelpers.JOB }
end

local function empty(world: RaidHelpers.World)
	assert(world.server.cycle.snapshot().participants == 0, "the place was not given back")
end

return {
	["a server that cannot prove its raid admits nobody"] = function()
		local wrong: { [string]: { [string]: any } } = {
			NoCycleId = { cycleId = "" },
			NoJobId = { jobId = false },
			WrongDestination = { destination = "Volcano" },
			CycleUnproven = { cycleOwner = false },
			NotOwner = { cycleOwner = "another" },
			NoRaid = { cycleId = "0a1d0000-0000-4000-8000-00000000FFFF" },
		}
		for expected, claim in wrong do
			local world = RaidHelpers.new()
			local party = world.reserve(1)
			world.start(party.raidId, claim)
			world.arrive(party.players[1])
			world.advance(1)
			assert(world.phase() == "Retired" and world.why() == expected, `expected {expected}, got {world.why()}`)
			assert(world.server.host.dismissed[party.players[1]] and #world.calls == 0)
			assert(world.server.cycle.snapshot().id == "" and world.raid().jobId == nil)
		end
	end,
	["a second server for the same raid leaves it alone"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		world.fake.settle(world.fake.start(function()
			return world.fake.server().report({
				raidId = party.raidId,
				jobId = "original",
				revision = 1,
				sentAt = world.fake.now(),
				mix = { 0, 0, 0 },
				settled = {},
			})
		end))
		world.start(party.raidId)
		assert(world.phase() == "Retired" and world.why() == "NotOwner")
		assert(world.raid().jobId == "original", "the losing server closed the raid")
	end,
	["a claim that never answers gives up after 45 seconds"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		local claim = hold(world, "claim")
		world.start(party.raidId)
		world.arrive(party.players[1])
		world.advance(44)
		assert(world.phase() == "AwaitingInitialization" and not world.server.host.dismissed[party.players[1]])
		world.advance(2)
		assert(world.phase() == "Retired" and world.why() == "NotInitialized")
		assert(world.server.host.dismissed[party.players[1]])
		claim.release(proof(party))
		assert(world.phase() == "Retired" and world.server.cycle.snapshot().id == "")
		assert(world.raid().jobId == nil, "a retired server registered")
	end,
	["registration is repeated while the board is down"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		world.fake.fail("refuse", "refuse", "refuse", "lost")
		world.start(party.raidId)
		world.arrive(party.players[1])
		assert(world.phase() == "AwaitingInitialization")
		world.advance(10)
		assert(world.phase() == "Active", world.phase())
	end,
	["a direct join is turned away without touching a profile"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		world.start(party.raidId)
		local stranger, thief = party.players[1], party.players[2]
		world.evidence[stranger] = nil
		world.evidence[thief].raidId = party.raidId
		for _, player in { stranger, thief } do
			world.arrive(player)
			assert(world.server.host.dismissed[player] and #world.calls == 0)
			assert(world.fake.time.read(player.key) == nil and world.fake.time.state.requests == 0)
		end
		empty(world)
	end,
	["someone else's ticket is refused"] = function()
		local world = RaidHelpers.new()
		local party, other = world.reserve(1), world.reserve(1)
		world.start(party.raidId)
		world.evidence[party.players[1]].ticket = other.ticket
		world.arrive(party.players[1])
		assert(world.server.host.dismissed[party.players[1]] and #world.calls == 0)
	end,
	["each failed step gives back the place, and an accepted profile once"] = function()
		for step, returned in { accept = 0, prepare = 1, enter = 1, play = 1 } :: { [string]: number } do
			for _, breaks in { false, true } do
				local world = RaidHelpers.new()
				local party = world.reserve(2)
				world.gateway[step] = function()
					assert(not breaks, "simulated bug")
					return false
				end
				world.start(party.raidId)
				world.arrive(party.players[1])
				assert(world.called("abandon") == returned, `{step}: {world.called("abandon")} abandoned`)
				assert(world.called("play") == 0 and world.server.host.dismissed[party.players[1]])
				empty(world)
				assert(world.raid().mix[2] == 0 and world.phase() ~= "Retired", "the other member is still coming")
			end
		end
	end,
	["a slow arrival gives up its place at 30 seconds and never gets control"] = function()
		for _, step in { "accept", "prepare", "enter" } do
			local world = RaidHelpers.new()
			local party = world.reserve(1)
			local held = hold(world, step)
			world.start(party.raidId)
			world.arrive(party.players[1])
			world.advance(29)
			assert(world.server.cycle.snapshot().participants == 1)
			world.advance(1)
			empty(world)
			assert(world.called("abandon") == 0, "undone while the step could still finish")
			held.release(true)
			assert(world.called("play") == 0 and world.called("abandon") == 1, step)
			assert(world.server.cycle.snapshot().startedAt == nil)
		end
	end,
	["leaving on the way in gives back the place"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		local held = hold(world, "enter")
		world.start(party.raidId)
		world.arrive(party.players[1])
		world.leave(party.players[1])
		empty(world)
		held.release(true)
		assert(world.called("play") == 0 and world.called("abandon") == 1)
	end,
	["leaving or shutting down while control is being given still returns the profile"] = function()
		for _, ends in { "leave", "close" } do
			local world = RaidHelpers.new()
			local party = world.reserve(1)
			local held = hold(world, "play")
			world.start(party.raidId)
			world.arrive(party.players[1])
			if ends == "leave" then
				world.leave(party.players[1])
			else
				world.close()
			end
			empty(world)
			held.release(true)
			assert(world.called("abandon") == 1, ends)
		end
	end,
	["losing the raid to another server stops admission but not play"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		world.start(party.raidId)
		world.arrive(party.players[1])
		world.gateway.board.report = function(): any
			return { kind = "Answered", outcome = { kind = "Refuse", reason = "NotOwner" }, recovered = false }
		end
		world.gateway.board.verify = function(): any
			return { kind = "Unavailable", cause = "Unavailable" }
		end
		world.advance(16)
		world.arrive(party.players[2])
		assert(world.server.host.dismissed[party.players[2]] and world.called("accept") == 1)
		assert(world.phase() == "Active" and world.server.cycle.isActive(party.players[1].UserId, party.raidId))
		assert(world.raid(), "closed a raid that belongs to another server")
	end,
	["shutdown before initialization closes nothing and starts nothing"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		local claim = hold(world, "claim")
		world.start(party.raidId)
		local box = world.close()
		world.advance(1)
		assert(box.done and world.phase() == "Retired" and world.why() == "Shutdown")
		claim.release(proof(party))
		world.advance(100)
		assert(world.server.cycle.snapshot().id == "")
	end,
	["a registration that lands after shutdown is taken back"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		world.fake.fail("answered")
		world.start(party.raidId)
		world.close()
		world.advance(1)
		world.fake.release()
		world.advance(1)
		assert(world.server.cycle.snapshot().id == "" and world.phase() == "Retired")
		assert(world.raid() == nil, "a raid without a server is still offered")
	end,
	["shutdown in play closes the raid and stops arrivals"] = function()
		local world = RaidHelpers.new()
		local playing, coming = world.reserve(1), world.reserve(1)
		world.start(playing.raidId)
		world.enter(playing)
		local held = hold(world, "enter")
		world.arrive(coming.players[1])
		local box = world.close()
		world.advance(1)
		assert(world.phase() == "Retired" and world.raid() == nil and not box.done, "did not wait for the arrival")
		assert(not world.server.host.dismissed[playing.players[1]], "kicked while the server closes")
		held.release(true)
		world.advance(1)
		assert(box.done and world.called("abandon") == 1 and world.called("play") == 1)
	end,
	["a late answer cannot bring back a retired raid"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		world.start(party.raidId)
		world.enter(party)
		world.fake.fail("middle")
		world.advance(15)
		for _, player in party.players do
			world.leave(player)
		end
		world.close()
		world.advance(1)
		assert(world.phase() == "Retired" and world.raid() == nil)
		world.fake.release()
		world.advance(600)
		assert(world.phase() == "Retired" and world.raid() == nil and world.why() == "Shutdown")
		local requests = world.fake.state.requests
		world.advance(600)
		assert(world.fake.state.requests == requests, "a retired server still talks to the board")
	end,
	["retirement waits for a result that is not saved"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(1)
		local player = party.players[1]
		world.start(party.raidId)
		world.enter(party)
		local RaidStates = require(world.server.modules.RaidStates) :: any
		local state = RaidStates.new("Settling")
		state.lastRaid = { saved = false, outcome = "Died", banked = 0, kept = 0 }
		RaidStates.byPlayer[player] = state
		world.advance(481)
		assert(world.phase() == "Finishing" and world.raid() == nil)
		world.advance(100)
		assert(world.phase() == "Finishing" and not world.server.host.dismissed[player])
		state.lastRaid.saved = true
		world.advance(1)
		assert(world.phase() == "Retired" and world.server.host.dismissed[player])
	end,
	["a revoked seat is refused even while the board cannot be read"] = function()
		local world = RaidHelpers.new()
		local party = world.reserve(2)
		local report = world.gateway.board.report
		world.gateway.board.report = function(value: any): any
			local result = report(value)
			if value.revision > 1 then
				result.outcome.revoked = { { ticket = party.ticket, users = { party.players[2].UserId }, party = {} } }
			end
			return result
		end
		world.start(party.raidId)
		world.arrive(party.players[1])
		world.gateway.board.verify = function(): any
			return { kind = "Unavailable", cause = "Unavailable" }
		end
		world.arrive(party.players[2])
		assert(world.server.host.dismissed[party.players[2]] and world.called("accept") == 1)
	end,
}
