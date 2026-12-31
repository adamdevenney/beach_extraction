--!strict
-- RaidCycle.luau: the one raid shared by everyone on this server: its clock, admission and timeline events.
-- Knows players only by UserId. Items and results belong to each player's own raidId. Repeating: a new raid follows each
-- one. Dedicated: a single raid whose id comes from the matchmaking board, entered by reservation and never replaced.

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))
local Clock = require(script.Parent.Clock)

-- Pending holds a place while deploying. Finished stays until the raid ends, so nobody enters the same raid twice.
type Membership = "Pending" | "Active" | "Finished"

-- The same moment on the clock clients can read, and on the one the matchmaking board and profile records use.
export type Start = { synced: number, utc: number }

type Cycle = {
	id: string,
	phase: Types.CyclePhase,
	startedAt: number?,
	startedUtc: number?,
	endsAt: number?,
	members: { [number]: Membership },
	fired: { [string]: boolean },
	ended: boolean, -- dedicated only: over for good
	plan: { start: Start, users: { [number]: boolean } }?, -- dedicated only: who is entering with this start
}

type Handler = (cycleId: string) -> ()

local MIN_TICK_SECONDS = 0.05

local RaidCycle = {}

local handlers: { [string]: { Handler } } = {}

local function newCycle(id: string): Cycle
	return {
		id = id,
		phase = "Waiting",
		startedAt = nil,
		startedUtc = nil,
		endsAt = nil,
		members = {},
		fired = {},
		ended = false,
		plan = nil,
	}
end

local NONE = newCycle("") -- until one of the two start functions runs, nobody can be admitted
local current = NONE
local dedicated = false

function RaidCycle.startRepeating()
	assert(current == NONE, "this server already has a raid cycle")
	current = newCycle(HttpService:GenerateGUID(false))
end

function RaidCycle.startDedicated(cycleId: string)
	assert(current == NONE, "this server already has a raid cycle")
	assert(cycleId ~= "", "a dedicated raid needs the id from the board")
	current, dedicated = newCycle(cycleId), true
end

-- Names are the event ids in RaidConfig, plus "AdmissionChanged" and "RaidEnded".
function RaidCycle.on(name: string, handler: Handler)
	handlers[name] = handlers[name] or {}
	table.insert(handlers[name], handler)
end

local function emit(name: string, cycle: Cycle)
	for _, handler in handlers[name] or {} do
		task.spawn(handler, cycle.id) -- one failing or yielding handler must not stop the raid clock
	end
end

local function count(cycle: Cycle, membership: Membership): number
	local total = 0
	for _, value in cycle.members do
		total += if value == membership then 1 else 0
	end
	return total
end

-- Finished players no longer take up a place.
local function occupied(cycle: Cycle): number
	return count(cycle, "Pending") + count(cycle, "Active")
end

-- The next raid gets a new id, so anything still holding the old one is ignored.
local function endIfEmpty(cycle: Cycle)
	if dedicated or cycle ~= current or not cycle.startedAt or occupied(cycle) > 0 then
		return -- only RaidServer knows whether a dedicated raid still expects someone
	end
	current = newCycle(HttpService:GenerateGUID(false))
	emit("RaidEnded", cycle)
	emit("AdmissionChanged", current)
end

-- Fires every threshold that has passed, in order and once each, however late this runs.
local function process(cycle: Cycle)
	for _, event in RaidConfig.EVENTS do
		local endsAt = cycle.endsAt
		if cycle ~= current or cycle.ended or not endsAt or endsAt - Clock.synced() > event.remaining then
			return
		elseif not cycle.fired[event.id] then
			cycle.fired[event.id] = true
			if event.id == "DeploymentClosed" then
				cycle.phase = "Closed"
				emit("AdmissionChanged", cycle)
			elseif event.id == "RaidExpired" then
				cycle.phase = "Expired"
				for userId, membership in cycle.members do
					if membership == "Pending" then
						cycle.members[userId] = nil
					end
				end
			end
			emit(event.id, cycle)
		end
	end
	endIfEmpty(cycle)
end

local function tick(cycle: Cycle)
	process(cycle)
	if cycle ~= current or cycle.ended or not cycle.endsAt then
		return
	end
	for _, event in RaidConfig.EVENTS do
		if not cycle.fired[event.id] then
			local dueIn = cycle.endsAt - event.remaining - Clock.synced()
			Clock.delay(math.max(dueIn, MIN_TICK_SECONDS), tick, cycle)
			return
		end
	end
end

-- Why this player cannot deploy right now, or nil if they can.
function RaidCycle.blockReason(userId: number): string?
	if current == NONE then
		return "NotReady"
	elseif dedicated then
		return "ReservationRequired"
	elseif current.members[userId] then
		return "AlreadyPlayed"
	elseif current.startedAt and Clock.synced() >= current.startedAt + RaidConfig.ADMISSION_WINDOW then
		return "RaidClosed"
	elseif occupied(current) >= RaidConfig.MAX_PARTICIPANTS then
		return "RaidFull"
	end
	return nil
end

-- Holds a place. Someone admitted in time may still arrive after deployment closes.
function RaidCycle.admit(userId: number): (string?, string?)
	process(current)
	local reason = RaidCycle.blockReason(userId)
	if reason then
		return nil, reason
	end
	current.members[userId] = "Pending"
	emit("AdmissionChanged", current)
	return current.id, nil
end

-- Dedicated only, instead of `admit`. `arriveBy` is when the reservation ends, in UTC, however long ago admission closed.
function RaidCycle.admitReserved(userId: number, arriveBy: number): (string?, string?)
	process(current)
	if not dedicated then
		return nil, "NotReady"
	elseif current.ended or current.phase == "Expired" then
		return nil, "RaidClosed"
	elseif current.members[userId] then
		return nil, "AlreadyPlayed"
	elseif Clock.utc() >= arriveBy then
		return nil, "ReservationExpired"
	elseif occupied(current) >= RaidConfig.MAX_PARTICIPANTS then
		return nil, "RaidFull"
	end
	current.members[userId] = "Pending"
	emit("AdmissionChanged", current)
	return current.id, nil
end

-- Dedicated only. When the raid began, or will have begun once someone now entering is confirmed. The entry is saved with
-- this time first, so everyone entering at once shares it. It is dropped if none of them gets in.
function RaidCycle.planStart(userId: number, cycleId: string): Start?
	if not dedicated or current.id ~= cycleId or current.ended or current.members[userId] ~= "Pending" then
		return nil
	elseif current.startedAt and current.startedUtc then
		return { synced = current.startedAt, utc = current.startedUtc }
	end
	local plan = current.plan or { start = { synced = Clock.synced(), utc = Clock.utc() }, users = {} }
	plan.users[userId] = true
	current.plan = plan
	return plan.start
end

-- Turns a held place into an active one. The first arrival starts the clock for everyone.
function RaidCycle.enter(userId: number, cycleId: string): boolean
	process(current)
	local cycle = current
	local plan = cycle.plan
	if cycle.id ~= cycleId or cycle.ended or cycle.members[userId] ~= "Pending" then
		return false
	elseif dedicated and not cycle.startedAt and not (plan and plan.users[userId]) then
		return false
	end
	cycle.members[userId] = "Active"
	if not cycle.startedAt and count(cycle, "Active") >= RaidConfig.MIN_PARTICIPANTS then
		local start = if plan then plan.start else { synced = Clock.synced(), utc = Clock.utc() }
		cycle.phase, cycle.startedAt, cycle.endsAt = "Open", start.synced, start.synced + RaidConfig.DURATION
		cycle.startedUtc, cycle.plan = start.utc, nil
		Clock.defer(tick, cycle) -- after the caller has finished putting the player in play
		emit("AdmissionChanged", cycle)
	end
	return true
end

-- A held place is given back. An active player is finished with this raid. Safe to repeat.
function RaidCycle.leave(userId: number, cycleId: string?)
	local membership = current.members[userId]
	if current.id ~= cycleId or not membership or membership == "Finished" then
		return
	end
	current.members[userId] = if membership == "Active" then "Finished" else nil
	if current.plan then
		current.plan.users[userId] = nil
		current.plan = if next(current.plan.users) then current.plan else nil
	end
	emit("AdmissionChanged", current)
	endIfEmpty(current)
end

function RaidCycle.isActive(userId: number, cycleId: string): boolean
	return current.id == cycleId and not current.ended and current.members[userId] == "Active"
end

-- True while deploying or in play. Finished players keep no place.
function RaidCycle.hasPlace(userId: number): boolean
	return current.members[userId] == "Pending" or current.members[userId] == "Active"
end

function RaidCycle.startedUtc(): number?
	return current.startedUtc
end

-- Dedicated only. Ends the raid for good: nobody can enter, no timer runs on and no other raid follows. Safe to repeat.
function RaidCycle.retire(cycleId: string)
	if not dedicated or current.id ~= cycleId or current.ended then
		return
	end
	current.ended, current.phase = true, "Expired"
	emit("RaidEnded", current)
	emit("AdmissionChanged", current)
end

-- Nil when that raid has not started or is no longer the current one.
function RaidCycle.endsAt(cycleId: string?): number?
	return if current.id == cycleId then current.endsAt else nil
end

function RaidCycle.snapshot(): Types.CycleSnapshot
	return {
		id = current.id,
		phase = current.phase,
		startedAt = current.startedAt,
		admissionClosesAt = if current.startedAt then current.startedAt + RaidConfig.ADMISSION_WINDOW else nil,
		endsAt = current.endsAt,
		participants = occupied(current),
	}
end

return RaidCycle
