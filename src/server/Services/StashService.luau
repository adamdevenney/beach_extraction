--!strict
-- StashService.luau: a read-only view of a player's own stash, as last confirmed by the store.
-- Sent only when that player asks, on the yacht. Unconfirmed raid results and loaned equipment never appear.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local ProfileService = require(script.Parent.ProfileService)
local RaidStates = require(script.Parent.RaidStates)

local StashService = {}

function StashService.view(player: Player): Types.StashView?
	local saved = ProfileService.confirmed(player)
	if not saved then
		return nil
	end
	local byItem: { [string]: Types.StashStack } = {}
	local view: Types.StashView = { stacks = {}, total = 0 }
	for _, item in saved.stash do
		local stack = byItem[item.itemId]
		if not stack then
			stack = { itemId = item.itemId, count = 0, packed = 0 }
			byItem[item.itemId] = stack
			table.insert(view.stacks, stack)
		end
		stack.count += 1
		stack.packed += if table.find(saved.loadout, item.uid) then 1 else 0
		view.total += 1
	end
	return view
end

function StashService.open(player: Player): (boolean, string?)
	local state = RaidStates.byPlayer[player]
	if not state or state.phase ~= "Yacht" then
		return false, "NotOnYacht"
	end
	local view = StashService.view(player)
	if not view then
		return false, "ProfileNotReady"
	end
	RaidStates.send(Remotes.StashUpdated, player, view)
	return true, nil
end

return StashService
