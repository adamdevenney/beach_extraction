--!strict
-- RaidBoardFuzz.spec.luau: thousands of seeded operations in a random order, with every rule checked after each one.
-- BoardHelpers.apply checks capacity, duplicates, expiry and storage limits. This file checks what needs a memory.

local BoardHelpers = require(script.Parent.BoardHelpers)
local RaidHistory = require(game:GetService("ServerScriptService").Server.Services.RaidHistory)

local STEPS = 1500
local USERS = 70

type Server = { revision: number, startedAt: number?, inside: { [number]: number }, settled: { any }, last: any }
type World = {
	random: Random,
	now: number,
	next: number,
	pool: BoardHelpers.Pool,
	requests: { any },
	servers: { [string]: Server },
	history: { [number]: any },
	seen: { [string]: "Live" | "Gone" },
	seats: { [string]: { expiresAt: number, users: { [number]: boolean } } }, -- every valid reservation
	counts: { [string]: number },
}

-- Counts only what is still valid now. A refused operation leaves expired entries in the stored value.
local function seatCount(world: World, ticketId: string): number
	for _, raid in if world.pool.value then world.pool.value.raids else {} do
		for _, ticket in raid.tickets do
			if ticket.id == ticketId and world.now < ticket.expiresAt then
				return #ticket.users - #(ticket.gone or {})
			end
		end
	end
	return 0
end

local function pick(world: World, list: { any }): any
	return if #list > 0 then list[world.random:NextInteger(1, #list)] else nil
end

local function allocate(world: World)
	local size = world.random:NextInteger(1, 3)
	local first = world.random:NextInteger(1, USERS)
	world.next += 1
	local request = BoardHelpers.request(world.next, {}, world.now - world.random:NextInteger(0, 3))
	local played: { [string]: boolean } = {}
	for index = 0, size - 1 do
		local userId = (first + index * 7) % USERS + 1
		local recent = RaidHistory.live(world.history[userId] or {}, world.now)
		table.insert(request.members, { userId = userId, played = recent })
		for _, entry in recent do
			played[entry.raidId] = true
		end
	end
	table.insert(world.requests, request)
	local joinable = BoardHelpers.couldJoin(world.pool.value, size, played, world.now)
	local outcome = BoardHelpers.allocate(world.pool, request, world.now)
	if outcome.kind == "Reserved" then
		assert(not outcome.repeated and #outcome.users == size, "a new ticket seats the whole party")
		assert(seatCount(world, request.ticket) == size, "in one raid")
		assert(outcome.created ~= joinable, "a raid is created exactly when none can be joined")
		assert(not played[outcome.raidId], "sent back into a recent raid")
		assert(outcome.arriveBy == request.issuedAt + 45)
		local users = {}
		for _, userId in outcome.users do
			users[userId] = true
		end
		world.seats[request.ticket] = { expiresAt = outcome.arriveBy, users = users }
	end
end

local function repeatTicket(world: World)
	local request = pick(world, world.requests)
	if request then
		local before = seatCount(world, request.ticket)
		if before > 0 then
			local forged = table.clone(request)
			forged.members = { { userId = USERS + 5, played = {} } }
			assert(BoardHelpers.allocate(world.pool, forged, world.now).reason == "Contradictory")
		end
		local outcome = BoardHelpers.allocate(world.pool, request, world.now)
		assert(before == 0 or (outcome.repeated and #outcome.users == before), "a repeat changes nothing")
		assert(before == 0 or seatCount(world, request.ticket) == before)
	end
end

local function cancel(world: World)
	local request = pick(world, world.requests)
	if request then
		local member = pick(world, request.members)
		local whole = world.random:NextNumber() < 0.5
		BoardHelpers.cancel(world.pool, request, world.now, if whole then nil else { member.userId })
		local seats = world.seats[request.ticket]
		if seats and whole then
			world.seats[request.ticket] = nil
		elseif seats then
			seats.users[member.userId] = nil
		end
		assert(not whole or seatCount(world, request.ticket) == 0 or world.pool.value == nil)
	end
end

local function send(world: World, raidId: string, server: Server): any
	server.revision += 1
	local mix = { 0, 0, 0 }
	for _, size in server.inside do
		mix[size] += 1
	end
	server.last = { startedAt = server.startedAt, mix = mix, settled = table.clone(server.settled) }
	local outcome = BoardHelpers.report(world.pool, raidId, server.revision, world.now, server.last)
	local raid = BoardHelpers.raid(world.pool, raidId)
	assert(outcome.kind ~= "Reported" or (raid.mix[1] == mix[1] and raid.mix[2] == mix[2] and raid.mix[3] == mix[3]))
	assert(outcome.kind == "Reported" or outcome.kind == "Retired" or outcome.reason == "NoRaid")
	for _, seat in if outcome.revoked then server.settled else {} do
		if world.seats[seat.ticket] then
			world.seats[seat.ticket].users[seat.userId] = nil
		end
	end
	for _, lost in outcome.revoked or {} do
		world.counts.revoked = (world.counts.revoked or 0) + 1
		world.seats[lost.ticket] = nil
	end
	return outcome
end

local function arrive(world: World)
	local raid = pick(world, if world.pool.value then world.pool.value.raids else {})
	local ticket = pick(world, if raid then raid.tickets else {})
	if not ticket or world.now >= ticket.expiresAt then
		return
	end
	if world.random:NextNumber() < 0.1 then -- more players inside than the board knows of, so reservations must give way
		local crowded = world.servers[raid.id]
		for guest = 1, if crowded then 6 else 0 do
			crowded.inside[-guest] = 1
		end
	end
	local server: Server = world.servers[raid.id] or { revision = 0, inside = {}, settled = {}, last = nil }
	world.servers[raid.id] = server
	local position = world.random:NextInteger(1, #ticket.users)
	local userId = ticket.users[position]
	local inside = 0
	for _ in server.inside do
		inside += 1
	end
	table.insert(server.settled, { ticket = ticket.id, userId = userId })
	while inside > 12 do
		local extra = next(server.inside)
		server.inside[extra :: number] = nil
		inside -= 1
	end
	if inside < 12 and world.random:NextNumber() < 0.9 then
		server.startedAt = server.startedAt or world.now
		server.inside[userId] = #ticket.users
		world.history[userId] = RaidHistory.record(world.history[userId] or {}, raid.id, world.now, world.now) or world.history[userId]
	end
	if world.random:NextNumber() < 0.9 then -- otherwise this report is lost, and the next one carries it
		send(world, raid.id, server)
	end
end

local function heartbeat(world: World)
	local ids = {}
	for raidId in world.servers do
		table.insert(ids, raidId)
	end
	table.sort(ids)
	for _, raidId in ids do
		local server = world.servers[raidId]
		for userId in table.clone(server.inside) do
			if (userId + world.next) % 9 == 0 then
				server.inside[userId] = nil
			end
		end
		local raid = BoardHelpers.raid(world.pool, raidId)
		if raid and raid.jobId then
			local revision = raid.revision
			local late = BoardHelpers.report(world.pool, raidId, revision - 1, world.now, server.last)
			local impostor = BoardHelpers.report(world.pool, raidId, revision + 9, world.now, { jobId = "impostor" })
			assert(late.kind == "Refuse" and impostor.kind == "Refuse", "only its own server, and only in order")
			raid = BoardHelpers.raid(world.pool, raidId)
			assert(raid.revision == revision)
		end
		send(world, raidId, server)
	end
end

-- Nothing valid may go missing, and nothing else may take up a place.
local function checkSeats(world: World)
	for ticketId, seats in world.seats do
		local expected = 0
		for _ in seats.users do
			expected += 1
		end
		if world.now >= seats.expiresAt or expected == 0 then
			world.seats[ticketId] = nil
			expected = 0
		end
		assert(seatCount(world, ticketId) == expected, "a reservation was orphaned or kept too long")
	end
end

-- A raid that has left the board must never be on it again.
local function noteRaids(world: World)
	local live = {}
	for _, raid in if world.pool.value then world.pool.value.raids else {} do
		live[raid.id] = true
		assert(world.seen[raid.id] ~= "Gone", "a raid came back")
		world.seen[raid.id] = "Live"
	end
	for raidId in world.seen do
		if not live[raidId] then
			world.seen[raidId] = "Gone"
			world.servers[raidId] = if world.next % 2 == 0 then nil else world.servers[raidId]
		end
	end
end

local OPERATIONS = {
	{ name = "allocate", weight = 40, run = allocate },
	{ name = "arrive", weight = 30, run = arrive },
	{ name = "cancel", weight = 12, run = cancel },
	{ name = "repeat", weight = 10, run = repeatTicket },
	{ name = "heartbeat", weight = 8, run = heartbeat },
}

local function run(seed: number): World
	local world: World = {
		random = Random.new(seed),
		now = 1798675200,
		next = 0,
		pool = BoardHelpers.pool(),
		requests = {},
		servers = {},
		history = {},
		seen = {},
		seats = {},
		counts = {},
	}
	for _ = 1, STEPS do
		world.now += if world.random:NextNumber() < 0.01 then 45 else world.random:NextNumber() * 1.5
		local roll = world.random:NextInteger(1, 100)
		for _, operation in OPERATIONS do
			roll -= operation.weight
			if roll <= 0 then
				operation.run(world)
				world.counts[operation.name] = (world.counts[operation.name] or 0) + 1
				break
			end
		end
		noteRaids(world)
		checkSeats(world)
		while #world.requests > 12 do
			table.remove(world.requests, 1)
		end
	end
	return world
end

local cases = {}

for seed = 1, 4 do
	cases[`rulesHoldAfterEveryStepSeed{seed}`] = function()
		local world = run(seed)
		for _, operation in OPERATIONS do
			assert((world.counts[operation.name] or 0) > 50, `{operation.name} was hardly tried`)
		end
		assert((world.counts.revoked or 0) > 0, "no reservation was ever revoked")
	end
end

function cases.sameSeedGivesTheSameBoard()
	local HttpService = game:GetService("HttpService")
	local first, second = run(9), run(9)
	assert(#first.pool.value.raids == #second.pool.value.raids and first.next == second.next)
	assert(HttpService:JSONEncode(first.pool.value.raids) == HttpService:JSONEncode(second.pool.value.raids))
end

return cases
