--!strict
-- ProfileStorage.luau: chooses where profiles are saved. The only module that touches DataStoreService.
-- Only the places in Places.luau are configured. Any other place gets errors, so it cannot write by accident.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Places = require(script.Parent.Places)
local ProfileSession = require(script.Parent.ProfileSession)

local DEV_STORE = "Profiles_Dev"
local STUDIO_STORE = "Profiles_Studio" -- keeps playtests away from live development servers

local ProfileStorage = {}

function ProfileStorage.dataStore(name: string, userIds: { number }): ProfileSession.Storage
	return {
		update = function(key, transform)
			DataStoreService:GetDataStore(name):UpdateAsync(key, function(record: any)
				local new = transform(record)
				if new == nil then
					return nil
				end
				return new, userIds
			end)
		end,
	}
end

-- Copies through JSON, as the real service does, so callers never share tables with the store.
function ProfileStorage.memory(): ProfileSession.Storage
	local records: { [string]: string } = {}
	return {
		update = function(key, transform)
			local current = records[key]
			local new = transform(if current then HttpService:JSONDecode(current) else nil)
			if new ~= nil then
				records[key] = HttpService:JSONEncode(new)
			end
		end,
	}
end

local localStorage = ProfileStorage.memory()

function ProfileStorage.forPlayer(player: Player): (ProfileSession.Storage, string)
	local key = `User_{player.UserId}`
	if Places.find(game.GameId, game.PlaceId) then
		if not RunService:IsStudio() then
			return ProfileStorage.dataStore(DEV_STORE, { player.UserId }), key
		end
		-- Set this attribute to playtest with a separate profile instead of clearing data.
		local testId = ServerStorage:GetAttribute("TestProfileId")
		if type(testId) == "string" and testId ~= "" then
			return ProfileStorage.dataStore(STUDIO_STORE, {}), `Test_{testId}_{player.UserId}`
		end
		return ProfileStorage.dataStore(STUDIO_STORE, { player.UserId }), key
	elseif game.GameId == 0 and RunService:IsStudio() then
		warn("[ProfileStorage] unpublished place: progress is kept in memory only")
		return localStorage, key
	end
	return {
		update = function()
			error("no profile store is configured for this place")
		end,
	}, key
end

return ProfileStorage
