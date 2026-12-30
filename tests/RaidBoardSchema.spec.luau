--!strict
-- RaidBoardSchema.spec.luau: pools stay apart, damaged boards are left alone and the largest board fits its key.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local Destination = require(game:GetService("ReplicatedStorage").Shared.Configs.Destination)
local MatchConfig = require(game:GetService("ReplicatedStorage").Shared.Configs.MatchConfig)
local RaidBoard = require(Services.RaidBoard)
local RaidBoardReport = require(Services.RaidBoardReport)
local Schema = require(Services.RaidBoardSchema)
local State = require(Services.RaidBoardState)

local request, allocate, expect = BoardHelpers.request, BoardHelpers.allocate, BoardHelpers.expect

local T = 1798675200
local LIMIT_BYTES = 32 * 1024

local cases = {}

function cases.poolsAreSeparate()
	local resort = RaidBoard.pool(Destination.id, 1, "Default")
	assert(resort == BoardHelpers.POOL, "the playable destination must be configured")
	assert(RaidBoard.pool(Destination.id, 2, "Default") ~= resort)
	assert(RaidBoard.pool(Destination.id, 1, "XboxOnly") ~= resort)
	assert(RaidBoard.pool("VolcanoSpa", 1, "Default") == nil, "not playable yet")
	assert(RaidBoard.pool(Destination.id, 0, "Default") == nil and RaidBoard.pool(Destination.id, 1, "") == nil)
	for _, name in { "Default", "XboxOnly", "PlayStationOnly" } do
		assert(#assert(RaidBoard.pool(Destination.id, 1, name)) <= 128, "the key must fit")
	end
end

function cases.aBoardIsOnlyUsedByItsOwnPool()
	local pool = BoardHelpers.pool()
	expect(allocate(pool, request(1, { 1 }, T), T), "Reserved")
	for _, other in { "VolcanoSpa:1:Default", "SunBleachedResort:2:Default", "SunBleachedResort:1:XboxOnly" } do
		local written, outcome = RaidBoard.allocate(pool.value, other, request(2, { 2 }, T), T)
		assert(written == nil and expect(outcome, "Malformed"))
	end
end

-- One sound raid with a part-used trio, after `change` has damaged it.
local function build(change: (any, any, any) -> ()): any
	local ticket = { id = "t1", expiresAt = T + 40, users = { 1, 2, 3 }, gone = { 2 } }
	local raid = { id = "r1", createdAt = T, startedAt = T, leaseUntil = T + 40, jobId = "job", revision = 1, mix = { 1, 0, 0 } } :: any
	raid.tickets = { ticket }
	local board = { pool = BoardHelpers.POOL, spent = { t0 = T + 5 }, raids = { raid } }
	change(board, raid, ticket)
	return board
end

function cases.damagedBoardsAreNeverWritten()
	assert(Schema.read(build(function() end), BoardHelpers.POOL), "the unchanged board is sound")
	local changes: { (any, any, any) -> () } = {
		function(board)
			board.pool = nil
		end,
		function(board)
			board.raids = nil
		end,
		function(board)
			board.raids = { [2] = board.raids[1] }
		end,
		function(board)
			board.spent = nil
		end,
		function(board)
			board.spent.t1 = T + 5
		end,
		function(board)
			board.spent.t0 = "soon"
		end,
		function(board, raid)
			table.insert(board.raids, raid)
		end,
		function(_, raid)
			raid.id = 5
		end,
		function(_, raid)
			raid.leaseUntil = nil
		end,
		function(_, raid)
			raid.createdAt = 0 / 0
		end,
		function(_, raid)
			raid.jobId = nil
		end,
		function(_, raid)
			raid.revision = 0
		end,
		function(_, raid)
			raid.mix = { 11, 0, 0 }
		end,
		function(_, raid)
			raid.mix = { 1, 0 }
		end,
		function(_, raid)
			raid.startedAt = "now"
		end,
		function(_, raid, ticket)
			table.insert(raid.tickets, { id = "t2", expiresAt = T + 1, users = { ticket.users[1] } })
		end,
		function(_, raid)
			table.insert(raid.tickets, { id = "t1", expiresAt = T + 1, users = { 8 } })
		end,
		function(_, _, ticket)
			ticket.users = {}
		end,
		function(_, _, ticket)
			ticket.users = { 1, 2, 3, 4 }
		end,
		function(_, _, ticket)
			ticket.gone = { 1, 2, 3 }
		end,
		function(_, _, ticket)
			ticket.gone = { 4 }
		end,
		function(_, _, ticket)
			ticket.expiresAt = math.huge
		end,
	}
	local values: { any } = { "text", 5, true, {} }
	for _, change in changes do
		table.insert(values, build(change))
	end
	local ask = request(5, { 50 }, T)
	local heartbeat: any = { raidId = "r1", jobId = "job", revision = 2, sentAt = T, startedAt = T, mix = { 0, 0, 0 }, settled = {} }
	for index, value in values do
		local results = {
			{ RaidBoard.allocate(value, BoardHelpers.POOL, ask, T) },
			{ RaidBoard.cancel(value, BoardHelpers.POOL, { ticket = ask.ticket, issuedAt = T }, T) },
			{ RaidBoard.expire(value, BoardHelpers.POOL, T) },
			{ RaidBoardReport.report(value, BoardHelpers.POOL, heartbeat, T) },
			{ RaidBoardReport.close(value, BoardHelpers.POOL, "r1", "job", T) },
		} :: { any }
		for operation, result in results do
			assert(result[1] == nil and result[2].reason == "Malformed", `value {index}, operation {operation}`)
		end
	end
end

function cases.readingCopiesEverything()
	local board = build(function() end)
	local copy: any = Schema.read(board, BoardHelpers.POOL)
	assert(copy ~= board and copy.raids[1] ~= board.raids[1] and copy.spent ~= board.spent)
	assert(copy.raids[1].mix ~= board.raids[1].mix and copy.raids[1].tickets[1].users ~= board.raids[1].tickets[1].users)
end

-- A raid with `parties` part-used parties of `size`, the largest ids, and times that need every digit.
local function heavyRaid(index: number, parties: number, size: number): any
	local time = T + 0.1234567
	local raid: any = { id = BoardHelpers.id("4a1d", index), createdAt = time, startedAt = time, leaseUntil = time + 40 }
	raid.jobId, raid.revision, raid.mix, raid.tickets = BoardHelpers.id("10b", index), 1000000, { 0, 0, 12 - parties }, {}
	for number = 1, parties do
		local ticket: any = { id = BoardHelpers.id("71c4e7", index * 100 + number), expiresAt = time + 45, users = {} }
		for position = 1, size do
			table.insert(ticket.users, 2 ^ 53 - index * 100 - number * 3 - position)
		end
		ticket.gone = if size == 3 then { 1, 2 } elseif size == 2 then { 1 } else nil
		table.insert(raid.tickets, ticket)
	end
	return raid
end

-- Fills the budget exactly as allocation would allow, with each shape that could be the largest.
function cases.largestBoardsFitTheirKey()
	local largest = 0
	for _, shape in { { 12, 3 }, { 12, 2 }, { 12, 1 }, { 4, 3 }, { 1, 1 }, { 0, 1 } } do
		local board: any = { pool = BoardHelpers.POOL, raids = {}, spent = {} }
		repeat
			table.insert(board.raids, heavyRaid(#board.raids + 1, shape[1], shape[2]))
		until State.cost(board) > MatchConfig.MAX_BOARD_BYTES
		table.remove(board.raids)
		local number = 0
		repeat
			number += 1
			board.spent[BoardHelpers.id("5be47", number)] = T + 45.1234567
		until State.cost(board) > MatchConfig.MAX_BOARD_BYTES
		board.spent[BoardHelpers.id("5be47", number)] = nil
		assert(Schema.read(board, BoardHelpers.POOL), "the measured board must be a sound one")
		local bytes = #HttpService:JSONEncode(board)
		assert(bytes <= State.cost(board), `{bytes} bytes cost only {State.cost(board)}`)
		largest = math.max(largest, bytes)
	end
	print(`[RaidBoard] largest possible board: {largest} bytes of {LIMIT_BYTES}`)
	assert(largest > MatchConfig.MAX_BOARD_BYTES * 0.9, "the estimate wastes no more than a tenth")
	assert(largest <= MatchConfig.MAX_BOARD_BYTES and MatchConfig.MAX_BOARD_BYTES <= LIMIT_BYTES * 0.75)
end

-- Fresh boards with today's ids: 11-digit players and whole-second times.
function cases.typicalSizes()
	for _, size in { 1, 2, 3 } do
		local pool = BoardHelpers.pool()
		local parties = 24 / size
		for index = 1, parties do
			local users = {}
			for position = 1, size do
				table.insert(users, 10000000000 + index * 10 + position)
			end
			expect(allocate(pool, request(index, users, T), T), "Reserved")
		end
		print(`[RaidBoard] 24 travellers in parties of {size}: {#HttpService:JSONEncode(pool.value)} bytes`)
		assert(#pool.value.raids == 2)
	end
end

return cases
