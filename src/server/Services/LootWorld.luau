--!strict
-- LootWorld.luau: finds the loot containers in the map and shows which are open. Holds no rules and no contents.
-- Opening changes the container itself, so every client sees it without extra messages.

local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local LootTable = require(Shared:WaitForChild("Configs"):WaitForChild("LootTable"))

-- Studio contract: a Model or Part tagged "LootContainer" with string attributes ContainerId (unique) and Location (a
-- LootTable pool), a ProximityPrompt inside, and optionally a part named Lid that disappears once opened.
-- The one tagged "CoralSuitcase", with SuitcaseId, belongs to each new player separately.
export type Container = {
	id: string,
	location: string,
	position: Vector3,
	instance: Instance?,
}

local CONTAINER_TAG = "LootContainer"
local STARTER_TAG = "CoralSuitcase"

local LootWorld = {}

local cached: { Container }? = nil

-- The map does not change during a session, so it is read once.
function LootWorld.containers(): { Container }
	if cached then
		return cached
	end
	local found: { Container } = {}
	local seen: { [string]: boolean } = {}
	for _, inst in CollectionService:GetTagged(CONTAINER_TAG) do
		local id, location = inst:GetAttribute("ContainerId"), inst:GetAttribute("Location")
		if not inst:IsA("PVInstance") or not inst:IsDescendantOf(workspace) then
			continue
		elseif type(id) ~= "string" or seen[id] or type(location) ~= "string" or not LootTable.POOLS[location] then
			warn(`[LootWorld] ignored {inst:GetFullName()}: missing or repeated ContainerId, or unknown Location`)
			continue
		end
		seen[id] = true
		table.insert(found, { id = id, location = location, position = inst:GetPivot().Position, instance = inst :: Instance })
	end
	table.sort(found, function(a: Container, b: Container)
		return a.id < b.id -- the same seed must always fill the same containers
	end)
	cached = found
	return found
end

function LootWorld.starter(): { id: string, position: Vector3, instance: Instance? }?
	for _, inst in CollectionService:GetTagged(STARTER_TAG) do
		local id = inst:GetAttribute("SuitcaseId")
		if type(id) == "string" and inst:IsA("PVInstance") and inst:IsDescendantOf(workspace) then
			return { id = id, position = inst:GetPivot().Position, instance = inst :: Instance }
		end
	end
	return nil
end

function LootWorld.setOpened(container: Container, opened: boolean)
	local instance = container.instance
	if not instance then
		return
	end
	local prompt = instance:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt then
		prompt.Enabled = not opened
	end
	local lid = instance:FindFirstChild("Lid")
	if lid and lid:IsA("BasePart") then
		lid.Transparency = if opened then 1 else 0
	end
end

return LootWorld
