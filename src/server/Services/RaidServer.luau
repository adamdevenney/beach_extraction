--!strict
-- RaidServer.luau: a dedicated raid server. Runs exactly one raid, whose id comes from the board, and then retires.
-- Never loads a profile the way a lobby does, because that would cancel the player's transfer.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))
local Clock = require(script.Parent.Clock)
local RaidArrivals = require(script.Parent.RaidArrivals)
local RaidCycle = require(script.Parent.RaidCycle)
local RaidExit = require(script.Parent.RaidExit)
local RaidGateway = require(script.Parent.RaidGateway)
local RaidLifecycle = require(script.Parent.RaidLifecycle)
local RaidReporter = require(script.Parent.RaidReporter)
local RaidService = require(script.Parent.RaidService)
local RaidStates = require(script.Parent.RaidStates)
local ServerHost = require(script.Parent.ServerHost)

local TICK_SECONDS = 1
local REGISTER_RETRY_SECONDS = 2
local SHUTDOWN_WAIT_SECONDS = 25 -- Roblox stops the server after 30
local TURNED_AWAY = "You can only join a raid from the yacht. Nothing was lost."
local FINISHED = "This raid is over. Join again to return to the yacht."

local RaidServer = {}

local started = false
local phase: RaidLifecycle.Phase = "AwaitingInitialization"
local ending: string? = nil
local phaseSince = 0
local fault: string? = nil
local registered, stopping, boardClosed = false, false, false
local reporter: RaidReporter.Reporter? = nil
local arrivals: RaidArrivals.Arrivals? = nil
local waiting: { [Player]: boolean } = {}

local function facts(): RaidLifecycle.Facts
	local cycle = RaidCycle.snapshot()
	local present, settling = 0, 0
	for _, state in RaidStates.byPlayer do
		present += 1
		settling += if state.lastRaid and not state.lastRaid.saved then 1 else 0
	end
	return {
		waited = Clock.time() - phaseSince,
		stopping = stopping,
		fault = fault,
		registered = registered,
		started = cycle.startedAt ~= nil,
		admissionClosed = cycle.startedAt ~= nil and Clock.synced() >= cycle.startedAt + RaidConfig.ADMISSION_WINDOW,
		expired = cycle.endsAt ~= nil and Clock.synced() >= cycle.endsAt,
		seated = cycle.participants + (if arrivals then arrivals.unseated() else 0),
		expecting = reporter ~= nil and reporter.isExpecting(),
		boardClosed = boardClosed,
		settling = settling,
		present = present,
	}
end

local function closeBoard()
	if reporter then
		reporter.close()
	end
	boardClosed = true
end

local function entered(reason: string?)
	phaseSince = Clock.time()
	if phase == "Finishing" then
		ending = reason
		task.spawn(closeBoard)
	elseif phase == "Retired" then
		ending = ending or reason
		if not boardClosed then
			task.spawn(closeBoard)
		end
		RaidCycle.retire(RaidCycle.snapshot().id)
		if not stopping then
			for player in table.clone(RaidStates.byPlayer) do
				ServerHost.dismiss(player, FINISHED)
			end
		end
	end
end

local function evaluate()
	while true do
		local before = phase
		local following, reason = RaidLifecycle.next(phase, facts())
		if following == before then
			return
		end
		phase = following
		entered(reason)
	end
end

local function tick()
	if phase == "Retired" then
		return
	elseif reporter and RaidLifecycle.admits(phase) then
		reporter.tick()
	end
	evaluate()
	Clock.delay(TICK_SECONDS, tick)
end

local function fail(reason: string)
	if phase == "AwaitingInitialization" then
		warn(`[RaidServer] this server cannot run a raid: {reason}`)
		fault = reason
		evaluate()
	end
end

-- Yields. Nobody is admitted until the board has confirmed that this server runs the raid.
local function initialize(gateway: RaidGateway.Gateway, destination: string)
	local ok, claim = pcall(gateway.claim)
	local problem = if ok then RaidGateway.problem(claim, destination) else "NoClaim"
	if problem or not claim then
		fail(problem or "NoClaim")
		return
	end
	local new = RaidReporter.new(gateway.board, claim.cycleId, claim.jobId, evaluate)
	while phase == "AwaitingInitialization" do
		local refused = new.register()
		if phase ~= "AwaitingInitialization" then
			if not refused then
				new.close() -- the answer came after this server had given up
			end
			return
		elseif not refused then
			break
		elseif refused ~= "Unavailable" and refused ~= "Malformed" then
			fail(refused)
			return
		end
		Clock.wait(REGISTER_RETRY_SECONDS)
	end
	if phase ~= "AwaitingInitialization" then
		return
	end
	RaidCycle.startDedicated(claim.cycleId)
	RaidCycle.on("AdmissionChanged", function()
		new.flush()
		evaluate()
	end)
	reporter = new
	arrivals = RaidArrivals.new({
		cycleId = claim.cycleId,
		gateway = gateway,
		reporter = new,
		admits = function()
			return RaidLifecycle.admits(phase) and new.isOpen()
		end,
		changed = evaluate,
	})
	registered = true
	evaluate()
end

function RaidServer.join(player: Player)
	if waiting[player] ~= nil then
		return
	end
	waiting[player] = true
	while phase == "AwaitingInitialization" and waiting[player] do
		Clock.wait(TICK_SECONDS / 4)
	end
	if not waiting[player] then
		return
	end
	waiting[player] = false
	local reason = if arrivals and RaidLifecycle.admits(phase) then arrivals.arrive(player) else "RaidClosed"
	if reason and player.Parent then
		warn(`[RaidServer] turned a player away: {reason}`)
		ServerHost.dismiss(player, TURNED_AWAY)
	end
end

function RaidServer.leave(player: Player)
	waiting[player] = nil
	if arrivals then
		arrivals.cancel(player, "Left")
	end
	RaidCycle.leave(player.UserId, RaidCycle.snapshot().id)
	RaidExit.leave(player)
	evaluate()
end

-- Yields until every profile is released or the shared deadline passes.
function RaidServer.close(reason: Enum.CloseReason)
	local deadline = Clock.time() + SHUTDOWN_WAIT_SECONDS
	local settled = false
	task.spawn(function()
		RaidExit.close(reason)
		settled = true
	end)
	stopping = true
	if arrivals then
		arrivals.cancelAll("Shutdown")
	end
	evaluate()
	while Clock.time() < deadline and not (settled and boardClosed and (not arrivals or arrivals.count() == 0)) do
		Clock.wait(0.1)
	end
end

-- Which phase the server is in, and why the raid ended once it has.
function RaidServer.status(): (RaidLifecycle.Phase, string?)
	return phase, ending
end

-- Without a gateway nothing can prove which raid this is, so the server retires at once and turns everyone away.
function RaidServer.start(destination: string, gateway: RaidGateway.Gateway?)
	assert(not started, "the raid server was already started")
	started = true
	phaseSince = Clock.time()
	RaidService.startWorld()
	ServerHost.handle(Remotes.Deploy, "Deploy", RaidStates.push, function()
		return false, "NotOnYacht"
	end)
	ServerHost.handle(Remotes.ReturnToYacht, "ReturnToYacht", RaidStates.push, function()
		return false, "ReturnUnavailable"
	end)
	ServerHost.handle(Remotes.OpenStash, "OpenStash", RaidStates.push, function()
		return false, "NotOnYacht"
	end)
	ServerHost.serve({ join = RaidServer.join, leave = RaidServer.leave, close = RaidServer.close })
	if gateway then
		task.spawn(initialize, gateway, destination)
		tick()
	else
		fail("NoGateway")
	end
end

return RaidServer
