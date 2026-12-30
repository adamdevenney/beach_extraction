--!strict
-- TransferRules.luau: decides what a server may do with a saved profile while it moves between the yacht and a raid.
-- Pure: same record, claimant and time, same decision. ProfileSession decides again on every UpdateAsync attempt.

-- Offered by a lobby in the write that reserves the equipment and drops the lock.
export type Transfer = {
	id: string,
	userId: number,
	placeId: number,
	raidId: string,
	cycleId: string,
	offeredAt: number,
	expiresAt: number, -- already expired at exactly this time
}

-- Replaces the transfer in the write that accepts it, and stays until the raid settles.
export type Admission = {
	id: string, -- the accepted transfer
	userId: number,
	placeId: number,
	raidId: string,
	cycleId: string,
	jobId: string,
	entered: boolean, -- saved as true before the player gains control
}

export type LobbyClaimant = {
	role: "Lobby",
	userId: number,
	sessionId: string,
	startedAt: number, -- when this claim began. Unchanged by retries
	cancels: string?, -- the one transfer to take back. Nil when loading a profile
}

export type RaidClaimant = {
	role: "Raid",
	userId: number,
	sessionId: string,
	placeId: number,
	cycleId: string,
	jobId: string,
	cycleOwner: string?, -- the only JobId allowed to run this cycle, from server-side evidence
	transferId: string?, -- expected offer, from server-side evidence and never from teleport data
	raidId: string?,
}

export type Claimant = LobbyClaimant | RaidClaimant

export type RefuseReason =
	"BadClaimant"
	| "Malformed"
	| "Contradictory"
	| "NoProfile"
	| "NoTransfer"
	| "WrongPlayer"
	| "WrongPlace"
	| "WrongRaid"
	| "WrongCycle"
	| "CycleUnproven" -- nothing shows which server runs this cycle
	| "RaidRestarted" -- same cycle, but its raid ran on another server
	| "StaleOperation"
	| "StaleClaim" -- a load that began before this transfer was offered. Load again with a new start time
	| "Expired"

export type Decision =
	{ kind: "Owned" }
	| { kind: "Accept", transferId: string, raidId: string }
	| { kind: "Cancel", transferId: string, raidId: string, outcome: "DeployFailed" }
	| { kind: "Recover", raidId: string, outcome: "DeployFailed" | "Shutdown" }
	| { kind: "Open", isNew: boolean }
	| { kind: "Locked" }
	| { kind: "Refuse", reason: RefuseReason }

type Fields = { [string]: unknown }
type Lock = { id: string, renewedAt: number }
type State = {
	lock: Lock?,
	raidId: string?,
	transfer: Transfer?,
	admission: Admission?,
	cancelled: string?, -- the last transfer taken back
}

local TransferRules = {}

local function refuse(reason: RefuseReason): Decision
	return { kind = "Refuse", reason = reason }
end

local function isId(value: unknown): boolean
	return type(value) == "string" and value ~= ""
end

local function isTime(value: unknown): boolean
	return type(value) == "number" and value >= 0 and value < math.huge
end

local function isWhole(value: unknown): boolean
	return type(value) == "number" and value >= 0 and value < 2 ^ 53 and value % 1 == 0
end

-- Studio gives the players of a local multi-client test negative ids.
local function isUserId(value: unknown): boolean
	return type(value) == "number" and isWhole(math.abs(value))
end

local function isTarget(fields: Fields): boolean
	return isId(fields.id) and isUserId(fields.userId) and isWhole(fields.placeId) and isId(fields.raidId) and isId(fields.cycleId)
end

local function isLock(value: unknown): boolean
	return type(value) == "table" and isId((value :: Fields).id) and isTime((value :: Fields).renewedAt)
end

local function isTransfer(value: unknown): boolean
	if type(value) ~= "table" or not isTarget(value :: Fields) then
		return false
	end
	local offeredAt, expiresAt = (value :: Fields).offeredAt, (value :: Fields).expiresAt
	return isTime(offeredAt) and isTime(expiresAt) and (offeredAt :: number) < (expiresAt :: number)
end

local function isAdmission(value: unknown): boolean
	return type(value) == "table"
		and isTarget(value :: Fields)
		and isId((value :: Fields).jobId)
		and type((value :: Fields).entered) == "boolean"
end

-- Only what ownership depends on. ProfileSchema still has to validate the profile itself before anything is written.
local function read(record: unknown): (State?, RefuseReason?)
	if type(record) ~= "table" then
		return nil, "Malformed"
	end
	local saved = record :: Fields
	local data = saved.data
	if type(data) ~= "table" or not isWhole(saved.revision) or not isId(saved.writer) then
		return nil, "Malformed"
	end
	local raid, settledRaids = (data :: Fields).raid, (data :: Fields).settledRaids
	if
		(saved.lock ~= nil and not isLock(saved.lock))
		or (saved.transfer ~= nil and not isTransfer(saved.transfer))
		or (saved.admission ~= nil and not isAdmission(saved.admission))
		or (saved.cancelled ~= nil and not isId(saved.cancelled))
		or (saved.claim ~= nil and not isId(saved.claim)) -- records from before 4.4.2A have none
		or (raid ~= nil and (type(raid) ~= "table" or not isId((raid :: Fields).raidId)))
		or (settledRaids ~= nil and type(settledRaids) ~= "table")
	then
		return nil, "Malformed"
	end
	local state: State = {
		lock = saved.lock :: Lock?,
		raidId = if raid then (raid :: Fields).raidId :: string else nil,
		transfer = saved.transfer :: Transfer?,
		admission = saved.admission :: Admission?,
		cancelled = saved.cancelled :: string?,
	}
	local lock: Lock?, transfer: Transfer?, admission: Admission? = state.lock, state.transfer, state.admission
	local move: { id: string, raidId: string }? = transfer or admission
	local insured = raid ~= nil and (raid :: Fields).insured ~= nil
	local beforeEntry = transfer ~= nil or (admission ~= nil and not admission.entered)
	if
		(lock and lock.id ~= saved.writer)
		or (transfer and (lock or admission))
		or (move and (move.raidId ~= state.raidId or move.id == state.cancelled))
		or (insured and beforeEntry) -- only a player in the raid can insure
		or (state.raidId and settledRaids and table.find(settledRaids :: { unknown }, state.raidId))
	then
		return nil, "Contradictory"
	end
	return state, nil
end

local function mismatch(claimant: RaidClaimant, target: Transfer | Admission): RefuseReason?
	if target.userId ~= claimant.userId then
		return "WrongPlayer"
	elseif target.placeId ~= claimant.placeId then
		return "WrongPlace"
	elseif target.cycleId ~= claimant.cycleId then
		return "WrongCycle"
	elseif target.id ~= claimant.transferId then
		return "StaleOperation"
	elseif target.raidId ~= claimant.raidId then
		return "WrongRaid"
	end
	return nil
end

local function decideRaid(state: State, claimant: RaidClaimant, now: number, isLive: boolean): Decision
	local lock, transfer, admission = state.lock, state.transfer, state.admission
	if lock and lock.id == claimant.sessionId then
		if not admission then
			return refuse("StaleOperation")
		end
		local problem = mismatch(claimant, admission)
		if problem then
			return refuse(problem)
		end
		return if admission.jobId == claimant.jobId then { kind = "Owned" } else refuse("RaidRestarted")
	elseif isLive then
		return { kind = "Locked" }
	elseif not transfer then
		return refuse("NoTransfer")
	end
	local problem = mismatch(claimant, transfer)
	if problem then
		return refuse(problem)
	elseif not claimant.cycleOwner then
		return refuse("CycleUnproven")
	elseif claimant.cycleOwner ~= claimant.jobId then
		return refuse("RaidRestarted")
	elseif now >= transfer.expiresAt then
		return refuse("Expired")
	end
	return { kind = "Accept", transferId = transfer.id, raidId = transfer.raidId }
end

local function decideLobby(state: State, claimant: LobbyClaimant, isLive: boolean): Decision
	local lock, transfer, admission, cancels = state.lock, state.transfer, state.admission, claimant.cancels
	if lock and lock.id == claimant.sessionId then
		if admission or (cancels and cancels ~= state.cancelled) then
			return refuse("StaleOperation")
		end
		return { kind = "Owned" }
	elseif isLive then
		return { kind = "Locked" }
	elseif transfer then
		if transfer.userId ~= claimant.userId then
			return refuse("WrongPlayer")
		elseif cancels and cancels ~= transfer.id then
			return refuse("StaleOperation")
		elseif not cancels and claimant.startedAt <= transfer.offeredAt then
			return refuse("StaleClaim")
		end
		return { kind = "Cancel", transferId = transfer.id, raidId = transfer.raidId, outcome = "DeployFailed" }
	elseif cancels then
		return refuse("StaleOperation") -- taking back one transfer never turns into recovering a raid
	elseif admission and admission.userId ~= claimant.userId then
		return refuse("WrongPlayer")
	elseif state.raidId then
		local neverEntered = admission ~= nil and not admission.entered
		return { kind = "Recover", raidId = state.raidId, outcome = if neverEntered then "DeployFailed" else "Shutdown" }
	end
	return { kind = "Open", isNew = false }
end

local function isClaimant(claimant: Claimant): boolean
	if not isId(claimant.sessionId) or not isUserId(claimant.userId) then
		return false
	elseif claimant.role == "Raid" then
		return isWhole(claimant.placeId) and isId(claimant.cycleId) and isId(claimant.jobId)
	end
	return claimant.role == "Lobby" and isTime(claimant.startedAt) and (claimant.cancels == nil or isId(claimant.cancels))
end

-- Why nobody may act on this record, or nil when its ownership is sound. Also checked before a record is written.
function TransferRules.problem(record: unknown): RefuseReason?
	local _, problem = read(record)
	return problem
end

-- `record` is exactly what the store holds, nil when the key has never been written. `now` is UTC seconds.
-- A lock is live for less than `lockExpirySeconds` after its last renewal, as in ProfileSession.
function TransferRules.decide(record: unknown, claimant: Claimant, now: number, lockExpirySeconds: number): Decision
	if not isClaimant(claimant) or not isTime(now) or not isTime(lockExpirySeconds) then
		return refuse("BadClaimant")
	elseif record == nil then
		local mayCreate = claimant.role == "Lobby" and claimant.cancels == nil
		return if mayCreate then { kind = "Open", isNew = true } else refuse("NoProfile")
	end
	local state, problem = read(record)
	if not state then
		return refuse(problem or "Malformed")
	end
	local lock = state.lock
	local isLive = lock ~= nil and now - lock.renewedAt < lockExpirySeconds
	if claimant.role == "Raid" then
		return decideRaid(state, claimant, now, isLive)
	end
	return decideLobby(state, claimant, isLive)
end

return TransferRules
