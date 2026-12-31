--!strict
-- WorldCheck.luau: names the parts of the map that a role needs and this place does not have. Looks once and never waits.

local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Destination = require(Shared:WaitForChild("Configs"):WaitForChild("Destination"))
local WorldQuery = require(script.Parent.WorldQuery)

local WorldCheck = {}

function WorldCheck.missing(role: Types.ServerRole): { string }
	local missing = {}
	local function need(folder: string, name: string)
		if not WorldQuery.position(folder, name) then
			table.insert(missing, `Workspace.{folder}.{name}`)
		end
	end
	need("Landmarks", Destination.arrivalLandmark)
	if role == "Lobby" then
		return missing
	end
	need("Spawns", Destination.curatedSpawn)
	for _, extract in Destination.extracts do
		if extract.guaranteed then
			need("Extracts", extract.marker)
		end
	end
	if #CollectionService:GetTagged("LootContainer") == 0 then
		table.insert(missing, "anything tagged LootContainer")
	end
	return missing
end

return WorldCheck
