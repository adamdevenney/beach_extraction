--!strict
-- MatchRequest.luau: one party's wish to deploy: its phases, and which of them may follow which.
-- Pure. Every change of phase makes a new generation, so work begun in an earlier one can tell that it is out of date.

local RaidBoard = require(script.Parent.RaidBoard)

-- A player without a request is idle. Who has to see to the seats:
export type Phase =
	"Searching" -- the search, which holds nothing except while a call is under way
	| "Resolving" -- the search, which may hold seats and must find out
	| "Reserved" -- Matchmaker, until `take`
	| "HandedOff" -- whoever took them
	| "Cancelling" -- MatchRelease
	| "Cancelled" -- nobody from here on
	| "Expired"
	| "Failed"

export type Reason =
	"Requested"
	| "MemberLeft"
	| "TeleportFailed"
	| "Closing" -- this server is
	| "Full"
	| "Unavailable" -- the board cannot be reached or read
	| "HeldElsewhere" -- a member still has seats from another request, perhaps on another server
	| "Lost" -- the ticket ended before its answer came
	| "TimedOut"
	| "RaidGone"
	| "Revoked"
	| "TooLate" -- not enough time left to travel
	| "TooManyRecentRaids"
	| "HistoryUnavailable" -- a member's profile is not loaded here, or its history cannot be read
	| "Internal"

export type Reservation = {
	requestId: string,
	ticket: string,
	issuedAt: number,
	raidId: string,
	users: { number },
	arriveBy: number, -- UTC. Also when a profile offered for this deployment must expire
}

export type Request = {
	id: string,
	destinationId: string,
	users: { number }, -- never changes
	phase: Phase,
	generation: number,
	startedAt: number, -- on the measuring clock
	ask: RaidBoard.Request?, -- the ticket being tried. Repeated exactly while there is any doubt about it
	exposed: boolean, -- that ticket was sent, and nothing shows yet that it holds no seats
	reservation: Reservation?,
	returning: { [number]: boolean }, -- after the hand-over: players whose seats are being given back
	travelled: boolean, -- after the hand-over: somebody left this server with a seat
	reason: Reason?,
	retryAfter: number?, -- seconds
}

-- A copy for others to keep.
export type View = {
	id: string,
	destinationId: string,
	users: { number },
	phase: Phase,
	reason: Reason?,
	retryAfter: number?,
	arriveBy: number?,
}

local NEXT: { [Phase]: { Phase } } = {
	Searching = { "Resolving", "Reserved", "Cancelling", "Cancelled", "Failed" },
	Resolving = { "Searching", "Reserved", "Cancelling", "Failed" },
	Reserved = { "HandedOff", "Cancelling", "Expired" },
	HandedOff = { "Cancelled", "Expired" },
	Cancelling = { "Cancelled", "Failed" },
	Cancelled = {},
	Expired = {},
	Failed = {},
}

local MatchRequest = {}

function MatchRequest.new(id: string, destinationId: string, users: { number }, startedAt: number): Request
	return {
		id = id,
		destinationId = destinationId,
		users = table.clone(users),
		phase = "Searching",
		generation = 1,
		startedAt = startedAt,
		ask = nil,
		exposed = false,
		reservation = nil,
		returning = {},
		travelled = false,
		reason = nil,
		retryAfter = nil,
	}
end

function MatchRequest.move(request: Request, phase: Phase)
	assert(table.find(NEXT[request.phase], phase), `a request cannot go from {request.phase} to {phase}`)
	request.phase = phase
	request.generation += 1
end

-- Before the seats are handed over. Giving up is still up to this server alone.
function MatchRequest.isPending(request: Request): boolean
	return request.phase == "Searching" or request.phase == "Resolving" or request.phase == "Reserved"
end

function MatchRequest.isFor(request: Request, destinationId: string, users: { number }): boolean
	for _, userId in users do
		if not table.find(request.users, userId) then
			return false
		end
	end
	return request.destinationId == destinationId and #users == #request.users
end

function MatchRequest.copy(reservation: Reservation): Reservation
	local copy = table.clone(reservation)
	copy.users = table.clone(reservation.users)
	return copy
end

function MatchRequest.view(request: Request): View
	return {
		id = request.id,
		destinationId = request.destinationId,
		users = table.clone(request.users),
		phase = request.phase,
		reason = request.reason,
		retryAfter = request.retryAfter,
		arriveBy = if request.reservation then request.reservation.arriveBy else nil,
	}
end

return MatchRequest
