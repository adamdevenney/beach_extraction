--!strict
-- BoardLive.luau: a small check of BoardStore on Roblox's own memory store. Run by hand in Studio, never by Tests.run.
-- Uses a new map each time, items that expire within 30s, about 100 request units, and removes the keys it made.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local RunService = game:GetService("RunService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardCall = require(Services.BoardCall)
local BoardHelpers = require(script.Parent.BoardHelpers)
local BoardStorage = require(Services.BoardStorage)
local BoardStore = require(Services.BoardStore)
local RaidBoard = require(Services.RaidBoard)
local State = require(Services.RaidBoardState)

local DEV_UNIVERSE_ID = 10792456490
local ITEM_SECONDS = 30
local RIVALS = 8

local request, POOL = BoardHelpers.request, BoardHelpers.POOL

local BoardLive = {}

type Bench = {
	deps: BoardCall.Deps,
	lines: { string },
	store: (matchmakingType: string?) -> BoardStore.BoardStore,
}

local function answer(result: any, expected: string): any
	assert(result.kind == "Answered", `expected {expected}, got {result.kind} {result.cause or result.message}`)
	return BoardHelpers.expect(result.outcome, expected)
end

local function sleep(bench: Bench, seconds: number)
	local thread = coroutine.running()
	bench.deps.delay(seconds, function()
		task.spawn(thread)
	end)
	coroutine.yield()
end

local function timed(bench: Bench, name: string, action: () -> any): any
	local startedAt = bench.deps.clock()
	local result = action()
	table.insert(bench.lines, string.format("%s: %.0f ms", name, (bench.deps.clock() - startedAt) * 1000))
	return result
end

local function oneTicket(bench: Bench)
	local store, now = bench.store(), bench.deps.now()
	local ask = request(1, { 1, 2 }, now)
	local first = answer(
		timed(bench, "first write", function()
			return store.allocate(ask, 10)
		end),
		"Reserved"
	)
	local again = answer(
		timed(bench, "repeat", function()
			return store.allocate(ask, 10)
		end),
		"Reserved"
	)
	assert(first.created and again.repeated and again.arriveBy == first.arriveBy and again.raidId == first.raidId)
	local report: any = {
		raidId = first.raidId,
		jobId = "job",
		revision = 1,
		sentAt = now,
		startedAt = now,
		mix = { 0, 1, 0 },
		settled = { { ticket = ask.ticket, userId = 1 } },
	}
	answer(
		timed(bench, "report", function()
			return store.report(report, 10)
		end),
		"Reported"
	)
	answer(store.report(report, 10), "Duplicate")
	local function verify(userId: number): any
		return store.verify({ raidId = first.raidId, jobId = "job", ticket = ask.ticket, userId = userId }, 10)
	end
	answer(
		timed(bench, "verify", function()
			return verify(2)
		end),
		"Admissible"
	)
	answer(verify(1), "Spent")
	answer(
		timed(bench, "cancel", function()
			return store.cancel({ ticket = ask.ticket, issuedAt = ask.issuedAt }, 10)
		end),
		"Cancelled"
	)
	answer(verify(2), "Spent")
	answer(store.allocate(ask, 10), "Spent")
	answer(store.close(first.raidId, "job", 10), "Closed")
end

-- All from this one server, so it shows how the service handles conflicts but not how independent servers behave.
local function rivals(bench: Bench)
	local results: { any }, stores: { BoardStore.BoardStore } = {}, {}
	local startedAt = bench.deps.clock()
	for number = 1, RIVALS do
		local store = bench.store("Rivals")
		table.insert(stores, store)
		task.spawn(function()
			local first = number * 10
			results[number] = store.allocate(request(number, { first, first + 1, first + 2 }, bench.deps.now()), 12)
		end)
	end
	local slowest, transforms, retries = 0, 0, 0
	for number = 1, RIVALS do
		while not results[number] do
			assert(bench.deps.clock() - startedAt < 20, "a rival never got an answer")
			sleep(bench, 0.05)
		end
	end
	local kinds: { [string]: number } = {}
	for number, store in stores do
		kinds[results[number].kind] = (kinds[results[number].kind] or 0) + 1
		slowest = math.max(slowest, store.metrics.elapsedMax)
		transforms += store.metrics.counts.transforms or 0
		retries += store.metrics.counts.retries or 0
	end
	local board: any = bench.deps.storage.read(bench.store("Rivals").pool)
	local seats, created = 0, 0
	for _, raid in board.raids do
		assert(State.taken(raid) <= 12, "overbooked")
		seats += State.reserved(raid)
	end
	for _, result in results do
		created += if result.kind == "Answered" and result.outcome.created then 1 else 0
	end
	assert(kinds.Answered ~= RIVALS or (seats == RIVALS * 3 and created == #board.raids and created == 2), "a seat was lost or doubled")
	table.insert(
		bench.lines,
		string.format(
			"%d rivals: %s, %d seats in %d raids, %d transforms, %d retries, slowest %.0f ms",
			RIVALS,
			HttpService:JSONEncode(kinds),
			seats,
			#board.raids,
			transforms,
			retries,
			slowest * 1000
		)
	)
end

local function nearCapacity(bench: Bench)
	local store = bench.store("Large")
	local now, board = bench.deps.now(), nil :: any
	for number = 1, 1000 do
		local written = RaidBoard.allocate(board, store.pool, request(number, { number }, now), now)
		if not written then
			break
		end
		board = written
	end
	for number = 2001, 2200 do
		local ask = request(number, {}, now)
		board = RaidBoard.cancel(board, store.pool, { ticket = ask.ticket, issuedAt = now }, now) or board
	end
	timed(bench, "large write", function()
		return bench.deps.storage.update(store.pool, function()
			return board
		end, ITEM_SECONDS)
	end)
	local stored: any = timed(bench, "large read", function()
		return bench.deps.storage.read(store.pool)
	end)
	local bytes = #HttpService:JSONEncode(board)
	assert(#HttpService:JSONEncode(stored) == bytes and State.cost(stored) == State.cost(board), "the board changed in storage")
	table.insert(bench.lines, `large board: {bytes} bytes as JSON, cost {State.cost(board)}`)
	answer(store.allocate(request(5000, { 5000 }, now), 10), "BoardFull")
	answer(store.cancel({ ticket = request(1, {}, now).ticket, issuedAt = now }, 10), "Cancelled")
end

local function expiry(bench: Bench)
	local storage = bench.deps.storage
	local function set(): any
		return storage.update("Expiry", function()
			return { spent = {}, list = {} }
		end, 4)
	end
	assert(set() ~= nil, "a write returns what was written")
	assert(storage.update("Expiry", function()
		return nil
	end, ITEM_SECONDS) == nil, "a cancelled update returns nil")
	sleep(bench, 2.5)
	set()
	sleep(bench, 2.5)
	assert(storage.read("Expiry") ~= nil, "a write did not renew the expiry")
	sleep(bench, 3.5)
	assert(storage.read("Expiry") == nil, "the item outlived its expiry")
	table.insert(bench.lines, "expiry: 4s kept, renewed by a write, not by a cancelled update")
end

local PARTS: { [string]: (Bench) -> () } = { oneTicket = oneTicket, rivals = rivals, nearCapacity = nearCapacity, expiry = expiry }

-- `deps.storage` must be a map nobody else uses.
function BoardLive.check(deps: BoardCall.Deps): { string }
	local bench: Bench = {
		deps = deps,
		lines = {},
		store = function(matchmakingType)
			return assert(BoardStore.new(deps, "SunBleachedResort", 1, matchmakingType or "Default"))
		end,
	}
	assert(deps.storage.read(POOL) == nil, "this map is already in use")
	for name, part in PARTS do
		local ok, problem = pcall(part, bench)
		table.insert(bench.lines, if ok then `PASS {name}` else `FAIL {name}: {problem}`)
	end
	return bench.lines
end

function BoardLive.run(): { string }
	assert(RunService:IsStudio() and game.GameId == DEV_UNIVERSE_ID, "only for the development experience in Studio")
	local name = `RaidBoards_Test_{HttpService:GenerateGUID(false)}`
	local storage = BoardStorage.hashMap(name)
	local lines = BoardLive.check(BoardStorage.deps({
		read = storage.read,
		update = function(key, transform, seconds)
			return storage.update(key, transform, math.min(seconds, ITEM_SECONDS))
		end,
	}))
	for _, key in { POOL, "SunBleachedResort:1:Rivals", "SunBleachedResort:1:Large", "Expiry" } do
		local ok, problem = pcall(function()
			MemoryStoreService:GetHashMap(name):RemoveAsync(key)
		end)
		if not ok then
			table.insert(lines, `not removed, expires by itself: {key}: {problem}`)
		end
	end
	for _, line in lines do
		print(`[BoardLive] {line}`)
	end
	return lines
end

return BoardLive
