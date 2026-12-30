--!strict
-- FakeStore.luau: a simulated profile store with a manual clock and scripted failures.
-- Shared by every simulated server in a test, so two sessions can compete for one profile.

local Services = game:GetService("ServerScriptService").Server.Services
local HttpService = game:GetService("HttpService")
local ProfileSchema = require(Services.ProfileSchema)
local ProfileSession = require(Services.ProfileSession)
local ProfileStorage = require(Services.ProfileStorage)

-- "refuse" fails before writing. "ambiguous" writes and then reports a failure. "contend" runs the transform, lets
-- `intervene` change the record, then runs the transform again on the new record, as UpdateAsync does.
export type Fault = "refuse" | "ambiguous" | "contend"

type Task = { at: number, order: number, run: () -> () }

export type Record = {
	revision: number,
	lock: { id: string }?,
	data: ProfileSchema.Data,
}

export type State = {
	clock: number,
	down: boolean,
	faults: { Fault },
	intervene: () -> (),
	requests: number,
	sleeps: { number },
	held: thread?,
	hold: boolean,
}

export type Store = {
	state: State,
	deps: ProfileSession.Deps,
	now: () -> number,
	wait: (number) -> (),
	delay: (number, (...any) -> ...any, ...any) -> (),
	advance: (number) -> (),
	resume: () -> (),
	fail: (number, Fault) -> (),
	read: (string) -> any, -- the raw saved record, which specs also corrupt on purpose
	write: (string, unknown) -> (),
	open: (string) -> (ProfileSession.Session?, string?),
	mustOpen: (string) -> ProfileSession.Session,
}

local FakeStore = {}

function FakeStore.new(): Store
	local memory = ProfileStorage.memory()
	local fake: State = {
		clock = 1000,
		down = false, -- every request fails while true
		faults = {}, -- consumed one per request
		intervene = function() end,
		requests = 0,
		sleeps = {},
		held = nil,
		hold = false, -- pauses the next request until its thread is resumed
	}
	local tasks: { Task } = {}
	local scheduled = 0

	local storage: ProfileSession.Storage = {
		update = function(key, transform)
			fake.requests += 1
			if fake.hold then
				fake.hold, fake.held = false, coroutine.running()
				coroutine.yield()
			end
			local fault = table.remove(fake.faults, 1)
			if fault == "refuse" or fake.down then
				error("simulated failure")
			elseif fault == "contend" then
				memory.update(key, function(record: any): any?
					transform(record)
					return nil
				end)
				fake.intervene()
			end
			memory.update(key, transform)
			if fault == "ambiguous" then
				error("simulated lost response")
			end
		end,
	}
	local function now(): number
		return fake.clock
	end
	-- `sleep` returns at once, for tests that only need the order of events.
	local deps: ProfileSession.Deps = {
		storage = storage,
		now = now,
		sleep = function(seconds)
			table.insert(fake.sleeps, seconds)
		end,
		random = function()
			return 0.5
		end,
	}

	local function delay(seconds: number, action: (...any) -> ...any, ...: any)
		local args = table.pack(...)
		scheduled += 1
		table.insert(tasks, {
			at = fake.clock + seconds,
			order = scheduled,
			run = function()
				task.spawn(action, table.unpack(args, 1, args.n))
			end,
		})
	end

	local function wait(seconds: number)
		delay(seconds, coroutine.running() :: any)
		coroutine.yield()
	end

	-- Runs everything due in the next `seconds`, in time order.
	local function advance(seconds: number)
		local target = fake.clock + seconds
		while true do
			local nextIndex: number? = nil
			for i, entry in tasks do
				local best = if nextIndex then tasks[nextIndex] else nil
				if entry.at <= target and (not best or entry.at < best.at or (entry.at == best.at and entry.order < best.order)) then
					nextIndex = i
				end
			end
			if not nextIndex then
				break
			end
			local entry = table.remove(tasks, nextIndex) :: Task
			fake.clock = math.max(fake.clock, entry.at)
			entry.run()
		end
		fake.clock = target
	end

	local function resume()
		local held = fake.held
		assert(held, "no request is being held")
		fake.held = nil
		task.spawn(held)
	end

	local function fail(count: number, fault: Fault)
		for _ = 1, count do
			table.insert(fake.faults, fault)
		end
	end

	-- What is saved right now, bypassing faults.
	local function read(key: string): any
		local found: any = nil
		memory.update(key, function(record: any): any?
			found = record
			return nil
		end)
		return found
	end

	local function write(key: string, record: any)
		memory.update(key, function(): any?
			return record
		end)
	end

	local function open(key: string): (ProfileSession.Session?, string?)
		local session, reason = ProfileSession.open(deps, key, HttpService:GenerateGUID(false))
		return session, reason
	end

	local function mustOpen(key: string): ProfileSession.Session
		local session, reason = open(key)
		assert(session, `expected {key} to open: {reason}`)
		return session
	end

	return {
		state = fake,
		deps = deps,
		now = now,
		wait = wait,
		delay = delay,
		advance = advance,
		resume = resume,
		fail = fail,
		read = read,
		write = write,
		open = open,
		mustOpen = mustOpen,
	}
end

return FakeStore
