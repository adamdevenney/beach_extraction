--!strict
-- RaidBoardReport.luau: what a raid server tells its pool: heartbeats, arrivals, departures and closing.
-- Pure, and used like RaidBoard. Only the first server to report for a raid is heard, in the order it numbered its reports.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local Schema = require(script.Parent.RaidBoardSchema)
local State = require(script.Parent.RaidBoardState)

type Board = State.Board
type Outcome = State.Outcome
type Revoked = State.Revoked

export type Report = {
	raidId: string,
	jobId: string,
	revision: number, -- from 1, higher for every new report of this server
	sentAt: number,
	startedAt: number?, -- never changes once set
	mix: { number }, -- everyone the server has admitted and who has not left
	settled: { { ticket: string, userId: number } }, -- seats admitted into `mix` or turned away. Repeated until confirmed
}

export type Seat = { raidId: string, jobId: string, ticket: string, userId: number }

local RaidBoardReport = {}

local function refuse(reason: State.RefuseReason): (Board?, Outcome)
	return nil, { kind = "Refuse", reason = reason }
end

local function isReport(report: Report, now: number): boolean
	if
		not Schema.isId(report.raidId)
		or not Schema.isId(report.jobId)
		or not Schema.isWhole(report.revision)
		or report.revision < 1
		or not Schema.isTime(report.sentAt)
		or not Schema.isTime(now)
		or report.sentAt > now
		or (report.startedAt ~= nil and (not Schema.isTime(report.startedAt) or report.startedAt > report.sentAt))
		or not Schema.isMix(report.mix)
		or not Schema.isList(report.settled)
	then
		return false
	end
	for _, seat in report.settled do
		if type(seat) ~= "table" or not Schema.isId(seat.ticket) or type(seat.userId) ~= "number" then
			return false
		end
	end
	return true
end

-- The newest party that is still complete, or the newest of all when every party has lost a seat already.
local function revokeNewest(board: Board, raid: State.Raid): Revoked
	local ticket = raid.tickets[#raid.tickets]
	for index = #raid.tickets, 1, -1 do
		if not raid.tickets[index].gone then
			ticket = raid.tickets[index]
			break
		end
	end
	local revoked = { ticket = ticket.id, users = State.liveUsers(ticket), party = ticket.users }
	State.spend(board, raid, ticket)
	return revoked
end

-- Heartbeat, arrival and departure. Seats become occupants in the same write, so none is counted twice or freed between.
-- A lapsed raid can still settle its reservations, but is never offered again. The server decides who is in the raid. If that leaves too few places, the newest reservations are revoked and returned.
function RaidBoardReport.report(value: unknown, pool: string, report: Report, now: number): (Board?, Outcome)
	if not isReport(report, now) then
		return refuse("BadRequest")
	end
	local board = Schema.read(value, pool)
	if not board then
		return refuse("Malformed")
	end
	State.expire(board, now)
	local raid = State.findRaid(board, report.raidId)
	if not raid then
		return refuse("NoRaid")
	elseif raid.jobId and raid.jobId ~= report.jobId then
		return refuse("NotOwner")
	elseif report.revision == raid.revision then
		return nil, { kind = "Duplicate" }
	end
	local leaseUntil = report.sentAt + MatchConfig.HEARTBEAT_LEASE_SECONDS
	if report.revision < raid.revision or now >= leaseUntil then
		return refuse("Stale")
	elseif raid.startedAt and report.startedAt ~= raid.startedAt then
		return refuse("Contradictory")
	end
	raid.jobId, raid.revision = report.jobId, report.revision
	raid.leaseUntil = if now < raid.leaseUntil then leaseUntil else raid.leaseUntil
	raid.startedAt, raid.mix = report.startedAt, table.clone(report.mix)
	for _, seat in report.settled do
		local ticket, holder = State.findTicket(board, seat.ticket)
		if ticket and holder == raid then
			State.release(board, raid, ticket, { seat.userId })
		end
	end
	local revoked: { Revoked } = {}
	while State.taken(raid) > MatchConfig.MAX_OCCUPANTS do
		table.insert(revoked, revokeNewest(board, raid))
	end
	State.expire(board, now)
	if not State.findRaid(board, raid.id) then
		return board, { kind = "Retired", revoked = revoked }
	end
	return board, { kind = "Reported", phase = State.phase(raid, now), revoked = revoked }
end

-- The raid takes nobody else. Its open reservations are revoked and returned.
function RaidBoardReport.close(value: unknown, pool: string, raidId: string, jobId: string, now: number): (Board?, Outcome)
	if not Schema.isId(raidId) or not Schema.isId(jobId) or not Schema.isTime(now) then
		return refuse("BadRequest")
	end
	local board = Schema.read(value, pool)
	if not board then
		return refuse("Malformed")
	end
	State.expire(board, now)
	local raid = State.findRaid(board, raidId)
	if not raid then
		return nil, { kind = "Unchanged" }
	elseif raid.jobId ~= jobId then
		return refuse("NotOwner")
	end
	local revoked: { Revoked } = {}
	while #raid.tickets > 0 do
		table.insert(revoked, revokeNewest(board, raid))
	end
	table.remove(board.raids, assert(table.find(board.raids, raid)))
	return board, { kind = "Closed", revoked = revoked }
end

-- Whether this player may still arrive, however long ago the raid stopped being offered. Changes nothing. The server must
-- have reported first, and makes the final decision: it alone knows who has already been in the raid.
function RaidBoardReport.verify(value: unknown, pool: string, seat: Seat, now: number): Outcome
	if
		not Schema.isId(seat.raidId)
		or not Schema.isId(seat.jobId)
		or not Schema.isId(seat.ticket)
		or type(seat.userId) ~= "number"
		or not Schema.isTime(now)
	then
		return { kind = "Refuse", reason = "BadRequest" }
	end
	local board = Schema.read(value, pool)
	if not board then
		return { kind = "Refuse", reason = "Malformed" }
	end
	local ticket, raid = State.findTicket(board, seat.ticket)
	local reason: State.RefuseReason? = nil
	if not ticket or not raid then
		reason = if board.spent[seat.ticket] then "Spent" else "NoTicket"
	elseif raid.id ~= seat.raidId then
		reason = "WrongRaid"
	elseif raid.jobId ~= seat.jobId then
		reason = "NotOwner"
	elseif not table.find(ticket.users, seat.userId) then
		reason = "WrongPlayer"
	elseif now >= ticket.expiresAt then
		reason = "Expired"
	elseif not table.find(State.liveUsers(ticket), seat.userId) then
		reason = "Spent"
	else
		local late = raid.startedAt ~= nil and now >= raid.startedAt + MatchConfig.ADMISSION_SECONDS
		return { kind = "Admissible", arriveBy = ticket.expiresAt, late = late }
	end
	return { kind = "Refuse", reason = reason }
end

return RaidBoardReport
