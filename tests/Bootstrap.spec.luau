--!strict
-- Bootstrap.spec.luau: what each role starts, what it must not touch, and that nothing starts twice or by accident.

local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local DEV, DEV_PLACE = 10792456490, 89320956149269
local REMOTES = { "Deploy", "OpenContainer", "InsureItem", "StartExtract", "CallExtract", "ReturnToYacht", "OpenStash" }

local function start(role: string?, placeId: number?, prepare: ((FakeServer.Server) -> ())?)
	local store = FakeStore.new()
	local server = FakeServer.new(store, true)
	if prepare then
		prepare(server)
	end
	local running = server.modules.Bootstrap
	local result = (require(running) :: any).start({
		universeId = DEV,
		placeId = placeId or DEV_PLACE,
		isStudio = true,
		test = if role then { role = role } else nil,
	})
	return store, server, result
end

local function join(server: FakeServer.Server, key: string): FakeServer.Player
	local player = FakeServer.player(key)
	task.spawn(assert(server.host.handlers).join, player)
	return player
end

local function count(items: { [any]: any }): number
	local total = 0
	for _ in items do
		total += 1
	end
	return total
end

return {
	["every role answers every request exactly once"] = function()
		for _, role in { "Combined", "Lobby", "Raid" } do
			local _, server, result = start(role)
			assert(result == role and server.host.role == role and server.host.refused == nil)
			assert(server.host.handlers)
			for _, name in REMOTES do
				assert(server.host.handled[name], `{role} does not answer {name}`)
			end
			assert(count(server.host.handled) == #REMOTES)
		end
	end,
	["the development place starts Combined and plays a raid"] = function()
		local store, server, result = start(nil)
		assert(result == "Combined" and server.cycle.snapshot().id ~= "")
		local player = join(server, "A")
		assert(server.profiles.get(player))
		assert(server.host.handled.Deploy(player, nil, nil))
		store.advance(0)
		assert(server.state(player).phase == "Looting" and server.cycle.snapshot().endsAt == store.now() + 480)
	end,
	["a player announced twice claims one profile"] = function()
		for _, role in { "Combined", "Lobby" } do
			local store, server = start(role)
			local player = join(server, "A")
			local requests, state = store.state.requests, server.state(player)
			task.spawn(assert(server.host.handlers).join, player)
			assert(requests == 1 and store.state.requests == 1, role)
			assert(server.state(player) == state, "the second announcement started the player over")
		end
	end,
	["an unknown place starts nothing"] = function()
		local store, server, result = start(nil, 1)
		assert(result == nil and server.host.refused and server.host.role == nil)
		assert(not server.host.handlers and count(server.host.handled) == 0)
		assert(server.cycle.snapshot().id == "" and store.state.requests == 0)
	end,
	["a server starts once"] = function()
		local _, server = start("Lobby")
		assert(not pcall((require(server.modules.Bootstrap) :: any).start, nil))
		assert(not pcall(server.cycle.startDedicated, ""))
		server.cycle.startDedicated("raid")
		assert(not pcall(server.cycle.startRepeating) and not pcall(server.cycle.startDedicated, "other"))
	end,
	["a role that fails to start turns players away"] = function()
		local _, server, result = start("Lobby", nil, function(new)
			new.modules.StashService:Destroy()
		end)
		assert(result == nil and server.host.refused and not server.host.handlers)
	end,
	["a missing map stops a raid server but not the yacht or Combined"] = function()
		for role, runs in { Combined = true, Lobby = true, Raid = false } :: { [string]: boolean } do
			local _, server, result = start(role, nil, function(new)
				(new :: any).query.position = function()
					return nil
				end
			end)
			assert((result ~= nil) == runs and (server.host.refused == nil) == runs, role)
			assert((server.host.handlers ~= nil) == runs)
		end
	end,
	["the map check names what is missing"] = function()
		local server = FakeServer.new(FakeStore.new(), true)
		local WorldCheck = require(server.modules.WorldCheck) :: any
		assert(#WorldCheck.missing("Raid") == 0)
		local query = (server :: any).query
		query.position = function(folder: string)
			return if folder == "Extracts" then nil else Vector3.zero
		end
		assert(table.concat(WorldCheck.missing("Raid"), ",") == "Workspace.Extracts.Pier3")
		assert(#WorldCheck.missing("Lobby") == 0, "the yacht needs no island")
	end,
	["a raid server without a gateway takes nobody and touches no profile"] = function()
		local store, server = start("Raid")
		local player = join(server, "A")
		store.advance(600)
		assert(server.host.dismissed[player] and store.state.requests == 0 and store.read("A") == nil)
		assert(server.cycle.snapshot().id == "", "a cycle was made up")
		assert((require(server.modules.RaidServer) :: any).status() == "Retired")
	end,
}
