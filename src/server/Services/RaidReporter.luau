--!strict
-- RaidReporter.luau: keeps the board informed about the one raid of this server, one numbered report at a time.
-- Holds no matchmaking rules. It repeats what the board has not confirmed, and learns from it whether anyone is still coming.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local BoardStore = require(script.Parent.BoardStore)
local Clock = require(script.Parent.Clock)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidGateway = require(script.Parent.RaidGateway)

-- Gone: the board has dropped the raid, so nobody else is expected. NotOwner: another server runs it.
type Standing = "Unregistered" | "Listed" | "Gone" | "NotOwner"

export type Reporter = {
	register: () -> string?, -- yields. Nil when registered, otherwise why not
	settle: (userId: number, ticket: string, partySize: number) -> (),
	flush: () -> (), -- sends the current state now, or right after the report under way
	tick: () -> (), -- heartbeat, when one is due
	verify: (userId: number, ticket: string, fallback: number) -> (number?, string?), -- yields. When the seat expires, or why not
	isOpen: () -> boolean, -- whether the board may still send anyone
	isExpecting: () -> boolean,
	close: () -> (), -- yields. Nothing is reported afterwards
}

local SKEW_SECONDS = 5 -- as MatchPolicy allows for reservations that nobody answered for
local OFFER_SECONDS = MatchConfig.ADVERTISE_SECONDS -- a raid that nobody has entered is not offered for longer than this

local RaidReporter = {}

function RaidReporter.new(board: RaidGateway.Board, cycleId: string, jobId: string, changed: () -> ()): Reporter
	local standing: Standing = "Unregistered"
	local openedAt = Clock.utc()
	local revision, sentAt, leaseUntil = 0, 0, 0
	local sending, again, stopped = false, false, false
	local sizes: { [number]: number } = {} -- everyone who used a seat -> their party size
	local unconfirmed: { { ticket: string, userId: number } } = {}
	local revoked: { [string]: boolean } = {}

	local function seatKey(ticket: string, userId: number): string
		return `{ticket}:{userId}`
	end

	local function mix(): { number }
		local counts = { 0, 0, 0 }
		for userId, size in sizes do
			counts[size] += if RaidCycle.hasPlace(userId) then 1 else 0
		end
		return counts
	end

	-- When the last reservation this raid could have been given is certainly over.
	local function expectedUntil(): number
		local startedAt = RaidCycle.startedUtc()
		local offeredUntil = if startedAt then startedAt + MatchConfig.ADVERTISE_SECONDS else leaseUntil
		return offeredUntil + MatchConfig.SEAT_SECONDS + SKEW_SECONDS
	end

	-- Yields. Every report has a new number and the whole current state, so one that was lost never needs repeating.
	local function send(): BoardStore.Result
		revision += 1
		sentAt = Clock.utc()
		if leaseUntil == 0 or sentAt < leaseUntil then -- the board never renews a lease that has lapsed
			leaseUntil = sentAt + MatchConfig.HEARTBEAT_LEASE_SECONDS
		end
		local included = #unconfirmed
		local result = board.report({
			raidId = cycleId,
			jobId = jobId,
			revision = revision,
			sentAt = sentAt,
			startedAt = RaidCycle.startedUtc(),
			mix = mix(),
			settled = table.clone(unconfirmed),
		})
		if stopped or result.kind ~= "Answered" then
			return result
		end
		local outcome = result.outcome
		if outcome.kind == "Refuse" then
			if outcome.reason == "NoRaid" then
				standing = "Gone"
			elseif outcome.reason == "NotOwner" then
				standing = "NotOwner"
			else
				warn(`[RaidReporter] report {revision} was refused: {outcome.reason}`)
			end
			return result
		end
		table.move(unconfirmed, included + 1, #unconfirmed + included, 1) -- drops the seats this report settled
		if outcome.kind == "Reported" or outcome.kind == "Retired" then
			for _, entry in outcome.revoked do
				for _, userId in entry.users do
					revoked[seatKey(entry.ticket, userId)] = true
				end
			end
		end
		standing = if outcome.kind == "Retired" then "Gone" else "Listed"
		return result
	end

	local function flush()
		if stopped or standing ~= "Listed" then
			return
		elseif sending then
			again = true
			return
		end
		sending = true
		repeat
			again = false
			send()
		until not again or stopped or standing ~= "Listed"
		sending = false
		if not stopped then
			changed()
		end
	end

	return {
		register = function()
			local result = send()
			if stopped then
				return "Stopped"
			elseif result.kind == "Answered" and result.outcome.kind == "Refuse" then
				return result.outcome.reason
			end
			return if standing == "Listed" then nil elseif standing == "Gone" then "NoRaid" else "Unavailable"
		end,
		settle = function(userId, ticket, partySize)
			sizes[userId] = partySize
			table.insert(unconfirmed, { ticket = ticket, userId = userId })
		end,
		flush = function()
			task.spawn(flush)
		end,
		tick = function()
			local now = Clock.utc()
			local unwanted = not RaidCycle.startedUtc() and now >= openedAt + OFFER_SECONDS
			if now < sentAt + MatchConfig.HEARTBEAT_SECONDS or now >= expectedUntil() then
				return
			elseif unwanted and now < leaseUntil then
				return -- lets the lease lapse, so that no lobby sends anyone else and the board can say who is still coming
			end
			task.spawn(flush)
		end,
		verify = function(userId, ticket, fallback)
			local seat = { raidId = cycleId, jobId = jobId, ticket = ticket, userId = userId }
			local result = board.verify(seat)
			if revoked[seatKey(ticket, userId)] then
				return nil, "Revoked"
			elseif result.kind ~= "Answered" then
				return fallback, nil
			elseif result.outcome.kind == "Admissible" then
				return result.outcome.arriveBy, nil
			end
			return nil, if result.outcome.kind == "Refuse" then result.outcome.reason else "NoReservation"
		end,
		isOpen = function()
			return standing == "Listed" and not stopped
		end,
		isExpecting = function()
			return standing == "Listed" and not stopped and Clock.utc() < expectedUntil()
		end,
		close = function()
			local owned = standing == "Listed"
			stopped = true
			if owned then
				board.close(cycleId, jobId)
			end
		end,
	}
end

return RaidReporter
