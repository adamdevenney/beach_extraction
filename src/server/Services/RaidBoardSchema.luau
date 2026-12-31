--!strict
-- RaidBoardSchema.luau: checks identifiers, parties and whole boards before RaidBoardState is trusted with them.
-- Pure. `read` returns a private copy, so the functions that change a board never touch the caller's value.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local State = require(script.Parent.RaidBoardState)

type Raid = State.Raid
type Board = State.Board
type Fields = { [string]: unknown }

local Schema = {}

function Schema.isId(value: unknown): boolean
	return type(value) == "string" and #value <= MatchConfig.MAX_ID_LENGTH and string.match(value, "^[%w%-]+$") ~= nil
end

function Schema.isTime(value: unknown): boolean
	return type(value) == "number" and value >= 0 and value < 1e10 -- ten digits before the point, as RaidBoardState.cost allows
end

function Schema.isWhole(value: unknown): boolean
	return type(value) == "number" and value >= 0 and value < 2 ^ 53 and value % 1 == 0
end

function Schema.isList(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local count = 0
	for _ in value :: Fields do
		count += 1
	end
	return count == #(value :: { unknown })
end

-- Unique and not empty. Studio gives the players of a local multi-client test negative ids.
function Schema.isParty(value: unknown): boolean
	if not Schema.isList(value) then
		return false
	end
	local users = value :: { unknown }
	local seen: { [unknown]: boolean } = {}
	for _, userId in users do
		if type(userId) ~= "number" or userId == 0 or not Schema.isWhole(math.abs(userId)) or seen[userId] then
			return false
		end
		seen[userId] = true
	end
	return #users >= 1 and #users <= MatchConfig.MAX_PARTY
end

function Schema.isMix(value: unknown): boolean
	if not Schema.isList(value) or #(value :: { unknown }) ~= MatchConfig.MAX_PARTY then
		return false
	end
	local total = 0
	for _, count in value :: { unknown } do
		if not Schema.isWhole(count) then
			return false
		end
		total += count :: number
	end
	return total <= MatchConfig.MAX_OCCUPANTS
end

local function isTicket(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local fields = value :: Fields
	if not Schema.isId(fields.id) or not Schema.isTime(fields.expiresAt) or not Schema.isParty(fields.users) then
		return false
	elseif fields.gone == nil then
		return true
	elseif not Schema.isParty(fields.gone) or #(fields.gone :: { number }) >= #(fields.users :: { number }) then
		return false
	end
	for _, position in fields.gone :: { number } do
		if not (fields.users :: { number })[position] then
			return false
		end
	end
	return true
end

local function isRaid(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local fields = value :: Fields
	if
		not Schema.isId(fields.id)
		or not Schema.isTime(fields.createdAt)
		or not Schema.isTime(fields.leaseUntil)
		or (fields.startedAt ~= nil and not Schema.isTime(fields.startedAt))
		or (fields.jobId ~= nil and not Schema.isId(fields.jobId))
		or not Schema.isWhole(fields.revision)
		or (fields.jobId == nil) ~= (fields.revision == 0)
		or (fields.jobId == nil and fields.startedAt ~= nil)
		or not Schema.isMix(fields.mix)
		or not Schema.isList(fields.tickets)
	then
		return false
	end
	for _, ticket in fields.tickets :: { unknown } do
		if not isTicket(ticket) then
			return false
		end
	end
	return State.taken(value :: Raid) <= MatchConfig.MAX_OCCUPANTS
end

local function isBoard(value: unknown, pool: string): boolean
	if type(value) ~= "table" then
		return false
	end
	local fields = value :: Fields
	if fields.pool ~= pool or not Schema.isList(fields.raids) or type(fields.spent) ~= "table" then
		return false
	end
	local raidIds: { [string]: boolean }, ticketIds: { [string]: boolean }, seated: { [number]: boolean } = {}, {}, {}
	for ticketId, expiresAt in fields.spent :: { [unknown]: unknown } do
		if not Schema.isId(ticketId) or not Schema.isTime(expiresAt) then
			return false
		end
		ticketIds[ticketId :: string] = true
	end
	for _, entry in fields.raids :: { unknown } do
		if not isRaid(entry) or raidIds[(entry :: Raid).id] then
			return false
		end
		local raid = entry :: Raid
		raidIds[raid.id] = true
		for _, ticket in raid.tickets do
			if ticketIds[ticket.id] then
				return false
			end
			ticketIds[ticket.id] = true
			for _, userId in State.liveUsers(ticket) do
				if seated[userId] then
					return false
				end
				seated[userId] = true
			end
		end
	end
	return true
end

function Schema.copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for key, child in value do
		result[key] = Schema.copy(child)
	end
	return result
end

-- Nil when the value is not a sound board of this pool. `value` is nil when the pool has never been used.
function Schema.read(value: unknown, pool: string): Board?
	if value == nil then
		return { pool = pool, raids = {}, spent = {} }
	end
	return if isBoard(value, pool) then Schema.copy(value) else nil
end

return Schema
