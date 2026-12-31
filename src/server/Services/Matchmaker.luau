--!strict
-- Matchmaker.luau: the deployment searches of one lobby server: at most one per player, from Deploy to the hand-over.
-- Users, ids and histories must come from the server, never from a client. Nothing in the game uses it yet.

local BoardMetrics = require(script.Parent.BoardMetrics)
local BoardStore = require(script.Parent.BoardStore)
local MatchCooldown = require(script.Parent.MatchCooldown)
local MatchIndex = require(script.Parent.MatchIndex)
local MatchPolicy = require(script.Parent.MatchPolicy)
local MatchRelease = require(script.Parent.MatchRelease)
local MatchRequest = require(script.Parent.MatchRequest)
local MatchSearch = require(script.Parent.MatchSearch)
local RaidBoard = require(script.Parent.RaidBoard)
local Schema = require(script.Parent.RaidBoardSchema)

type Request = MatchRequest.Request
type Reason = MatchRequest.Reason
type View = MatchRequest.View
type Reservation = MatchRequest.Reservation

export type Deps = MatchSearch.Deps & {
	stores: { [string]: BoardStore.BoardStore }, -- by destination
	changed: (View) -> (), -- after every change of phase. It may call the matchmaker
}

export type Refusal =
	MatchCooldown.Reason
	| "BadRequest"
	| "Closing"
	| "Busy" -- a member is in another request, being handed over, or their old seats are still being given back
	| "Stale" -- that request is over, or is not this player's
	| "NotReserved"
	| "TooLate"
	| "HistoryUnavailable"

export type Matchmaker = {
	metrics: BoardMetrics.Metrics, -- requests and tickets. Calls to the service are in the metrics of each store
	releases: BoardMetrics.Metrics,
	-- Starts a search for one to three players. The same party asking again gets the request it already has.
	begin: (destinationId: string, users: { number }) -> (View?, Refusal?, number?),
	view: (userId: number) -> View?,
	cancel: (userId: number, requestId: string) -> (boolean, Refusal?), -- for the whole party. Safe to repeat
	leave: (userId: number) -> (), -- the player has left this server
	take: (userId: number, requestId: string) -> (Reservation?, Refusal?), -- once: the only permission to deploy
	failed: (requestId: string, users: { number }) -> boolean, -- after `take`: these UserIds did not travel
	revoked: (requestId: string) -> boolean, -- before `take`: the raid no longer has the seats
	close: (seconds: number) -> (), -- yields. The server is closing
	outstanding: () -> { requests: number, releases: number, cooldowns: number },
}

local Matchmaker = {}

function Matchmaker.new(deps: Deps): Matchmaker
	local metrics = BoardMetrics.new()
	local release = MatchRelease.new(deps)
	local cooldown = MatchCooldown.new(deps.clock, deps.random)
	local index = MatchIndex.new()
	local closing = false

	local function changed(request: Request)
		BoardMetrics.add(metrics, `phase.{request.phase}`)
		task.spawn(deps.changed, MatchRequest.view(request))
	end

	local function finish(request: Request, phase: MatchRequest.Phase, reason: Reason?)
		MatchRequest.move(request, phase)
		request.reason = reason or request.reason
		for _, userId in request.users do
			index.remove(request, userId)
		end
		if request.reason then
			BoardMetrics.add(metrics, `reason.{request.reason}`)
		end
		changed(request)
	end

	-- The party stays busy until its seats are certainly gone, so the next ticket cannot meet this one.
	local function abandon(request: Request, ending: "Cancelled" | "Failed", reason: Reason)
		local ask = request.ask
		if not request.exposed or not ask then
			finish(request, ending, reason)
			return
		end
		MatchRequest.move(request, "Cancelling")
		request.reason = reason
		changed(request)
		local seats: RaidBoard.Cancellation = { ticket = ask.ticket, issuedAt = ask.issuedAt }
		release.start(deps.stores[request.destinationId], seats, function()
			finish(request, ending, reason)
		end)
	end

	-- When the board drops the ticket. Nothing has to be cancelled then.
	local function expireLater(request: Request, reservation: Reservation)
		local generation = request.generation
		deps.delay(math.max(reservation.arriveBy - deps.now(), 0), function()
			if request.generation == generation and index.find(request.id) then
				finish(request, "Expired")
			end
		end)
	end

	local host: MatchSearch.Host = {
		metrics = metrics,
		changed = changed,
		refused = function(request, reason)
			cooldown.refused(request.destinationId, request.users, reason)
		end,
		seated = function(request, reservation)
			local seconds = deps.clock() - request.startedAt
			BoardMetrics.elapsed(metrics, seconds)
			if seconds > MatchPolicy.SEARCH_SECONDS then
				BoardMetrics.add(metrics, "reserved.late")
			end
			cooldown.worked(request.destinationId)
			request.reservation = reservation
			MatchRequest.move(request, "Reserved")
			expireLater(request, reservation)
			changed(request)
		end,
		give = function(request, reason)
			local _, seconds = cooldown.check(request.destinationId, request.users)
			request.retryAfter = seconds
			abandon(request, "Failed", reason)
		end,
	}

	local function refuse(reason: Refusal, seconds: number?): (nil, Refusal, number?)
		BoardMetrics.add(metrics, `refused.{reason}`)
		return nil, reason, seconds
	end

	local function begin(destinationId: string, users: { number }): (View?, Refusal?, number?)
		BoardMetrics.add(metrics, "asked")
		local store = deps.stores[destinationId]
		if closing then
			return refuse("Closing")
		elseif not store or not Schema.isParty(users) then
			return refuse("BadRequest")
		end
		for _, userId in users do
			local current = index.of(userId)
			if current and MatchRequest.isPending(current) and MatchRequest.isFor(current, destinationId, users) then
				BoardMetrics.add(metrics, "duplicates")
				return MatchRequest.view(current), nil, nil
			elseif current then
				return refuse("Busy")
			end
		end
		local early, seconds = cooldown.check(destinationId, users)
		if early then
			return refuse(early, seconds)
		end
		local request = MatchRequest.new(deps.id(), destinationId, users, deps.clock())
		index.add(request)
		BoardMetrics.add(metrics, "requests")
		changed(request)
		if request.phase == "Searching" then
			task.spawn(MatchSearch.run, deps, host, store, request)
		end
		return MatchRequest.view(request), nil, nil
	end

	local function cancel(userId: number, requestId: string): (boolean, Refusal?)
		local request = index.of(userId)
		if not request or request.id ~= requestId or request.phase == "HandedOff" then
			return false, "Stale"
		elseif MatchRequest.isPending(request) then
			cooldown.cancelled(request.users)
			abandon(request, "Cancelled", "Requested")
		end
		return true, nil
	end

	local function leave(userId: number)
		local request = index.of(userId)
		if request and MatchRequest.isPending(request) then
			abandon(request, "Cancelled", "MemberLeft")
		elseif request and request.phase == "HandedOff" and not request.returning[userId] then
			request.travelled = true -- most likely, so the seat is not touched
			index.remove(request, userId)
		end
	end

	local function take(userId: number, requestId: string): (Reservation?, Refusal?)
		local request = index.of(userId)
		if not request or request.id ~= requestId then
			return nil, "Stale"
		end
		local reservation = request.reservation
		if request.phase ~= "Reserved" or not reservation then
			return nil, "NotReserved"
		elseif reservation.arriveBy - deps.now() < MatchPolicy.MIN_TRAVEL_SECONDS then
			abandon(request, "Failed", "TooLate")
			return nil, "TooLate"
		end
		for _, member in request.users do
			if not deps.played(member) then
				abandon(request, "Failed", "HistoryUnavailable")
				return nil, "HistoryUnavailable"
			end
		end
		MatchRequest.move(request, "HandedOff")
		expireLater(request, reservation)
		changed(request)
		return MatchRequest.copy(reservation), nil
	end

	local function failed(requestId: string, users: { number }): boolean
		local request = index.find(requestId)
		local reservation = if request then request.reservation else nil
		if not request or not reservation or request.phase ~= "HandedOff" or not Schema.isParty(users) then
			return false
		end
		local seats: { number } = {}
		for _, userId in users do
			if index.of(userId) ~= request then
				return false
			elseif not request.returning[userId] then
				table.insert(seats, userId)
			end
		end
		if #seats == 0 then
			return true
		end
		for _, userId in seats do
			request.returning[userId] = true
		end
		BoardMetrics.add(metrics, "travel.failed")
		-- Always by UserId: the others in the party may have arrived already.
		local cancellation: RaidBoard.Cancellation = { ticket = reservation.ticket, issuedAt = reservation.issuedAt, users = seats }
		release.start(deps.stores[request.destinationId], cancellation, function()
			for _, userId in seats do
				index.remove(request, userId)
			end
			if request.phase == "HandedOff" and not request.travelled and not index.find(requestId) then
				finish(request, "Cancelled", "TeleportFailed")
			end
		end)
		return true
	end

	return {
		metrics = metrics,
		releases = release.metrics,
		begin = begin,
		view = function(userId)
			local request = index.of(userId)
			return if request then MatchRequest.view(request) else nil
		end,
		cancel = cancel,
		leave = leave,
		take = take,
		failed = failed,
		revoked = function(requestId)
			local request = index.find(requestId)
			if not request or request.phase ~= "Reserved" then
				return false
			end
			abandon(request, "Failed", "Revoked")
			return true
		end,
		close = function(seconds)
			local deadline = deps.clock() + seconds
			closing = true
			for _, store in deps.stores do
				store.stop()
			end
			release.close(deadline)
			for _, request in index.all() do
				if MatchRequest.isPending(request) then
					abandon(request, "Cancelled", "Closing")
				end
			end
			while release.count() > 0 and deps.clock() < deadline do
				MatchSearch.sleep(deps, 0.1)
			end
		end,
		outstanding = function()
			return { requests = #index.all(), releases = release.count(), cooldowns = cooldown.size() }
		end,
	}
end

return Matchmaker
