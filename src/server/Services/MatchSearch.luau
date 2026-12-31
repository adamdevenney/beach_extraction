--!strict
-- MatchSearch.luau: finds seats for one request. One loop per request, with at most one ticket in doubt at a time.
-- After every yield the request may have been cancelled, so nothing is done with an answer from an earlier generation.

local BoardMetrics = require(script.Parent.BoardMetrics)
local BoardStore = require(script.Parent.BoardStore)
local MatchPolicy = require(script.Parent.MatchPolicy)
local MatchRequest = require(script.Parent.MatchRequest)
local RaidBoard = require(script.Parent.RaidBoard)
local RaidHistory = require(script.Parent.RaidHistory)

export type Deps = {
	now: () -> number, -- UTC seconds, the same clock as the store's
	clock: () -> number, -- never goes back. Only for measuring
	delay: (number, () -> ()) -> (),
	random: () -> number, -- 0 to 1
	id: () -> string, -- a new GUID every time
	played: (userId: number) -> { RaidHistory.Played }?, -- nil unless this server owns the profile and can read its history
}

export type Host = {
	metrics: BoardMetrics.Metrics,
	changed: (MatchRequest.Request) -> (),
	refused: (MatchRequest.Request, MatchRequest.Reason) -> (), -- nothing is held. What it means for the next search is up to MatchCooldown
	seated: (MatchRequest.Request, MatchRequest.Reservation) -> (),
	give: (MatchRequest.Request, MatchRequest.Reason) -> (), -- ends the request as Failed, with its seats if it has any
}

local MatchSearch = {}

function MatchSearch.sleep(deps: Deps, seconds: number)
	local thread = coroutine.running()
	deps.delay(seconds, function()
		task.spawn(thread)
	end)
	coroutine.yield()
end

local function newTicket(deps: Deps, request: MatchRequest.Request): RaidBoard.Request?
	local members = {}
	for _, userId in request.users do
		local played = deps.played(userId)
		if not played then
			return nil
		end
		table.insert(members, { userId = userId, played = played })
	end
	return { ticket = deps.id(), issuedAt = deps.now(), newRaidId = deps.id(), members = members }
end

-- Whoever hears of the change may cancel the request at once, so the generation is the one from before they heard.
local function move(host: Host, request: MatchRequest.Request, phase: MatchRequest.Phase): number
	MatchRequest.move(request, phase)
	local generation = request.generation
	host.changed(request)
	return generation
end

-- Yields until the request has seats, has ended or was changed by someone else.
function MatchSearch.run(deps: Deps, host: Host, store: BoardStore.BoardStore, request: MatchRequest.Request)
	local searchUntil = request.startedAt + MatchPolicy.SEARCH_SECONDS
	local giveUpAt = request.startedAt + MatchPolicy.GIVE_UP_SECONDS
	local refusals, repeats = 0, 0
	while true do
		local ask = request.ask or newTicket(deps, request)
		if not ask then
			host.give(request, "HistoryUnavailable")
			return
		end
		local doubted = request.exposed
		request.ask, request.exposed = ask, true
		local generation = request.generation
		BoardMetrics.add(host.metrics, if doubted then "ticket.repeated" else "ticket.new")
		local result = store.allocate(ask, math.min(MatchPolicy.OPERATION_SECONDS, giveUpAt - deps.clock()))
		if request.generation ~= generation then
			BoardMetrics.add(host.metrics, "answer.superseded")
			return
		end
		local verdict = MatchPolicy.judge(result, doubted)
		BoardMetrics.add(host.metrics, `answer.{verdict.kind}`)
		local pause: number
		if verdict.kind == "Seated" then
			host.seated(request, {
				requestId = request.id,
				ticket = ask.ticket,
				issuedAt = ask.issuedAt,
				raidId = verdict.raidId,
				users = table.clone(request.users),
				arriveBy = verdict.arriveBy,
			})
			return
		elseif verdict.kind == "Stop" then
			request.exposed = verdict.held
			host.give(request, verdict.reason)
			return
		elseif verdict.kind == "Unsure" then
			repeats += 1
			pause = MatchPolicy.repeatAfter(repeats, deps.random())
			if deps.clock() + pause >= giveUpAt then
				host.give(request, "TimedOut")
				return
			elseif request.phase == "Searching" then
				generation = move(host, request, "Resolving")
			end
		else
			request.ask, request.exposed = nil, false
			refusals += 1
			host.refused(request, verdict.reason)
			pause = MatchPolicy.backoff(refusals, deps.random())
			if deps.clock() + pause >= searchUntil then
				host.give(request, verdict.reason)
				return
			elseif request.phase == "Resolving" then
				generation = move(host, request, "Searching")
			end
		end
		if request.generation == generation then
			MatchSearch.sleep(deps, pause)
		end
		if request.generation ~= generation then
			return
		end
	end
end

return MatchSearch
