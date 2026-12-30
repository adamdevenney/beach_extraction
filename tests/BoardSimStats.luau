--!strict
-- BoardSimStats.luau: what BoardSim counts, and how it is printed.

local HttpService = game:GetService("HttpService")
local BoardHelpers = require(script.Parent.BoardHelpers)

export type Stats = {
	players: number,
	seconds: number,
	asked: { [number]: boolean }, -- players who wanted to deploy at least once
	allocated: { [number]: boolean },
	gaveUp: number, -- players who ran out of patience
	waiting: number, -- players still trying when the simulation ended
	requests: number,
	repeats: number, -- answered with a reservation that already existed
	refused: { [string]: number },
	delays: { number }, -- from wanting to deploy to knowing the raid, per party
	reservedSeats: number,
	expiredSeats: number,
	revoked: number,
	arrived: number,
	late: number, -- arrived on a reservation after standard admission had closed
	turnedAway: number,
	created: number,
	started: number,
	peaks: number, -- the most players at once in each started raid, added up
	unnecessary: number,
	splits: number,
	reentries: number,
	broken: { [string]: number }, -- rules found broken in a written board
	operations: { number }, -- UpdateAsync calls in each minute
	reads: number,
	largest: number, -- JSON bytes of the largest board written
	mostRaids: number,
	rejectedCost: number,
	rejectedBytes: number, -- JSON bytes of the largest board refused with BoardFull
}

local BoardSimStats = {}

function BoardSimStats.new(players: number, seconds: number): Stats
	return {
		players = players,
		seconds = seconds,
		asked = {},
		allocated = {},
		gaveUp = 0,
		waiting = 0,
		requests = 0,
		repeats = 0,
		refused = {},
		delays = {},
		reservedSeats = 0,
		expiredSeats = 0,
		revoked = 0,
		arrived = 0,
		late = 0,
		turnedAway = 0,
		created = 0,
		started = 0,
		peaks = 0,
		unnecessary = 0,
		splits = 0,
		reentries = 0,
		broken = {},
		operations = table.create(math.ceil(seconds / 60), 0),
		reads = 0,
		largest = 0,
		mostRaids = 0,
		rejectedCost = 0,
		rejectedBytes = 0,
	}
end

function BoardSimStats.count(tally: { [string]: number }, name: string)
	tally[name] = (tally[name] or 0) + 1
end

-- Returns the board as MemoryStore would hand it back.
function BoardSimStats.wrote(stats: Stats, board: any, now: number): any
	local json = HttpService:JSONEncode(board)
	local problem = BoardHelpers.problem(board, now)
	if problem then
		BoardSimStats.count(stats.broken, problem)
	end
	stats.largest = math.max(stats.largest, #json)
	stats.mostRaids = math.max(stats.mostRaids, #board.raids)
	return HttpService:JSONDecode(json)
end

-- `board` has nothing expired in it. The refused party would have added a ticket, and a raid unless it could join one.
function BoardSimStats.rejected(stats: Stats, board: any, request: any, joinable: boolean, cost: number?)
	if not cost or cost <= stats.rejectedCost then
		return
	end
	local users = {}
	for _, member in request.members do
		table.insert(users, member.userId)
	end
	local bytes = #HttpService:JSONEncode(board)
		+ #HttpService:JSONEncode({ id = request.ticket, expiresAt = request.issuedAt + 45, users = users })
		+ 1
	if not joinable then
		local time = request.issuedAt
		local raid = { id = request.newRaidId, createdAt = time, leaseUntil = time, revision = 0, mix = { 0, 0, 0 }, tickets = {} }
		bytes += #HttpService:JSONEncode(raid) + 1
	end
	stats.rejectedCost, stats.rejectedBytes = cost, bytes
end

function BoardSimStats.total(tally: { [any]: number }): number
	local total = 0
	for _, number in tally do
		total += number
	end
	return total
end

function BoardSimStats.size(set: { [any]: any }): number
	local total = 0
	for _ in set do
		total += 1
	end
	return total
end

function BoardSimStats.percentile(values: { number }, share: number): number
	local sorted = table.clone(values)
	table.sort(sorted)
	return if #sorted == 0 then 0 else sorted[math.max(1, math.ceil(#sorted * share))]
end

function BoardSimStats.describe(name: string, stats: Stats): string
	local refused = {}
	for reason, total in stats.refused do
		table.insert(refused, `{reason} {total}`)
	end
	local operations = BoardSimStats.total(stats.operations)
	return table.concat({
		`[BoardSim] {name}, {stats.seconds}s: asked {BoardSimStats.size(stats.asked)}, allocated {BoardSimStats.size(stats.allocated)}`,
		`gave up {stats.gaveUp}, still waiting {stats.waiting}, requests {stats.requests} ({stats.repeats} repeats)`,
		`refused [{table.concat(refused, " ")}]`,
		`delay {BoardSimStats.percentile(stats.delays, 0.5)}s median {BoardSimStats.percentile(stats.delays, 0.95)}s p95`,
		`raids {stats.created} created {stats.started} started`,
		string.format(
			"%.1f arrivals and %.1f at once per raid",
			stats.arrived / math.max(stats.started, 1),
			stats.peaks / math.max(stats.started, 1)
		),
		`arrived {stats.arrived} ({stats.late} late), turned away {stats.turnedAway}`,
		string.format("expired %.1f%% of %d seats", stats.expiredSeats / math.max(stats.reservedSeats, 1) * 100, stats.reservedSeats),
		`revoked {stats.revoked}`,
		string.format("board %d bytes %d raids", stats.largest, stats.mostRaids),
		`rejected {stats.rejectedBytes} bytes costing {stats.rejectedCost}`,
		string.format(
			"%.0f updates a minute, %d at most, %d reads",
			operations / stats.seconds * 60,
			math.max(0, unpack(stats.operations)),
			stats.reads
		),
		`splits {stats.splits} re-entries {stats.reentries} unnecessary {stats.unnecessary} broken {BoardSimStats.total(stats.broken)}`,
	}, ", ")
end

return BoardSimStats
