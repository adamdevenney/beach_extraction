--!strict
-- HandoffSeal.spec.luau: a profile cannot change between the moment an offer copies it and the moment its fate is known.
-- Changes are tried through references taken before the offer, as a service that yielded would hold them.

local Services = game:GetService("ServerScriptService").Server.Services
local HttpService = game:GetService("HttpService")
local Inventory = require(Services.Inventory)
local Profile = require(Services.Profile)
local ProfileSession = require(Services.ProfileSession)
local ProfileTransfer = require(Services.ProfileTransfer)
local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local Helpers = require(script.Parent.TransferHelpers)

local KEY = Helpers.KEY

local function split(uids: { string }): ({ string }, { string })
	return { uids[3], uids[4] }, { uids[1], uids[2] }
end

local function deploying(): (FakeStore.Store, { string }, ProfileSession.Session)
	local store, uids = Helpers.newPlayer()
	return store, uids, Helpers.deploying(store, "T1")
end

local function offer(store: FakeStore.Store, lobby: ProfileSession.Session): (boolean, string?)
	return ProfileTransfer.offer(store.deps, lobby, Helpers.offerOf("T1"))
end

-- Every way to change items, tried on a profile that has begun raid-T1.
local function assertSealed(profile: Profile.Profile, uids: { string })
	local holdings = profile.holdings
	local before = HttpService:JSONEncode(holdings)
	local attempts: { [string]: () -> any } = {
		addFind = function()
			return (Inventory.addFind(holdings, Inventory.create("SignetRing", "Scavenged")))
		end,
		insure = function()
			return (Inventory.insure(holdings, uids[1]))
		end,
		selectLoadout = function()
			return (Inventory.selectLoadout(holdings, {}))
		end,
		beginRaid = function()
			return (Inventory.beginRaid(holdings, "raid-T2"))
		end,
		settle = function()
			return Profile.settle(profile, "raid-T1", "DeployFailed")
		end,
	}
	for name, attempt in attempts do
		assert(not attempt(), `{name} changed a profile that is being offered`)
	end
	assert(HttpService:JSONEncode(holdings) == before, "a refused change left something behind")
end

local function deployOn(store: FakeStore.Store): (FakeServer.Server, FakeServer.Player, any)
	local server = FakeServer.new(store)
	local player = server.join(KEY)
	local profiles = server.profiles :: any
	assert(Inventory.beginRaid(profiles.get(player).holdings, "raid-T1"))
	return server, player, profiles
end

-- The player loads on another yacht, which takes back or recovers whatever the first server left.
local function reload(store: FakeStore.Store, player: FakeServer.Player)
	assert((ProfileSession.open(store.deps, KEY, "another yacht", player.UserId)))
end

return {
	["nothing changes while an offer is waiting, or after it succeeds"] = function()
		local store, uids, lobby = deploying()
		store.state.hold = true
		local offered: boolean? = nil
		task.spawn(function()
			offered = offer(store, lobby)
		end)
		assertSealed(lobby.profile, uids)
		store.resume()
		assert(offered == true)
		assertSealed(lobby.profile, uids)
		Helpers.conserved(store, split(uids))
		store.state.clock += 1
		local raid = assert(Helpers.accept(store, "T1"))
		assert(ProfileTransfer.enter(store.deps, raid))
		local find = Helpers.insuredFind(store, raid)
		assertSealed(lobby.profile, uids)
		Helpers.settle(store, raid, "raid-T1", "Extracted")
		Helpers.conserved(store, { uids[1], uids[2], uids[3], uids[4], find }, {})
	end,
	["an offer that certainly failed gives the lobby its profile back"] = function()
		local store, uids, lobby = deploying()
		store.fail(6, "refuse")
		assert(not offer(store, lobby) and lobby.status == "Open")
		Helpers.settle(store, lobby, "raid-T1", "DeployFailed")
		Helpers.conserved(store, uids, {})
	end,
	["an offer refused by the rules leaves the profile usable"] = function()
		local store, _, raid = Helpers.accepted("T1")
		local again = Helpers.offerOf("T2")
		again.raidId = "raid-T1"
		assert(not ProfileTransfer.offer(store.deps, raid, again))
		assert(ProfileTransfer.enter(store.deps, raid))
		Helpers.insuredFind(store, raid)
	end,
	["an offer in doubt stays sealed until a later save settles it"] = function()
		local store, uids, lobby = deploying()
		store.fail(1, "dropped")
		store.fail(4, "refuse")
		assert(not offer(store, lobby) and lobby.status == "Open") -- the check afterwards found no offer
		assertSealed(lobby.profile, uids)
		assert(ProfileSession.save(store.deps, lobby))
		assert(not store.land(), "the offer landed after the lobby had taken its profile back")
		Helpers.settle(store, lobby, "raid-T1", "DeployFailed")
		Helpers.conserved(store, uids, {})
	end,
	["an offer that lands late closes the lobby without a change slipping through"] = function()
		local store, uids, lobby = deploying()
		store.fail(1, "dropped")
		store.fail(5, "refuse")
		assert(not offer(store, lobby))
		assertSealed(lobby.profile, uids)
		assert(store.land())
		local ok, reason = ProfileSession.save(store.deps, lobby)
		assert(not ok and reason == "HandedOff" and lobby.status == "Closed")
		assertSealed(lobby.profile, uids)
		assert(Helpers.cancel(store, "T1"))
		Helpers.conserved(store, uids, {})
	end,
	["a failed repeat does not forget that the first offer is in doubt"] = function()
		local store, uids, lobby = deploying()
		store.fail(1, "dropped")
		store.fail(5, "refuse")
		assert(not offer(store, lobby))
		store.fail(6, "refuse")
		assert(not offer(store, lobby))
		assertSealed(lobby.profile, uids)
		assert(store.land() and offer(store, lobby) and lobby.status == "Closed")
		Helpers.conserved(store, split(uids))
	end,
	["an offer is recognised by all of its details, not only its id"] = function()
		local store, uids, lobby = deploying()
		store.fail(1, "ambiguous")
		store.fail(5, "refuse")
		assert(not offer(store, lobby))
		local other = Helpers.offerOf("T1")
		other.placeId = 501
		local ok, reason = ProfileTransfer.offer(store.deps, lobby, other)
		assert(not ok and reason == "HandedOff", "an offer to one place was confirmed as an offer to another")
		assert(store.read(KEY).transfer.placeId == 500)
		Helpers.conserved(store, split(uids))
	end,
	["insurance that is being saved blocks an offer"] = function()
		local store, uids, lobby = deploying()
		store.state.hold = true
		local insured: boolean?, offered: boolean?, reason: string? = nil, nil, nil
		task.spawn(function()
			insured = Inventory.insure(lobby.profile.holdings, uids[1], function()
				return (ProfileSession.save(store.deps, lobby))
			end)
		end)
		task.spawn(function()
			offered, reason = offer(store, lobby)
		end)
		store.resume()
		assert(insured == true and offered == false and reason == "RaidStarted", `got {reason}`)
		assert(store.read(KEY).data.raid.insured.uid == uids[1] and lobby.status == "Open")
	end,
	["a server cannot reach a profile in doubt until an autosave settles it"] = function()
		local store, uids = Helpers.newPlayer()
		local _, player, profiles = deployOn(store)
		local profile = profiles.get(player)
		store.fail(1, "dropped")
		store.fail(5, "refuse")
		local offered: boolean? = nil
		task.spawn(function()
			offered = profiles.offer(player, Helpers.offerOf("T1"))
		end)
		assert(profiles.get(player) == nil, "the profile was handed out during the offer")
		store.advance(10)
		assert(offered == false and profiles.get(player) == nil)
		store.advance(50)
		assert(profiles.get(player) == profile and not store.land())
		assert(Profile.settle(profile, "raid-T1", "DeployFailed") and profiles.commit(player))
		Helpers.conserved(store, uids, {})
	end,
	["leaving during an offer keeps every item, whatever became of it"] = function()
		for _, landed in { true, false } do
			local store, uids = Helpers.newPlayer()
			local server, player, profiles = deployOn(store)
			store.fail(1, if landed then "ambiguous" else "dropped")
			store.fail(5, "refuse")
			task.spawn(profiles.offer, player, Helpers.offerOf("T1"))
			server.leave(player)
			store.advance(20)
			assert(server.profiles.isIdle() and store.read(KEY).lock == nil)
			assert((store.read(KEY).transfer ~= nil) == landed and (landed or not store.land()))
			Helpers.conserved(store, split(uids))
			reload(store, player)
			Helpers.conserved(store, uids, {})
		end
	end,
	["shutdown wakes an offer that is waiting to retry"] = function()
		local store, uids = Helpers.newPlayer()
		local server, player, profiles = deployOn(store)
		store.state.down = true
		task.spawn(profiles.offer, player, Helpers.offerOf("T1"))
		store.advance(4) -- asleep until 7.5
		store.state.down = false
		task.spawn(server.exit.close, Enum.CloseReason.DeveloperShutdown)
		store.advance(1)
		assert(server.profiles.isIdle(), "shutdown waited for a retry")
		Helpers.conserved(store, split(uids))
		reload(store, player)
		Helpers.conserved(store, uids, {})
	end,
	["retries that start during shutdown stay close together"] = function()
		local store, uids = Helpers.newPlayer()
		local server, player = deployOn(store)
		store.state.down = true
		task.spawn(server.exit.close, Enum.CloseReason.DeveloperShutdown)
		store.advance(4)
		store.state.down = false
		store.advance(1)
		assert(server.profiles.isIdle(), "the final save was still waiting")
		reload(store, player)
		Helpers.conserved(store, uids, {})
	end,
	["shutdown is bounded when an offer meets an outage"] = function()
		local store, uids = Helpers.newPlayer()
		local server, player, profiles = deployOn(store)
		store.state.down = true
		task.spawn(profiles.offer, player, Helpers.offerOf("T1"))
		local closed = false
		task.spawn(function()
			server.exit.close(Enum.CloseReason.DeveloperShutdown)
			closed = true
		end)
		store.advance(26)
		assert(closed, "shutdown ran past its deadline")
		local requests = store.state.requests
		store.advance(30)
		assert(server.profiles.isIdle() and store.state.requests - requests <= 5, "retries went on after the deadline")
		store.state.down = false
		store.state.clock += ProfileSession.LOCK_EXPIRY_SECONDS
		reload(store, player)
		Helpers.conserved(store, uids, {})
	end,
}
