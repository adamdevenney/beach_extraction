--!strict
-- RaidHistory.luau: the raids a player entered recently, so matchmaking never sends them back into one.
-- Pure. The caller keeps the list and records a raid only once the player has really entered it.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local Schema = require(script.Parent.RaidBoardSchema)

export type Played = { raidId: string, expiresAt: number } -- already expired at exactly this time

-- As loaded from a profile record. A list that cannot be read is not taken for an empty one: `unknownUntil` is when no
-- raid it could have named can be offered any more, although some may still be running.
export type History = { entries: { Played }, unknownUntil: number }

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

-- `startedAt` is when the raid began, not when this player entered it: that decides when it stops being offered, for good.
-- The entry ends soon after that. The raid itself runs on for minutes, but no lobby can send anyone there again.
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

-- `value` is what the record holds, nil when the player has never entered a matched raid.
function RaidHistory.read(value: unknown, now: number): History
	-- Everything saved so far began before now, so a later end is a wrong clock or damage.
	local latest = now + MatchConfig.PLAYED_SECONDS
	if value == nil then
		return { entries = {}, unknownUntil = 0 }
	elseif not Schema.isList(value) or #(value :: { unknown }) > MatchConfig.MAX_PLAYED then
		return { entries = {}, unknownUntil = latest }
	end
	local entries: { Played } = {}
	for _, entry in value :: { any } do
		if type(entry) ~= "table" or not Schema.isId(entry.raidId) or not Schema.isTime(entry.expiresAt) then
			return { entries = {}, unknownUntil = latest }
		end
		table.insert(entries, { raidId = entry.raidId, expiresAt = math.min(entry.expiresAt, latest) })
	end
	return { entries = entries, unknownUntil = 0 }
end

-- What matchmaking may rely on, or nil while the saved list is unreadable and could still matter.
function RaidHistory.known(history: History, now: number): { Played }?
	return if now < history.unknownUntil then nil else RaidHistory.live(history.entries, now)
end

return RaidHistory
