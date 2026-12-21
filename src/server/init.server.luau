--!strict
-- init.server.luau: server entry point. Creates the remotes, then starts the raid services.
-- Services own their remote handlers. Every reward decision is made on the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Requiring Remotes on the server creates every RemoteEvent before any client asks for one.
require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local RaidService = require(script.Services.RaidService)

RaidService.start()
