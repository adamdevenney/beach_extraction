--!strict
-- ServerRole.spec.luau: which role a server gets from its universe and place, and that any doubt gives none.

local Services = game:GetService("ServerScriptService").Server.Services
local Places = require(Services.Places)
local ServerRole = require(Services.ServerRole)

local DEV, DEV_PLACE = 10792456490, 89320956149269
local RESORT = "SunBleachedResort"

local UNIVERSES: any = {
	[1] = {
		[10] = { role = "Lobby" },
		[20] = { role = "Raid", destination = RESORT },
		[30] = { role = "Raid" },
		[40] = { role = "Raid", destination = "Volcano" },
		[50] = {},
		[60] = { role = "Admin", destination = RESORT },
	},
}

local function identity(universeId: number, placeId: number, isStudio: boolean, test: any?): ServerRole.Identity
	return { universeId = universeId, placeId = placeId, isStudio = isStudio, test = test }
end

local function resolves(who: ServerRole.Identity, role: string, destination: string?)
	local resolved, problem = ServerRole.resolve(who, UNIVERSES)
	assert(resolved and resolved.role == role and resolved.destination == destination, problem)
end

local function refuses(who: ServerRole.Identity, expected: string)
	local resolved, problem = ServerRole.resolve(who, UNIVERSES)
	assert(not resolved and problem == expected, `expected {expected}, got {problem}`)
end

return {
	["the development place is Combined, live and in Studio"] = function()
		for _, isStudio in { true, false } do
			local resolved = assert(ServerRole.resolve(identity(DEV, DEV_PLACE, isStudio)))
			assert(resolved.role == "Combined" and resolved.destination == RESORT)
		end
	end,
	["configured places get their own role"] = function()
		resolves(identity(1, 10, false), "Lobby", nil)
		resolves(identity(1, 20, false), "Raid", RESORT)
	end,
	["unknown places and universes get no role"] = function()
		refuses(identity(1, 99, false), "UnknownPlace")
		refuses(identity(1, 99, true), "UnknownPlace")
		refuses(identity(2, 10, false), "UnknownUniverse")
		refuses(identity(2, 10, true), "UnknownUniverse")
		refuses(identity(0, 0, false), "UnknownUniverse")
		assert(not ServerRole.resolve(identity(DEV, 1, false)) and not ServerRole.resolve(identity(1, DEV_PLACE, false)))
	end,
	["an incomplete place gets no role"] = function()
		refuses(identity(1, 50, false), "MissingRole")
		refuses(identity(1, 60, false), "MissingRole")
		refuses(identity(1, 30, false), "MissingDestination")
		refuses(identity(1, 40, false), "UnknownDestination")
	end,
	["a file without a universe runs Combined in Studio only"] = function()
		resolves(identity(0, 0, true), "Combined", RESORT)
	end,
	["a test role works in Studio only, and only in a known place"] = function()
		resolves(identity(1, 10, true, { role = "Raid", destination = RESORT }), "Raid", RESORT)
		resolves(identity(1, 20, true, { role = "Lobby" }), "Lobby", nil)
		resolves(identity(0, 0, true, { role = "Lobby" }), "Lobby", nil)
		resolves(identity(1, 10, false, { role = "Raid", destination = RESORT }), "Lobby", nil)
		refuses(identity(1, 99, true, { role = "Combined" }), "UnknownPlace")
		refuses(identity(2, 10, true, { role = "Combined" }), "UnknownUniverse")
		refuses(identity(1, 10, true, { role = "Raid" }), "MissingDestination")
		for _, role in { "", "raid", 1, true } :: { unknown } do
			refuses(identity(1, 10, true, { role = role }), "BadTestRole")
		end
	end,
	["storage only knows the configured places"] = function()
		assert(Places.find(DEV, DEV_PLACE))
		assert(not Places.find(DEV, 1) and not Places.find(1, DEV_PLACE) and not Places.find(0, 0))
	end,
}
