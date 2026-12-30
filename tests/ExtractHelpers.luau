--!strict
-- ExtractHelpers.luau: names, timings and shortcuts shared by the extraction specs.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local H = {}

H.DURATION = 480
H.PIER, H.ROOFTOP, H.COVE, H.DOCK = "Pier3", "Rooftop", "Cove", "ServiceDock"
H.BOARDING = { [H.PIER] = 12, [H.ROOFTOP] = 8, [H.COVE] = 18, [H.DOCK] = 12 }

function H.start(...: string)
	local store = FakeStore.new()
	local server = FakeServer.new(store)
	server.overrides.alternatives = { ... }
	server.overrides.opensAfter = 200
	return store, server
end

function H.rejects(reason: string, ok: boolean, actual: string?)
	assert(not ok and actual == reason, `expected {reason}, got {ok} {actual}`)
end

function H.seen(player: FakeServer.Player, id: string): Types.ExtractView?
	for _, view in player.seen or {} do
		if view.id == id then
			return view
		end
	end
	return nil
end

function H.call(server: FakeServer.Server, player: FakeServer.Player, id: unknown?): (boolean, string?)
	player.Position = server.places.ServiceDock + Vector3.new(0, 0, 30)
	return server.raids.callExtract(player, if id == nil then H.DOCK else id, server.state(player).raidId)
end

-- Brings an extraction to the point where it can be boarded.
function H.open(store: FakeStore.Store, server: FakeServer.Server, player: FakeServer.Player, id: string)
	if id == H.ROOFTOP then
		store.advance(200)
	elseif id == H.DOCK then
		assert(H.call(server, player))
		store.advance(30)
	end
end

function H.ended(server: FakeServer.Server, player: FakeServer.Player, outcome: string)
	assert(player.result and player.result.outcome == outcome, `expected {outcome}, got {player.result and player.result.outcome}`)
	local count = 0
	for _, result in server.results do
		count += if result.survivedSeconds == player.result.survivedSeconds and result.outcome == outcome then 1 else 0
	end
	assert(count >= 1)
end

return H
