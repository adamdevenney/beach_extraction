--!strict
-- init.client.luau: raid HUD and input. Touch and keyboard from the first build; remotes only via Shared.Remotes.
-- Feedback stays local, but every outcome comes from the server through RaidStateUpdated.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local HttpService = game:GetService("HttpService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kits = require(Shared:WaitForChild("Configs"):WaitForChild("Kits"))

local HudView = require(script:WaitForChild("Controllers"):WaitForChild("HudView"))

local player = Players.LocalPlayer
local BOAT = HudView.BOAT
local RETRY_AFTER = 2.5
local key = HudView.key

local hud = HudView.build(player:WaitForChild("PlayerGui"))
local toast, kitPanel, kitTitle, kitButtons = hud.toast, hud.kitPanel, hud.kitTitle, hud.kitButtons
local riskButton, storeButton, extractButton = hud.riskButton, hud.storeButton, hud.extractButton
local resultPanel, resultBody, retryButton = hud.resultPanel, hud.resultBody, hud.retryButton

-- State and requests ----------------------------------------------------------
local state: Types.PlayerRaidState? = nil
local riskChoice = false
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
	local inRaid = s ~= nil and (s.phase == "Looting" or s.phase == "Boarding")
	kitPanel.Visible = s ~= nil and s.phase == "KitSelect"
	riskButton.Visible = s ~= nil and s.lossPolicy == "OptionalRisk"
	riskButton.Text = `{key("R")}Risk contraband for a bigger haul: {if riskChoice then "ON" else "OFF"}`
	storeButton.Visible = inRaid
	extractButton.Visible = s ~= nil and s.pierRevealed and s.phase == "Looting"
	extractButton.Text = `{BOAT} {key("G")}Board`
	if s then
		storeButton.Text = `{key("F")}Pouch {#s.pouch.slots}/{s.pouch.capacity}`
		if s.phase == "KitSelect" or inRaid then
			resultPanel.Visible = false
		end
	end
end

local function chooseKit(index: number)
	local kitId = Kits.ORDER[index]
	if kitId and state and state.phase == "KitSelect" then
		send(Remotes.SelectKit, "SelectKit", kitId, riskChoice)
	end
end

local function store()
	send(Remotes.TransferLoot, "TransferLoot", nil)
end

local function extract()
	send(Remotes.StartExtract, "StartExtract")
end

local function retry()
	if resultPanel.Visible then
		send(Remotes.RequestRetry, "RequestRetry")
	end
end

local function toggleRisk()
	riskChoice = not riskChoice
	render()
end

local function itemNames(items: { Types.LootItem }): string
	local names = {}
	for _, item in items do
		table.insert(names, item.displayName)
	end
	return if #names > 0 then table.concat(names, ", ") else "nothing"
end

-- Server events ---------------------------------------------------------------
local REASONS: { [string]: string } = {
	PouchFull = "Pouch full",
	NothingToStore = "Nothing to store",
	TooFar = "Get closer",
	TakenByOther = "Someone got there first",
	AlreadyLooted = "Already opened",
	NotReady = "Exit not open yet",
	RaidInProgress = "Raid in progress",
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
	OptionalRisk = "Second raid: you only lose contraband if you chose to risk it.",
	LoseUnsecuredContraband = "Contraband outside the pouch is lost.",
}

Remotes.ShowDeathRecap.OnClientEvent:Connect(function(recap: Types.DeathRecap)
	resultBody.Text = `{recap.cause} after {recap.survivedSeconds}s\n{POLICY_TEXT[recap.lossPolicy]}\n`
		.. `Kept: {itemNames(recap.keptItems)}\nLost: {itemNames(recap.lostItems)}`
	resultPanel.Visible = true
end)

Remotes.ExtractionComplete.OnClientEvent:Connect(function(unlock: Types.ExtractUnlockState, secured: { Types.LootItem })
	local lines = { `{BOAT} Extracted (#{unlock.successfulExtracts})`, `Secured: {itemNames(secured)}` }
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
	resultPanel.Visible = true
end)

-- Input: every action has a thumb-sized button and a key ----------------------
for i, b in kitButtons do
	b.Activated:Connect(function()
		chooseKit(i)
	end)
end
riskButton.Activated:Connect(toggleRisk)
storeButton.Activated:Connect(store)
extractButton.Activated:Connect(extract)
retryButton.Activated:Connect(retry)

local KEYS: { [Enum.KeyCode]: () -> () } = {
	[Enum.KeyCode.One] = function() chooseKit(1) end,
	[Enum.KeyCode.Two] = function() chooseKit(2) end,
	[Enum.KeyCode.Three] = function() chooseKit(3) end,
	[Enum.KeyCode.R] = function() if riskButton.Visible and kitPanel.Visible then toggleRisk() end end,
	[Enum.KeyCode.F] = store,
	[Enum.KeyCode.G] = function() if extractButton.Visible then extract() end end,
	[Enum.KeyCode.Return] = retry,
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

-- Kit countdown: shared server clock, so it matches the server's 15s auto-pick.
task.spawn(function()
	while true do
		local s = state
		if s and s.phase == "KitSelect" then
			local left = math.max(0, math.ceil(s.kitSelectEndsAt - workspace:GetServerTimeNow()))
			kitTitle.Text = `Choose your kit ({left}s)`
		end
		task.wait(0.25)
	end
end)

render()
