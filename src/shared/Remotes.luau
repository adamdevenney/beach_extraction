--!strict
-- Remotes.luau: the only place RemoteEvents are created or looked up.
-- The server creates them under this module; clients wait for them. Payloads are validated on the server.

local RunService = game:GetService("RunService")

local container: Instance = script

local function resolve(name: string): RemoteEvent
	if RunService:IsServer() then
		local existing = container:FindFirstChild(name)
		if existing and existing:IsA("RemoteEvent") then
			return existing :: RemoteEvent
		end
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = container
		return remote
	end
	return container:WaitForChild(name) :: RemoteEvent
end

local Remotes = {
	-- Client -> server. First argument is always a requestId string, reused on retry.
	Deploy = resolve("Deploy"), -- (requestId)
	OpenContainer = resolve("OpenContainer"), -- (requestId, containerId, raidId) raidId rejects requests from an earlier raid
	InsureItem = resolve("InsureItem"), -- (requestId, itemUid?) nil = one-tap: most valuable eligible item
	StartExtract = resolve("StartExtract"), -- (requestId, extractId, raidId)
	CallExtract = resolve("CallExtract"), -- (requestId, extractId, raidId) use the radio
	ReturnToYacht = resolve("ReturnToYacht"), -- (requestId) leave the results screen
	OpenStash = resolve("OpenStash"), -- (requestId) on the yacht only

	-- Server -> client.
	RaidStateUpdated = resolve("RaidStateUpdated"), -- (PlayerRaidState, ActionResult?)
	RaidResults = resolve("RaidResults"), -- (RaidSummary)
	StashUpdated = resolve("StashUpdated"), -- (StashView) the player's own confirmed stash
	RaidEvent = resolve("RaidEvent"), -- (eventId from RaidConfig.EVENTS)
}

return Remotes
