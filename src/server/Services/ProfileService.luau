--!strict
-- ProfileService.luau: each player's raid counts and item holdings.
-- In memory only. Persistence is not implemented yet, so profiles are lost on leave.

local Inventory = require(script.Parent.Inventory)

export type Profile = {
	raidsStarted: number,
	successfulExtracts: number,
	holdings: Inventory.Holdings,
}

local ProfileService = {}

local profiles: { [Player]: Profile } = {}

function ProfileService.get(player: Player): Profile
	local profile = profiles[player]
	if not profile then
		profile = { raidsStarted = 0, successfulExtracts = 0, holdings = Inventory.new() }
		profiles[player] = profile
	end
	return profile
end

function ProfileService.release(player: Player)
	profiles[player] = nil
end

return ProfileService
