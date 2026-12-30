--!strict
-- ExtractionPlan.spec.luau: the draw and the timetable, from seeds and fixed times alone.

local Configs = game:GetService("ReplicatedStorage").Shared.Configs
local Destination = require(Configs.Destination)
local RaidConfig = require(Configs.RaidConfig)
local ExtractionPlan = require(game:GetService("ServerScriptService").Server.Services.ExtractionPlan) :: any

local DURATION = RaidConfig.DURATION

local function draw(seed: number, overrides: any?): { any }
	return ExtractionPlan.create(Destination.extracts, Destination.alternativesPerRaid, DURATION, Random.new(seed), overrides)
end

local function named(id: string): any
	for _, config in Destination.extracts do
		if config.id == id then
			return config
		end
	end
	error(`no extraction {id}`)
end

local function status(entry: any, now: number): string
	return ExtractionPlan.status(entry, 0, DURATION, now)
end

return {
	["every seed gives Pier 3 and two different alternatives, and every pair turns up"] = function()
		local pairsSeen: { [string]: number }, distinct = {}, 0
		for seed = 1, 600 do
			local ids = {}
			for _, entry in draw(seed) do
				assert(not table.find(ids, entry.config.id), "one extraction was drawn twice")
				table.insert(ids, entry.config.id)
			end
			assert(#ids == 3 and table.find(ids, "Pier3"), table.concat(ids, ","))
			table.sort(ids)
			local key = table.concat(ids, ",")
			distinct += if pairsSeen[key] then 0 else 1
			pairsSeen[key] = (pairsSeen[key] or 0) + 1
		end
		assert(distinct == 3)
		for key, count in pairsSeen do
			assert(count > 140, `{key} came up only {count} times in 600`)
		end
	end,
	["the same seed gives the same raid"] = function()
		for seed = 1, 20 do
			local a, b = draw(seed), draw(seed)
			for i, entry in a do
				assert(entry.config.id == b[i].config.id and entry.opensAfter == b[i].opensAfter)
			end
		end
	end,
	["a scheduled opening stays in its range and always fits before the deadline"] = function()
		local config = named("Rooftop")
		for seed = 1, 600 do
			for _, entry in draw(seed) do
				if entry.opensAfter then
					assert(entry.opensAfter >= config.opensAfter.min and entry.opensAfter <= config.opensAfter.max)
					local opensAt, closesAt = ExtractionPlan.window(entry, 0, DURATION)
					assert(math.abs(closesAt - opensAt - config.openSeconds) < 1e-6 and closesAt <= DURATION)
				end
			end
		end
	end,
	["a range that is too late for the raid is pulled forward"] = function()
		local config = table.clone(named("Rooftop"))
		config.opensAfter = { min = 460, max = 900 }
		for seed = 1, 50 do
			local entry = ExtractionPlan.create({ config }, 1, DURATION, Random.new(seed))[1]
			assert(entry.opensAfter == DURATION - config.openSeconds)
		end
	end,
	["a scheduled extraction is announced, opens and closes at its exact times"] = function()
		local entry = { config = named("Rooftop"), opensAfter = 200 }
		for _, case in
			{
				{ at = 0, status = "Later" },
				{ at = 139.9, status = "Later" },
				{ at = 140, status = "Incoming" },
				{ at = 199.9, status = "Incoming" },
				{ at = 200, status = "Open" },
				{ at = 289.9, status = "Open" },
				{ at = 290, status = "Closed" },
				{ at = 480, status = "Closed" },
			}
		do
			assert(status(entry, case.at) == case.status, `at {case.at} it was {status(entry, case.at)}`)
		end
		local changes, now = {}, 0
		while true do
			local at = ExtractionPlan.nextChange(entry, 0, DURATION, now)
			if not at then
				break
			end
			now = at
			table.insert(changes, at)
		end
		assert(table.concat(changes, ",") == "140,200,290", table.concat(changes, ","))
	end,
	["a radio extraction waits for its call, then stays until the deadline"] = function()
		local entry = { config = named("ServiceDock"), requestedAt = nil :: number? }
		assert(status(entry, 400) == "NeedsRadio" and status(entry, DURATION) == "Closed")
		entry.requestedAt = 100
		assert(status(entry, 129.9) == "Incoming" and status(entry, 130) == "Open")
		assert(status(entry, 479.9) == "Open" and status(entry, 480) == "Closed")
	end,
	["the configuration is complete and usable"] = function()
		local ids, guaranteed = {}, 0
		for _, config in Destination.extracts do
			assert(not ids[config.id] and config.boardingSeconds > 0 and config.radius > 0 and config.height > 0)
			ids[config.id] = true
			if config.guaranteed then
				guaranteed += 1
				assert(config.kind == "Always", "the guaranteed exit must stay open all raid")
			end
			if config.kind == "Scheduled" then
				assert(config.opensAfter and config.openSeconds and config.announceSeconds)
				assert(config.announceSeconds <= config.opensAfter.min, "it would open before it could be announced")
				assert(config.openSeconds > config.boardingSeconds)
				assert(config.opensAfter.max + config.openSeconds <= DURATION)
			elseif config.kind == "Activated" then
				assert(config.arrivalSeconds and config.arrivalSeconds + config.boardingSeconds < DURATION)
			end
		end
		assert(guaranteed == 1 and Destination.alternativesPerRaid == 2)
	end,
}
