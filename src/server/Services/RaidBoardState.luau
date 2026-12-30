--!strict
-- RaidBoardState.luau: the saved form of one matchmaking pool, how it is counted, and how seats and raids leave it.
-- Pure. Functions given a board or raid change it, so pass only the copy from RaidBoardSchema.read.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))

-- One party's reservation.
export type Ticket = {
	id: string,
	expiresAt: number, -- already expired at exactly this time, like every time here
	users: { number }, -- the whole party, as first reserved
	gone: { number }?, -- positions in `users` whose seat was cancelled or used. Positions keep the board small
}

export type Raid = {
	id: string,
	createdAt: number, -- when a lobby reserved the first seat
	startedAt: number?, -- when the first player reached the beach. Nil while Starting
	leaseUntil: number, -- the server may be gone after this. Never renewed once it has passed
	jobId: string?, -- the only server whose reports count. Nil until its first one
	revision: number, -- of the last report applied
	mix: { number }, -- players in the raid who came alone, in pairs and in threes
	tickets: { Ticket },
}

export type Board = {
	pool: string,
	raids: { Raid },
	spent: { [string]: number }, -- ticket ids that must not reserve again, until they expire
}

-- Unlisted: offered to nobody, for good. It stays on the board only while someone still holds a reservation for it.
export type Phase = "Starting" | "Open" | "Unlisted"

export type RefuseReason =
	"BadRequest"
	| "Malformed" -- the stored value is not a sound board of this pool
	| "Expired"
	| "Spent" -- every seat of this ticket was used, cancelled or lost with its raid
	| "Contradictory"
	| "AlreadyReserved" -- a member holds a seat under another ticket
	| "TooManyRecentRaids"
	| "RaidIdInUse"
	| "BoardFull"
	| "NoTicket"
	| "WrongPlayer"
	| "WrongRaid"
	| "NoRaid" -- nobody holds a reservation for it either
	| "NotOwner"
	| "Stale"

-- `users` lost their seats. Anyone else in `party` had already used or given back theirs.
export type Revoked = { ticket: string, users: { number }, party: { number } }

export type Outcome =
	{ kind: "Reserved", raidId: string, created: boolean, repeated: boolean, users: { number }, arriveBy: number, live: boolean }
	| { kind: "Cancelled", released: number, raidRemoved: boolean }
	| { kind: "Admissible", arriveBy: number, late: boolean } -- late: after standard admission
	| { kind: "Reported", phase: Phase, revoked: { Revoked } }
	| { kind: "Retired", revoked: { Revoked } } -- unlisted, and nobody is still expected. No more reports are needed
	| { kind: "Duplicate" }
	| { kind: "Closed", revoked: { Revoked } }
	| { kind: "Expired" }
	| { kind: "Unchanged" }
	| { kind: "Refuse", reason: RefuseReason, cost: number? } -- cost: with BoardFull, what was refused

local BOARD_BYTES = #'{"pool":"","raids":[],"spent":{}}'
local SPENT_BYTES = #'"":,'
local TICKET_BYTES = #'{"id":"","expiresAt":,"users":[],"gone":[1,2]},'
local RAID_BYTES = #'{"id":"","createdAt":,"startedAt":,"leaseUntil":,"jobId":"","revision":,"mix":[12,12,12],"tickets":[]},'
	+ 2 * #"1798675200.1234567"
	+ MatchConfig.MAX_ID_LENGTH
	+ #"9007199254740991"

local State = {}

function State.liveUsers(ticket: Ticket): { number }
	local live = {}
	for position, userId in ticket.users do
		if not ticket.gone or not table.find(ticket.gone, position) then
			table.insert(live, userId)
		end
	end
	return live
end

function State.occupants(raid: Raid): number
	local total = 0
	for _, count in raid.mix do
		total += count
	end
	return total
end

function State.reserved(raid: Raid): number
	local total = 0
	for _, ticket in raid.tickets do
		total += #State.liveUsers(ticket)
	end
	return total
end

function State.taken(raid: Raid): number
	return State.occupants(raid) + State.reserved(raid)
end

-- Only whether the raid may be offered. It says nothing about reservations already made.
function State.phase(raid: Raid, now: number): Phase
	if now >= raid.leaseUntil then
		return "Unlisted"
	elseif not raid.startedAt then
		return "Starting"
	end
	return if now < raid.startedAt + MatchConfig.ADVERTISE_SECONDS then "Open" else "Unlisted"
end

-- The longest a JSON encoder writes this number.
local function digits(value: number): number
	return #string.format("%.17g", value)
end

-- Never less than the length of the board as JSON, now or after any report, arrival or cancellation. What cannot change is
-- counted as it is, and what can still grow or appear at its longest.
function State.cost(board: Board): number
	local total = BOARD_BYTES + #board.pool
	for ticketId, expiresAt in board.spent do
		total += SPENT_BYTES + #ticketId + digits(expiresAt)
	end
	for _, raid in board.raids do
		total += RAID_BYTES + #raid.id + digits(raid.createdAt)
		for _, ticket in raid.tickets do
			total += TICKET_BYTES + #ticket.id + digits(ticket.expiresAt)
			for _, userId in ticket.users do
				total += 1 + digits(userId)
			end
		end
	end
	return total
end

function State.findRaid(board: Board, raidId: string): Raid?
	for _, raid in board.raids do
		if raid.id == raidId then
			return raid
		end
	end
	return nil
end

function State.findTicket(board: Board, ticketId: string): (Ticket?, Raid?)
	for _, raid in board.raids do
		for _, ticket in raid.tickets do
			if ticket.id == ticketId then
				return ticket, raid
			end
		end
	end
	return nil, nil
end

-- A ticket nobody is using any more is remembered only by its id.
function State.spend(board: Board, raid: Raid, ticket: Ticket)
	table.remove(raid.tickets, assert(table.find(raid.tickets, ticket)))
	board.spent[ticket.id] = ticket.expiresAt
end

-- Returns how many seats this call gave back.
function State.release(board: Board, raid: Raid, ticket: Ticket, users: { number }): number
	local gone, released = ticket.gone or {}, 0
	for _, userId in users do
		local position = table.find(ticket.users, userId)
		if position and not table.find(gone, position) then
			table.insert(gone, position)
			released += 1
		end
	end
	ticket.gone = if #gone > 0 then gone else nil
	if #gone == #ticket.users then
		State.spend(board, raid, ticket)
	end
	return released
end

-- Changes `board`. Returns whether anything had expired. Safe to repeat. A valid reservation always keeps its raid.
function State.expire(board: Board, now: number): boolean
	local changed = false
	for raidIndex = #board.raids, 1, -1 do
		local raid = board.raids[raidIndex]
		for index = #raid.tickets, 1, -1 do
			if now >= raid.tickets[index].expiresAt then
				table.remove(raid.tickets, index)
				changed = true
			end
		end
		if #raid.tickets == 0 and State.phase(raid, now) == "Unlisted" then
			table.remove(board.raids, raidIndex)
			changed = true
		end
	end
	for ticketId, expiresAt in table.clone(board.spent) do
		if now >= expiresAt then
			board.spent[ticketId] = nil
			changed = true
		end
	end
	return changed
end

return State
