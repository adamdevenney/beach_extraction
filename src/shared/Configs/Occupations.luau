--!strict
-- Occupations.luau: who the player is: health, speed and the signature tools future abilities will use.
-- Independent of carried equipment. Identical for every player, never tied to purchases.

local Types = require(script.Parent.Parent.Types)

export type Occupation = {
	id: Types.OccupationId,
	displayName: string,
	blurb: string,
	maxHealth: number,
	walkSpeed: number,
	signatureTools: { string },
}

local Occupations = {}

Occupations.DEFAULT = "Lifeguard" :: Types.OccupationId
Occupations.ORDER = { "Lifeguard", "Bellhop", "Groundskeeper" } :: { Types.OccupationId }

local BY_ID: { [Types.OccupationId]: Occupation } = {
	Lifeguard = {
		id = "Lifeguard",
		displayName = "Lifeguard",
		blurb = "Fastest on sand. Whistle and flare.",
		maxHealth = 100,
		walkSpeed = 18,
		signatureTools = { "Whistle", "Flare" },
	},
	Bellhop = {
		id = "Bellhop",
		displayName = "Bellhop",
		blurb = "Tougher. Master key and luggage cart.",
		maxHealth = 120,
		walkSpeed = 16,
		signatureTools = { "MasterKey", "LuggageCart" },
	},
	Groundskeeper = {
		id = "Groundskeeper",
		displayName = "Groundskeeper",
		blurb = "Balanced. Shears and radio.",
		maxHealth = 110,
		walkSpeed = 17,
		signatureTools = { "Shears", "Radio" },
	},
}

function Occupations.get(id: Types.OccupationId): Occupation
	return BY_ID[id]
end

-- Turns untrusted remote input into an OccupationId, or nil.
function Occupations.parse(value: unknown): Types.OccupationId?
	if type(value) ~= "string" then
		return nil
	end
	for _, id in Occupations.ORDER do
		if id == value then
			return id
		end
	end
	return nil
end

return Occupations
