--!strict
-- BoardStorage.luau: where boards are stored. The only module that touches MemoryStoreService.
-- Only the places in Places.luau are configured. Any other gets nil, so it cannot write by accident.

local MemoryStoreService = game:GetService("MemoryStoreService")
local RunService = game:GetService("RunService")

local BoardCall = require(script.Parent.BoardCall)
local Clock = require(script.Parent.Clock)
local Places = require(script.Parent.Places)

-- How boards are stored. What they mean is versioned by MatchConfig.PROTOCOL_VERSION, which is part of the key.
local STORE_VERSION = 1

local BoardStorage = {}

function BoardStorage.hashMap(name: string): BoardCall.Storage
	return {
		update = function(key, transform, expiration)
			return MemoryStoreService:GetHashMap(name):UpdateAsync(key, transform, expiration)
		end,
		read = function(key)
			return MemoryStoreService:GetHashMap(name):GetAsync(key)
		end,
	}
end

-- Roblox already keeps Studio apart from live servers. The name says so too.
function BoardStorage.forExperience(): BoardCall.Storage?
	if not Places.find(game.GameId, game.PlaceId) then
		return nil
	end
	return BoardStorage.hashMap(`RaidBoards_{if RunService:IsStudio() then "Studio" else "Dev"}_v{STORE_VERSION}`)
end

function BoardStorage.deps(storage: BoardCall.Storage): BoardCall.Deps
	return {
		storage = storage,
		now = Clock.utc,
		clock = Clock.time,
		delay = Clock.delay,
		random = function()
			return Clock.between(0, 1)
		end,
	}
end

return BoardStorage
