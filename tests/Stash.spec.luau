--!strict
-- Stash.spec.luau: what players are told was saved, and what their stash shows, against what the store really holds.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local Controllers = game:GetService("StarterPlayer").StarterPlayerScripts.Client.Controllers
local ResultsView = require(Controllers.ResultsView)
local StashView = require(Controllers.StashView)

local function start()
	local store = FakeStore.new()
	return store, FakeServer.new(store)
end

-- Reaches the beach carrying only the recovery kit.
local function deploy(store: FakeStore.Store, server: FakeServer.Server, key: string): FakeServer.Player
	local player = server.join(key)
	assert(server.raids.deploy(player))
	store.advance(0)
	return player
end

local function count(view: any, itemId: string): number
	for _, stack in view.stacks do
		if stack.itemId == itemId then
			return stack.count
		end
	end
	return 0
end

local function has(text: string, part: string)
	assert(string.find(text, part, 1, true), `"{part}" is missing from: {text}`)
end

local function lacks(text: string, part: string)
	assert(not string.find(text:lower(), part, 1, true), `"{part}" should not be in: {text}`)
end

local function die(store: FakeStore.Store, player: FakeServer.Player)
	player.alive = false
	player.Died.fire()
	store.advance(1)
end

return {
	["several finds are in memory, in the store, in the results and in the stash, and survive a rejoin"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		local uids = { server.find(player, "GoldWatch"), server.find(player, "SuiteKeycard"), server.find(player, "SuiteKeycard") }
		assert(#store.read("A").data.stash == 0 and #server.items(player) == 3)
		server.extract(player)
		assert(FakeServer.stashIs(store.read("A"), uids), "the store does not hold exactly what was carried")
		local _, body = ResultsView.describe(assert(player.result))
		has(body, "Saved to your stash: ")
		has(body, "Gold Watch")
		has(body, "2× Suite Keycard")
		lacks(body, "nothing")
		assert(ResultsView.lastRaid(server.state(player).lastRaid) == "Last raid: 3 finds saved to your stash")
		assert(server.raids.returnToYacht(player) and server.stash.open(player))
		assert(
			assert(player.stash).total == 3
				and count(assert(player.stash), "SuiteKeycard") == 2
				and count(assert(player.stash), "GoldWatch") == 1
		)
		server.leave(player)
		store.advance(5)
		local again = FakeServer.new(store)
		local rejoined = again.join("A")
		assert(again.stash.open(rejoined) and assert(rejoined.stash).total == 3)
	end,
	["extracting with no finds is a success, not a failed save"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		server.extract(player)
		local title, body = ResultsView.describe(assert(player.result))
		has(title, "Extracted")
		has(body, "No finds this time")
		lacks(title .. body, "not saved")
		assert(ResultsView.lastRaid(server.state(player).lastRaid) == "Last raid: extracted with no finds to save")
		assert(assert(player.result).saved and store.read("A").data.successfulExtracts == 1)
	end,
	["recovery equipment never appears in the store, the stash or the results"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		server.find(player, "GoldWatch")
		server.extract(player)
		local _, body = ResultsView.describe(assert(player.result))
		lacks(body, "pistol")
		assert(server.raids.returnToYacht(player) and server.stash.open(player))
		assert(assert(player.stash).total == 1 and #assert(player.stash).stacks == 1 and #store.read("A").data.stash == 1)
	end,
	["an insured item kept through death is described as insured, and the rest as lost"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		local ring = server.find(player, "SignetRing")
		server.find(player, "GoldWatch")
		task.spawn(server.insure, player, ring)
		store.advance(1)
		die(store, player)
		local title, body = ResultsView.describe(assert(player.result))
		lacks(title, "extracted")
		has(body, "Kept by insurance, saved to your stash: Signet Ring")
		has(body, "Lost: Gold Watch")
		assert(FakeServer.stashIs(store.read("A"), { ring }))
		assert(ResultsView.lastRaid(server.state(player).lastRaid) == "Last raid: your insured item was saved")
		assert(server.raids.returnToYacht(player) and server.stash.open(player))
		assert(assert(player.stash).total == 1 and count(assert(player.stash), "SignetRing") == 1)
	end,
	["dying uninsured says what was lost and that nothing was kept"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		server.find(player, "GoldWatch")
		die(store, player)
		local _, body = ResultsView.describe(assert(player.result))
		has(body, "Lost: Gold Watch")
		lacks(body, "saved to your stash")
		assert(ResultsView.lastRaid(server.state(player).lastRaid) == "Last raid: nothing was kept")
	end,
	["nothing is called saved, or shown in the stash, until the store confirms it"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		local watch = server.find(player, "GoldWatch")
		store.advance(50)
		assert(server.board(player))
		store.state.down = true
		store.advance(12)
		assert(server.state(player).phase == "Settling" and not player.result, "a result was shown before any answer")
		store.advance(12)
		assert(player.result and not player.result.saved)
		local title, body = ResultsView.describe(player.result)
		has(title, "not saved yet")
		has(body, "Still trying to save 1 find")
		lacks(body, "saved to your stash")
		assert(server.raids.returnToYacht(player))
		assert(ResultsView.lastRaid(server.state(player).lastRaid) == "Last raid not saved yet. Still trying…")
		assert(#assert(server.profiles.get(player)).holdings.stash == 1, "the find should be waiting in memory")
		assert(server.stash.open(player) and player.stash.total == 0, "an unconfirmed item was shown as owned")
		store.state.down = false
		store.advance(20)
		assert(ResultsView.lastRaid(server.state(player).lastRaid) == "Last raid: 1 find saved to your stash")
		assert(server.stash.open(player) and player.stash.total == 1 and FakeServer.stashIs(store.read("A"), { watch }))
	end,
	["a lost response is retried and pays once"] = function()
		local store, server = start()
		local player = deploy(store, server, "A")
		local watch = server.find(player, "GoldWatch")
		store.advance(50)
		assert(server.board(player))
		store.fail(3, "ambiguous")
		store.advance(20)
		assert(assert(player.result).saved and FakeServer.stashIs(store.read("A"), { watch }))
		assert(server.raids.returnToYacht(player) and server.stash.open(player) and assert(player.stash).total == 1)
	end,
	["each player is sent only their own stash, and only on the yacht"] = function()
		local store, server = start()
		local a, b = deploy(store, server, "A"), deploy(store, server, "B")
		server.find(a, "GoldWatch")
		server.find(b, "SignetRing")
		local ok, reason = server.stash.open(a)
		assert(not ok and reason == "NotOnYacht" and a.stash == nil)
		store.advance(50)
		assert(server.board(a) and server.board(b))
		store.advance(12)
		assert(server.raids.returnToYacht(a) and server.raids.returnToYacht(b))
		assert(server.stash.open(a) and b.stash == nil, "one player's request reached another")
		assert(server.stash.open(b))
		assert(count(a.stash, "GoldWatch") == 1 and count(a.stash, "SignetRing") == 0)
		assert(count(b.stash, "SignetRing") == 1 and count(b.stash, "GoldWatch") == 0)
	end,
	["packed equipment is marked, and a stash that is not loaded is refused"] = function()
		local store, server = start()
		local stranger = FakeServer.player("Z")
		assert(not server.stash.open(stranger))
		local player, knife = server.startRaid("A")
		server.find(player, "GoldWatch")
		server.extract(player)
		assert(server.raids.returnToYacht(player) and server.stash.open(player))
		local sorted = StashView.sorted(assert(player.stash).stacks)
		assert(sorted[1].itemId == "GoldWatch" and sorted[2].itemId == "BasicKnife" and sorted[2].packed == 1, knife)
		has(StashView.details(sorted[2]), "1 packed")
		assert(store.read("A").data.loadout[1] == knife)
	end,
}
