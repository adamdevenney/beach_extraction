--!strict
-- MatchSim.luau: parties on several yachts, raid servers and one slow board that fails often for 10s of every 40.
-- Every board and permission to deploy is checked. Delays imitate what Studio measured: 0.15-0.3s, now and then 2-4s.

local Services = game:GetService("ServerScriptService").Server.Services
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeMemory = require(script.Parent.FakeMemory)
local Helpers = require(script.Parent.MatchHelpers)
local MatchPolicy = require(Services.MatchPolicy)
local RaidHistory = require(Services.RaidHistory)

local LOBBIES = 5
local FAULTS: { FakeMemory.Fault } = { "refuse", "throttle", "lost", "dropped", "conflict", "early", "middle", "answered" }

export type Settings = { seed: number, parties: number, seconds: number, faults: number, outage: number, slow: number, givingUp: number }
export type World = {
	fake: FakeMemory.Fake,
	random: Random,
	lobbies: { Helpers.Lobby },
	histories: { [number]: any },
	over: { [string]: boolean }, -- tickets of requests that have ended
	raids: { [string]: any },
	counts: { [string]: number },
	delays: { number },
	problems: { string },
	boxes: { FakeMemory.Box },
	open: boolean,
	landing: boolean, -- a lost write is being delivered, long after it was worked out
}

local MatchSim = {}

local function count(world: World, name: string)
	world.counts[name] = (world.counts[name] or 0) + 1
end

local function check(world: World, condition: any, problem: string)
	if not condition then
		table.insert(world.problems, problem)
	end
end

local function run(world: World, action: () -> ())
	table.insert(
		world.boxes,
		world.fake.start(function(): any
			action()
			return nil
		end)
	)
end

-- Admits whoever arrives in time, once, and reports until the board needs no more.
local function runRaid(world: World, raidId: string)
	local fake, raid = world.fake, world.raids[raidId]
	local store = fake.server()
	local revision, startedAt = 0, nil :: number?
	local mix, settled: { any } = { 0, 0, 0 }, {}
	while world.open do
		for _, traveller in raid.arrivals do
			if fake.now() < traveller.arriveBy then
				check(world, not raid.inside[traveller.userId], "entered the same raid twice")
				raid.inside[traveller.userId] = true
				startedAt = startedAt or fake.now()
				mix[traveller.size] += 1
				table.insert(settled, { ticket = traveller.ticket, userId = traveller.userId })
				local history = RaidHistory.record(world.histories[traveller.userId] or {}, raidId, startedAt :: number, fake.now())
				world.histories[traveller.userId] = assert(history)
				count(world, "entered")
			end
		end
		raid.arrivals = {}
		check(world, mix[1] + mix[2] + mix[3] <= 12, "too many players in a raid")
		revision += 1
		local report =
			FakeMemory.report(raidId, revision, fake.now(), { jobId = raidId, startedAt = startedAt, mix = mix, settled = settled })
		local result: any = store.report(report)
		if result.kind == "Answered" and (result.outcome.kind == "Retired" or result.outcome.reason == "NoRaid") then
			return
		end
		fake.time.wait(world.random:NextNumber(3, 8))
	end
end

local function checkTake(world: World, users: { number }, reservation: any)
	local held = 0
	for _, raid in world.fake.read(BoardHelpers.POOL).raids do
		for _, ticket in raid.tickets do
			if ticket.id == reservation.ticket and raid.id == reservation.raidId then
				held = #ticket.users - #(ticket.gone or {})
			end
		end
	end
	check(world, held == #users, `{held} of {#users} seats behind a permission to deploy`)
	check(world, not world.over[reservation.ticket], "a finished ticket was handed over")
	for _, userId in users do
		for _, entry in RaidHistory.live(world.histories[userId] or {}, world.fake.now()) do
			check(world, entry.raidId ~= reservation.raidId, "sent back into a recent raid")
		end
	end
end

local function travel(world: World, lobby: Helpers.Lobby, users: { number }, reservation: any)
	local random, fake = world.random, world.fake
	if not world.raids[reservation.raidId] then
		world.raids[reservation.raidId] = { arrivals = {}, inside = {} }
		run(world, function()
			runRaid(world, reservation.raidId)
		end)
	end
	local stayed = {}
	for _, userId in users do
		if random:NextNumber() < 0.1 then
			table.insert(stayed, userId)
		else
			lobby.matchmaker.leave(userId)
		end
	end
	if #stayed > 0 then
		count(world, "teleport failed")
		check(world, lobby.matchmaker.failed(reservation.requestId, stayed), "a failed teleport was refused")
	end
	fake.time.wait(random:NextNumber(3, 20))
	for _, userId in users do
		if not table.find(stayed, userId) then
			table.insert(
				world.raids[reservation.raidId].arrivals,
				{ ticket = reservation.ticket, userId = userId, size = #users, arriveBy = reservation.arriveBy }
			)
		end
	end
	fake.time.wait(random:NextNumber(45, 90))
end

local function deploy(world: World, lobby: Helpers.Lobby, users: { number }, givingUp: number)
	local random, fake = world.random, world.fake
	for _, userId in users do
		lobby.histories[userId] = world.histories[userId]
	end
	local startedAt = fake.time.now()
	local view = lobby.matchmaker.begin(Helpers.PLACE, users)
	if not view then
		count(world, "refused at once")
		return
	end
	local again = lobby.matchmaker.begin(Helpers.PLACE, users)
	check(world, not again or again.id == view.id, "a second search for the same party")
	local stopAt = if random:NextNumber() < givingUp then startedAt + random:NextNumber(0, 4) else math.huge
	while true do
		local current = lobby.matchmaker.view(users[1])
		if not current or current.id ~= view.id then
			break
		elseif current.phase == "Reserved" then
			local reservation = lobby.matchmaker.take(users[1], view.id)
			if reservation then
				table.insert(world.delays, fake.time.now() - startedAt)
				checkTake(world, users, reservation)
				travel(world, lobby, users, reservation)
			end
			return
		elseif fake.time.now() >= stopAt then
			count(world, "gave up")
			if random:NextNumber() < 0.5 then
				lobby.matchmaker.cancel(users[1], view.id)
			else
				lobby.matchmaker.leave(users[#users])
			end
			stopAt = math.huge
		end
		check(world, fake.time.now() - startedAt <= MatchPolicy.GIVE_UP_SECONDS + MatchPolicy.RELEASE_SECONDS + 1, "a request never ended")
		fake.time.wait(0.05)
	end
	count(world, `ended {lobby.last(users[1]).reason}`)
end

function MatchSim.run(settings: Settings): World
	local fake = Helpers.world()
	local random = Random.new(settings.seed)
	local world: World = {
		fake = fake,
		random = random,
		lobbies = {},
		histories = {},
		over = {},
		raids = {},
		counts = {},
		delays = {},
		problems = {},
		boxes = {},
		open = true,
		landing = false,
	}
	fake.state.latency = function()
		return if random:NextNumber() < settings.slow then random:NextNumber(0.6, 1.3) else random:NextNumber(0.05, 0.1)
	end
	fake.state.fault = function(): FakeMemory.Fault?
		local chance = if fake.time.now() % 40 < 10 then settings.outage else settings.faults
		return if world.open and random:NextNumber() < chance then FAULTS[random:NextInteger(1, #FAULTS)] else nil
	end
	fake.state.onCommit = function(_, board, at)
		local problem = BoardHelpers.problem(board, at)
		local outdated = problem and (string.find(problem, "expired", 1, true) or string.find(problem, "useless", 1, true))
		check(world, not problem or (world.landing and outdated), tostring(problem))
		for _, raid in board.raids do
			for _, ticket in raid.tickets do
				check(world, not world.over[ticket.id], "seats came back after their request had ended")
			end
		end
	end
	for _ = 1, LOBBIES do
		local lobby = Helpers.lobby(fake, {
			random = function()
				return random:NextNumber()
			end,
		})
		lobby.onChanged = function(view)
			if view.phase == "Cancelled" or view.phase == "Failed" or view.phase == "Expired" then
				for _, sent in lobby.asks do
					if sent.ask.members[1].userId == view.users[1] then
						world.over[sent.ask.ticket] = true
					end
				end
			end
		end
		table.insert(world.lobbies, lobby)
	end
	for party = 1, settings.parties do
		run(world, function()
			local users = {}
			for number = 1, random:NextInteger(1, 3) do
				table.insert(users, party * 10 + number)
			end
			fake.time.wait(random:NextNumber(0, 10))
			while world.open do
				deploy(world, world.lobbies[random:NextInteger(1, LOBBIES)], users, settings.givingUp)
				fake.time.wait(random:NextNumber(1, 10))
			end
		end)
	end
	for _ = 1, settings.seconds do
		fake.time.advance(1)
		if #fake.state.late > 0 and random:NextNumber() < 0.5 then
			world.landing = true
			count(world, if fake.land() then "landed late" else "too late")
			world.landing = false
		end
		if random:NextNumber() < 0.5 then
			pcall(fake.release)
		end
	end
	world.open = false
	fake.time.advance(200)
	for _, box in world.boxes do
		check(world, box.done, "something never ended")
		check(world, not box.problem, tostring(box.problem))
	end
	for _, lobby in world.lobbies do
		local left = lobby.matchmaker.outstanding()
		check(world, left.requests == 0 and left.releases == 0, "a lobby still has work")
	end
	return world
end

return MatchSim
