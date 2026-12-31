--!strict
-- FakeWorld.luau: replaces the map under one simulated server: places, arrival points, containers and extraction signs.

local Services = game:GetService("ServerScriptService").Server.Services
local ExtractionPlan = require(Services.ExtractionPlan)
local FakeTypes = require(script.Parent.FakeTypes)

type Player = FakeTypes.Player
type Spot = FakeTypes.Spot
type Container = FakeTypes.Container

export type World = {
	query: any,
	spawnWorld: any,
	places: { [string]: Vector3 },
	spots: { Spot },
	containers: { Container },
	shown: { [string]: string },
	overrides: ExtractionPlan.Overrides,
}

local FakeWorld = {}

function FakeWorld.install(modules: any, humanoid: (any) -> any): World
	local WorldQuery = require(modules.WorldQuery) :: any
	-- Pier 3 is at the origin and the other extractions far away. player.zone says which one the player stands in.
	local places: { [string]: Vector3 } =
		{ Rooftop = Vector3.new(0, 0, 50000), Cove = Vector3.new(0, 0, 60000), ServiceDock = Vector3.new(0, 0, 70000) }
	WorldQuery.position = function(_, name: string, child: string?)
		return (places[name] or Vector3.zero) + (if child == "Radio" then Vector3.new(0, 0, 30) else Vector3.zero)
	end
	WorldQuery.humanoid = humanoid
	WorldQuery.root = function(player)
		return if player.characterGone then nil else player
	end
	WorldQuery.isNear = function(root)
		return root ~= nil and root.atPier
	end
	WorldQuery.isInZone = function(root: Player?, center: Vector3)
		return root ~= nil and root.atPier and center == (root.zone and places[root.zone] or Vector3.zero)
	end
	WorldQuery.isAliveNear = function(player: Player, target: Vector3, radius: number)
		local near = if target == Vector3.zero then player.atPier else (player.Position - target).Magnitude <= radius
		return player.alive and near and not player.characterGone
	end

	WorldQuery.part = function()
		return nil
	end
	WorldQuery.canReach = function(player)
		return not player.walledOff
	end

	-- A line of arrival points far apart, and one container of each kind of place. Tests may replace either list.
	local spots: { Spot } = {}
	for i = 1, 16 do
		table.insert(spots, { id = `Spot{i}`, area = "Test", cframe = CFrame.new(200 + i * 100, 0, 0), clear = true })
	end
	local containers: { Container } = {}
	for i, location in { "Beach", "BeachClub", "Reception", "Hotel", "Maintenance", "Marina", "Shops", "Villas", "Gardens", "Tunnels" } do
		table.insert(containers, { id = location, location = location, position = Vector3.new(0, 0, i * 100), opened = false })
	end
	local SpawnWorld = require(modules.SpawnWorld) :: any
	SpawnWorld.spots = function()
		return spots
	end
	SpawnWorld.isClear = function(spot)
		return spot.clear
	end
	SpawnWorld.cover = function(spot)
		return spot.cover or 0
	end
	SpawnWorld.canSee = function()
		return false
	end
	local LootWorld = require(modules.LootWorld) :: any
	LootWorld.containers = function()
		return containers
	end
	LootWorld.starter = function()
		return { id = "Starter", position = Vector3.new(0, 0, -100) }
	end
	LootWorld.setOpened = function(container, opened)
		container.opened = opened
	end

	local shown: { [string]: string } = {}
	local ExtractionWorld = require(modules.ExtractionWorld) :: any
	ExtractionWorld.show = function(marker, status)
		shown[marker] = status
	end
	local overrides: ExtractionPlan.Overrides = {}
	local StudioOverrides = require(modules.StudioOverrides) :: any
	StudioOverrides.extraction = function()
		return overrides
	end

	return {
		query = WorldQuery,
		spawnWorld = SpawnWorld,
		places = places,
		spots = spots,
		containers = containers,
		shown = shown,
		overrides = overrides,
	}
end

return FakeWorld
