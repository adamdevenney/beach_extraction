--!strict
-- StudioOverrides.luau: playtest shortcuts read from ServerStorage attributes. Always empty outside Studio.

local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local StudioOverrides = {}

-- TestExtracts: comma-separated ids to draw from. TestOpensAfter: seconds until a scheduled extraction opens.
function StudioOverrides.extraction(): { alternatives: { string }?, opensAfter: number? }?
	if not RunService:IsStudio() then
		return nil
	end
	local ids, opensAfter = ServerStorage:GetAttribute("TestExtracts"), ServerStorage:GetAttribute("TestOpensAfter")
	return {
		alternatives = if type(ids) == "string" then string.split(ids, ",") else nil,
		opensAfter = if type(opensAfter) == "number" then opensAfter else nil,
	}
end

return StudioOverrides
