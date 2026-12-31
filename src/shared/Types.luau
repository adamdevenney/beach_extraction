--!strict
-- Types.luau: shared type definitions for the raid lifecycle, items and results.
-- Types only, no runtime logic. Required by both server and client.

-- What one server does. Combined: yacht and island together. Lobby: the yacht. Raid: one raid on one destination.
export type ServerRole = "Combined" | "Lobby" | "Raid"

export type OccupationId = "Lifeguard" | "Bellhop" | "Groundskeeper"

export type ItemCategory = "Souvenir" | "Valuable" | "Contraband" | "Supply" | "Equipment"

-- Personal items belong to the player for good. Loaner items vanish at raid end. Scavenged items become Personal when kept.
export type ItemOwnership = "Personal" | "Loaner" | "Scavenged"

export type ItemInstance = {
	uid: string,
	itemId: string,
	ownership: ItemOwnership,
}

export type RaidInventory = {
	items: { ItemInstance },
	bagSlots: number, -- limits scavenged items only; equipment is worn
	insuredUid: string?, -- confirmed by a save
	pendingInsuredUid: string?, -- chosen, still being saved
}

-- Settling: the raid is over and its outcome is being saved.
export type RaidPhase = "Yacht" | "Deploying" | "Looting" | "Boarding" | "Settling" | "Results"

-- Waiting: an earlier session still holds the profile.
-- Invalid: the saved data was refused, so retrying cannot help.
export type ProfileStatus = "Loading" | "Waiting" | "Ready" | "Failed" | "Invalid"

-- Closed: the raid is running but nobody else may deploy into it.
export type CyclePhase = "Waiting" | "Open" | "Closed" | "Expired"

-- The raid shared by the whole server. Times are workspace:GetServerTimeNow() on both sides.
export type CycleSnapshot = {
	id: string,
	phase: CyclePhase,
	startedAt: number?,
	admissionClosesAt: number?,
	endsAt: number?,
	participants: number,
}

-- Later: scheduled but not announced. NeedsRadio: waiting for a player to call it. Closed: it has left.
export type ExtractStatus = "Later" | "NeedsRadio" | "Incoming" | "Open" | "Closed"

-- One of this raid's extractions. Names and rules come from the same id in Configs/Destination.
export type ExtractView = {
	id: string,
	status: ExtractStatus,
	position: Vector3, -- sent because the marker may not be streamed in
	radio: Vector3?, -- where to call it from, while NeedsRadio
	opensAt: number?, -- while Incoming
	closesAt: number?, -- while Open
}

export type Boarding = {
	extractId: string,
	startedAt: number,
	endsAt: number,
}

-- The last raid of this session. `saved` turns true only once the store has confirmed it.
export type LastRaid = { saved: boolean, outcome: RaidOutcome, banked: number, kept: number }

-- Identical items are counted together. `packed` of them are reserved for the next deployment.
export type StashStack = { itemId: string, count: number, packed: number }
export type StashView = { stacks: { StashStack }, total: number }

export type PlayerRaidState = {
	raidId: string, -- this player's own settlement identity
	cycleId: string?, -- the shared raid they are in
	cycle: CycleSnapshot?,
	deployBlock: string?, -- why Deploy is unavailable, on the yacht only
	raidNumber: number,
	phase: RaidPhase,
	profile: ProfileStatus,
	occupation: OccupationId,
	inventory: RaidInventory?, -- only between deployment and settlement
	starterAvailable: boolean, -- their own suitcase is still unopened. First raid only
	extractsRevealed: boolean, -- guidance only: a first raid shows the extractions late, but they already work
	extracts: { ExtractView }?, -- in play only
	raidStartedAt: number, -- workspace:GetServerTimeNow() on both sides
	boarding: Boarding?,
	lastRaid: LastRaid?,
}

export type RaidOutcome = "Extracted" | "Died" | "MissedExtraction" | "DeployFailed" | "Shutdown"

export type SettlementResult = {
	kept: { ItemInstance },
	banked: { ItemInstance },
	lost: { ItemInstance },
}

export type RaidSummary = {
	outcome: RaidOutcome,
	cause: string?,
	survivedSeconds: number,
	saved: boolean, -- false until the outcome is confirmed in the player's saved data
	items: SettlementResult,
}

export type ActionResult = {
	requestId: string,
	action: string,
	ok: boolean,
	reason: string?,
}

return {}
