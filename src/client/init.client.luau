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
local Items = require(Shared:WaitForChild("Configs"):WaitForChild("Items"))
local RaidConfig = require(Shared:WaitForChild("Configs"):WaitForChild("RaidConfig"))

local Controllers = script:WaitForChild("Controllers")
local HudView = require(Controllers:WaitForChild("HudView"))
local CameraView = require(Controllers:WaitForChild("CameraView"))
local BagView = require(Controllers:WaitForChild("BagView"))
local Messages = require(Controllers:WaitForChild("Messages"))
local RaidClock = require(Controllers:WaitForChild("RaidClock"))

local player = Players.LocalPlayer
local BOAT = HudView.BOAT
local RETRY_AFTER = 2.5
local key = HudView.key

local hud = HudView.build(player:WaitForChild("PlayerGui"))
local toast, lobby, deployButton = hud.toast, hud.lobby, hud.deployButton
local insureButton, bagButton, extractButton = hud.insureButton, hud.bagButton, hud.extractButton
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

local function insure(uid: string?)
	send(Remotes.InsureItem, "InsureItem", uid)
end

local bag = BagView.build(hud, insure)
local showClock = RaidClock.build(hud.gui)

local PROFILE_LABELS: { [Types.ProfileStatus]: string } = {
	Loading = "LOADING YOUR STASH…",
	Waiting = "CLOSING LAST SESSION…",
	Failed = "RETRY LOADING",
	Invalid = "STASH UNAVAILABLE",
}

local function render()
	local s = state
	local phase = if s then s.phase else nil
	local inRaid = phase == "Looting" or phase == "Boarding"
	lobby.Visible = phase == "Yacht" or phase == "Deploying"
	toast.Position = if lobby.Visible then UDim2.new(0.25, 0, 0.14, 24) else UDim2.new(0.25, 0, 0, 56)
	local profileLabel = if s then PROFILE_LABELS[s.profile] else PROFILE_LABELS.Loading
	local block = if s then s.deployBlock else nil
	local idleLabel = if block then "RAID IN PROGRESS" else `{key("Enter")}DEPLOY`
	deployButton.Text = if phase == "Deploying" then "DEPLOYING…" else profileLabel or idleLabel
	local lastRaid = if s then s.lastRaid else nil
	local saveText = if s and s.profile == "Invalid"
		then "Your saved items couldn't be read. Nothing was changed."
		elseif not lastRaid then ""
		elseif lastRaid.saved then "Last raid saved"
		else "Last raid not saved yet. Still trying…"
	local blockText = if block then Messages.DEPLOY_BLOCKS[block] or "" else ""
	hud.saveStatus.Text = if saveText ~= "" and blockText ~= "" then `{saveText}\n{blockText}` else saveText .. blockText
	hud.saveStatus.BackgroundTransparency = if hud.saveStatus.Text == "" then 1 else 0.1
	resultPanel.Visible = phase == "Results" or phase == "Settling"
	returnButton.Visible = phase == "Results"
	if phase == "Settling" then
		resultTitle.Text, resultBody.Text = "Raid over", "Saving your items…"
	end
	GuiService.TouchControlsEnabled = inRaid
	showClock(if inRaid and s and s.cycle then s.cycle.endsAt else nil)
	local inventory = if inRaid and s then s.inventory else nil
	bagButton.Visible = inventory ~= nil
	insureButton.Visible = false
	if inventory then
		bag.render(inventory)
		bagButton.Text = `{key("B")}Bag {BagView.used(inventory)}/{inventory.bagSlots}`
		insureButton.Visible = inventory.insuredUid == nil and inventory.pendingInsuredUid == nil and #bag.eligible > 0
		insureButton.Text = `{key("F")}Insure find`
	else
		bag.panel.Visible = false
	end
	extractButton.Visible = s ~= nil and s.pierRevealed and phase == "Looting"
	extractButton.Text = `{BOAT} {key("G")}Board`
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
	if state and state.phase == "Yacht" and (state.profile == "Ready" or state.profile == "Failed") then
		send(Remotes.Deploy, "Deploy")
	end
end

local function insureBest()
	if insureButton.Visible then
		insure(nil)
	end
end

local function toggleBag()
	bag.panel.Visible = bagButton.Visible and not bag.panel.Visible
end

local function extract()
	send(Remotes.StartExtract, "StartExtract")
end

local function returnToYacht()
	if state and state.phase == "Results" then
		send(Remotes.ReturnToYacht, "ReturnToYacht")
	end
end

local function itemNames(items: { Types.ItemInstance }): string
	local names = {}
	for _, item in items do
		table.insert(names, Items.get(item.itemId).displayName)
	end
	return if #names > 0 then table.concat(names, ", ") else "nothing"
end

Remotes.RaidStateUpdated.OnClientEvent:Connect(function(newState: Types.PlayerRaidState, result: Types.ActionResult?)
	state = newState
	if result then
		pending[result.requestId] = nil
		if inFlight[result.action] == result.requestId then
			inFlight[result.action] = nil
		end
		if result.ok and result.action == "InsureItem" and result.reason == nil then
			cue("PouchSnap") -- only once the server confirms
			showToast("Item insured")
		elseif result.ok and result.action == "LootSuitcase" then
			local items = if newState.inventory then newState.inventory.items else {}
			local newest = items[#items]
			showToast(if newest then `Found: {Items.get(newest.itemId).displayName}` else "Opened")
		elseif result.ok and result.action == "StartExtract" then
			showToast(`{BOAT} Boarding… hold position`)
		elseif not result.ok then
			showToast(Messages.REASONS[result.reason or ""] or "Can't do that yet")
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

Remotes.RaidEvent.OnClientEvent:Connect(function(eventId: string)
	for _, event in RaidConfig.EVENTS do
		if event.id == eventId then
			showToast(event.message)
		end
	end
end)

Remotes.RaidResults.OnClientEvent:Connect(function(summary: Types.RaidSummary)
	local extracted = summary.outcome == "Extracted"
	if not summary.saved then
		resultTitle.Text = "Not saved yet"
		resultBody.Text = "Your raid is over, but its result isn't confirmed. Still trying to save it."
		return
	end
	resultTitle.Text = if extracted then `{BOAT} Extracted`
		elseif summary.outcome == "MissedExtraction" then "Missed the last boat"
		else "Lost at the resort"
	resultBody.Text = table.concat({
		`{summary.cause or "Boarded"} after {summary.survivedSeconds}s`,
		`Banked: {itemNames(summary.items.banked)}`,
		`{if extracted then "Equipment kept" else "Kept by insurance"}: {itemNames(summary.items.kept)}`,
		`Lost: {itemNames(summary.items.lost)}`,
	}, "\n")
end)

-- Every action has a thumb-sized button and a key.
deployButton.Activated:Connect(deploy)
insureButton.Activated:Connect(insureBest)
bagButton.Activated:Connect(toggleBag)
bag.closeButton.Activated:Connect(toggleBag)
extractButton.Activated:Connect(extract)
returnButton.Activated:Connect(returnToYacht)

local KEYS: { [Enum.KeyCode]: () -> () } = {
	[Enum.KeyCode.F] = insureBest,
	[Enum.KeyCode.B] = toggleBag,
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
	elseif not processed and bag.panel.Visible then
		local uid = bag.eligible[input.KeyCode.Value - Enum.KeyCode.Zero.Value]
		if uid then
			insure(uid)
		end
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
