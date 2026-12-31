--!strict
-- RaidGateway.luau: what a dedicated raid server needs from outside: proof of which raid it runs, the matchmaking board
-- and the profile handoff. Types and checks only. Nothing implements it until Milestone 4.4.6, so nobody can get in.

local RaidBoardReport = require(script.Parent.RaidBoardReport)
local BoardStore = require(script.Parent.BoardStore)
local Schema = require(script.Parent.RaidBoardSchema)

-- Which raid this server runs, from server-side evidence such as its own reserved server id.
export type Claim = {
	cycleId: string, -- the raid id on the board
	destination: string,
	jobId: string, -- this server
	cycleOwner: string?, -- the only server that may run this raid
}

-- Who is arriving, from server-side evidence. Never from teleport data, which clients can forge.
export type Arrival = {
	cycleId: string,
	raidId: string, -- the player's own saved raid
	ticket: string,
	partySize: number, -- when it was reserved. The board does not return it yet
	arriveBy: number, -- when the saved transfer expires, in UTC. Used only while the board cannot be read
}

-- The part of a BoardStore a raid server uses.
export type Board = {
	report: (report: RaidBoardReport.Report, seconds: number?) -> BoardStore.Result,
	verify: (seat: RaidBoardReport.Seat, seconds: number?) -> BoardStore.Result,
	close: (raidId: string, jobId: string, seconds: number?) -> BoardStore.Result,
}

-- Everything except `board` may yield. A step that fails must leave nothing held, so only `accept` is ever undone.
export type Gateway = {
	board: Board,
	claim: () -> Claim?,
	identify: (Player) -> Arrival?, -- reads only
	accept: (Player, Arrival) -> boolean, -- takes the profile over. Must never load it as a lobby would
	prepare: (Player, Arrival) -> boolean, -- finds and streams an arrival point, while the player has no character
	enter: (Player, Arrival, startedAt: number) -> boolean, -- true only once the entry is saved
	play: (Player, Arrival) -> boolean, -- gives the character and control
	abandon: (Player, Arrival) -> (), -- gives an accepted profile back. The player may have left during `play`,
	-- so this settles DeployFailed only if RaidExit has not settled the raid already
}

local RaidGateway = {}

-- Why this claim does not let the server run its raid, or nil when it does.
function RaidGateway.problem(claim: Claim?, destination: string): string?
	if not claim then
		return "NoClaim"
	elseif not Schema.isId(claim.cycleId) then
		return "NoCycleId"
	elseif not Schema.isId(claim.jobId) then
		return "NoJobId"
	elseif claim.destination ~= destination then
		return "WrongDestination"
	elseif not claim.cycleOwner then
		return "CycleUnproven"
	elseif claim.cycleOwner ~= claim.jobId then
		return "NotOwner"
	end
	return nil
end

-- Why nobody can be admitted with this evidence, or nil.
function RaidGateway.arrivalProblem(arrival: Arrival?, cycleId: string): string?
	if not arrival then
		return "NoReservation"
	elseif arrival.cycleId ~= cycleId then
		return "WrongRaid"
	elseif not Schema.isId(arrival.ticket) or not Schema.isId(arrival.raidId) or arrival.raidId == cycleId then
		return "BadReservation"
	elseif not table.find({ 1, 2, 3 }, arrival.partySize) or not Schema.isTime(arrival.arriveBy) then
		return "BadReservation"
	end
	return nil
end

return RaidGateway
