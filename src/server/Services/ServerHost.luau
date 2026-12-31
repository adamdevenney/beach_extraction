--!strict
-- ServerHost.luau: the only place that connects to joining, leaving, shutdown and client requests. Each role uses it once.
-- Connecting anything twice is an error, because it would claim profiles or run requests twice.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local RoleInfo = require(Shared:WaitForChild("RoleInfo"))
local Types = require(Shared:WaitForChild("Types"))
local RequestGuard = require(script.Parent.RequestGuard)

export type Handlers = {
	join: (Player) -> (), -- may be called twice for a player who joins during startup
	leave: (Player) -> (),
	close: (Enum.CloseReason) -> (),
}

type Push = (Player, Types.ActionResult?) -> ()

local ServerHost = {}

local served = false
local handled: { [RemoteEvent]: boolean } = {}

local function onJoin(join: (Player) -> ())
	Players.CharacterAutoLoads = false
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		task.spawn(join, player)
	end
end

function ServerHost.serve(handlers: Handlers)
	assert(not served, "this server already has a role")
	served = true
	Players.PlayerRemoving:Connect(function(player: Player)
		handlers.leave(player)
	end)
	game:BindToClose(handlers.close)
	onJoin(handlers.join)
end

function ServerHost.handle(remote: RemoteEvent, action: string, push: Push, handler: (Player, unknown, unknown) -> (boolean, string?))
	assert(not handled[remote], `{action} already has a handler`)
	handled[remote] = true
	remote.OnServerEvent:Connect(function(player: Player, requestId: unknown, first: unknown, second: unknown)
		RequestGuard.run(player, requestId, action, push, function()
			return handler(player, first, second)
		end)
	end)
end

function ServerHost.dismiss(player: Player, message: string)
	player:Kick(message)
end

-- For a server that must not run. Works even if a role had already started.
function ServerHost.refuse(message: string)
	onJoin(function(player)
		ServerHost.dismiss(player, message)
	end)
end

function ServerHost.publish(role: Types.ServerRole)
	RoleInfo.publish(role)
end

return ServerHost
