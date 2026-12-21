--!strict
-- RequestGuard.luau: per-player requestId cache so a retried remote replays its result instead of re-running.
-- This guards the transport. Payout idempotency is also enforced per item uid and per raidId in the services.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))

type Entry = {
	results: { [string]: Types.ActionResult },
	order: { string },
}

local MAX_REMEMBERED = 64
local MAX_ID_LENGTH = 64

local RequestGuard = {}

local byPlayer: { [Player]: Entry } = {}

local function entryFor(player: Player): Entry
	local entry = byPlayer[player]
	if not entry then
		entry = { results = {}, order = {} }
		byPlayer[player] = entry
	end
	return entry
end

-- Returns (validId, cachedResult). validId is nil when the id is malformed: drop the request.
function RequestGuard.check(player: Player, requestId: unknown): (string?, Types.ActionResult?)
	if type(requestId) ~= "string" or #requestId == 0 or #requestId > MAX_ID_LENGTH then
		return nil, nil
	end
	return requestId, entryFor(player).results[requestId]
end

function RequestGuard.record(player: Player, result: Types.ActionResult)
	local entry = entryFor(player)
	if entry.results[result.requestId] then
		return
	end
	entry.results[result.requestId] = result
	table.insert(entry.order, result.requestId)
	if #entry.order > MAX_REMEMBERED then
		local oldest = table.remove(entry.order, 1)
		if oldest then
			entry.results[oldest] = nil
		end
	end
end

-- Runs a handler at most once per requestId and always pushes its result back.
-- `handler` must not yield: the check and the record have to happen in the same resumption.
function RequestGuard.run(
	player: Player,
	requestId: unknown,
	action: string,
	push: (Player, Types.ActionResult?) -> (),
	handler: () -> (boolean, string?)
)
	local id, cached = RequestGuard.check(player, requestId)
	if not id then
		return
	end
	if cached then
		push(player, cached)
		return
	end
	local ok, reason = handler()
	local result: Types.ActionResult = { requestId = id, action = action, ok = ok, reason = reason }
	RequestGuard.record(player, result)
	push(player, result)
end

function RequestGuard.clear(player: Player)
	byPlayer[player] = nil
end

return RequestGuard
