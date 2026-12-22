--!strict
-- init.client.luau: lobby, raid HUD and results input. Touch and keyboard; remotes only via Shared.Remotes.
-- Feedback stays local, but every outcome comes from the server through RaidStateUpdated.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local HttpService = game:GetService("HttpService")
local SoundService = game:GetService("SoundService")
local GuiService = game:GetService("GuiService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Controllers = script:WaitForChild("Controllers")
local HudView = require(Controllers:WaitForChild("HudView"))
local CameraView = require(Controllers:WaitForChild("CameraView"))

local player = Players.LocalPlayer
local BOAT = HudView.BOAT
local RETRY_AFTER = 2.5
local key = HudView.key

local hud = HudView.build(player:WaitForChild("PlayerGui"))
local toast, lobby, deployButton = hud.toast, hud.lobby, hud.deployButton
local storeButton, extractButton = hud.storeButton, hud.extractButton
local resultPanel, resultTitle, resultBody, returnButton = hud.resultPanel, hud.resultTitle, hud.resultBody, hud.returnButton

local state: Types.PlayerRaidState? = nil
local cameraInRaid: boolean? = nil
local pending: { [string]: boolean } = {}
local inFlight: { [string]: string } = {} -- action -> requestId
local toastToken = 0

local function showToast(message: string)
	toastToken += 1
	local token = toastToken
	toast.Text = message
	task.delay(2.5, function()
		if toastToken == token then
			toast.Text = ""
		end
	end)
end

local function cue(name: string)
	-- Sounds live in SoundService.RaidCues once audio is approved; no placeholder asset ids.
	local folder = SoundService:FindFirstChild("RaidCues")
	local sound = if folder then folder:FindFirstChild(name) else nil
	if sound and sound:IsA("Sound") then
		SoundService:PlayLocalSound(sound :: Sound)
	end
end

-- Fires once, resends once with the same requestId; the server replays instead of re-running.
local function send(remote: RemoteEvent, action: string, ...: any)
	if inFlight[action] then
		return -- swallow double taps
	end
	local requestId = HttpService:GenerateGUID(false)
	inFlight[action] = requestId
	local args = table.pack(...)
	pending[requestId] = true
	remote:FireServer(requestId, table.unpack(args, 1, args.n))
	task.delay(RETRY_AFTER, function()
		if pending[requestId] then
			remote:FireServer(requestId, table.unpack(args, 1, args.n))
		end
	end)
	task.delay(RETRY_AFTER * 2, function()
		pending[requestId] = nil
		if inFlight[action] == requestId then
			inFlight[action] = nil -- give up if the server never answered
		end
	end)
end

local function render()
	local s = state
	local phase = if s then s.phase else nil
	local inRaid = phase == "Looting" or phase == "Boarding"
	lobby.Visible = phase == "Yacht" or phase == "Deploying"
	deployButton.Text = if phase == "Deploying" then "DEPLOYING…" else `{key("Enter")}DEPLOY`
	resultPanel.Visible = phase == "Results"
	GuiService.TouchControlsEnabled = inRaid
	storeButton.Visible = inRaid
	extractButton.Visible = s ~= nil and s.pierRevealed and phase == "Looting"
	extractButton.Text = `{BOAT} {key("G")}Board`
	if s then
		storeButton.Text = `{key("F")}Pouch {#s.pouch.slots}/{s.pouch.capacity}`
	end
end

local function updateCamera()
	local phase = if state then state.phase else nil
	local inRaid = phase == "Looting" or phase == "Boarding"
	if inRaid == cameraInRaid then
		return
	end
	cameraInRaid = inRaid
	if inRaid then
		CameraView.follow(player.Character or player.CharacterAdded:Wait())
	else
		CameraView.showYacht()
	end
end

local function deploy()
	if state and state.phase == "Yacht" then
		send(Remotes.Deploy, "Deploy")
	end
end

local function store()
	if storeButton.Visible then
		send(Remotes.TransferLoot, "TransferLoot", nil)
	end
end

local function extract()
	send(Remotes.StartExtract, "StartExtract")
end

local function returnToYacht()
	if state and state.phase == "Results" then
		send(Remotes.ReturnToYacht, "ReturnToYacht")
	end
end

local function itemNames(items: { Types.LootItem }): string
	local names = {}
	for _, item in items do
		table.insert(names, item.displayName)
	end
	return if #names > 0 then table.concat(names, ", ") else "nothing"
end

local REASONS: { [string]: string } = {
	PouchFull = "Pouch full",
	NothingToStore = "Nothing to store",
	TooFar = "Get closer",
	TakenByOther = "Someone got there first",
	AlreadyLooted = "Already opened",
	NotReady = "Exit not open yet",
	RaidInProgress = "Raid in progress",
	DeployFailed = "Couldn't deploy. Try again",
}

Remotes.RaidStateUpdated.OnClientEvent:Connect(function(newState: Types.PlayerRaidState, result: Types.ActionResult?)
	state = newState
	if result then
		pending[result.requestId] = nil
		if inFlight[result.action] == result.requestId then
			inFlight[result.action] = nil
		end
		if result.ok and result.action == "TransferLoot" and result.reason == nil then
			cue("PouchSnap") -- snap only on confirmed storage
			showToast("Secured in pouch")
		elseif result.ok and result.action == "LootSuitcase" then
			local newest = newState.carried[#newState.carried]
			showToast(if newest then `Found: {newest.displayName}` else "Opened")
		elseif result.ok and result.action == "StartExtract" then
			showToast(`{BOAT} Boarding… hold position`)
		elseif not result.ok then
			showToast(REASONS[result.reason or ""] or "Can't do that yet")
		end
	end
	render()
	updateCamera()
end)

local marker: Part? = nil
Remotes.PierMarkerUpdated.OnClientEvent:Connect(function(data: Types.PierMarker)
	if marker then
		marker:Destroy()
		marker = nil
	end
	local position = data.position
	if not data.visible or not position then
		return
	end
	marker = HudView.pierMarker(position)
	showToast(`{BOAT} Pier 3 is open. Pool deck or service corridor?`)
end)

local POLICY_TEXT: { [Types.LossPolicy]: string } = {
	ProtectAll = "First raid: everything you found is protected.",
	OptionalRisk = "Second raid: everything you found is protected.",
	LoseUnsecuredContraband = "Contraband outside the pouch is lost.",
}

Remotes.ShowDeathRecap.OnClientEvent:Connect(function(recap: Types.DeathRecap)
	resultTitle.Text = "Lost at the resort"
	resultBody.Text = `{recap.cause} after {recap.survivedSeconds}s\n{POLICY_TEXT[recap.lossPolicy]}\n`
		.. `Kept: {itemNames(recap.keptItems)}\nLost: {itemNames(recap.lostItems)}`
end)

Remotes.ExtractionComplete.OnClientEvent:Connect(function(unlock: Types.ExtractUnlockState, secured: { Types.LootItem })
	resultTitle.Text = `{BOAT} Extracted`
	local lines = { `Extraction #{unlock.successfulExtracts}`, `Secured: {itemNames(secured)}` }
	if unlock.villaWatchDisplayed then
		table.insert(lines, "The gold watch is on display in your villa.")
	end
	if unlock.crewInviteOffered then
		table.insert(lines, "Crew invites and weekly yacht repairs are open.")
	end
	if unlock.cosmeticsUnlocked then
		table.insert(lines, "Resort boutique unlocked.")
	end
	resultBody.Text = table.concat(lines, "\n")
end)

-- Every action has a thumb-sized button and a key.
deployButton.Activated:Connect(deploy)
storeButton.Activated:Connect(store)
extractButton.Activated:Connect(extract)
returnButton.Activated:Connect(returnToYacht)

local KEYS: { [Enum.KeyCode]: () -> () } = {
	[Enum.KeyCode.F] = store,
	[Enum.KeyCode.G] = function() if extractButton.Visible then extract() end end,
	[Enum.KeyCode.Return] = function()
		deploy()
		returnToYacht()
	end,
}
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	local action = if processed then nil else KEYS[input.KeyCode]
	if action then
		action()
	end
end)

-- Suitcases use ProximityPrompts, which already handle touch taps and the E key.
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
	local node: Instance? = prompt.Parent
	while node and node ~= workspace and node:GetAttribute("SuitcaseId") == nil do
		node = node.Parent
	end
	local suitcaseId = if node then node:GetAttribute("SuitcaseId") else nil
	if type(suitcaseId) == "string" then
		cue("ClaspClick") -- on hand contact, before the server answers
		send(Remotes.LootSuitcase, "LootSuitcase", suitcaseId)
	end
end)

render()
