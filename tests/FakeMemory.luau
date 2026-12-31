--!strict
-- FakeMemory.luau: a simulated MemoryStore hash map shared by many servers, with latency, versions, expiry and faults.
-- A write only lands if nobody has written since its value was read. Time comes from the manual clock of FakeStore.

local HttpService = game:GetService("HttpService")
local Services = game:GetService("ServerScriptService").Server.Services
local BoardCall = require(Services.BoardCall)
local BoardStore = require(Services.BoardStore)
local BoardHelpers = require(script.Parent.BoardHelpers)
local FakeStore = require(script.Parent.FakeStore)

-- "refuse", "throttle" and "memory" fail before the transform. "lost" writes, then fails. "dropped" fails after the
-- transform, and `land` may still deliver that write. "conflict" gives up. "contend" lets `intervene` write first.
-- "early", "middle" and "answered" stop before the transform, before the write and after it, until `release`.
export type Fault = "refuse" | "throttle" | "memory" | "lost" | "dropped" | "conflict" | "contend" | "early" | "middle" | "answered"

type Item = { saved: string, version: number, expiresAt: number }
type Late = { key: string, version: number, saved: string, seconds: number }

export type Box = { done: boolean, value: any, problem: string? }

export type State = {
	latency: () -> number, -- each way
	faults: { Fault },
	fault: () -> Fault?, -- used when `faults` is empty
	intervene: () -> (),
	onCommit: (key: string, value: any, at: number) -> (), -- `at`: when the transform ran
	requests: number,
	commits: number,
	conflicts: number,
	late: { Late },
}

export type Fake = {
	state: State,
	storage: BoardCall.Storage,
	time: FakeStore.Store,
	now: () -> number,
	deps: (skew: number?) -> BoardCall.Deps,
	server: (skew: number?, matchmakingType: string?) -> BoardStore.BoardStore,
	start: (() -> any) -> Box,
	settle: (Box, number?) -> any,
	fail: (...Fault) -> (),
	land: () -> boolean,
	release: () -> (),
	read: (key: string) -> any,
	write: (key: string, value: any) -> (),
}

local START = 1798675200
local MAX_CONFLICTS = 25
local VALUE_BYTES = 32 * 1024

local ERRORS = {
	refuse = "InternalError: Internal Error. API: HashMap.Update",
	throttle = "RequestThrottled: Recent MemoryStores requests hit one or more limits. API: HashMap.Update",
	memory = "TotalMemoryOverLimit: Exceeds universe-level memory quota. API: HashMap.Update",
	conflict = "DataUpdateConflict: Conflict due to concurrent update. API: HashMap.Update",
	size = "ItemValueSizeTooLarge: Value size exceeds limit. API: HashMap.Update",
}

local FakeMemory = {}

function FakeMemory.answer(result: any, expected: string): any
	assert(result.kind == "Answered", `expected {expected}, got {result.kind} {result.cause or result.message}`)
	return BoardHelpers.expect(result.outcome, expected)
end

function FakeMemory.unsure(result: any, kind: string, cause: string): any
	assert(result.kind == kind and result.cause == cause, `expected {kind} {cause}, got {result.kind} {result.cause}`)
	assert(not BoardCall.settles(result))
	return result
end

function FakeMemory.whole(ask: any): any
	return { ticket = ask.ticket, issuedAt = ask.issuedAt }
end

function FakeMemory.report(raidId: string, revision: number, now: number, changes: { [string]: any }?): any
	local value: any = { raidId = raidId, jobId = "job", revision = revision, sentAt = now, mix = { 0, 0, 0 }, settled = {} }
	for key, change in changes or {} do
		value[key] = change
	end
	return value
end

function FakeMemory.tickets(fake: Fake): number
	local total = 0
	for _, raid in (fake.read(BoardHelpers.POOL) or { raids = {} }).raids do
		total += #raid.tickets
	end
	return total
end

function FakeMemory.new(): Fake
	local time = FakeStore.new()
	time.state.clock = START
	local items: { [string]: Item } = {}
	local versions = 0
	local held: { thread } = {}
	local state: State = {
		latency = function()
			return 0
		end,
		faults = {},
		fault = function(): Fault?
			return nil
		end,
		intervene = function() end,
		onCommit = function() end,
		requests = 0,
		commits = 0,
		conflicts = 0,
		late = {},
	}

	-- An expired item and one that never existed look the same, as they do in the service.
	local function current(key: string): (any, number)
		local item = items[key]
		if not item or time.now() >= item.expiresAt then
			return nil, 0
		end
		return HttpService:JSONDecode(item.saved), item.version
	end

	local function commit(key: string, version: number, saved: string, seconds: number, at: number): boolean
		local _, latest = current(key)
		if latest ~= version then
			state.conflicts += 1
			return false
		end
		versions += 1
		state.commits += 1
		items[key] = { saved = saved, version = versions, expiresAt = time.now() + seconds }
		state.onCommit(key, HttpService:JSONDecode(saved), at)
		return true
	end

	local function travel()
		local seconds = state.latency()
		if seconds > 0 then
			time.wait(seconds)
		end
	end

	local function stop()
		table.insert(held, coroutine.running())
		coroutine.yield()
	end

	local function begin(): Fault?
		state.requests += 1
		local fault = table.remove(state.faults, 1) or state.fault()
		travel()
		if fault == "refuse" or fault == "throttle" or fault == "memory" then
			error(ERRORS[fault], 0)
		elseif fault == "early" then
			stop()
		end
		return fault
	end

	local function update(key: string, transform: (unknown) -> unknown, seconds: number): unknown
		local fault = begin()
		for _ = 1, MAX_CONFLICTS do
			local value, version = current(key)
			local at = math.floor(time.now())
			local new = transform(value)
			if new == nil then
				return nil
			end
			local saved = HttpService:JSONEncode(new)
			if #saved > VALUE_BYTES then
				error(ERRORS.size, 0)
			elseif fault == "conflict" then
				error(ERRORS.conflict, 0)
			elseif fault == "dropped" then
				table.insert(state.late, { key = key, version = version, saved = saved, seconds = seconds })
				error(ERRORS.refuse, 0)
			elseif fault == "contend" then
				fault = nil
				state.intervene()
			elseif fault == "middle" then
				fault = nil
				stop()
			end
			travel()
			if commit(key, version, saved, seconds, at) then
				if fault == "answered" then
					stop()
				end
				travel()
				if fault == "lost" then
					error(ERRORS.refuse, 0)
				end
				return new
			end
		end
		error(ERRORS.conflict, 0)
	end

	local storage: BoardCall.Storage = {
		update = update,
		read = function(key)
			begin()
			local value = current(key)
			travel()
			return value
		end,
	}

	local function deps(skew: number?): BoardCall.Deps
		return {
			storage = storage,
			now = function()
				return math.floor(time.now() + (skew or 0))
			end,
			clock = time.now,
			delay = time.delay,
			random = function()
				return 0
			end,
		}
	end

	local function start(action: () -> any): Box
		local box: Box = { done = false }
		task.spawn(function()
			local ok, value = pcall(action)
			box.done = true
			if ok then
				box.value = value
			else
				box.problem = tostring(value)
			end
		end)
		return box
	end

	local function settle(box: Box, seconds: number?): any
		if not box.done then
			time.advance(seconds or 20)
		end
		assert(not box.problem, box.problem)
		assert(box.done, "still waiting for an answer")
		return box.value
	end

	return {
		state = state,
		storage = storage,
		time = time,
		now = function()
			return math.floor(time.now())
		end,
		deps = deps,
		server = function(skew, matchmakingType)
			local store = BoardStore.new(deps(skew), "SunBleachedResort", 1, matchmakingType or "Default")
			return assert(store, "the pool cannot be played")
		end,
		start = start,
		settle = settle,
		fail = function(...)
			for _, fault in { ... } do
				table.insert(state.faults, fault)
			end
		end,
		-- Delivers the oldest dropped write. False if the board has changed since it was read.
		land = function()
			local late = table.remove(state.late, 1)
			assert(late, "no write was dropped")
			return commit(late.key, late.version, late.saved, late.seconds, math.floor(time.now()))
		end,
		release = function()
			local thread = table.remove(held, 1)
			assert(thread, "no request is being held")
			task.spawn(thread)
		end,
		read = function(key)
			return (current(key))
		end,
		write = function(key, value)
			versions += 1
			items[key] = { saved = HttpService:JSONEncode(value), version = versions, expiresAt = time.now() + 120 }
		end,
	}
end

return FakeMemory
