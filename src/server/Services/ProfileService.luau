--!strict
-- ProfileService.luau: per-player progression: stash, raid and extract counts, settled raids, villa display, unlocks.
-- In memory only. Persistence and failed-save handling are not implemented yet, so profiles are lost on leave.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local LootTable = require(Shared:WaitForChild("Configs"):WaitForChild("LootTable"))

export type Profile = {
	raidsStarted: number,
	successfulExtracts: number,
	settledRaids: { [string]: boolean },
	stash: { Types.LootItem },
	villaDisplay: { [string]: boolean },
}

export type Hooks = {
	onVillaWatchDisplayed: ((Player) -> ())?,
	onCrewInviteOffered: ((Player) -> ())?,
	onYachtRepairsOffered: ((Player) -> ())?,
	onCosmeticsUnlocked: ((Player) -> ())?,
}

local CREW_INVITE_AFTER = 1
local YACHT_REPAIRS_AFTER = 1
local COSMETICS_AFTER = 2 -- CLAUDE.md: sell cosmetics only after two successful extracts

local ProfileService = {}
ProfileService.Hooks = {} :: Hooks -- villa, crew, yacht and shop systems plug in here

local profiles: { [Player]: Profile } = {}

local function callHook(hook: ((Player) -> ())?, player: Player)
	if hook then
		task.spawn(hook, player) -- a failing hook must not break settlement
	end
end

function ProfileService.get(player: Player): Profile
	local profile = profiles[player]
	if not profile then
		profile = { raidsStarted = 0, successfulExtracts = 0, settledRaids = {}, stash = {}, villaDisplay = {} }
		profiles[player] = profile
	end
	return profile
end

function ProfileService.release(player: Player)
	profiles[player] = nil
end

-- Returns the new raid's number (1 for the player's first raid).
function ProfileService.beginRaid(player: Player): number
	local profile = ProfileService.get(player)
	profile.raidsStarted += 1
	return profile.raidsStarted
end

-- CLAUDE.md: protect raid one, optional risk on raid two, unsecured contraband at stake from raid three.
function ProfileService.lossPolicyFor(raidNumber: number): Types.LossPolicy
	if raidNumber <= 1 then
		return "ProtectAll"
	elseif raidNumber == 2 then
		return "OptionalRisk"
	end
	return "LoseUnsecuredContraband"
end

-- The single gate that keeps a raid from paying out twice. True only the first time for a raidId.
function ProfileService.settle(player: Player, raidId: string): boolean
	local profile = ProfileService.get(player)
	if profile.settledRaids[raidId] then
		return false
	end
	profile.settledRaids[raidId] = true
	return true
end

function ProfileService.bank(player: Player, items: { Types.LootItem })
	local stash = ProfileService.get(player).stash
	table.move(items, 1, #items, #stash + 1, stash)
end

function ProfileService.unlockState(player: Player): Types.ExtractUnlockState
	local profile = ProfileService.get(player)
	return {
		successfulExtracts = profile.successfulExtracts,
		cosmeticsUnlocked = profile.successfulExtracts >= COSMETICS_AFTER,
		crewInviteOffered = profile.successfulExtracts >= CREW_INVITE_AFTER,
		yachtRepairsOffered = profile.successfulExtracts >= YACHT_REPAIRS_AFTER,
		villaWatchDisplayed = profile.villaDisplay[LootTable.SOUVENIR_ITEM] == true,
	}
end

-- Call after settle() and bank(). Counts the extract, displays the watch and fires each unlock hook once.
function ProfileService.recordExtract(player: Player): Types.ExtractUnlockState
	local profile = ProfileService.get(player)
	profile.successfulExtracts += 1
	local count = profile.successfulExtracts

	if not profile.villaDisplay[LootTable.SOUVENIR_ITEM] then
		for _, item in profile.stash do
			if item.itemId == LootTable.SOUVENIR_ITEM then
				profile.villaDisplay[LootTable.SOUVENIR_ITEM] = true
				callHook(ProfileService.Hooks.onVillaWatchDisplayed, player)
				break
			end
		end
	end
	if count == CREW_INVITE_AFTER then
		callHook(ProfileService.Hooks.onCrewInviteOffered, player)
	end
	if count == YACHT_REPAIRS_AFTER then
		callHook(ProfileService.Hooks.onYachtRepairsOffered, player)
	end
	if count == COSMETICS_AFTER then
		callHook(ProfileService.Hooks.onCosmeticsUnlocked, player)
	end
	return ProfileService.unlockState(player)
end

return ProfileService
