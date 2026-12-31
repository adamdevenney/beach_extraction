--!strict
-- RaidLifecycle.spec.luau: when each phase of a dedicated raid server ends, from facts alone.

local Services = game:GetService("ServerScriptService").Server.Services
local RaidLifecycle = require(Services.RaidLifecycle)

local PHASES: { RaidLifecycle.Phase } =
	{ "AwaitingInitialization", "AwaitingArrivals", "Active", "AdmissionClosed", "Finishing", "Retired" }

local function facts(changes: { [string]: any }): RaidLifecycle.Facts
	local base: any = {
		waited = 0,
		stopping = false,
		registered = true,
		started = false,
		admissionClosed = false,
		expired = false,
		seated = 0,
		expecting = false,
		boardClosed = false,
		settling = 0,
		present = 0,
	}
	for key, value in changes do
		base[key] = value
	end
	return base
end

local function expect(phase: RaidLifecycle.Phase, changes: { [string]: any }, following: string, why: string?)
	local actual, reason = RaidLifecycle.next(phase, facts(changes))
	assert(actual == following and reason == why, `{phase}: expected {following} {why}, got {actual} {reason}`)
end

return {
	["initialization ends with proof, a fault or time"] = function()
		expect("AwaitingInitialization", { registered = false }, "AwaitingInitialization")
		expect("AwaitingInitialization", { registered = false, waited = 44.9 }, "AwaitingInitialization")
		expect("AwaitingInitialization", { registered = false, waited = 45 }, "Retired", "NotInitialized")
		expect("AwaitingInitialization", { registered = false, fault = "NotOwner" }, "Retired", "NotOwner")
		expect("AwaitingInitialization", { registered = true }, "AwaitingArrivals")
	end,
	["an empty raid waits while someone is expected"] = function()
		expect("AwaitingArrivals", { expecting = true }, "AwaitingArrivals")
		expect("Active", { started = true, expecting = true }, "Active")
		expect("AdmissionClosed", { started = true, admissionClosed = true, expecting = true }, "AdmissionClosed")
		expect("AwaitingArrivals", {}, "Finishing", "Abandoned")
		expect("Active", { started = true }, "Finishing", "Empty")
	end,
	["someone inside or arriving keeps the raid"] = function()
		expect("AwaitingArrivals", { seated = 1 }, "AwaitingArrivals")
		expect("AwaitingArrivals", { seated = 1, started = true }, "Active")
		expect("Active", { seated = 1, started = true, admissionClosed = true }, "AdmissionClosed")
		expect("AdmissionClosed", { seated = 1, started = true, admissionClosed = true }, "AdmissionClosed")
	end,
	["the deadline ends it whoever is left"] = function()
		expect("AdmissionClosed", { seated = 3, started = true, expired = true, expecting = true }, "Finishing", "Expired")
	end,
	["finishing waits for saves, then for results to be read, but not forever"] = function()
		expect("Finishing", { boardClosed = true }, "Retired", "Finished")
		expect("Finishing", {}, "Finishing")
		expect("Finishing", { boardClosed = true, present = 1, waited = 59 }, "Finishing")
		expect("Finishing", { boardClosed = true, present = 1, waited = 60 }, "Retired", "Finished")
		expect("Finishing", { boardClosed = true, present = 1, settling = 1, waited = 299 }, "Finishing")
		expect("Finishing", { present = 1, settling = 1, waited = 300 }, "Retired", "Finished")
	end,
	["shutdown retires every phase and nothing leaves Retired"] = function()
		for _, phase in PHASES do
			local following = RaidLifecycle.next(phase, facts({ stopping = true, seated = 5 }))
			assert(following == "Retired")
		end
		for _, changes in { {}, { seated = 1, started = true }, { expecting = true }, { registered = true } } :: { any } do
			expect("Retired", changes, "Retired")
		end
	end,
	["only three phases admit anyone"] = function()
		local admitting = {}
		for _, phase in PHASES do
			if RaidLifecycle.admits(phase) then
				table.insert(admitting, phase)
			end
		end
		assert(table.concat(admitting, ",") == "AwaitingArrivals,Active,AdmissionClosed")
	end,
}
