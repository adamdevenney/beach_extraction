--!strict
-- ExtractionService.luau: the extractions of the current shared raid: drawn once, scheduled, and called by radio.
-- Shared state only. Who is boarding belongs to each player, so nobody can block an extraction for others.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Configs = Shared:WaitForChild("Configs")
local Types = require(Shared:WaitForChild("Types"))
local Destination = require(Configs:WaitForChild("Destination"))
local RaidConfig = require(Configs:WaitForChild("RaidConfig"))
local Clock = require(script.Parent.Clock)
local ExtractionPlan = require(script.Parent.ExtractionPlan)
local ExtractionWorld = require(script.Parent.ExtractionWorld)
local RaidCycle = require(script.Parent.RaidCycle)
local StudioOverrides = require(script.Parent.StudioOverrides)

type Plan = { cycleId: string, entries: { ExtractionPlan.Entry }, shown: string, timer: number }

local MIN_TICK_SECONDS = 0.05

local ExtractionService = {}

local seeds = Random.new()
local plan: Plan? = nil
local changed: { (cycleId: string) -> () } = {}

-- Drawn the first time the current raid needs it, usually while its first player is deploying, and never again.
-- The draw must stay private and unrelated to the cycle id, which clients can see.
local function planFor(cycleId: string?): Plan?
	if not cycleId or RaidCycle.snapshot().id ~= cycleId then
		return nil
	elseif plan and plan.cycleId == cycleId then
		return plan
	end
	local present = {}
	for _, config in Destination.extracts do
		if ExtractionWorld.position(config.marker) then
			table.insert(present, config)
		else
			warn(`[ExtractionService] {config.id} has no marker in the map, so it is left out`)
		end
	end
	local entries = ExtractionPlan.create(
		present, Destination.alternativesPerRaid, RaidConfig.DURATION, seeds, StudioOverrides.extraction()
	)
	local new: Plan = { cycleId = cycleId, entries = entries, shown = "", timer = 0 }
	plan = new
	return new
end

local function find(cycleId: string?, id: unknown): (ExtractionPlan.Entry?, Plan?)
	local current = planFor(cycleId)
	for _, entry in if current then current.entries else {} do
		if entry.config.id == id then
			return entry, current
		end
	end
	return nil, nil
end

-- Updates the map, tells listeners when any status differs from last time, and waits for the next change.
local function refresh(current: Plan)
	local cycle = RaidCycle.snapshot()
	local startedAt, endsAt = cycle.startedAt, cycle.endsAt
	if plan ~= current or cycle.id ~= current.cycleId or not startedAt or not endsAt then
		return
	end
	local now = Clock.synced()
	local statuses, nextAt = {}, math.huge
	for _, entry in current.entries do
		local status = ExtractionPlan.status(entry, startedAt, endsAt, now)
		ExtractionWorld.show(entry.config.marker, status)
		table.insert(statuses, status)
		nextAt = math.min(nextAt, ExtractionPlan.nextChange(entry, startedAt, endsAt, now) or math.huge)
	end
	current.timer += 1
	local timer = current.timer
	if nextAt < math.huge then
		Clock.delay(math.max(nextAt - now, MIN_TICK_SECONDS), function()
			if current.timer == timer then
				refresh(current)
			end
		end)
	end
	local shown = table.concat(statuses, ",")
	if shown ~= current.shown then
		current.shown = shown
		for _, handler in changed do
			task.spawn(handler, current.cycleId)
		end
	end
end

-- Called with the cycle id whenever an extraction of that raid changes status.
function ExtractionService.onChanged(handler: (cycleId: string) -> ())
	table.insert(changed, handler)
end

-- Where this raid's extractions are, open or not. Ones that were not drawn are left out.
function ExtractionService.positions(): { Vector3 }
	local found: { Vector3 } = {}
	local current = planFor(RaidCycle.snapshot().id)
	for _, entry in if current then current.entries else {} do
		local at = ExtractionWorld.position(entry.config.marker)
		if at then
			table.insert(found, at)
		end
	end
	return found
end

-- What players may know. A scheduled opening time stays hidden until it is announced.
function ExtractionService.views(cycleId: string?): { Types.ExtractView }?
	local current, cycle = planFor(cycleId), RaidCycle.snapshot()
	local startedAt, endsAt = cycle.startedAt, cycle.endsAt
	if not current or not startedAt or not endsAt then
		return nil
	end
	local views: { Types.ExtractView } = {}
	for _, entry in current.entries do
		local position = ExtractionWorld.position(entry.config.marker)
		if position then
			local status = ExtractionPlan.status(entry, startedAt, endsAt, Clock.synced())
			local opensAt, closesAt = ExtractionPlan.window(entry, startedAt, endsAt)
			table.insert(views, {
				id = entry.config.id,
				status = status,
				position = position,
				radio = if status == "NeedsRadio" then (ExtractionWorld.radio(entry.config.marker)) else nil,
				opensAt = if status == "Incoming" then opensAt else nil,
				closesAt = if status == "Open" then closesAt else nil,
			})
		end
	end
	return views
end

export type Zone = { config: Destination.Extract, position: Vector3, closesAt: number }

-- Nil and a reason unless that extraction is open right now.
function ExtractionService.open(cycleId: string?, id: unknown): (Zone?, string?)
	local entry = find(cycleId, id)
	local cycle = RaidCycle.snapshot()
	local position = if entry then ExtractionWorld.position(entry.config.marker) else nil
	if not entry or not position then
		return nil, "BadExtract"
	elseif not cycle.startedAt or not cycle.endsAt then
		return nil, "NotReady"
	end
	local status = ExtractionPlan.status(entry, cycle.startedAt, cycle.endsAt, Clock.synced())
	if status ~= "Open" then
		return nil, if status == "Closed" then "ExtractClosed" else "NotReady"
	end
	local _, closesAt = ExtractionPlan.window(entry, cycle.startedAt, cycle.endsAt)
	return { config = entry.config, position = position, closesAt = closesAt }, nil
end

-- Where to stand to call this extraction, or nil when it has no radio in this raid.
function ExtractionService.radio(cycleId: string?, id: unknown): (Vector3?, Instance?)
	local entry = find(cycleId, id)
	if not entry or entry.config.kind ~= "Activated" then
		return nil, nil
	end
	return ExtractionWorld.radio(entry.config.marker)
end

-- The caller has already checked who is asking and where they stand. Only the first call counts.
function ExtractionService.activate(cycleId: string?, id: unknown): (boolean, string?)
	local entry, current = find(cycleId, id)
	local endsAt = RaidCycle.endsAt(cycleId)
	if not entry or not current or entry.config.kind ~= "Activated" then
		return false, "BadExtract"
	elseif not endsAt then
		return false, "NotReady"
	elseif entry.requestedAt then
		return false, "AlreadyCalled"
	end
	local now = Clock.synced()
	if now + (entry.config.arrivalSeconds or 0) + entry.config.boardingSeconds > endsAt then
		return false, "TooLateToCall"
	end
	entry.requestedAt = now
	refresh(current)
	return true, nil
end

RaidCycle.on("DeploymentOpen", function(cycleId: string)
	local current = planFor(cycleId)
	if current then
		refresh(current)
	end
end)

local function hideAll()
	for _, config in Destination.extracts do
		ExtractionWorld.show(config.marker, "Closed")
	end
end

RaidCycle.on("RaidEnded", function(cycleId: string)
	if plan and plan.cycleId == cycleId then
		plan = nil
	end
	hideAll()
end)

function ExtractionService.start()
	hideAll()
end

return ExtractionService
