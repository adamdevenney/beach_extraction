--!strict
-- ExtractionPlan.luau: which extractions one raid has, and what each is doing at a given time.
-- Everything follows from fixed times, so a late or repeated timer cannot change an answer.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Destination = require(Shared:WaitForChild("Configs"):WaitForChild("Destination"))

export type Entry = {
	config: Destination.Extract,
	opensAfter: number?, -- Scheduled only
	requestedAt: number?, -- Activated only
}

export type Overrides = { alternatives: { string }?, opensAfter: number? }

local ExtractionPlan = {}

-- The guaranteed extractions, then `count` of the others, each set equally likely.
function ExtractionPlan.create(
	extracts: { Destination.Extract },
	count: number,
	duration: number,
	rng: Random,
	overrides: Overrides?
): { Entry }
	local entries: { Entry } = {}
	local others: { Destination.Extract } = {}
	local forced = if overrides then overrides.alternatives else nil
	for _, config in extracts do
		if config.guaranteed then
			table.insert(entries, { config = config })
		elseif not forced or table.find(forced, config.id) then
			table.insert(others, config)
		end
	end
	for _ = 1, math.min(count, #others) do
		local config = table.remove(others, rng:NextInteger(1, #others)) :: Destination.Extract
		local entry: Entry = { config = config }
		local range = config.opensAfter
		if range then
			local latest = math.min(range.max, duration - (config.openSeconds or 0))
			entry.opensAfter = (overrides and overrides.opensAfter) or rng:NextNumber(math.min(range.min, latest), latest)
		end
		table.insert(entries, entry)
	end
	return entries
end

-- When it opens and closes. Opening is nil until a radio call. Every extraction closes with the raid at the latest.
function ExtractionPlan.window(entry: Entry, startedAt: number, endsAt: number): (number?, number)
	local config = entry.config
	if config.kind == "Scheduled" then
		local opensAt = startedAt + (entry.opensAfter or 0)
		return opensAt, math.min(opensAt + (config.openSeconds or 0), endsAt)
	elseif config.kind == "Activated" then
		local requestedAt = entry.requestedAt
		return if requestedAt then requestedAt + (config.arrivalSeconds or 0) else nil, endsAt
	end
	return startedAt, endsAt
end

function ExtractionPlan.status(entry: Entry, startedAt: number, endsAt: number, now: number): Types.ExtractStatus
	local opensAt, closesAt = ExtractionPlan.window(entry, startedAt, endsAt)
	if now >= closesAt then
		return "Closed"
	elseif not opensAt then
		return "NeedsRadio"
	elseif now >= opensAt then
		return "Open"
	elseif entry.config.kind == "Scheduled" and now < opensAt - (entry.config.announceSeconds or 0) then
		return "Later"
	end
	return "Incoming"
end

-- The next time after `now` at which the status changes by itself.
function ExtractionPlan.nextChange(entry: Entry, startedAt: number, endsAt: number, now: number): number?
	local opensAt, closesAt = ExtractionPlan.window(entry, startedAt, endsAt)
	local announcedAt = if opensAt then opensAt - (entry.config.announceSeconds or 0) else nil
	for _, at in { announcedAt or closesAt, opensAt or closesAt, closesAt } do
		if at > now then
			return at
		end
	end
	return nil
end

return ExtractionPlan
