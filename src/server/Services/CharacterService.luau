--!strict
-- CharacterService.luau: spawns, places and removes raid characters. Players on the yacht have no character.
-- Holds no raid state. RaidService decides when each player enters or leaves the raid world.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Configs = Shared:WaitForChild("Configs")
local Destination = require(Configs:WaitForChild("Destination"))
local Occupations = require(Configs:WaitForChild("Occupations"))
local Clock = require(script.Parent.Clock)
local WorldQuery = require(script.Parent.WorldQuery)

local STREAM_POLL_SECONDS = 0.1

local CharacterService = {}

-- Yields for at most `seconds`. Asks for the area around `position` to be sent before the player gets there. True means
-- the request finished, not that everything arrived: StreamingIntegrityMode still pauses a client standing on nothing.
function CharacterService.stream(player: Player, position: Vector3, seconds: number): boolean
	local finished, ok = false, false
	task.spawn(function()
		ok = pcall(player.RequestStreamAroundAsync, player, position, seconds)
		finished = true
	end)
	local giveUpAt = Clock.time() + seconds
	while not finished and Clock.time() < giveUpAt do
		Clock.wait(STREAM_POLL_SECONDS)
	end
	return finished and ok
end

-- Yields. Returns false and the reason when no usable character appears.
function CharacterService.load(player: Player): (boolean, string?)
	player.ReplicationFocus = nil
	local ok, err = pcall(function()
		player:LoadCharacterAsync()
	end)
	return ok, if ok then nil else tostring(err)
end

-- Returns the living humanoid once it stands at `cframe` with its occupation stats applied, or nil.
function CharacterService.prepare(player: Player, occupationId: Types.OccupationId, cframe: CFrame): Humanoid?
	local character, humanoid = player.Character, WorldQuery.humanoid(player)
	if not character or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	character:PivotTo(cframe)
	local occupation = Occupations.get(occupationId)
	humanoid.MaxHealth = occupation.maxHealth
	humanoid.Health = occupation.maxHealth
	humanoid.WalkSpeed = occupation.walkSpeed
	return humanoid
end

function CharacterService.remove(player: Player)
	-- Streaming follows the character, so a player without one needs an explicit focus.
	player.ReplicationFocus = WorldQuery.part("Landmarks", Destination.arrivalLandmark)
	local character = player.Character
	if character then
		player.Character = nil
		character:Destroy()
	end
end

return CharacterService
