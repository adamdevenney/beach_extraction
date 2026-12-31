--!strict
-- ServerRole.luau: decides which role this server has, from its universe and place. Clients have no say in it.
-- Pure except for `identity`. No role means that nothing may start.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local RunService = game:GetService("RunService")

local Types = require(Shared:WaitForChild("Types"))
local Destination = require(Shared:WaitForChild("Configs"):WaitForChild("Destination"))
local Places = require(script.Parent.Places)
local StudioOverrides = require(script.Parent.StudioOverrides)

export type Identity = {
	universeId: number,
	placeId: number,
	isStudio: boolean,
	test: StudioOverrides.Role?, -- ignored outside Studio
}

export type Resolved = { role: Types.ServerRole, destination: string? }

export type Problem = "UnknownUniverse" | "UnknownPlace" | "BadTestRole" | "MissingRole" | "MissingDestination" | "UnknownDestination"

local ROLES: { [unknown]: boolean } = { Combined = true, Lobby = true, Raid = true }

local ServerRole = {}

function ServerRole.identity(): Identity
	return {
		universeId = game.GameId,
		placeId = game.PlaceId,
		isStudio = RunService:IsStudio(),
		test = StudioOverrides.role(),
	}
end

-- A test role only replaces the role of a place that is configured, so it cannot open an unknown one.
function ServerRole.resolve(identity: Identity, universes: Places.Universes?): (Resolved?, Problem?)
	local places = (universes or Places.UNIVERSES)[identity.universeId]
	local isLocal = identity.universeId == 0 and identity.isStudio
	if not places and not isLocal then
		return nil, "UnknownUniverse"
	end
	local place = if places then places[identity.placeId] else Places.LOCAL
	if not place then
		return nil, "UnknownPlace"
	end
	local role: unknown, destination = place.role, place.destination
	local test = if identity.isStudio then identity.test else nil
	if test then
		if not ROLES[test.role] then
			return nil, "BadTestRole"
		end
		role, destination = test.role, test.destination or destination
	end
	if not ROLES[role] then
		return nil, "MissingRole"
	elseif role == "Lobby" then
		return { role = "Lobby", destination = nil }, nil
	elseif not destination then
		return nil, "MissingDestination"
	elseif destination ~= Destination.id then
		return nil, "UnknownDestination"
	end
	return { role = role :: Types.ServerRole, destination = destination }, nil
end

return ServerRole
