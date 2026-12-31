--!strict
-- Places.luau: which universes and places this code may run in, and the role of each. Data only, read by ServerRole.
-- Anything not listed here starts nothing. What a destination contains belongs in Shared/Configs/Destinations.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))

-- `destination` is the id of the raid destination in this place. A lobby has none.
export type Place = { role: Types.ServerRole, destination: string? }
export type Universes = { [number]: { [number]: Place } }

local Places = {}

-- The development universe. The future yacht and resort places are added here once they exist.
Places.UNIVERSES = {
	[10792456490] = {
		[89320956149269] = { role = "Combined", destination = "SunBleachedResort" },
	},
} :: Universes

-- A file opened in Studio that belongs to no universe. Its profiles stay in memory.
Places.LOCAL = { role = "Combined", destination = "SunBleachedResort" } :: Place

function Places.find(universeId: number, placeId: number): Place?
	local places = Places.UNIVERSES[universeId]
	return if places then places[placeId] else nil
end

return Places
