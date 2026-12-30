--!strict
-- BoardSim.luau: simulated players deploying, travelling, playing and deploying again on one matchmaking pool.
-- A model, not a measurement: every number below is an assumption, and a write takes no time and never conflicts.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local BoardSimStats = require(script.Parent.BoardSimStats)
local RaidBoard = require(Services.RaidBoard)
local RaidBoardReport = require(Services.RaidBoardReport)
local RaidHistory = require(Services.RaidHistory)

local BURST_SECONDS, STAGGER_SECONDS = 5, 300 -- everyone's first deployment falls within this time
local TRAVEL = { 6, 18 }
local SLOW_TRAVEL = { 25, 55 } -- some of these arrive after admission closes, or after their reservation ends
local STAY = { 40, 420 }
local LOBBY = { 5, 40 }
local FAILED, VANISHED, SLOW = 0.03, 0.01, 0.03 -- teleports: cancelled, never heard of again, slow
local LOST_ANSWER, LOST_REPORT, CUT_OFF = 0.02, 0.05, 0.01 -- a server that is cut off plays on without the board
local PATIENCE = 120 -- then the party stops trying
local RETRY_FIRST, RETRY_MOST = 2, 15

export type Options = { seed: number, players: number, seconds: number, burst: boolean, eager: boolean? } -- eager: retry every second
type Member = { userId: number, arrivesAt: number?, leavesAt: number?, history: any }
type Party = {
	members: { Member },
	readyAt: number,
	wantedAt: number?, -- since when this deployment has been wanted
	tries: number,
	request: any, -- the last ticket
	unsure: boolean, -- an answer about it was lost, so it may hold seats
	raidId: string?,
	arriveBy: number,
}
type Server = {
	id: string,
	jobId: string,
	startedAt: number?,
	inside: { [Member]: number },
	settled: { any },
	revision: number,
	peak: number,
	sentAt: number,
	done: boolean,
	cutOff: boolean,
}

local BoardSim = {}

function BoardSim.run(options: Options): BoardSimStats.Stats
	local random = Random.new(options.seed)
	local start = 1798675200
	local now, tickets = start, 0
	local board: any = nil
	local servers: { [string]: Server }, order: { Server } = {}, {}
	local stats = BoardSimStats.new(options.players, options.seconds)

	local function between(range: { number }): number
		return random:NextInteger(range[1], range[2])
	end

	local parties: { Party } = {}
	local count = 0
	while count < options.players do
		local roll = random:NextNumber()
		local size = math.min(if roll < 0.6 then 1 elseif roll < 0.85 then 2 else 3, options.players - count)
		local readyAt = now + random:NextInteger(1, if options.burst then BURST_SECONDS else STAGGER_SECONDS)
		local party: Party =
			{ members = {}, readyAt = readyAt, wantedAt = nil, tries = 0, request = nil, unsure = false, raidId = nil, arriveBy = 0 }
		for _ = 1, size do
			count += 1
			table.insert(party.members, { userId = 10000000000 + count, history = {} })
		end
		table.insert(parties, party)
	end

	local function store(written: any)
		stats.operations[(now - start - 1) // 60 + 1] += 1
		if written then
			board = BoardSimStats.wrote(stats, written, now)
		end
	end

	local function report(server: Server)
		server.sentAt = now
		if server.done or server.cutOff or random:NextNumber() < LOST_REPORT then
			return
		end
		server.revision += 1
		local mix = { 0, 0, 0 }
		for _, size in server.inside do
			mix[size] += 1
		end
		local written, outcome: any = RaidBoardReport.report(board, BoardHelpers.POOL, {
			raidId = server.id,
			jobId = server.jobId,
			revision = server.revision,
			sentAt = now,
			startedAt = server.startedAt,
			mix = mix,
			settled = server.settled,
		}, now)
		store(written)
		server.done = outcome.kind == "Retired" or outcome.reason == "NoRaid"
		for _, lost in outcome.revoked or {} do
			stats.revoked += #lost.users
		end
	end

	local function cancel(request: any, users: { number }?): number
		local cancelled: RaidBoard.Cancellation = { ticket = request.ticket, issuedAt = request.issuedAt, users = users }
		local written, result = RaidBoard.cancel(board, BoardHelpers.POOL, cancelled, now)
		store(written)
		return (result :: any).released or 0
	end

	-- Backing off doubles the wait up to a limit, with jitter so that a crowd does not come back together.
	local function retryLater(party: Party)
		party.tries += 1
		local wait = math.min(RETRY_FIRST * 2 ^ (party.tries - 1), RETRY_MOST) * (0.5 + random:NextNumber())
		party.readyAt = now + if options.eager then 1 else math.ceil(wait)
	end

	local function travel(party: Party, request: any)
		for _, member in party.members do
			local roll = random:NextNumber()
			if roll < FAILED then
				cancel(request, { member.userId })
			elseif roll < FAILED + VANISHED then
				stats.expiredSeats += 1
			else
				member.arrivesAt = now + between(if roll > 1 - SLOW then SLOW_TRAVEL else TRAVEL)
			end
		end
	end

	-- An unsure ticket is repeated until it expires. One that was refused holds nothing, and a new one gets the full 45s.
	-- A new wish first cancels whatever is left of the old ticket.
	local function currentRequest(party: Party): any
		local old = party.request
		local isLive = old ~= nil and now < old.issuedAt + 45
		if isLive and party.unsure then
			return old
		elseif isLive and not party.wantedAt then
			stats.expiredSeats -= cancel(old)
		end
		tickets += 1
		party.unsure = false
		return BoardHelpers.request(tickets, {}, now)
	end

	local function deploy(party: Party)
		local request = currentRequest(party)
		party.request, party.wantedAt = request, party.wantedAt or now
		local played: { [string]: boolean } = {}
		table.clear(request.members)
		for _, member in party.members do
			stats.asked[member.userId] = true
			member.history = RaidHistory.live(member.history, now)
			table.insert(request.members, { userId = member.userId, played = member.history })
			for _, entry in member.history do
				played[entry.raidId] = true
			end
		end
		local size = #party.members
		local joinable = BoardHelpers.couldJoin(board, size, played, now)
		local before = board
		local written, outcome: any = RaidBoard.allocate(board, BoardHelpers.POOL, request, now)
		store(written)
		stats.requests += 1
		if outcome.kind ~= "Reserved" then
			BoardSimStats.count(stats.refused, outcome.reason)
			BoardSimStats.rejected(stats, RaidBoard.expire(before, BoardHelpers.POOL, now) or before, request, joinable, outcome.cost)
			retryLater(party)
			if now - (party.wantedAt :: number) >= PATIENCE then
				party.readyAt = math.huge
				stats.gaveUp += size
			end
			return
		elseif outcome.repeated then
			stats.repeats += 1
		else
			stats.reservedSeats += size
			stats.created += if outcome.created then 1 else 0
			stats.unnecessary += if outcome.created and joinable then 1 else 0
			stats.splits += if #outcome.users ~= size then 1 else 0
			stats.reentries += if played[outcome.raidId] then 1 else 0
		end
		if random:NextNumber() < LOST_ANSWER then
			party.unsure = true
			retryLater(party)
			return
		end
		for _, member in party.members do
			stats.allocated[member.userId] = true
		end
		table.insert(stats.delays, now - (party.wantedAt :: number))
		party.raidId, party.arriveBy, party.wantedAt, party.tries, party.unsure = outcome.raidId, outcome.arriveBy, nil, 0, false
		travel(party, request)
	end

	local function arrive(party: Party, member: Member, raidId: string)
		member.arrivesAt = nil
		if not servers[raidId] then
			servers[raidId] = {
				id = raidId,
				jobId = BoardHelpers.id("10b", tickets),
				startedAt = nil,
				inside = {},
				settled = {},
				revision = 0,
				peak = 0,
				sentAt = now,
				done = false,
				cutOff = false,
			}
			table.insert(order, servers[raidId])
			report(servers[raidId])
		end
		local server = servers[raidId]
		local admitted, late = now < party.arriveBy, false
		if not server.cutOff then
			local seat = { raidId = raidId, jobId = server.jobId, ticket = party.request.ticket, userId = member.userId }
			local answer: any = RaidBoardReport.verify(board, BoardHelpers.POOL, seat, now)
			stats.reads += 1
			if answer.reason == "NotOwner" then
				report(server) -- the first report was lost, so this server is not known yet
				member.arrivesAt = now + 1
				return
			end
			admitted, late = answer.kind == "Admissible", answer.late == true
		end
		local inside = BoardSimStats.size(server.inside)
		table.insert(server.settled, { ticket = party.request.ticket, userId = member.userId })
		if admitted and inside < 12 then
			local startedAt = server.startedAt or now
			stats.started += if server.startedAt then 0 else 1
			stats.arrived += 1
			stats.late += if late then 1 else 0
			server.startedAt = startedAt
			server.inside[member] = #party.members
			stats.peaks += if inside + 1 > server.peak then 1 else 0
			server.peak = math.max(server.peak, inside + 1)
			member.leavesAt = math.min(now + between(STAY), startedAt + 480)
			member.history = assert(RaidHistory.record(member.history, raidId, startedAt, now), "the history overflowed")
		else
			stats.turnedAway += 1
			stats.expiredSeats += if now >= party.arriveBy then 1 else 0
		end
		report(server)
	end

	local function step(party: Party)
		local raidId = party.raidId
		if not raidId then
			if now >= party.readyAt then
				deploy(party)
			end
			return
		end
		local busy = false
		for _, member in party.members do
			if member.arrivesAt and now >= member.arrivesAt then
				arrive(party, member, raidId)
			elseif member.leavesAt and now >= member.leavesAt then
				member.leavesAt = nil
				servers[raidId].inside[member] = nil
				report(servers[raidId])
			end
			busy = busy or member.arrivesAt ~= nil or member.leavesAt ~= nil
		end
		if not busy then
			party.raidId = nil
			party.readyAt = now + between(LOBBY)
		end
	end

	for second = 1, options.seconds do
		now += 1
		for _, party in parties do
			step(party)
		end
		for _, server in order do
			if not server.done and not server.cutOff and now - server.sentAt >= 15 then
				server.cutOff = random:NextNumber() < CUT_OFF
				report(server)
			end
		end
		if second % 30 == 0 then
			task.wait()
		end
	end
	for _, party in parties do
		stats.waiting += if party.wantedAt and party.readyAt < math.huge then #party.members else 0
	end
	return stats
end

return BoardSim
