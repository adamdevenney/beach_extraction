--!strict
-- Kits.luau: starter kits and pouch size. Identical for every player, never tied to purchases.
-- Starter gear is always protected on death; it is not part of loot.

local Types = require(script.Parent.Parent.Types)

export type KitStats = {
	id: Types.KitId,
	displayName: string,
	blurb: string,
	maxHealth: number,
	walkSpeed: number,
	starterGear: { string },
}

local Kits = {}

Kits.POUCH_CAPACITY = 2
Kits.KIT_SELECT_SECONDS = 15
Kits.DEFAULT_KIT = "Lifeguard" :: Types.KitId
Kits.ORDER = { "Lifeguard", "Bellhop", "Groundskeeper" } :: { Types.KitId }

local BY_ID: { [Types.KitId]: KitStats } = {
	Lifeguard = {
		id = "Lifeguard",
		displayName = "Lifeguard",
		blurb = "Fastest on sand. Whistle and flare.",
		maxHealth = 100,
		walkSpeed = 18,
		starterGear = { "Whistle", "Flare" },
	},
	Bellhop = {
		id = "Bellhop",
		displayName = "Bellhop",
		blurb = "Tougher. Master key and luggage cart.",
		maxHealth = 120,
		walkSpeed = 16,
		starterGear = { "MasterKey", "LuggageCart" },
	},
	Groundskeeper = {
		id = "Groundskeeper",
		displayName = "Groundskeeper",
		blurb = "Balanced. Shears and radio.",
		maxHealth = 110,
		walkSpeed = 17,
		starterGear = { "Shears", "Radio" },
	},
}

function Kits.get(id: Types.KitId): KitStats
	return BY_ID[id]
end

-- Turns untrusted remote input into a KitId, or nil.
function Kits.parse(value: unknown): Types.KitId?
	if type(value) ~= "string" then
		return nil
	end
	for _, id in Kits.ORDER do
		if id == value then
			return id
		end
	end
	return nil
end

return Kits
