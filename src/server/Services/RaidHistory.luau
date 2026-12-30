--!strict
-- RaidHistory.luau: the raids a player entered recently, so matchmaking never sends them back into one.
-- Pure. The caller keeps the list and records a raid only once the player has really entered it.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))

export type Played = { raidId: string, expiresAt: number } -- already expired at exactly this time

local RaidHistory = {}

function RaidHistory.live(history: { Played }, now: number): { Played }
	local live = {}
	for _, played in history do
		if now < played.expiresAt then
			table.insert(live, table.clone(played))
		end
	end
	return live
end

-- `startedAt` is when the raid began, not when this player entered it: that is what ends its time on the board.
-- Returns a new list, or nil when it is full. RaidBoard refuses players with a full list, so an entry always fits.
function RaidHistory.record(history: { Played }, raidId: string, startedAt: number, now: number): { Played }?
	local live = RaidHistory.live(history, now)
	local expiresAt = startedAt + MatchConfig.PLAYED_SECONDS
	for _, played in live do
		if played.raidId == raidId then
			played.expiresAt = math.max(played.expiresAt, expiresAt)
			return live
		end
	end
	if now >= expiresAt then
		return live
	elseif #live >= MatchConfig.MAX_PLAYED then
		return nil
	end
	table.insert(live, { raidId = raidId, expiresAt = expiresAt })
	return live
end

return RaidHistory
