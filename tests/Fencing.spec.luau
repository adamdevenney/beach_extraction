--!strict
-- Fencing.spec.luau: a write counts as saved only with proof that this very write landed. Repeated claims, unlocks and
-- requests that resume late must leave the newest owner alone. A "claim" is one successful load or acceptance.

local Services = game:GetService("ServerScriptService").Server.Services
local HttpService = game:GetService("HttpService")
local Inventory = require(Services.Inventory)
local Profile = require(Services.Profile)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local FakeStore = require(script.Parent.FakeStore)
local Helpers = require(script.Parent.TransferHelpers)

local KEY = Helpers.KEY
local EXPIRY = ProfileSession.LOCK_EXPIRY_SECONDS

local function split(uids: { string }): ({ string }, { string })
	return { uids[3], uids[4] }, { uids[1], uids[2] }
end

local function saved(store: FakeStore.Store): string
	return HttpService:JSONEncode(store.read(KEY))
end

return {
	["of two acceptances with one session id only the newest can enter"] = function()
		local store, uids, first = Helpers.accepted("T1")
		local second = assert(Helpers.accept(store, "T1", first.id))
		local before = saved(store)
		local entered, reason = ProfileTransfer.enter(store.deps, first)
		assert(not entered and reason == "Lost" and first.status == "Lost", `the obsolete session was told {entered}, {reason}`)
		assert(saved(store) == before and store.read(KEY).admission.entered == false)
		assert(ProfileTransfer.enter(store.deps, second) and store.read(KEY).admission.entered == true)
		local find = Helpers.insuredFind(store, second)
		assert(not ProfileSession.save(store.deps, first, true), "the obsolete session closed the profile")
		Helpers.settle(store, second, "raid-T1", "Extracted")
		Helpers.conserved(store, { uids[1], uids[2], uids[3], uids[4], find }, {})
	end,
	["a second load with one session id fences off the first"] = function()
		local store = FakeStore.new()
		local first = assert((ProfileSession.open(store.deps, KEY, "same", FakeStore.USER_ID)))
		local second = assert((ProfileSession.open(store.deps, KEY, "same", FakeStore.USER_ID)))
		first.profile.currency = 999
		for _ = 1, 3 do
			assert(not ProfileSession.save(store.deps, first), "an unsaved change was confirmed")
		end
		second.profile.currency = 5
		assert(ProfileSession.save(store.deps, second) and store.read(KEY).data.currency == 5)
	end,
	["nothing written after an unlock is confirmed"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		assert(ProfileSession.unlock(store.deps, KEY, raid.id))
		local before = saved(store)
		local entered = ProfileTransfer.enter(store.deps, raid)
		assert(not entered and raid.status == "Lost" and saved(store) == before, "entry was confirmed but never saved")
		store.mustOpen(KEY)
		Helpers.conserved(store, uids, {})

		local second = FakeStore.new()
		local session = second.mustOpen(KEY)
		assert(ProfileSession.unlock(second.deps, KEY, session.id))
		session.profile.currency = 999
		assert(not ProfileSession.save(second.deps, session) and second.read(KEY).data.currency == 0)
	end,
	["a claim that resumes after a newer one with its id gives up"] = function()
		local store, uids = Helpers.offered("T1")
		store.state.hold = true
		local late: ProfileSession.Session?, reason: string? = nil, nil
		task.spawn(function()
			late, reason = Helpers.accept(store, "T1", "same")
		end)
		local newest = assert(Helpers.accept(store, "T1", "same"))
		local before = saved(store)
		store.resume()
		assert(late == nil and reason == "StaleOperation" and saved(store) == before, `the late claim got {reason}`)
		assert(ProfileTransfer.enter(store.deps, newest))
		Helpers.conserved(store, split(uids))
	end,
	["a request that resumes after a new owner took over changes nothing"] = function()
		for _, action in { "enter", "save", "close", "unlock" } do
			local store, uids, raid = Helpers.accepted("T1")
			store.state.hold = true
			local confirmed: boolean? = nil
			task.spawn(function()
				if action == "enter" then
					confirmed = ProfileTransfer.enter(store.deps, raid)
				elseif action == "unlock" then
					ProfileSession.unlock(store.deps, KEY, raid.id)
					confirmed = false
				else
					confirmed = ProfileSession.save(store.deps, raid, action == "close")
				end
			end)
			store.state.clock += EXPIRY
			local owner = store.mustOpen(KEY)
			local before = saved(store)
			store.resume()
			assert(confirmed == false and saved(store) == before, `{action}: an obsolete request got through`)
			assert(ProfileSession.save(store.deps, owner), `{action}: the new owner lost the profile`)
			Helpers.conserved(store, uids, {})
		end
	end,
	["a transform repeated on a changed record checks its claim again"] = function()
		local store, _, first = Helpers.accepted("T1")
		local second: ProfileSession.Session? = nil
		store.fail(1, "contend")
		store.state.intervene = function()
			second = Helpers.accept(store, "T1", first.id)
		end
		assert(not ProfileTransfer.enter(store.deps, first) and first.status == "Lost")
		assert(store.read(KEY).admission.entered == false)
		assert(ProfileTransfer.enter(store.deps, assert(second)))
	end,
	["ownership that changes between two attempts is noticed"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		store.fail(1, "dropped")
		store.state.betweenAttempts = function()
			store.state.betweenAttempts = function() end
			store.state.clock += EXPIRY
			store.mustOpen(KEY)
		end
		assert(not ProfileTransfer.enter(store.deps, raid) and raid.status == "Lost")
		assert(not store.land(), "a dropped write landed over the new owner")
		Helpers.conserved(store, uids, {})
	end,
	["a write that landed without an answer is confirmed and not repeated"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		session.profile.currency = 5
		local commits = store.state.commits
		local savedAt = store.state.clock
		store.fail(1, "ambiguous")
		store.state.betweenAttempts = function()
			store.state.clock += 1
		end
		assert(ProfileSession.save(store.deps, session))
		assert(store.state.commits - commits == 1 and store.read(KEY).lock.renewedAt == savedAt, "saved twice")
	end,
	["entry without an answer is not confirmed until it is repeated"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		store.fail(1, "ambiguous")
		store.fail(4, "refuse")
		assert(not ProfileTransfer.enter(store.deps, raid) and raid.status == "Open")
		assert(store.read(KEY).admission.entered == true)
		assert(ProfileTransfer.enter(store.deps, raid))
		Helpers.conserved(store, split(uids))
		local second, others, crashed = Helpers.accepted("T1")
		second.fail(1, "ambiguous")
		second.fail(4, "refuse")
		assert(not ProfileTransfer.enter(second.deps, crashed))
		second.state.clock += EXPIRY
		second.mustOpen(KEY)
		Helpers.conserved(second, others, {})
	end,
	["entry that never landed is not confirmed and gives the equipment back"] = function()
		local store, uids, raid = Helpers.accepted("T1")
		store.fail(5, "dropped")
		assert(not ProfileTransfer.enter(store.deps, raid) and store.read(KEY).admission.entered == false)
		assert(not Inventory.insure(raid.profile.holdings, uids[1], function()
			return (ProfileSession.save(store.deps, raid))
		end))
		assert(Profile.settle(raid.profile, "raid-T1", "DeployFailed") and ProfileSession.save(store.deps, raid, true))
		assert(not store.land())
		Helpers.conserved(store, uids, {})
	end,
	["a record from an older version loads, and one it rewrites is given up"] = function()
		local store, uids = Helpers.offered("T1")
		local record = store.read(KEY)
		record.claim, record.transfer = nil, nil
		store.write(KEY, record)
		local session = store.mustOpen(KEY)
		Helpers.conserved(store, uids, {})
		assert(ProfileSession.save(store.deps, session) and store.read(KEY).data.version == 1)
		record = store.read(KEY)
		record.claim = nil
		store.write(KEY, record)
		assert(not ProfileSession.save(store.deps, session) and session.status == "Lost")
	end,
	["a damaged claim is refused, and unlocking leaves damaged ownership alone"] = function()
		local store, _, raid = Helpers.accepted("T1")
		local good = store.read(KEY)
		for name, damage in
			{
				claim = function(record)
					record.claim = 7
				end,
				admission = function(record)
					record.admission.entered = nil
				end,
				both = function(record)
					record.transfer = { id = "T2" }
				end,
			} :: { [string]: (any) -> () }
		do
			local record = table.clone(good)
			record.admission = table.clone(good.admission)
			damage(record)
			store.write(KEY, record)
			local before = saved(store)
			assert(ProfileSession.unlock(store.deps, KEY, raid.id) and saved(store) == before, `{name}: unlock wrote`)
			assert(store.open(KEY) == nil and saved(store) == before, `{name}: a load wrote`)
		end
	end,
	["a save that failed reports the failure, not what an earlier attempt saw"] = function()
		local store = Helpers.newPlayer()
		local lobby = Helpers.deploying(store, "T1")
		store.fail(1, "ambiguous")
		store.fail(5, "refuse")
		assert(not ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1")))
		store.fail(1, "dropped")
		store.fail(4, "refuse")
		local ok, reason = ProfileSession.save(store.deps, lobby)
		assert(not ok and string.find(reason or "", "simulated failure") and lobby.status == "Open", `got {reason}`)
		local _, settled = ProfileSession.save(store.deps, lobby)
		assert(settled == "HandedOff" and lobby.status == "Closed")
	end,
	["a bug inside a write is reported at once and not retried"] = function()
		local store = FakeStore.new()
		local session = store.mustOpen(KEY)
		local requests, commits = store.state.requests, store.state.commits
		local ok, reason = ProfileSession.apply(store.deps, session, {
			closes = false,
			amend = function()
				error("simulated bug")
			end,
		})
		assert(not ok and string.find(reason or "", "simulated bug") and session.status == "Invalid")
		assert(store.state.requests - requests == 1 and store.state.commits == commits, "a bug was retried")
		local broken = table.clone(store.deps)
		broken.now = function(): number
			error("simulated bug")
		end
		requests = store.state.requests
		local loaded, _, refused = ProfileSession.claim(broken, KEY, {
			role = "Lobby",
			userId = FakeStore.USER_ID,
			sessionId = "other",
			startedAt = 1000,
			cancels = nil,
		})
		assert(loaded == nil and refused and store.state.requests - requests == 1, "a bug was retried")
	end,
}
