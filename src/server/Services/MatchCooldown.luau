--!strict
-- MatchCooldown.luau: when a new search may start again after a refusal by the board or a player's own cancellation.
-- One party's failure holds back only that party. Unrelated parties failing with no success in between hold back everyone.

local MatchPolicy = require(script.Parent.MatchPolicy)
local MatchRequest = require(script.Parent.MatchRequest)

export type Reason = "Full" | "Unavailable" | "CoolingDown"

type Pause = { failures: number, untilTime: number, reason: Reason, users: { number } }
type Place = { shared: Pause?, own: { [number]: Pause } }

export type Cooldown = {
	refused: (destinationId: string, users: { number }, reason: MatchRequest.Reason) -> (),
	worked: (destinationId: string) -> (), -- a party got seats, so earlier failures say nothing any more
	cancelled: (users: { number }) -> (),
	check: (destinationId: string, users: { number }) -> (Reason?, number?), -- why not yet, and for how many seconds
	size: () -> number,
}

local MatchCooldown = {}

local function overlaps(a: { number }, b: { number }): boolean
	for _, userId in a do
		if table.find(b, userId) then
			return true
		end
	end
	return false
end

function MatchCooldown.new(clock: () -> number, random: () -> number): Cooldown
	local places: { [string]: Place } = {}
	local readyAt: { [number]: number } = {}

	local function isForgotten(pause: Pause): boolean
		return clock() >= pause.untilTime + MatchPolicy.BACKOFF_CAP_SECONDS
	end

	-- Whoever never comes back is forgotten here, so the tables hold only the last half minute.
	local function prune()
		for userId, at in readyAt do
			if clock() >= at then
				readyAt[userId] = nil
			end
		end
		for _, place in places do
			if place.shared and isForgotten(place.shared) then
				place.shared = nil
			end
			for userId, pause in place.own do
				if isForgotten(pause) then
					place.own[userId] = nil
				end
			end
		end
	end

	-- Refusals during a pause belong to searches from before it, and do not make it longer.
	local function lengthen(before: Pause?, reason: Reason, users: { number }): Pause
		if before and clock() < before.untilTime then
			return before
		end
		local failures = if before then before.failures + 1 else 1
		return { failures = failures, untilTime = clock() + MatchPolicy.backoff(failures, random()), reason = reason, users = users }
	end

	return {
		refused = function(destinationId, users, reason)
			if reason ~= "Full" and reason ~= "Unavailable" then
				return
			end
			prune()
			local place: Place = places[destinationId] or { own = {} }
			places[destinationId] = place
			local isShared = place.shared ~= nil
			for _, pause in place.own do
				isShared = isShared or not overlaps(pause.users, users)
			end
			if isShared then
				place.shared = lengthen(place.shared, reason, users)
			end
			for _, userId in users do
				place.own[userId] = lengthen(place.own[userId], reason, users)
			end
		end,
		worked = function(destinationId)
			places[destinationId] = nil
		end,
		cancelled = function(users)
			prune()
			for _, userId in users do
				readyAt[userId] = clock() + MatchPolicy.CANCEL_COOLDOWN_SECONDS
			end
		end,
		check = function(destinationId, users)
			prune()
			local now, wait = clock(), 0
			local reason: Reason? = nil
			local place = places[destinationId]
			local function consider(untilTime: number, why: Reason)
				if untilTime - now > wait then
					wait, reason = untilTime - now, why
				end
			end
			if place and place.shared then
				consider(place.shared.untilTime, place.shared.reason)
			end
			for _, userId in users do
				local own = if place then place.own[userId] else nil
				if own then
					consider(own.untilTime, own.reason)
				end
				consider(readyAt[userId] or 0, "CoolingDown")
			end
			return reason, if reason then wait else nil
		end,
		size = function()
			local total = 0
			for _ in readyAt do
				total += 1
			end
			for _, place in places do
				for _ in place.own do
					total += 1
				end
			end
			return total
		end,
	}
end

return MatchCooldown
