--!strict
-- SpawnService.luau: chooses where each deployment arrives, and holds that place until the player is there.
-- Never yields, so simultaneous deployments cannot be given the same place.

local Configs = game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Configs")
local Config = require(Configs:WaitForChild("SpawnConfig"))
local Clock = require(script.Parent.Clock)
local LootWorld = require(script.Parent.LootWorld)
local SpawnWorld = require(script.Parent.SpawnWorld)
local WorldQuery = require(script.Parent.WorldQuery)

export type Request = {
	userId: number,
	enemies: { Vector3 }, -- the caller decides who counts, so a future squad can leave its own members out
	beginner: boolean,
}

local SpawnService = {}

local reserved: { [number]: SpawnWorld.Spot } = {}
local usedAt: { [string]: number } = {}

local function nearest(from: Vector3, points: { Vector3 }): number
	local best = math.huge
	for _, point in points do
		best = math.min(best, (point - from).Magnitude)
	end
	return best
end

-- Nil when the position is unsafe. Otherwise higher is better.
function SpawnService.score(spot: SpawnWorld.Spot, enemies: { Vector3 }, loot: { Vector3 }): number?
	local at = spot.cframe.Position
	local sinceUsed = Clock.time() - (usedAt[spot.id] or -math.huge)
	local enemyDistance = nearest(at, enemies)
	local extract = WorldQuery.position("Extracts", "Pier3")
	local extractDistance = if extract then (extract - at).Magnitude else math.huge
	if
		sinceUsed < Config.REUSE_SECONDS
		or enemyDistance < Config.MIN_ENEMY_DISTANCE
		or extractDistance < Config.MIN_EXTRACT_DISTANCE
		or not SpawnWorld.isClear(spot)
	then
		return nil
	end
	local seenBy = 0
	for _, enemy in enemies do
		if SpawnWorld.canSee(enemy, at) then
			if (enemy - at).Magnitude < Config.MIN_UNSEEN_DISTANCE then
				return nil
			end
			seenBy += 1
		end
	end
	local function share(distance: number, best: number): number
		return math.min(distance / best, 1)
	end
	return Config.ENEMY_DISTANCE.weight * share(enemyDistance, Config.ENEMY_DISTANCE.best)
		+ Config.EXTRACT_DISTANCE.weight * share(extractDistance, Config.EXTRACT_DISTANCE.best)
		- Config.LOOT_DISTANCE.weight * share(nearest(at, loot), Config.LOOT_DISTANCE.worst)
		- Config.SEEN_PENALTY * seenBy
		- Config.RECENT_PENALTY.weight * (1 - share(sinceUsed, Config.RECENT_PENALTY.seconds))
end

-- Holds the best safe place, or returns nil when there is none. Asking again checks the place already held, and moves
-- it if it has become unsafe.
function SpawnService.reserve(request: Request): SpawnWorld.Spot?
	local held = reserved[request.userId]
	reserved[request.userId] = nil
	local enemies, taken = table.clone(request.enemies), {} :: { [string]: boolean }
	for _, spot in reserved do
		taken[spot.id] = true
		table.insert(enemies, spot.cframe.Position)
	end
	local loot = {}
	for _, container in LootWorld.containers() do
		table.insert(loot, container.position)
	end
	local starter = LootWorld.starter()

	local best: SpawnWorld.Spot?, bestScore = nil, -math.huge
	for _, spot in SpawnWorld.spots() do
		local score = if taken[spot.id] then nil else SpawnService.score(spot, enemies, loot)
		if not score then
			continue
		elseif held and held.id == spot.id then
			score = math.huge
		elseif request.beginner and spot.id == SpawnWorld.CURATED then
			score = 1e6
		elseif request.beginner and starter then
			score = -(starter.position - spot.cframe.Position).Magnitude -- as close to their suitcase as is safe
		else
			score += Clock.between(0, Config.RANDOM)
		end
		if score > bestScore then
			best, bestScore = spot, score
		end
	end
	if best then
		reserved[request.userId] = best
	end
	return best
end

-- The player is standing there now, so the place is free again after REUSE_SECONDS.
function SpawnService.arrived(userId: number)
	local spot = reserved[userId]
	if spot then
		usedAt[spot.id] = Clock.time()
		reserved[userId] = nil
	end
end

function SpawnService.release(userId: number)
	reserved[userId] = nil
end

return SpawnService
