--!strict
-- RaidHelpers.luau: a dedicated raid server on the simulated board, with a scripted gateway in place of the real handoff.
-- Reservations are made by a real lobby BoardStore, so arrivals are judged by the same rules as in the game.

local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)
local FakeServer = require(script.Parent.FakeServer)
local RaidGateway = require(game:GetService("ServerScriptService").Server.Services.RaidGateway)

type Player = FakeServer.Player

export type Party = { players: { Player }, raidId: string, ticket: string, arriveBy: number }

export type World = {
	fake: FakeMemory.Fake,
	server: FakeServer.Server,
	raids: any,
	gateway: any, -- a test may replace any step
	evidence: { [Player]: RaidGateway.Arrival },
	calls: { string }, -- every step that ran after identify, in order
	advance: (number) -> (),
	reserve: (size: number) -> Party,
	start: (raidId: string, claim: { [string]: any }?) -> (),
	arrive: (Player) -> (),
	enter: (Party) -> (),
	leave: (Player) -> (),
	close: () -> { done: boolean },
	phase: () -> string,
	why: () -> string?,
	raid: () -> any, -- as the board has it now
	called: (string) -> number,
}

local RaidHelpers = {}

RaidHelpers.JOB = "job"

function RaidHelpers.new(): World
	local fake = FakeMemory.new()
	local server = FakeServer.new(fake.time, true);
	(require(server.modules.Clock) :: any).utc = fake.now -- whole seconds, as os.time gives
	local raids = require(server.modules.RaidServer) :: any
	local lobby = fake.server()
	local evidence: { [Player]: RaidGateway.Arrival } = {}
	local calls: { string } = {}
	local parties = 0
	local watched: string? = nil

	local function step(name: string): (Player) -> boolean
		return function()
			table.insert(calls, name)
			return true
		end
	end
	local gateway: any = {
		board = fake.server(),
		identify = function(player: Player)
			return evidence[player]
		end,
		accept = step("accept"),
		prepare = step("prepare"),
		enter = step("enter"),
		play = step("play"),
		abandon = step("abandon"),
	}

	local world: any = {
		fake = fake,
		server = server,
		raids = raids,
		gateway = gateway,
		evidence = evidence,
		calls = calls,
		advance = fake.time.advance,
	}

	function world.reserve(size: number): Party
		parties += 1
		local players, users = {}, {}
		for i = 1, size do
			players[i] = FakeServer.player(`P{parties}-{i}`)
			users[i] = players[i].UserId
		end
		local ask = BoardHelpers.request(parties, users, fake.now())
		local result = fake.settle(
			fake.start(function()
				return lobby.allocate(ask)
			end),
			0
		)
		local outcome = FakeMemory.answer(result, "Reserved")
		for i, player in players do
			evidence[player] = {
				cycleId = outcome.raidId,
				raidId = BoardHelpers.id("5e1f", parties * 10 + i),
				ticket = ask.ticket,
				partySize = size,
				arriveBy = outcome.arriveBy,
			}
		end
		return { players = players, raidId = outcome.raidId, ticket = ask.ticket, arriveBy = outcome.arriveBy }
	end

	function world.start(raidId: string, claim: { [string]: any }?)
		watched = raidId
		gateway.claim = gateway.claim
			or function()
				local proof: any =
					{ cycleId = raidId, destination = "SunBleachedResort", jobId = RaidHelpers.JOB, cycleOwner = RaidHelpers.JOB }
				for key, value in claim or {} do
					proof[key] = if value == false then nil else value
				end
				return proof
			end
		raids.start("SunBleachedResort", gateway)
	end

	function world.arrive(player: Player)
		task.spawn(assert(server.host.handlers).join, player)
	end

	function world.enter(party: Party)
		for _, player in party.players do
			world.arrive(player)
			assert(server.cycle.isActive(player.UserId, party.raidId), `not in play: {server.host.dismissed[player]}`)
		end
	end

	function world.leave(player: Player)
		player.Parent = nil
		task.spawn(assert(server.host.handlers).leave, player)
	end

	function world.close(): { done: boolean }
		local box = { done = false }
		task.spawn(function()
			assert(server.host.handlers).close(Enum.CloseReason.DeveloperShutdown)
			box.done = true
		end)
		return box
	end

	function world.phase(): string
		return (raids.status())
	end

	function world.why(): string?
		local _, reason = raids.status()
		return reason
	end

	function world.raid(): any
		return BoardHelpers.raid({ value = fake.read(BoardHelpers.POOL), name = "" }, assert(watched))
	end

	function world.called(name: string): number
		local total = 0
		for _, call in calls do
			total += if call == name then 1 else 0
		end
		return total
	end

	return world
end

return RaidHelpers
