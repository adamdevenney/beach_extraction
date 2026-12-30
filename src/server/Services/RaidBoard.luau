--!strict
-- RaidBoard.luau: what a lobby does with a pool: reserve and cancel seats. Each function is the body of one UpdateAsync.
-- Pure: they return the board to write, or nil to write nothing, and an outcome. Run them again on whatever is stored now.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local RaidHistory = require(script.Parent.RaidHistory)
local RaidRanking = require(script.Parent.RaidRanking)
local Schema = require(script.Parent.RaidBoardSchema)
local State = require(script.Parent.RaidBoardState)

export type Board = State.Board
export type Outcome = State.Outcome

export type Request = {
	ticket: string, -- new for every deployment attempt, and the same when that attempt is repeated
	issuedAt: number, -- when the ticket was made. Unchanged by repeats
	newRaidId: string, -- used only if a raid has to be created. Never used before
	members: { { userId: number, played: { RaidHistory.Played } } },
}

export type Cancellation = {
	ticket: string,
	issuedAt: number,
	users: { number }?, -- nil gives back every seat, and also blocks a reservation that has not landed yet
}

local RaidBoard = {}

local function refuse(reason: State.RefuseReason): (Board?, Outcome)
	return nil, { kind = "Refuse", reason = reason }
end

-- The key of the pool this party belongs to. Nil when that destination cannot be played.
function RaidBoard.pool(destinationId: string, protocolVersion: number, matchmakingType: string): string?
	if
		not MatchConfig.DESTINATIONS[destinationId]
		or not Schema.isWhole(protocolVersion)
		or protocolVersion < 1
		or string.match(matchmakingType, "^%a+$") == nil
	then
		return nil
	end
	return `{destinationId}:{protocolVersion}:{matchmakingType}`
end

local function isRequest(request: Request, now: number): boolean
	if
		not Schema.isId(request.ticket)
		or not Schema.isId(request.newRaidId)
		or not Schema.isTime(request.issuedAt)
		or not Schema.isTime(now)
		or request.issuedAt > now
		or not Schema.isList(request.members)
	then
		return false
	end
	local users: { unknown } = {}
	for _, member in request.members do
		if type(member) ~= "table" or type(member.userId) ~= "number" or not Schema.isList(member.played) then
			return false
		end
		for _, played in member.played do
			if type(played) ~= "table" or not Schema.isId(played.raidId) or not Schema.isTime(played.expiresAt) then
				return false
			end
		end
		table.insert(users, member.userId)
	end
	return Schema.isParty(users)
end

local function sameParty(a: { number }, b: { number }): boolean
	for _, userId in a do
		if not table.find(b, userId) then
			return false
		end
	end
	return #a == #b
end

local function reserved(raid: State.Raid, ticket: State.Ticket, now: number, created: boolean, repeated: boolean): Outcome
	return {
		kind = "Reserved",
		raidId = raid.id,
		created = created,
		repeated = repeated,
		users = State.liveUsers(ticket),
		arriveBy = ticket.expiresAt,
		live = now < raid.leaseUntil,
	}
end

local function holdsSeat(board: Board, users: { number }): boolean
	for _, raid in board.raids do
		for _, ticket in raid.tickets do
			for _, userId in State.liveUsers(ticket) do
				if table.find(users, userId) then
					return true
				end
			end
		end
	end
	return false
end

-- Seats the whole party in the best raid it may join, or in a new Starting raid when there is none.
function RaidBoard.allocate(value: unknown, pool: string, request: Request, now: number): (Board?, Outcome)
	if not isRequest(request, now) then
		return refuse("BadRequest")
	end
	local board = Schema.read(value, pool)
	if not board then
		return refuse("Malformed")
	end
	State.expire(board, now)
	local expiresAt = request.issuedAt + MatchConfig.SEAT_SECONDS
	local users, played = {}, {} :: { [string]: boolean }
	local tooMany = false
	for _, member in request.members do
		table.insert(users, member.userId)
		local recent = RaidHistory.live(member.played, now)
		tooMany = tooMany or #recent >= MatchConfig.MAX_PLAYED
		for _, entry in recent do
			played[entry.raidId] = true
		end
	end
	local held, heldIn = State.findTicket(board, request.ticket)
	if held and heldIn then
		if held.expiresAt ~= expiresAt or not sameParty(held.users, users) then
			return refuse("Contradictory")
		end
		return nil, reserved(heldIn, held, now, false, true)
	elseif board.spent[request.ticket] then
		return refuse("Spent")
	elseif now >= expiresAt then
		return refuse("Expired")
	elseif holdsSeat(board, users) then
		return refuse("AlreadyReserved")
	elseif tooMany then
		return refuse("TooManyRecentRaids")
	end
	local chosen = RaidRanking.choose(board.raids, #users, played, now)
	local raid: State.Raid = chosen
		or {
			id = request.newRaidId,
			createdAt = now,
			leaseUntil = now + MatchConfig.STARTING_LEASE_SECONDS,
			revision = 0,
			mix = table.create(MatchConfig.MAX_PARTY, 0),
			tickets = {},
		}
	if not chosen then
		if State.findRaid(board, raid.id) or played[raid.id] then
			return refuse("RaidIdInUse")
		end
		table.insert(board.raids, raid)
	end
	local ticket: State.Ticket = { id = request.ticket, expiresAt = expiresAt, users = users }
	table.insert(raid.tickets, ticket)
	local cost = State.cost(board)
	if cost > MatchConfig.MAX_BOARD_BYTES then
		return nil, { kind = "Refuse", reason = "BoardFull", cost = cost }
	end
	return board, reserved(raid, ticket, now, chosen == nil, false)
end

-- Gives seats back. Named by the ticket, so a late one cannot touch a newer reservation of the same players.
function RaidBoard.cancel(value: unknown, pool: string, request: Cancellation, now: number): (Board?, Outcome)
	local users = request.users
	if
		not Schema.isId(request.ticket)
		or not Schema.isTime(request.issuedAt)
		or not Schema.isTime(now)
		or request.issuedAt > now
		or (users ~= nil and not Schema.isParty(users))
	then
		return refuse("BadRequest")
	end
	local board = Schema.read(value, pool)
	if not board then
		return refuse("Malformed")
	end
	State.expire(board, now)
	local expiresAt = request.issuedAt + MatchConfig.SEAT_SECONDS
	local ticket, raid = State.findTicket(board, request.ticket)
	if not ticket or not raid then
		if board.spent[request.ticket] or now >= expiresAt then
			return nil, { kind = "Unchanged" }
		elseif users then
			return refuse("NoTicket")
		end
		board.spent[request.ticket] = expiresAt
		local cost = State.cost(board)
		if cost > MatchConfig.MAX_CANCEL_BYTES then
			return nil, { kind = "Refuse", reason = "BoardFull", cost = cost }
		end
		return board, { kind = "Cancelled", released = 0, raidRemoved = false }
	elseif ticket.expiresAt ~= expiresAt then
		return refuse("Contradictory")
	end
	for _, userId in users or {} do
		if not table.find(ticket.users, userId) then
			return refuse("WrongPlayer")
		end
	end
	local released = State.release(board, raid, ticket, users or ticket.users)
	if released == 0 then
		return nil, { kind = "Unchanged" }
	end
	if not raid.startedAt and State.taken(raid) == 0 then
		table.remove(board.raids, assert(table.find(board.raids, raid)))
	end
	State.expire(board, now)
	return board, { kind = "Cancelled", released = released, raidRemoved = State.findRaid(board, raid.id) == nil }
end

-- Every other operation does this first. On its own it only makes the stored value smaller.
function RaidBoard.expire(value: unknown, pool: string, now: number): (Board?, Outcome)
	if not Schema.isTime(now) then
		return refuse("BadRequest")
	end
	local board = Schema.read(value, pool)
	if not board then
		return refuse("Malformed")
	elseif State.expire(board, now) then
		return board, { kind = "Expired" }
	end
	return nil, { kind = "Unchanged" }
end

return RaidBoard
