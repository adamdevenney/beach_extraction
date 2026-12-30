--!strict
-- Profile.luau: one player's data in memory, and the raid changes that touch more than their items.
-- Functions never yield, so a profile is always whole when it is saved.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Occupations = require(Shared:WaitForChild("Configs"):WaitForChild("Occupations"))
local Inventory = require(script.Parent.Inventory)

export type Profile = {
	currency: number,
	occupation: Types.OccupationId,
	raidsStarted: number,
	successfulExtracts: number,
	holdings: Inventory.Holdings,
}

local Profile = {}

function Profile.new(): Profile
	return {
		currency = 0,
		occupation = Occupations.DEFAULT,
		raidsStarted = 0,
		successfulExtracts = 0,
		holdings = Inventory.new(),
	}
end

-- Items and statistics change together or not at all. Returns nil if this raid is not active or already settled.
function Profile.settle(profile: Profile, raidId: string, outcome: Types.RaidOutcome): Types.SettlementResult?
	local result = Inventory.settle(profile.holdings, raidId, outcome)
	if result and outcome == "Extracted" then
		profile.successfulExtracts += 1
	end
	return result
end

-- A loaded profile with an active raid belonged to a server that stopped before settling it. The cause is
-- unknown, so it counts as a shutdown: equipment and the insured item come back, and other finds were never saved.
-- "DeployFailed" is for a raid the player is known never to have entered.
function Profile.recover(profile: Profile, outcome: ("DeployFailed" | "Shutdown")?)
	local raid = profile.holdings.raid
	if raid then
		Profile.settle(profile, raid.raidId, outcome or "Shutdown")
	end
end

return Profile
