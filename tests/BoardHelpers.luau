--!strict
-- BoardHelpers.luau: builds matchmaking requests and applies them to a board, as one UpdateAsync after another would.
-- Every step checks the board it wrote and that the stored value was left alone.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local MatchConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MatchConfig)
local RaidBoard = require(Services.RaidBoard)
local RaidBoardReport = require(Services.RaidBoardReport)

local BoardHelpers = {}

BoardHelpers.POOL = "SunBleachedResort:1:Default"

export type Pool = { value: any, name: string }

function BoardHelpers.pool(): Pool
	return { value = nil, name = BoardHelpers.POOL }
end

-- As long as a real GUID, and different for every kind and number.
function BoardHelpers.id(kind: string, number: number): string
	return string.format("%s-0000-4000-8000-%012X", string.sub(kind .. "00000000", 1, 8), number)
end

local function seatsOf(ticket: any): number
	return #ticket.users - #(ticket.gone or {})
end

-- Written apart from the board's own code. Returns the first broken rule.
function BoardHelpers.problem(board: any, now: number): string?
	local users: { [number]: boolean }, tickets: { [string]: boolean }, raids: { [string]: boolean } = {}, {}, {}
	for ticketId, expiresAt in board.spent do
		tickets[ticketId] = true
		if now >= expiresAt then
			return "expired spent ticket"
		end
	end
	for _, raid in board.raids do
		local taken = raid.mix[1] + raid.mix[2] + raid.mix[3]
		if raids[raid.id] then
			return "duplicate raid"
		elseif #raid.tickets == 0 and (now >= raid.leaseUntil or (raid.startedAt and now >= raid.startedAt + 75)) then
			return "useless raid"
		end
		raids[raid.id] = true
		for _, ticket in raid.tickets do
			taken += seatsOf(ticket)
			if tickets[ticket.id] then
				return "duplicate ticket"
			elseif seatsOf(ticket) < 1 then
				return "empty ticket"
			elseif now >= ticket.expiresAt then
				return "expired ticket"
			end
			tickets[ticket.id] = true
			for position, userId in ticket.users do
				if not table.find(ticket.gone or {}, position) then
					if users[userId] then
						return "player holds two seats"
					end
					users[userId] = true
				end
			end
		end
		if taken > 12 then
			return "over capacity"
		end
	end
	if #HttpService:JSONEncode(board) > MatchConfig.MAX_CANCEL_BYTES then
		return "over the storage limit"
	end
	return nil
end

-- Also written apart from the board's own code: could these players have joined a raid that was already there?
function BoardHelpers.couldJoin(board: any, partySize: number, played: { [string]: boolean }, now: number): boolean
	for _, raid in if board then board.raids else {} do
		local taken = raid.mix[1] + raid.mix[2] + raid.mix[3]
		for _, ticket in raid.tickets do
			taken += if now < ticket.expiresAt then seatsOf(ticket) else 0
		end
		local advertised = now < raid.leaseUntil and (not raid.startedAt or now < raid.startedAt + 75)
		if advertised and taken + partySize <= 12 and not played[raid.id] then
			return true
		end
	end
	return false
end

-- Stores what the operation returns, through JSON as MemoryStore would.
function BoardHelpers.apply(pool: Pool, now: number, operation: (any) -> (any, any)): any
	local before = HttpService:JSONEncode(pool.value or {})
	local written, outcome = operation(pool.value)
	assert(HttpService:JSONEncode(pool.value or {}) == before, "the stored value was changed in place")
	if written then
		local problem = BoardHelpers.problem(written, now)
		assert(not problem, problem)
		pool.value = HttpService:JSONDecode(HttpService:JSONEncode(written))
	end
	return outcome
end

-- `changes` replaces fields. `played` applies to every member.
function BoardHelpers.request(number: number, users: { number }, issuedAt: number, changes: { [string]: any }?, played: any?): any
	local members = {}
	for _, userId in users do
		table.insert(members, { userId = userId, played = played or {} })
	end
	local request: any = {
		ticket = BoardHelpers.id("71c4e7", number),
		issuedAt = issuedAt,
		newRaidId = BoardHelpers.id("4a1d", number),
		members = members,
	}
	for key, value in changes or {} do
		request[key] = value
	end
	return request
end

function BoardHelpers.allocate(pool: Pool, request: any, now: number): any
	return BoardHelpers.apply(pool, now, function(value)
		local written, outcome = RaidBoard.allocate(value, pool.name, request, now)
		assert(not written or #HttpService:JSONEncode(written) <= MatchConfig.MAX_BOARD_BYTES, "reserved past the storage limit")
		return written, outcome
	end)
end

function BoardHelpers.cancel(pool: Pool, request: any, now: number, users: { number }?): any
	return BoardHelpers.apply(pool, now, function(value)
		return RaidBoard.cancel(value, pool.name, { ticket = request.ticket, issuedAt = request.issuedAt, users = users }, now)
	end)
end

function BoardHelpers.report(pool: Pool, raidId: string, revision: number, now: number, changes: { [string]: any }?): any
	local report: any = { raidId = raidId, jobId = "job", revision = revision, sentAt = now, mix = { 0, 0, 0 }, settled = {} }
	for key, value in changes or {} do
		report[key] = value
	end
	return BoardHelpers.apply(pool, now, function(value)
		return RaidBoardReport.report(value, pool.name, report, now)
	end)
end

function BoardHelpers.verify(pool: Pool, raidId: string, ticket: string, userId: number, now: number, jobId: string?): any
	return RaidBoardReport.verify(pool.value, pool.name, { raidId = raidId, jobId = jobId or "job", ticket = ticket, userId = userId }, now)
end

function BoardHelpers.raid(pool: Pool, raidId: string): any
	for _, raid in if pool.value then pool.value.raids else {} do
		if raid.id == raidId then
			return raid
		end
	end
	return nil
end

function BoardHelpers.expect(outcome: any, expected: string): any
	local actual = outcome.reason or outcome.kind
	assert(actual == expected, `expected {expected}, got {actual}`)
	return outcome
end

return BoardHelpers
