--!strict
-- Destination.luau: the raid destination this place runs. Services read map names, extractions and loot pools only here.
-- A second destination is another module in Destinations and a different choice below.

-- Always: open for the whole raid. Scheduled: announced, then open for a while. Activated: arrives once a player asks.
export type ExtractKind = "Always" | "Scheduled" | "Activated"

-- Times are in seconds and distances in studs. The boarding zone is an upright cylinder around the marker.
export type Extract = {
	id: string,
	displayName: string,
	vehicle: string,
	marker: string, -- child of workspace.Extracts. An Activated one holds a part named Radio
	kind: ExtractKind,
	guaranteed: boolean?, -- in every raid. The others are drawn at random
	boardingSeconds: number,
	radius: number,
	height: number, -- how far above or below the marker still counts
	opensAfter: { min: number, max: number }?, -- Scheduled: from the start of the raid
	announceSeconds: number?, -- Scheduled: warning before it opens
	openSeconds: number?, -- Scheduled
	arrivalSeconds: number?, -- Activated: from the request
}

export type Destination = {
	id: string,
	extracts: { Extract },
	alternativesPerRaid: number, -- how many of the extractions that are not guaranteed each raid gets
	firstRaidHint: string, -- shown when a first raid's extractions are revealed
	arrivalLandmark: string, -- child of workspace.Landmarks. The lobby focuses on it and first raids face it
	curatedSpawn: string, -- child of workspace.Spawns used for first raids
	lootPools: { [string]: { items: { string }, weights: { [string]: number }? } },
}

return require(script.Parent.Destinations.Resort) :: Destination
