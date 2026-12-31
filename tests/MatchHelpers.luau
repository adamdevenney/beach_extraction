--!strict
-- MatchHelpers.luau: lobby servers with a real Matchmaker and BoardStore on the simulated memory store.
-- Every board written is checked. `scripted` replaces the store where a test needs one exact answer.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardMetrics = require(Services.BoardMetrics)
local BoardStore = require(Services.BoardStore)
local Matchmaker = require(Services.Matchmaker)
local MatchRequest = require(Services.MatchRequest)
local RaidBoard = require(Services.RaidBoard)
local RaidHistory = require(Services.RaidHistory)
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)

export type Lobby = {
	matchmaker: Matchmaker.Matchmaker,
	store: BoardStore.BoardStore,
	log: { MatchRequest.View },
	histories: { [number]: any }, -- false: the profile is not loaded here
	asks: { any }, -- every ticket sent, repeats included
	onChanged: (MatchRequest.View) -> (),
	begin: (...number) -> MatchRequest.View,
	refused: (string, ...number) -> number?,
	phases: (number) -> string,
	last: (number) -> MatchRequest.View,
	close: (number) -> FakeMemory.Box,
}

local MatchHelpers = {}

MatchHelpers.PLACE = "SunBleachedResort"

local ids = 0

local function copyOf(ask: any): any
	local copy = table.clone(ask)
	copy.members = table.clone(ask.members)
	return copy
end

function MatchHelpers.world(oneWay: number?): FakeMemory.Fake
	local fake = FakeMemory.new()
	fake.state.latency = function()
		return oneWay or 0
	end
	fake.state.onCommit = function(_, board, at)
		local problem = BoardHelpers.problem(board, at)
		assert(not problem, problem)
	end
	return fake
end

function MatchHelpers.lobby(fake: FakeMemory.Fake, changes: { store: any?, skew: number?, random: (() -> number)? }?): Lobby
	local options: any = changes or {}
	local deps = fake.deps(options.skew)
	local real: any = options.store or fake.server(options.skew)
	local lobby = {} :: any
	lobby.log, lobby.histories, lobby.asks = {}, {}, {}
	lobby.onChanged = function() end
	local store = table.clone(real)
	store.allocate = function(ask: any, seconds: number?)
		table.insert(lobby.asks, { ask = copyOf(ask), at = deps.clock(), seconds = seconds })
		return real.allocate(ask, seconds)
	end
	lobby.store = store
	lobby.matchmaker = Matchmaker.new({
		now = deps.now,
		clock = deps.clock,
		delay = deps.delay,
		random = options.random or deps.random,
		id = function()
			ids += 1
			return BoardHelpers.id("1d", ids)
		end,
		played = function(userId: number): { RaidHistory.Played }?
			local history = lobby.histories[userId]
			return if history == false then nil else RaidHistory.live(history or {}, deps.now())
		end,
		stores = { [MatchHelpers.PLACE] = store },
		changed = function(view)
			table.insert(lobby.log, view)
			lobby.onChanged(view)
		end,
	})
	lobby.begin = function(...: number): MatchRequest.View
		local view, reason = lobby.matchmaker.begin(MatchHelpers.PLACE, { ... })
		return assert(view, `refused: {reason}`)
	end
	lobby.refused = function(expected: string, ...: number): number?
		local view, reason, seconds = lobby.matchmaker.begin(MatchHelpers.PLACE, { ... })
		assert(not view and reason == expected, `expected {expected}, got {reason or "a request"}`)
		return seconds
	end
	lobby.last = function(userId: number): MatchRequest.View
		for index = #lobby.log, 1, -1 do
			if table.find(lobby.log[index].users, userId) then
				return lobby.log[index]
			end
		end
		error("nothing was ever said about that player")
	end
	lobby.phases = function(userId: number): string
		local phases = {}
		for _, view in lobby.log do
			if table.find(view.users, userId) then
				table.insert(phases, view.phase)
			end
		end
		return table.concat(phases, ">")
	end
	lobby.close = function(seconds: number): FakeMemory.Box
		return fake.start(function(): any
			lobby.matchmaker.close(seconds)
			return nil
		end)
	end
	return lobby
end

-- Answers allocations from a list, the last one again and again. Cancellations work once `refusals` have been given.
function MatchHelpers.scripted(answers: { any }, refusals: { any }?): any
	local store = { pool = "Scripted", metrics = BoardMetrics.new(), allocations = 0, cancellations = {} } :: any
	store.allocate = function()
		store.allocations += 1
		return answers[math.min(store.allocations, #answers)]
	end
	store.cancel = function(request: any)
		table.insert(store.cancellations, request)
		local refusal = if refusals then refusals[#store.cancellations] else nil
		return refusal or { kind = "Answered", outcome = { kind = "Cancelled", released = 1, raidRemoved = false }, recovered = false }
	end
	store.stop = function() end
	return store
end

function MatchHelpers.refusal(reason: string): any
	return { kind = "Answered", outcome = { kind = "Refuse", reason = reason }, recovered = false }
end

-- Valid seats of real parties, without the ones `fill` added.
function MatchHelpers.seats(fake: FakeMemory.Fake): { [number]: string }
	local seats = {}
	for _, raid in (fake.read(BoardHelpers.POOL) or { raids = {} }).raids do
		for _, ticket in raid.tickets do
			for position, userId in ticket.users do
				if userId < 1e6 and fake.now() < ticket.expiresAt and not table.find(ticket.gone or {}, position) then
					assert(not seats[userId], "a player holds two seats")
					seats[userId] = raid.id
				end
			end
		end
	end
	return seats
end

function MatchHelpers.noSeats(fake: FakeMemory.Fake)
	assert(next(MatchHelpers.seats(fake)) == nil, "seats were left behind")
end

-- A board without room for one more reservation. Its raids are all full.
function MatchHelpers.fill(fake: FakeMemory.Fake)
	local board: any = nil
	for number = 1, 1000 do
		local ask = BoardHelpers.request(5e6 + number, { 1e6 + number }, fake.now())
		local written = RaidBoard.allocate(board, BoardHelpers.POOL, ask, fake.now())
		if not written then
			break
		end
		board = written
	end
	fake.write(BoardHelpers.POOL, board)
end

function MatchHelpers.idle(lobby: Lobby)
	local left = lobby.matchmaker.outstanding()
	assert(left.requests == 0 and left.releases == 0, `{left.requests} requests and {left.releases} releases are left`)
end

return MatchHelpers
