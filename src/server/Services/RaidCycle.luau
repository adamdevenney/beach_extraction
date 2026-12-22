--!strict
-- RaidCycle.luau: the one raid shared by everyone on this server: its clock, admission and timeline events.
-- Knows players only by UserId. Items, characters and results belong to each player's own raidId, not to this id.

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))
local Clock = require(script.Parent.Clock)

-- Pending holds a place while deploying. Finished stays until the raid ends, so nobody enters the same raid twice.
type Membership = "Pending" | "Active" | "Finished"

type Cycle = {
	id: string,
	phase: Types.CyclePhase,
	startedAt: number?,
	endsAt: number?,
	members: { [number]: Membership },
	fired: { [string]: boolean },
}

type Handler = (cycleId: string) -> ()

local MIN_TICK_SECONDS = 0.05

local RaidCycle = {}

local handlers: { [string]: { Handler } } = {}

local function newCycle(): Cycle
	return {
		id = HttpService:GenerateGUID(false),
		phase = "Waiting",
		startedAt = nil,
		endsAt = nil,
		members = {},
		fired = {},
	}
end

local current = newCycle()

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
	if cycle ~= current or not cycle.startedAt or occupied(cycle) > 0 then
		return
	end
	current = newCycle()
	emit("RaidEnded", cycle)
	emit("AdmissionChanged", current)
end

-- Fires every threshold that has passed, in order and once each, however late this runs.
local function process(cycle: Cycle)
	for _, event in RaidConfig.EVENTS do
		local endsAt = cycle.endsAt
		if cycle ~= current or not endsAt or endsAt - Clock.synced() > event.remaining then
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
	if cycle ~= current or not cycle.endsAt then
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
	if current.members[userId] then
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

-- Turns a held place into an active one. The first arrival starts the clock for everyone.
function RaidCycle.enter(userId: number, cycleId: string): boolean
	process(current)
	local cycle = current
	if cycle.id ~= cycleId or cycle.members[userId] ~= "Pending" then
		return false
	end
	cycle.members[userId] = "Active"
	if not cycle.startedAt and count(cycle, "Active") >= RaidConfig.MIN_PARTICIPANTS then
		local startedAt = Clock.synced()
		cycle.phase, cycle.startedAt, cycle.endsAt = "Open", startedAt, startedAt + RaidConfig.DURATION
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
	emit("AdmissionChanged", current)
	endIfEmpty(current)
end

function RaidCycle.isActive(userId: number, cycleId: string): boolean
	return current.id == cycleId and current.members[userId] == "Active"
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
