--!strict
-- StudioOverrides.luau: playtest shortcuts read from ServerStorage attributes. Always empty outside Studio.

local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

export type Role = { role: unknown, destination: string? }

local StudioOverrides = {}

-- TestServerRole: Combined, Lobby or Raid, in place of this place's own role. TestDestination: for a Raid server.
function StudioOverrides.role(): Role?
	local role = if RunService:IsStudio() then ServerStorage:GetAttribute("TestServerRole") else nil
	if role == nil then
		return nil
	end
	local destination = ServerStorage:GetAttribute("TestDestination")
	return { role = role, destination = if type(destination) == "string" then destination else nil }
end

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
