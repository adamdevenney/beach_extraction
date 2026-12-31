--!strict
-- Bootstrap.luau: finds this server's role and starts only what that role needs.
-- Role modules are required here and nowhere else, so a lobby never loads raid services. Any doubt starts nothing.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local ServerHost = require(script.Parent.ServerHost)
local ServerRole = require(script.Parent.ServerRole)
local WorldCheck = require(script.Parent.WorldCheck)

local UNAVAILABLE = "This place isn't open. Nothing was changed. Join from the main experience."

local Bootstrap = {}

local started = false

local STARTERS: { [Types.ServerRole]: (ServerRole.Resolved) -> () } = {
	Combined = function()
		require(script.Parent.RaidCycle).startRepeating()
		require(script.Parent.RaidService).start()
	end,
	Lobby = function()
		require(script.Parent.LobbyService).start()
	end,
	-- Nothing can bring players here until Milestone 4.4.6 supplies a gateway, so this server turns everyone away.
	Raid = function(resolved)
		require(script.Parent.RaidServer).start(assert(resolved.destination), nil)
	end,
}

local function refuse(problem: string)
	warn(`[Bootstrap] nothing was started: {problem}`)
	ServerHost.refuse(UNAVAILABLE)
end

-- Returns the role that is running, or nil when this server must not run.
function Bootstrap.start(identity: ServerRole.Identity?): Types.ServerRole?
	assert(not started, "the server was already started")
	started = true
	local who = identity or ServerRole.identity()
	local resolved, problem = ServerRole.resolve(who)
	if not resolved then
		refuse(`{problem}, universe {who.universeId}, place {who.placeId}. See Places.luau`)
		return nil
	end
	local role = resolved.role
	local missing = WorldCheck.missing(role)
	if #missing > 0 then
		local message = `a {role} server needs {table.concat(missing, ", ")}`
		if role == "Raid" then
			refuse(message)
			return nil
		end
		warn(`[Bootstrap] {message}`)
	end
	-- Published before the remotes exist, so a client that has found them can always read it.
	ServerHost.publish(role)
	require(ReplicatedStorage.Shared.Remotes)
	local ok, err = xpcall(function(): string?
		STARTERS[role](resolved)
		return nil
	end, debug.traceback)
	if not ok then
		refuse(`the {role} role failed to start: {err}`)
		return nil
	end
	return role
end

return Bootstrap
