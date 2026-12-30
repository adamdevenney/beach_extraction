--!strict
-- TransferRules.spec.luau: who may claim, accept, cancel or recover a profile between the yacht and a raid.
-- Competing servers are simulated by applying each decision to the record, as one UpdateAsync would.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local LOCK_EXPIRY = require(Services.ProfileSession).LOCK_EXPIRY_SECONDS
local Profile = require(Services.Profile)
local ProfileSchema = require(Services.ProfileSchema)
local TransferRules = require(Services.TransferRules)

local USER, PLACE = 7, 500
local OFFERED, NOW, EXPIRES = 1000, 1010, 1045

local WATCH = { uid = "watch", itemId = "GoldWatch" }

-- Changes one field by its dotted path. A nil value removes it.
local function set(target: any, path: string, value: any): any
	local keys = string.split(path, ".")
	local parent = target
	for index = 1, #keys - 1 do
		parent = parent[keys[index]]
	end
	parent[keys[#keys]] = value
	return target
end

local function with(target: any, changes: { [string]: any }?): any
	for key, value in changes or {} do
		target[key] = value
	end
	return target
end

local function lobby(changes: { [string]: any }?): any
	return with({ role = "Lobby", userId = USER, sessionId = "lobby", startedAt = NOW }, changes)
end

local function raid(changes: { [string]: any }?): any
	local claimant = { role = "Raid", userId = USER, sessionId = "raidSession", placeId = PLACE, cycleId = "cycle", jobId = "job" }
	return with(with(claimant, { cycleOwner = "job", transferId = "T1", raidId = "raid" }), changes)
end

local function clean(): any
	return { data = ProfileSchema.encode(Profile.new()), revision = 4, writer = "old" }
end

local function own(record: any, id: string, renewedAt: number): any
	return with(record, { writer = id, lock = { id = id, renewedAt = renewedAt } })
end

local function active(): any
	return set(clean(), "data.raid", { raidId = "raid", committed = {} })
end

local function offer(record: any, id: string, raidId: string, at: number): any
	record.lock, record.data.raid = nil, { raidId = raidId, committed = {} }
	record.transfer = { id = id, userId = USER, placeId = PLACE, raidId = raidId, cycleId = "cycle", offeredAt = at, expiresAt = at + 45 }
	return record
end

local function pending(): any
	return offer(clean(), "T1", "raid", OFFERED)
end

local function admitted(entered: boolean?): any
	local admission =
		{ id = "T1", userId = USER, placeId = PLACE, raidId = "raid", cycleId = "cycle", jobId = "job", entered = entered == true }
	return with(own(active(), "raidSession", NOW), { admission = admission })
end

local function decide(record: any, claimant: any, now: number?): any
	return TransferRules.decide(record, claimant, now or NOW, LOCK_EXPIRY)
end

local function expect(decision: any, kind: string, detail: string?): any
	local actual = decision.reason or decision.outcome
	assert(
		decision.kind == kind and (detail == nil or actual == detail),
		`expected {kind} {detail or ""}, got {decision.kind} {actual or ""}`
	)
	return decision
end

local function refuseAll(records: { any }, reason: string)
	for index, record in records do
		for _, claimant in { lobby(), raid() } do
			local decision = decide(record, claimant)
			assert(decision.reason == reason, `record {index} gave {decision.kind} {decision.reason}`)
		end
	end
end

-- Makes the change a decision allows, as Milestone 4.4.2 must in one write. Anything else leaves the record alone.
local function apply(record: any, claimant: any, now: number): any
	local decision = decide(record, claimant, now)
	if decision.kind == "Accept" then
		record.admission = with(table.clone(record.transfer), { jobId = claimant.jobId, entered = false })
	elseif decision.kind == "Cancel" or decision.kind == "Recover" then
		record.data.raid, record.admission = nil, nil
		record.cancelled = decision.transferId or record.cancelled
	elseif decision.kind ~= "Open" then
		return decision
	end
	record.transfer = nil
	record.revision += 1
	own(record, claimant.sessionId, now)
	return decision
end

return {
	["a lobby opens a clean profile without transfer metadata"] = function()
		assert(expect(decide(clean(), lobby()), "Open").isNew == false)
	end,
	["only a loading lobby may start a new profile"] = function()
		assert(expect(decide(nil, lobby()), "Open").isNew == true)
		expect(decide(nil, raid()), "Refuse", "NoProfile")
		expect(decide(nil, lobby({ cancels = "T1" })), "Refuse", "NoProfile")
	end,
	["a lobby recognises its own lock, even an old one or one with a raid on the same server"] = function()
		expect(decide(own(clean(), "lobby", NOW), lobby()), "Owned")
		expect(decide(own(clean(), "lobby", NOW), lobby(), NOW + LOCK_EXPIRY + 1), "Owned")
		expect(decide(own(active(), "lobby", NOW), lobby()), "Owned")
	end,
	["a raid recognises its own acceptance after the transfer would have expired"] = function()
		expect(decide(admitted(false), raid(), EXPIRES + 1), "Owned")
		expect(decide(admitted(true), raid(), NOW + LOCK_EXPIRY + 1), "Owned")
	end,
	["a session id alone does not prove ownership"] = function()
		expect(decide(own(active(), "raidSession", NOW), raid()), "Refuse", "StaleOperation")
		expect(decide(admitted(false), raid({ transferId = "T0" })), "Refuse", "StaleOperation")
		expect(decide(admitted(false), raid({ userId = 8 })), "Refuse", "WrongPlayer")
		expect(decide(admitted(false), raid({ raidId = "other" })), "Refuse", "WrongRaid")
		expect(decide(admitted(false), raid({ jobId = "job2", cycleOwner = "job2" })), "Refuse", "RaidRestarted")
		expect(decide(admitted(false), lobby({ sessionId = "raidSession" })), "Refuse", "StaleOperation")
	end,
	["a different live owner is never overridden"] = function()
		for _, record in { own(clean(), "other", NOW), own(active(), "other", NOW) } do
			expect(decide(record, lobby()), "Locked")
			expect(decide(record, lobby({ cancels = "T1" })), "Locked")
			expect(decide(record, raid()), "Locked")
		end
		expect(decide(admitted(false), lobby()), "Locked")
		expect(decide(admitted(true), raid({ sessionId = "second" })), "Locked")
	end,
	["a lock is live until exactly its expiry"] = function()
		local record = own(clean(), "other", NOW)
		expect(decide(record, lobby(), NOW + LOCK_EXPIRY - 1), "Locked")
		expect(decide(record, lobby(), NOW + LOCK_EXPIRY), "Open")
		expect(decide(record, lobby(), NOW + LOCK_EXPIRY + 1), "Open")
		expect(decide(record, lobby(), NOW - 5), "Locked") -- another server's clock may be ahead
	end,
	["a matching raid accepts a transfer until exactly its expiry"] = function()
		local decision = expect(decide(pending(), raid(), EXPIRES - 1), "Accept")
		assert(decision.transferId == "T1" and decision.raidId == "raid")
		expect(decide(pending(), raid(), EXPIRES), "Refuse", "Expired")
		expect(decide(pending(), raid(), EXPIRES + 1), "Refuse", "Expired")
	end,
	["a transfer for anything else is refused, even the same cycle on a restarted server"] = function()
		expect(decide(pending(), raid({ userId = 8 })), "Refuse", "WrongPlayer")
		expect(decide(pending(), raid({ placeId = 501 })), "Refuse", "WrongPlace")
		expect(decide(pending(), raid({ raidId = "other" })), "Refuse", "WrongRaid")
		expect(decide(pending(), raid({ cycleId = "other" })), "Refuse", "WrongCycle")
		expect(decide(pending(), raid({ transferId = "T0" })), "Refuse", "StaleOperation")
		expect(decide(pending(), lobby({ userId = 8 })), "Refuse", "WrongPlayer")
		expect(decide(pending(), set(raid(), "transferId", nil)), "Refuse", "StaleOperation")
		expect(decide(pending(), set(raid(), "raidId", nil)), "Refuse", "WrongRaid")
		expect(decide(pending(), raid({ jobId = "job2" })), "Refuse", "RaidRestarted")
		expect(decide(pending(), set(raid(), "cycleOwner", nil)), "Refuse", "CycleUnproven")
	end,
	["a raid never opens or recovers a profile without a transfer"] = function()
		expect(decide(clean(), raid()), "Refuse", "NoTransfer")
		expect(decide(active(), raid()), "Refuse", "NoTransfer")
		expect(decide(own(active(), "other", NOW), raid(), NOW + LOCK_EXPIRY), "Refuse", "NoTransfer")
		expect(decide(admitted(true), raid({ sessionId = "second" }), NOW + LOCK_EXPIRY), "Refuse", "NoTransfer")
	end,
	["a lobby cancels an unclaimed transfer before and after expiry"] = function()
		for _, now in { NOW, EXPIRES, EXPIRES + 1000 } do
			for _, claimant in { lobby(), lobby({ cancels = "T1", startedAt = 0 }) } do
				local decision = expect(decide(pending(), claimant, now), "Cancel", "DeployFailed")
				assert(decision.transferId == "T1" and decision.raidId == "raid")
			end
		end
	end,
	["a load that began before the offer cannot cancel it"] = function()
		expect(decide(pending(), lobby({ startedAt = OFFERED - 1 })), "Refuse", "StaleClaim")
		expect(decide(pending(), lobby({ startedAt = OFFERED })), "Refuse", "StaleClaim")
		expect(decide(pending(), lobby({ startedAt = OFFERED + 1 })), "Cancel")
	end,
	["an abandoned raid is a shutdown, or a failed deployment if the player never entered"] = function()
		expect(decide(active(), lobby()), "Recover", "Shutdown")
		expect(decide(own(active(), "other", NOW), lobby(), NOW + LOCK_EXPIRY), "Recover", "Shutdown")
		expect(decide(admitted(false), lobby(), NOW + LOCK_EXPIRY), "Recover", "DeployFailed")
		expect(decide(admitted(true), lobby(), NOW + LOCK_EXPIRY), "Recover", "Shutdown")
		local insured = set(admitted(true), "data.raid.insured", WATCH)
		expect(decide(insured, lobby(), NOW + LOCK_EXPIRY), "Recover", "Shutdown")
		expect(decide(admitted(true), lobby({ userId = 8 }), NOW + LOCK_EXPIRY), "Refuse", "WrongPlayer")
	end,
	["cancelling a named transfer never recovers a raid or opens a profile"] = function()
		expect(decide(clean(), lobby({ cancels = "T1" })), "Refuse", "StaleOperation")
		expect(decide(admitted(false), lobby({ cancels = "T1" }), NOW + LOCK_EXPIRY), "Refuse", "StaleOperation")
		expect(decide(own(clean(), "lobby", NOW), lobby({ cancels = "T1" })), "Refuse", "StaleOperation")
	end,
	["malformed records are refused, not treated as new"] = function()
		refuseAll({ false, 0, "", {}, { data = {} }, { revision = 1, writer = "a" } }, "Malformed")
		refuseAll({
			set(clean(), "revision", 1.5),
			set(clean(), "writer", nil),
			set(clean(), "lock", { id = "old" }),
			set(clean(), "lock", { id = "old", renewedAt = 0 / 0 }),
			set(clean(), "cancelled", 5),
			set(clean(), "data.raid", { committed = {} }),
			set(clean(), "data.settledRaids", "raid"),
			set(clean(), "transfer", false),
			set(clean(), "admission", {}),
		}, "Malformed")
	end,
	["every transfer and admission field is required"] = function()
		for name, make in { transfer = pending, admission = admitted } :: { [string]: (boolean?) -> any } do
			for field in make()[name] do
				refuseAll({ set(make(), `{name}.{field}`, nil), set(make(), `{name}.{field}`, {}) }, "Malformed")
			end
		end
		expect(decide(set(pending(), "transfer.expiresAt", OFFERED), lobby()), "Refuse", "Malformed")
	end,
	["contradictory records are refused for everyone"] = function()
		refuseAll({
			own(pending(), "lobby", NOW),
			set(pending(), "admission", admitted(false).admission),
			set(pending(), "data.raid", nil),
			set(pending(), "data.raid.raidId", "other"),
			set(pending(), "data.raid.insured", WATCH),
			set(pending(), "cancelled", "T1"),
			set(admitted(true), "data.raid", nil),
			set(admitted(false), "data.raid.insured", WATCH),
			set(admitted(false), "cancelled", "T1"),
			set(active(), "data.settledRaids", { "raid" }),
			set(own(clean(), "lobby", NOW), "writer", "other"),
		}, "Contradictory")
	end,
	["an incomplete claimant or time is refused"] = function()
		expect(decide(clean(), lobby({ sessionId = "" })), "Refuse", "BadClaimant")
		expect(decide(clean(), lobby({ startedAt = 0 / 0 })), "Refuse", "BadClaimant")
		expect(decide(pending(), raid({ jobId = "", cycleOwner = "" })), "Refuse", "BadClaimant")
		expect(decide(clean(), lobby({ role = "Admin" })), "Refuse", "BadClaimant")
		expect(decide(pending(), raid(), 0 / 0), "Refuse", "BadClaimant")
	end,
	["accept first: the cancellation loses and a retry is still owned"] = function()
		local record = pending()
		expect(apply(record, raid(), NOW), "Accept")
		expect(apply(record, lobby({ cancels = "T1" }), NOW), "Locked")
		expect(apply(record, lobby(), NOW), "Locked")
		expect(apply(record, raid(), EXPIRES + 1), "Owned")
		assert(record.revision == 5 and record.admission.id == "T1", "a losing or repeated claim changed the record")
	end,
	["cancel first: the acceptance loses and a retry is still owned"] = function()
		local record = pending()
		expect(apply(record, lobby({ cancels = "T1" }), NOW), "Cancel")
		expect(apply(record, raid(), NOW), "Locked")
		expect(apply(record, lobby({ cancels = "T1" }), NOW), "Owned")
		record.lock = nil
		expect(apply(record, raid(), NOW), "Refuse", "NoTransfer")
		assert(record.revision == 5 and record.data.raid == nil)
	end,
	["retries of an old transfer leave a newer one alone"] = function()
		local record = pending()
		expect(apply(record, lobby({ cancels = "T1" }), NOW), "Cancel")
		offer(record, "T2", "raid2", NOW + 2)
		expect(apply(record, raid(), NOW + 3), "Refuse", "StaleOperation")
		expect(apply(record, lobby({ cancels = "T1" }), NOW + 3), "Refuse", "StaleOperation")
		expect(apply(record, lobby(), NOW + 3), "Refuse", "StaleClaim")
		expect(apply(record, raid({ transferId = "T2", raidId = "raid2" }), NOW + 3), "Accept")
		expect(apply(record, raid(), NOW + 4), "Refuse", "StaleOperation")
	end,
	["a retried cancellation is stale once a newer transfer was cancelled"] = function()
		local record = pending()
		expect(apply(record, lobby({ cancels = "T1" }), NOW), "Cancel")
		offer(record, "T2", "raid2", NOW + 2)
		expect(apply(record, lobby({ cancels = "T2" }), NOW + 3), "Cancel")
		expect(apply(record, lobby({ cancels = "T1" }), NOW + 4), "Refuse", "StaleOperation")
		expect(apply(record, lobby({ cancels = "T2" }), NOW + 4), "Owned")
	end,
	["a recovery that lost its response is owned on retry"] = function()
		local record = admitted(false)
		expect(apply(record, lobby(), NOW + LOCK_EXPIRY), "Recover", "DeployFailed")
		expect(apply(record, lobby(), NOW + LOCK_EXPIRY), "Owned")
		expect(apply(record, raid(), NOW + LOCK_EXPIRY), "Locked")
	end,
	["deciding is repeatable and changes neither the record nor the claimant"] = function()
		for _, record in { clean(), active(), pending(), admitted(false), admitted(true) } do
			for _, claimant in { lobby(), lobby({ cancels = "T1" }), raid() } do
				local before = HttpService:JSONEncode({ record, claimant })
				local first = HttpService:JSONEncode(decide(record, claimant))
				assert(HttpService:JSONEncode(decide(record, claimant)) == first)
				assert(HttpService:JSONEncode({ record, claimant }) == before, "the input was changed")
			end
		end
	end,
}
