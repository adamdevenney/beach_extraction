--!strict
-- MatchPolicy.luau: how long a search may take, how fast it repeats, and what each answer of BoardStore means for it.
-- Pure. Who may join which raid is decided on the board, and whether a doubt has ended by BoardCall.settles.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local BoardCall = require(script.Parent.BoardCall)
local MatchRequest = require(script.Parent.MatchRequest)
local State = require(script.Parent.RaidBoardState)

export type Verdict =
	-- The whole party has seats.
	{ kind: "Seated", raidId: string, arriveBy: number }
	-- Seats may be held. Repeat the same ticket, or give it back.
	| { kind: "Unsure" }
	-- Nothing is held, and a new ticket may do better.
	| { kind: "Again", reason: MatchRequest.Reason }
	-- Another ticket would not help. `held`: this one may still hold seats.
	| { kind: "Stop", reason: MatchRequest.Reason, held: boolean }

local MatchPolicy = {}

-- From the start of the request. A search normally ends within SEARCH_SECONDS: no new ticket is tried after it. An answer
-- still on its way is waited for until GIVE_UP_SECONDS, because lateness does not show that no seats were reserved.
MatchPolicy.SEARCH_SECONDS = 3
MatchPolicy.GIVE_UP_SECONDS = 12

-- One BoardStore call with its own retries. The slowest of eight rivals in Studio took 2.8s, too close to its default of 3s.
MatchPolicy.OPERATION_SECONDS = 6

MatchPolicy.REPEAT_SECONDS = 2 -- the soonest an uncertain ticket is sent again
MatchPolicy.BACKOFF_SECONDS = 2
MatchPolicy.BACKOFF_CAP_SECONDS = 15
MatchPolicy.RELEASE_CAP_SECONDS = 8

-- Seats nobody could give back are over this long after their ticket was issued, clock differences included.
MatchPolicy.RELEASE_SECONDS = MatchConfig.SEAT_SECONDS + 5

MatchPolicy.MIN_TRAVEL_SECONDS = 15 -- a reservation with less left than this is not worth a teleport

-- After a player cancels. Each cancelled ticket stays on the shared board for 45s, so doing it quickly would fill it.
MatchPolicy.CANCEL_COOLDOWN_SECONDS = 5

local AGAIN: { [State.RefuseReason]: MatchRequest.Reason } =
	{ BoardFull = "Full", Spent = "Lost", Expired = "Lost", AlreadyReserved = "HeldElsewhere" }
local STOP: { [State.RefuseReason]: MatchRequest.Reason } = { TooManyRecentRaids = "TooManyRecentRaids", Malformed = "Unavailable" }

-- Shortened at random by up to half, so that servers refused together do not come back together.
function MatchPolicy.backoff(failures: number, random: number): number
	return math.min(MatchPolicy.BACKOFF_SECONDS * 2 ^ (failures - 1), MatchPolicy.BACKOFF_CAP_SECONDS) * (1 - random / 2)
end

-- Lengthened instead, because REPEAT_SECONDS is a minimum.
function MatchPolicy.repeatAfter(tries: number, random: number): number
	return math.min(MatchPolicy.REPEAT_SECONDS * 2 ^ (tries - 1), MatchPolicy.RELEASE_CAP_SECONDS) * (1 + random / 2)
end

-- `doubted`: an earlier call with this ticket had no certain answer.
function MatchPolicy.judge(result: BoardCall.Result, doubted: boolean): Verdict
	if result.kind == "Answered" and result.outcome.kind == "Reserved" then
		local outcome = result.outcome
		if not outcome.live then
			return { kind = "Stop", reason = "RaidGone", held = true }
		end
		return { kind = "Seated", raidId = outcome.raidId, arriveBy = outcome.arriveBy }
	end
	local held = doubted and not BoardCall.settles(result)
	if result.kind == "Fault" then
		return { kind = "Stop", reason = "Internal", held = held or result.uncertain }
	elseif result.kind == "Unknown" or held then
		return { kind = "Unsure" }
	elseif result.kind == "Unavailable" then
		if result.cause == "Stopping" then
			return { kind = "Stop", reason = "Closing", held = false }
		end
		return { kind = "Again", reason = "Unavailable" }
	end
	local refused = if result.outcome.kind == "Refuse" then result.outcome.reason else nil
	local again = if refused then AGAIN[refused] else nil
	if again then
		return { kind = "Again", reason = again }
	end
	return { kind = "Stop", reason = (if refused then STOP[refused] else nil) or "Internal", held = false }
end

return MatchPolicy
