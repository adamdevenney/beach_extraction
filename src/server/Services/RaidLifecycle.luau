--!strict
-- RaidLifecycle.luau: the phases of a dedicated raid server and when each one ends. Pure: RaidServer supplies the facts.
-- Phases only move forward. Retired is final, so a server never runs a second raid.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))

export type Phase =
	"AwaitingInitialization" -- nothing proves yet which raid this server runs
	| "AwaitingArrivals" -- registered on the board. The clock has not started
	| "Active"
	| "AdmissionClosed" -- 90s after the start. Only reservations made before then still get in
	| "Finishing" -- nobody else can enter. Results are saved and shown
	| "Retired"

export type Facts = {
	waited: number, -- seconds in the current phase
	stopping: boolean, -- the server is shutting down
	fault: string?, -- why this server can never run its raid
	registered: boolean,
	started: boolean,
	admissionClosed: boolean,
	expired: boolean,
	seated: number, -- arriving, deploying or in play
	expecting: boolean, -- somebody else may still hold a valid reservation
	boardClosed: boolean, -- closing the raid on the board has been tried
	settling: number, -- results not saved yet
	present: number, -- players with a state on this server, results screen included
}

local RaidLifecycle = {}

-- Players bring the server up, so once every reservation made before then has ended nobody is coming.
RaidLifecycle.INITIALIZE_SECONDS = MatchConfig.SEAT_SECONDS
RaidLifecycle.RESULTS_SECONDS = 60
RaidLifecycle.FINISH_LIMIT_SECONDS = 300 -- as long as ProfileService keeps trying to save after a player leaves

local ADMITS: { [Phase]: boolean } = { AwaitingArrivals = true, Active = true, AdmissionClosed = true }

function RaidLifecycle.admits(phase: Phase): boolean
	return ADMITS[phase] == true
end

-- The phase that follows from these facts, and why when the raid is ending. Call again until it stops changing.
function RaidLifecycle.next(phase: Phase, facts: Facts): (Phase, string?)
	if phase == "Retired" then
		return phase, nil
	elseif facts.stopping then
		return "Retired", "Shutdown"
	elseif phase == "AwaitingInitialization" then
		if facts.fault then
			return "Retired", facts.fault
		elseif facts.registered then
			return "AwaitingArrivals", nil
		end
		local late = facts.waited >= RaidLifecycle.INITIALIZE_SECONDS
		return if late then "Retired" else phase, if late then "NotInitialized" else nil
	elseif phase == "Finishing" then
		local saved = facts.settling == 0 and facts.boardClosed
		local seen = facts.present == 0 or facts.waited >= RaidLifecycle.RESULTS_SECONDS
		local over = (saved and seen) or facts.waited >= RaidLifecycle.FINISH_LIMIT_SECONDS
		return if over then "Retired" else phase, if over then "Finished" else nil
	elseif facts.expired then
		return "Finishing", "Expired"
	elseif facts.seated == 0 and not facts.expecting then
		return "Finishing", if facts.started then "Empty" else "Abandoned"
	elseif facts.admissionClosed then
		return "AdmissionClosed", nil
	end
	return if facts.started then "Active" else "AwaitingArrivals", nil
end

return RaidLifecycle
