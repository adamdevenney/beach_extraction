--!strict
-- RaidArrivals.luau: brings reserved players into a dedicated raid. Control comes last, after their entry has been saved.
-- After each yield the visit may have been cancelled: timed out, left or shut down. Then nothing more is granted.

local Clock = require(script.Parent.Clock)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidGateway = require(script.Parent.RaidGateway)
local RaidReporter = require(script.Parent.RaidReporter)

type Visit = {
	player: Player,
	arrival: RaidGateway.Arrival?,
	accepted: boolean, -- the profile is ours and must be given back on failure
	cancelled: string?,
}

export type Deps = {
	cycleId: string,
	gateway: RaidGateway.Gateway,
	reporter: RaidReporter.Reporter,
	admits: () -> boolean,
	changed: () -> (),
}

export type Arrivals = {
	arrive: (Player) -> string?, -- yields. Nil once the player is in play, otherwise why not
	cancel: (Player, reason: string) -> (),
	cancelAll: (reason: string) -> (),
	count: () -> number, -- visits under way, given up ones included until their profile is released
	unseated: () -> number, -- visits that may still take a place
}

local RaidArrivals = {}

RaidArrivals.TIMEOUT_SECONDS = 30 -- from joining to having control

function RaidArrivals.new(deps: Deps): Arrivals
	local cycleId, gateway, reporter = deps.cycleId, deps.gateway, deps.reporter
	local visits: { [Player]: Visit } = {}

	-- Gives the place back at once, even while a step is still waiting for an answer.
	local function cancel(visit: Visit, reason: string)
		if visits[visit.player] == visit and not visit.cancelled then
			visit.cancelled = reason
			RaidCycle.leave(visit.player.UserId, cycleId)
			deps.changed()
		end
	end

	-- Runs the steps in order. Returns why the player did not get in.
	local function admit(visit: Visit): string?
		local player, userId = visit.player, visit.player.UserId
		local arrival = gateway.identify(player)
		local problem = visit.cancelled or RaidGateway.arrivalProblem(arrival, cycleId)
		if problem or not arrival then
			return problem or "NoReservation"
		end
		local arriveBy, refused = reporter.verify(userId, arrival.ticket, arrival.arriveBy)
		if visit.cancelled or not arriveBy then
			return visit.cancelled or refused
		elseif not deps.admits() then
			return "RaidClosed"
		end
		-- Settled before it is known whether they get in: a seat is used up by being turned away as well.
		reporter.settle(userId, arrival.ticket, arrival.partySize)
		local admitted, full = RaidCycle.admitReserved(userId, arriveBy)
		if not admitted then
			reporter.flush()
			return full
		end
		visit.arrival = arrival
		visit.accepted = gateway.accept(player, arrival)
		if visit.cancelled or not visit.accepted then
			return visit.cancelled or "NotAccepted"
		end
		local ready = gateway.prepare(player, arrival)
		if visit.cancelled or not ready then
			return visit.cancelled or "NoSafeSpawn"
		end
		local start = RaidCycle.planStart(userId, cycleId)
		if not start then
			return "RaidClosed"
		end
		local saved = gateway.enter(player, arrival, start.utc)
		if visit.cancelled or not saved then
			return visit.cancelled or "EntryNotSaved"
		elseif not RaidCycle.enter(userId, cycleId) then
			return "RaidClosed"
		end
		local placed = gateway.play(player, arrival)
		return visit.cancelled or (if placed then nil else "NotPlaced")
	end

	return {
		arrive = function(player)
			if visits[player] then
				return "AlreadyArriving"
			end
			local visit: Visit = { player = player, arrival = nil, accepted = false, cancelled = nil }
			visits[player] = visit
			Clock.delay(RaidArrivals.TIMEOUT_SECONDS, cancel, visit, "TimedOut")
			local ok, answer = pcall(admit, visit)
			local reason: string? = if ok then answer else "Error"
			if not ok then
				warn(`[RaidArrivals] an arrival failed: {answer}`)
			end
			if reason then
				cancel(visit, reason)
				if visit.accepted and visit.arrival then
					local released, err = pcall(gateway.abandon, player, visit.arrival)
					if not released then
						warn(`[RaidArrivals] a profile was not given back: {err}`)
					end
				end
			end
			visits[player] = nil
			deps.changed()
			return reason
		end,
		cancel = function(player, reason)
			local visit = visits[player]
			if visit then
				cancel(visit, reason)
			end
		end,
		cancelAll = function(reason)
			for _, visit in table.clone(visits) do
				cancel(visit, reason)
			end
		end,
		count = function()
			local total = 0
			for _ in visits do
				total += 1
			end
			return total
		end,
		unseated = function()
			local total = 0
			for player, visit in visits do
				total += if visit.cancelled or RaidCycle.hasPlace(player.UserId) then 0 else 1
			end
			return total
		end,
	}
end

return RaidArrivals
