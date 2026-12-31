--!strict
-- MatchFuzz.spec.luau: whole populations looking for raids, on a service that works and on one that often does not.
-- The figures it prints come from the model in MatchSim, not from Roblox.

local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.MatchHelpers)
local MatchSim = require(script.Parent.MatchSim)

local function summary(name: string, worlds: { MatchSim.World }): { [string]: number }
	local totals: { [string]: number }, delays = {}, {}
	for _, world in worlds do
		assert(#world.problems == 0, `{name}: {#world.problems} problems, first: {world.problems[1]}`)
		table.move(world.delays, 1, #world.delays, #delays + 1, delays)
		for key, value in world.counts do
			totals[key] = (totals[key] or 0) + value
		end
		for _, lobby in world.lobbies do
			for _, key in { "requests", "ticket.new", "ticket.repeated", "duplicates" } do
				totals[key] = (totals[key] or 0) + (lobby.matchmaker.metrics.counts[key] or 0)
			end
		end
		totals.storage = (totals.storage or 0) + world.fake.state.requests
	end
	table.sort(delays)
	local function at(share: number): number
		return delays[math.max(math.ceil(#delays * share), 1)]
	end
	local parts = {}
	for key, value in totals do
		table.insert(parts, `{key} {value}`)
	end
	table.sort(parts)
	print(
		string.format(
			"[MatchFuzz] %s: %d seated, p50 %.2fs, p95 %.2fs, p99 %.2fs, max %.2fs",
			name,
			#delays,
			at(0.5),
			at(0.95),
			at(0.99),
			at(1)
		)
	)
	print(`[MatchFuzz] {name}: {table.concat(parts, ", ")}`)
	totals.seated = #delays
	return totals
end

local cases = {}

function cases.aWorkingServiceSeatsEveryoneQuickly()
	local worlds = {}
	for seed = 1, 4 do
		table.insert(worlds, MatchSim.run({ seed = seed, parties = 20, seconds = 300, faults = 0, outage = 0, slow = 0.02, givingUp = 0 }))
	end
	local totals = summary("working", worlds)
	assert(totals.seated == totals.requests, "somebody was not seated")
end

function cases.anUnreliableServiceBreaksNoRule()
	local worlds = {}
	for seed = 11, 18 do
		table.insert(
			worlds,
			MatchSim.run({ seed = seed, parties = 20, seconds = 300, faults = 0.2, outage = 0.9, slow = 0.05, givingUp = 0.3 })
		)
	end
	local totals = summary("unreliable", worlds)
	for _, name in { "landed late", "too late", "gave up", "teleport failed", "entered", "ticket.repeated", "ended TimedOut" } do
		assert((totals[name] or 0) >= 3, `the simulation hardly covers: {name} ({totals[name]})`)
	end
end

-- Two hours in which 3,600 different players come, cancel, leave or travel, with a call failing now and then.
function cases.nothingPilesUpOverALongTime()
	local fake = Helpers.world()
	local random = Random.new(5)
	fake.state.fault = function(): FakeMemory.Fault?
		return if random:NextNumber() < 0.2 then "refuse" else nil
	end
	local lobby = Helpers.lobby(fake)
	local most = 0
	for userId = 1, 3600 do
		local view = lobby.matchmaker.begin(Helpers.PLACE, { userId })
		if view and userId % 3 == 0 then
			lobby.matchmaker.cancel(userId, view.id)
		elseif view and userId % 3 == 1 then
			lobby.matchmaker.take(userId, view.id)
		end
		lobby.matchmaker.leave(userId)
		fake.time.advance(2)
		local left = lobby.matchmaker.outstanding()
		most = math.max(most, left.requests + left.releases + left.cooldowns)
		table.clear(lobby.log)
		table.clear(lobby.asks)
	end
	assert(most <= 30, `{most} entries at once`)
	local names = 0
	for _, metrics in { lobby.matchmaker.metrics, lobby.matchmaker.releases, lobby.store.metrics } do
		for _ in metrics.counts do
			names += 1
		end
	end
	assert(names <= 80, `{names} counters`)
	fake.time.advance(60)
	Helpers.idle(lobby)
end

return cases
