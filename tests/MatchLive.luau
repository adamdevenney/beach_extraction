--!strict
-- MatchLive.luau: a small check of Matchmaker on Roblox's own memory store. Run by hand in Studio, never by Tests.run.
-- Uses a new map each time, made-up players, items that expire within 60s, about 80 request units, and removes its key.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local RunService = game:GetService("RunService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardCall = require(Services.BoardCall)
local BoardHelpers = require(script.Parent.BoardHelpers)
local BoardStorage = require(Services.BoardStorage)
local BoardStore = require(Services.BoardStore)
local Matchmaker = require(Services.Matchmaker)
local MatchRequest = require(Services.MatchRequest)

local DEV_UNIVERSE_ID = 10792456490
local ITEM_SECONDS = 60
local LIMIT_SECONDS = 20
local PLACE, POOL = "SunBleachedResort", BoardHelpers.POOL
local PARTIES = 8

type Lobby = { matchmaker: Matchmaker.Matchmaker, last: { [number]: MatchRequest.View }, played: { [number]: any } }
type Bench = { deps: BoardCall.Deps, lines: { string }, lobbies: { Lobby } }

local MatchLive = {}

local function newLobby(deps: BoardCall.Deps): Lobby
	local last: { [number]: MatchRequest.View }, played: { [number]: any } = {}, {}
	local store = assert(BoardStore.new(deps, PLACE, 1, "Default"))
	local matchmaker = Matchmaker.new({
		now = deps.now,
		clock = deps.clock,
		delay = deps.delay,
		random = deps.random,
		id = function()
			return HttpService:GenerateGUID(false)
		end,
		played = function(userId)
			return played[userId] or {}
		end,
		stores = { [PLACE] = store },
		changed = function(view)
			for _, userId in view.users do
				last[userId] = view
			end
		end,
	})
	return { matchmaker = matchmaker, last = last, played = played }
end

local function sleep(bench: Bench, seconds: number)
	local thread = coroutine.running()
	bench.deps.delay(seconds, function()
		task.spawn(thread)
	end)
	coroutine.yield()
end

local function begin(lobby: Lobby, users: { number }): string
	local view, reason = lobby.matchmaker.begin(PLACE, users)
	return assert(view, `refused: {reason}`).id
end

-- Yields until the player's request reaches one of these phases. Returns the seconds it took.
local function reach(bench: Bench, lobby: Lobby, userId: number, ...: string): number
	local startedAt = bench.deps.clock()
	while not table.find({ ... }, lobby.last[userId].phase) do
		assert(bench.deps.clock() - startedAt < LIMIT_SECONDS, `player {userId} is still {lobby.last[userId].phase}`)
		sleep(bench, 0.02)
	end
	return bench.deps.clock() - startedAt
end

local function seats(bench: Bench): { [number]: string }
	local found = {}
	for _, raid in (bench.deps.storage.read(POOL) :: any).raids do
		for _, ticket in raid.tickets do
			for position, userId in ticket.users do
				if not table.find(ticket.gone or {}, position) then
					assert(not found[userId], "a player holds two seats")
					found[userId] = raid.id
				end
			end
		end
	end
	return found
end

local function say(bench: Bench, name: string, seconds: number)
	table.insert(bench.lines, string.format("%s: %.0f ms", name, seconds * 1000))
end

local function reserveJoinAndAvoid(bench: Bench)
	local first, second = bench.lobbies[1], bench.lobbies[2]
	local id = begin(first, { 1 })
	assert(begin(first, { 1 }) == id, "a repeated request started another search")
	say(bench, "first search", reach(bench, first, 1, "Reserved", "Failed"))
	local reservation = assert(first.matchmaker.take(1, id), "no permission to deploy")
	begin(second, { 2, 3 })
	say(bench, "joining from another lobby", reach(bench, second, 2, "Reserved", "Failed"))
	local found = seats(bench)
	assert(found[1] == reservation.raidId and found[2] == found[1] and found[3] == found[1], "they did not meet")
	second.played[4] = { { raidId = found[1], expiresAt = bench.deps.now() + 100 } }
	begin(second, { 4 })
	reach(bench, second, 4, "Reserved", "Failed")
	found = seats(bench)
	assert(found[4] and found[4] ~= found[1], "sent back into a recent raid")
	assert(first.matchmaker.failed(id, { 1 }))
	reach(bench, first, 1, "Cancelled")
	found = seats(bench)
	assert(not found[1] and found[2], "the wrong seat was given back")
end

local function cancelInFlight(bench: Bench)
	local lobby = bench.lobbies[1]
	for number, wait in { 0, 0.1, 0.25 } do
		local userId = 10 + number
		local id = begin(lobby, { userId })
		if wait > 0 then
			sleep(bench, wait)
		end
		assert(lobby.matchmaker.cancel(userId, id))
		say(bench, `cancelled {wait * 1000} ms into a search`, reach(bench, lobby, userId, "Cancelled"))
		assert(not lobby.matchmaker.take(userId, id))
	end
	sleep(bench, 1)
	local found = seats(bench)
	assert(not found[11] and not found[12] and not found[13], "a cancelled player kept a seat")
end

-- Lobbies of one server. How independent servers compete still has to be measured with live ones.
local function crowd(bench: Bench)
	for number = 1, PARTIES do
		begin(bench.lobbies[number % 2 + 1], { number * 100, number * 100 + 1, number * 100 + 2 })
	end
	local slowest, reserved = 0, 0
	for number = 1, PARTIES do
		local lobby = bench.lobbies[number % 2 + 1]
		slowest += reach(bench, lobby, number * 100, "Reserved", "Failed", "Cancelled")
		reserved += if lobby.last[number * 100].phase == "Reserved" then 1 else 0
	end
	local found = seats(bench)
	for number = 1, PARTIES do
		local whole = found[number * 100] ~= nil
			and found[number * 100] == found[number * 100 + 1]
			and found[number * 100] == found[number * 100 + 2]
		assert(whole == (bench.lobbies[number % 2 + 1].last[number * 100].phase == "Reserved"), "a lobby and the board disagree")
	end
	say(bench, `{PARTIES} parties of three at once, {reserved} reserved, all done after`, slowest)
end

local function close(bench: Bench)
	for _, lobby in bench.lobbies do
		lobby.matchmaker.close(10)
	end
	assert(next(seats(bench)) == nil, "seats were left behind")
end

local PARTS: { { name: string, run: (Bench) -> () } } = {
	{ name = "reserveJoinAndAvoid", run = reserveJoinAndAvoid },
	{ name = "cancelInFlight", run = cancelInFlight },
	{ name = "crowd", run = crowd },
	{ name = "close", run = close },
}

-- `deps.storage` must be a map nobody else uses.
function MatchLive.check(deps: BoardCall.Deps): { string }
	assert(deps.storage.read(POOL) == nil, "this map is already in use")
	local bench: Bench = { deps = deps, lines = {}, lobbies = { newLobby(deps), newLobby(deps) } }
	for _, part in PARTS do
		local ok, problem = pcall(part.run, bench)
		table.insert(bench.lines, if ok then `PASS {part.name}` else `FAIL {part.name}: {problem}`)
	end
	return bench.lines
end

function MatchLive.run(): { string }
	assert(RunService:IsStudio() and game.GameId == DEV_UNIVERSE_ID, "only for the development experience in Studio")
	local name = `RaidBoards_Test_{HttpService:GenerateGUID(false)}`
	local storage = BoardStorage.hashMap(name)
	local requests, transforms = 0, 0
	local lines = MatchLive.check(BoardStorage.deps({
		read = function(key)
			requests += 1
			return storage.read(key)
		end,
		update = function(key, transform, seconds)
			requests += 1
			return storage.update(key, function(value)
				transforms += 1
				return transform(value)
			end, math.min(seconds, ITEM_SECONDS))
		end,
	}))
	table.insert(lines, `{requests} calls, {transforms} transforms`)
	local ok, problem = pcall(function()
		MemoryStoreService:GetHashMap(name):RemoveAsync(POOL)
	end)
	if not ok then
		table.insert(lines, `not removed, expires by itself: {problem}`)
	end
	for _, line in lines do
		print(`[MatchLive] {line}`)
	end
	return lines
end

return MatchLive
