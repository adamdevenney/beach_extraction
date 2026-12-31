--!strict
-- BoardStoreFuzz.spec.luau: lobbies and raid servers with their own clocks share one slow, unreliable board.
-- Every committed board is checked, and so is every promise the store made: what it called over never comes back.

local BoardCall = require(game:GetService("ServerScriptService").Server.Services.BoardCall)
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)
local RaidHistory = require(game:GetService("ServerScriptService").Server.Services.RaidHistory)

local LOBBIES = 5
local PARTIES = 26
local SECONDS = 400
local FAULTS: { FakeMemory.Fault } = { "refuse", "throttle", "lost", "dropped", "conflict", "early", "middle", "answered" }

type World = {
	fake: FakeMemory.Fake,
	random: Random,
	next: number,
	over: { [string]: string }, -- tickets and raids that must not hold a place again, and why
	expiresAt: { [string]: number }, -- of every ticket, as first promised
	arrivals: { [string]: { any } }, -- by raid
	history: { [number]: any },
	counts: { [string]: number },
	problems: { string },
	boxes: { FakeMemory.Box },
	open: boolean,
}

local function count(world: World, name: string)
	world.counts[name] = (world.counts[name] or 0) + 1
end

local function check(world: World, condition: any, problem: string)
	if not condition then
		table.insert(world.problems, problem)
	end
end

local function checkBoard(world: World, board: any, at: number)
	check(world, not BoardHelpers.problem(board, at), tostring(BoardHelpers.problem(board, at)))
	for _, raid in board.raids do
		check(world, not world.over[raid.id], `raid came back after {world.over[raid.id]}`)
		for _, ticket in raid.tickets do
			check(world, not world.over[ticket.id], `ticket came back after {world.over[ticket.id]}`)
			check(world, ticket.expiresAt == world.expiresAt[ticket.id], "a reservation changed its end")
		end
	end
end

local function run(world: World, action: () -> ())
	local box = world.fake.start(function(): any
		action()
		return nil
	end)
	table.insert(world.boxes, box)
end

-- Reports what is inside until the board wants no more. Admits whoever verifies, once.
local function runRaid(world: World, raidId: string, skew: number)
	local store = world.fake.server(skew)
	local revision, startedAt = 0, nil :: number?
	local inside, settled: { any } = {}, {}
	local mix = { 0, 0, 0 }
	while world.open do
		for _, traveller in table.clone(world.arrivals[raidId]) do
			table.remove(world.arrivals[raidId], assert(table.find(world.arrivals[raidId], traveller)))
			local seat = { raidId = raidId, jobId = raidId, ticket = traveller.ticket, userId = traveller.userId }
			local result: any = if revision > 0 then store.verify(seat) else nil
			if result and result.kind == "Answered" and result.outcome.kind == "Admissible" then
				check(world, not inside[traveller.userId], "entered the same raid twice")
				inside[traveller.userId] = true
				startedAt = startedAt or world.fake.now()
				mix[traveller.size] += 1
				table.insert(settled, { ticket = traveller.ticket, userId = traveller.userId })
				world.history[traveller.userId] =
					assert(RaidHistory.record(world.history[traveller.userId] or {}, raidId, startedAt :: number, world.fake.now()))
				count(world, "entered")
			end
		end
		revision += 1
		local result: any = store.report({
			raidId = raidId,
			jobId = raidId,
			revision = revision,
			sentAt = math.floor(world.fake.time.now() + skew),
			startedAt = startedAt,
			mix = mix,
			settled = settled,
		})
		count(world, `report {result.kind}`)
		check(world, result.kind ~= "Fault", "report fault")
		if result.kind == "Answered" then
			local outcome = result.outcome
			if outcome.kind == "Retired" or outcome.reason == "NoRaid" then
				world.over[raidId] = "retiring"
				return
			end
			check(world, outcome.kind ~= "Refuse", `report refused: {outcome.reason}`)
		end
		world.fake.time.wait(if #world.arrivals[raidId] > 0 then 1 else world.random:NextNumber(3, 8))
	end
end

-- One wish to deploy: a ticket, repeated while in doubt, then cancelled until the doubt has gone or its time has passed.
local function deploy(world: World, store: any, skew: number, users: { number })
	local function now(): number
		return math.floor(world.fake.time.now() + skew)
	end
	world.next += 1
	local ask = BoardHelpers.request(world.next, users, now())
	local played: { [string]: boolean } = {}
	for _, member in ask.members do
		member.played = RaidHistory.live(world.history[member.userId] or {}, now())
		for _, entry in member.played do
			played[entry.raidId] = true
		end
	end
	world.expiresAt[ask.ticket] = ask.issuedAt + 45
	local result: any = store.allocate(ask)
	count(world, `allocate {result.kind}`)
	check(world, result.kind ~= "Fault", "allocation fault")
	if result.kind == "Unknown" and world.random:NextNumber() < 0.5 then
		result = store.allocate(ask)
		if not BoardCall.settles(result) then
			result = { kind = "Unknown" }
		end
	end
	if result.kind == "Answered" and result.outcome.kind == "Reserved" then
		local outcome = result.outcome
		check(world, outcome.arriveBy == ask.issuedAt + 45, "the reservation was extended")
		check(world, #outcome.users == #users, "part of a party was seated")
		check(world, not played[outcome.raidId], "sent back into a recent raid")
		if not world.arrivals[outcome.raidId] then
			world.arrivals[outcome.raidId] = {}
			run(world, function()
				runRaid(world, outcome.raidId, world.random:NextInteger(0, 1))
			end)
		end
		if world.random:NextNumber() < 0.75 then
			world.fake.time.wait(world.random:NextNumber(2, 20))
			for _, userId in users do
				table.insert(world.arrivals[outcome.raidId], { ticket = ask.ticket, userId = userId, size = #users })
			end
			world.fake.time.wait(world.random:NextNumber(50, 80))
			return
		end
	elseif result.kind ~= "Unknown" then
		world.over[ask.ticket] = if result.kind == "Answered" then result.outcome.reason else result.kind
		return
	end
	while now() < ask.issuedAt + 50 do
		result = store.cancel({ ticket = ask.ticket, issuedAt = ask.issuedAt })
		if BoardCall.settles(result) then
			world.over[ask.ticket] = "cancelling"
			count(world, "cancelled")
			return
		end
		world.fake.time.wait(2)
	end
	world.over[ask.ticket] = "expiring"
end

local function simulate(seed: number): World
	local fake = FakeMemory.new()
	local random = Random.new(seed)
	local world: World = {
		fake = fake,
		random = random,
		next = 0,
		over = {},
		expiresAt = {},
		arrivals = {},
		history = {},
		counts = {},
		problems = {},
		boxes = {},
		open = true,
	}
	fake.state.latency = function()
		return random:NextNumber(0.02, 0.15)
	end
	fake.state.fault = function(): FakeMemory.Fault?
		return if world.open and random:NextNumber() < 0.15 then FAULTS[random:NextInteger(1, #FAULTS)] else nil
	end
	fake.state.onCommit = function(_, board, at)
		checkBoard(world, board, at)
	end
	local lobbies = {}
	for index = 1, LOBBIES do
		-- Clocks up to a second apart.
		table.insert(lobbies, { store = fake.server(index % 2), skew = index % 2 })
	end
	for party = 1, PARTIES do
		run(world, function()
			local users = {}
			for index = 1, random:NextInteger(1, 3) do
				table.insert(users, party * 10 + index)
			end
			fake.time.wait(random:NextNumber(0, 20))
			while world.open do
				local lobby = lobbies[random:NextInteger(1, LOBBIES)]
				deploy(world, lobby.store, lobby.skew, users)
				fake.time.wait(random:NextNumber(1, 10))
			end
		end)
	end
	for _ = 1, SECONDS do
		fake.time.advance(1)
		if #fake.state.late > 0 and random:NextNumber() < 0.5 then
			count(world, if fake.land() then "landed late" else "too late")
		end
		if random:NextNumber() < 0.3 then
			pcall(fake.release)
		end
	end
	world.open = false
	fake.time.advance(120)
	for _, box in world.boxes do
		check(world, box.done, "an operation never ended")
		check(world, not box.problem, tostring(box.problem))
	end
	return world
end

local cases = {}

function cases.unreliableServiceKeepsEveryPromise()
	local totals: { [string]: number } = {}
	for seed = 1, 6 do
		local world = simulate(seed)
		assert(#world.problems == 0, `seed {seed}: {#world.problems} problems, first: {world.problems[1]}`)
		for name, value in world.counts do
			totals[name] = (totals[name] or 0) + value
		end
		totals.conflicts = (totals.conflicts or 0) + world.fake.state.conflicts
		totals.requests = (totals.requests or 0) + world.fake.state.requests
	end
	for _, name in { "landed late", "too late", "conflicts", "allocate Unknown", "allocate Unavailable", "cancelled", "entered" } do
		assert((totals[name] or 0) >= 5, `the simulation hardly covers: {name} ({totals[name]})`)
	end
	local parts = {}
	for name, value in totals do
		table.insert(parts, `{name} {value}`)
	end
	table.sort(parts)
	print(`[BoardStoreFuzz] {table.concat(parts, ", ")}`)
end

return cases
