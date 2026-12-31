--!strict
-- RoleInfo.luau: tells clients which role their server has, so they build only the screens it uses.
-- For presentation only. The server never reads it back, and a client that changes its own copy gains nothing.

local Types = require(script.Parent:WaitForChild("Types"))

local ATTRIBUTE = "ServerRole"

local RoleInfo = {}

function RoleInfo.publish(role: Types.ServerRole)
	script:SetAttribute(ATTRIBUTE, role)
end

-- Clients must require Remotes first: the server publishes the role before it creates them.
function RoleInfo.current(): Types.ServerRole
	local role = script:GetAttribute(ATTRIBUTE)
	return if role == "Lobby" or role == "Raid" then role else "Combined"
end

return RoleInfo
