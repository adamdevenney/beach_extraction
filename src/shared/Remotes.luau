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
	SelectKit = resolve("SelectKit"), -- (requestId, kitId, riskOptIn)
	LootSuitcase = resolve("LootSuitcase"), -- (requestId, suitcaseId)
	TransferLoot = resolve("TransferLoot"), -- (requestId, itemUid?) nil = one-tap: most valuable item
	StartExtract = resolve("StartExtract"), -- (requestId)
	RequestRetry = resolve("RequestRetry"), -- (requestId) start the next raid

	-- Server -> client.
	RaidStateUpdated = resolve("RaidStateUpdated"), -- (PlayerRaidState, ActionResult?)
	PierMarkerUpdated = resolve("PierMarkerUpdated"), -- (PierMarker)
	ShowDeathRecap = resolve("ShowDeathRecap"), -- (DeathRecap)
	ExtractionComplete = resolve("ExtractionComplete"), -- (ExtractUnlockState, { LootItem })
}

return Remotes
