--!strict
-- Destination.luau: the raid destination this place runs. Services read map names and loot pools only from here.
-- A second destination is another module in Destinations and a different choice below.

export type Destination = {
	id: string,
	extracts: { string }, -- children of workspace.Extracts. Boarding uses the first
	arrivalLandmark: string, -- child of workspace.Landmarks. The lobby focuses on it and first raids face it
	curatedSpawn: string, -- child of workspace.Spawns used for first raids
	lootPools: { [string]: { items: { string }, weights: { [string]: number }? } },
}

return require(script.Parent.Destinations.Resort) :: Destination
