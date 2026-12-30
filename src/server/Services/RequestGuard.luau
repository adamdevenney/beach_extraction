--!strict
-- RequestGuard.luau: per-player requestId cache so a retried remote replays its result instead of re-running.
-- Each player also has a budget of requests, and anything beyond it is dropped without an answer.
-- This guards the transport. Payout idempotency is also enforced per item uid and per raidId in the services.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))
local Clock = require(script.Parent.Clock)

type Entry = {
	results: { [string]: Types.ActionResult },
	order: { string },
	running: { [string]: boolean },
	budget: number,
	spentAt: number,
}

local MAX_REMEMBERED = 64
local MAX_ID_LENGTH = 64
local BURST = 12
local REQUESTS_PER_SECOND = 4

local RequestGuard = {}

local byPlayer: { [Player]: Entry } = {}

local function entryFor(player: Player): Entry
	local entry = byPlayer[player]
	if not entry then
		entry = { results = {}, order = {}, running = {}, budget = BURST, spentAt = Clock.time() }
		byPlayer[player] = entry
	end
	return entry
end

local function spend(entry: Entry): boolean
	local now = Clock.time()
	entry.budget = math.min(BURST, entry.budget + (now - entry.spentAt) * REQUESTS_PER_SECOND)
	entry.spentAt = now
	if entry.budget < 1 then
		return false
	end
	entry.budget -= 1
	return true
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
-- `handler` may yield. A repeat of a request that is still running is ignored, because its answer is on the way.
function RequestGuard.run(
	player: Player,
	requestId: unknown,
	action: string,
	push: (Player, Types.ActionResult?) -> (),
	handler: () -> (boolean, string?)
)
	local id, cached = RequestGuard.check(player, requestId)
	if not id or not spend(entryFor(player)) then
		return
	end
	if cached then
		push(player, cached)
		return
	end
	local entry = entryFor(player)
	if entry.running[id] then
		return
	end
	entry.running[id] = true
	local ok, reason = handler()
	entry.running[id] = nil
	if byPlayer[player] ~= entry then
		return -- the player left while the handler was waiting
	end
	local result: Types.ActionResult = { requestId = id, action = action, ok = ok, reason = reason }
	RequestGuard.record(player, result)
	push(player, result)
end

function RequestGuard.clear(player: Player)
	byPlayer[player] = nil
end

return RequestGuard
