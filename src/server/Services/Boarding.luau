--!strict
-- Boarding.luau: one player's boarding attempt, judged on the raid character they arrived with.
-- The start check guarantees that a finished boarding was finished before the extraction and the raid closed.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Destination = require(Shared:WaitForChild("Configs"):WaitForChild("Destination"))
local Clock = require(script.Parent.Clock)
local ExtractionService = require(script.Parent.ExtractionService)
local RaidCycle = require(script.Parent.RaidCycle)
local WorldQuery = require(script.Parent.WorldQuery)

export type Body = {
	humanoid: Humanoid,
	root: BasePart?,
	endedAt: number?, -- when it died or was removed
	insideAt: number, -- when it was last seen in the zone it is boarding from
}

local CHECK_SECONDS = 0.25
local LATE_SECONDS = 0.5 -- a check this long after boarding finished no longer shows where the player was then

local Boarding = {}

-- Kept after Roblox removes the character, so it can still be judged.
local bodies: { [Player]: Body } = {}
local zones: { [Types.Boarding]: ExtractionService.Zone } = setmetatable({}, { __mode = "k" }) :: any

function Boarding.track(player: Player, humanoid: Humanoid): Body
	local body: Body = { humanoid = humanoid, root = WorldQuery.root(player), endedAt = nil, insideAt = -math.huge }
	bodies[player] = body
	return body
end

function Boarding.forget(player: Player)
	bodies[player] = nil
end

local function isInside(body: Body, zone: ExtractionService.Zone): boolean
	return WorldQuery.isInZone(body.root, zone.position, zone.config.radius, zone.config.height)
end

-- True once boarding finished, even if its timer has not run yet or the character is already gone. The player must
-- have been alive at that moment. When the server was too busy to look at that moment, being seen in the zone just
-- before it is enough.
function Boarding.finished(player: Player, state: Types.PlayerRaidState): boolean
	local body, boarding = bodies[player], state.boarding
	local zone = if boarding then zones[boarding] else nil
	local late = if boarding then Clock.synced() - boarding.endsAt else -1
	if state.phase ~= "Boarding" or not body or not boarding or not zone or late < 0 then
		return false
	end
	local survived = if body.endedAt then body.endedAt >= boarding.endsAt else body.humanoid.Health > 0
	local seenBefore = late > LATE_SECONDS and body.insideAt >= boarding.endsAt - LATE_SECONDS
	return survived and (seenBefore or isInside(body, zone))
end

-- `ended` runs once: true when the player boarded, false when they left the zone. It does not run after a death or
-- departure, because the state has moved on by then.
function Boarding.start(player: Player, state: Types.PlayerRaidState, extractId: unknown, ended: (boolean) -> ()): (boolean, string?)
	local body, cycleId = bodies[player], state.cycleId
	if state.phase ~= "Looting" or not cycleId or not RaidCycle.isActive(player.UserId, cycleId) then
		return false, "NotReady"
	elseif not body or body.endedAt or WorldQuery.humanoid(player) ~= body.humanoid or body.humanoid.Health <= 0 then
		return false, "NotReady"
	end
	local zone, reason = ExtractionService.open(cycleId, extractId)
	if not zone then
		return false, reason
	elseif not isInside(body, zone) then
		return false, "TooFar"
	end
	local now = Clock.synced()
	local endsAt = now + zone.config.boardingSeconds
	if endsAt > zone.closesAt then
		return false, "TooLate"
	end
	local boarding: Types.Boarding = { extractId = zone.config.id, startedAt = now, endsAt = endsAt }
	zones[boarding] = zone
	body.insideAt = now
	state.phase, state.boarding = "Boarding", boarding

	local function check()
		if state.boarding ~= boarding or state.phase ~= "Boarding" then
			return
		end
		local at = Clock.synced()
		if at >= boarding.endsAt then
			ended(Boarding.finished(player, state))
			return
		elseif not body.endedAt then
			if not isInside(body, zone) then
				ended(false)
				return
			end
			body.insideAt = at
		end
		Clock.delay(math.min(CHECK_SECONDS, boarding.endsAt - at), check)
	end
	Clock.delay(CHECK_SECONDS, check)
	return true, nil
end

function Boarding.name(boarding: Types.Boarding): string
	for _, config in Destination.extracts do
		if config.id == boarding.extractId then
			return config.displayName
		end
	end
	return boarding.extractId
end

return Boarding
