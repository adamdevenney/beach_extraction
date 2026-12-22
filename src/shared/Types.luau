--!strict
-- Types.luau: shared type definitions for the raid lifecycle, items and results.
-- Types only, no runtime logic. Required by both server and client.

export type OccupationId = "Lifeguard" | "Bellhop" | "Groundskeeper"

export type ItemCategory = "Souvenir" | "Valuable" | "Contraband" | "Equipment"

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
	insuredUid: string?,
}

export type RaidPhase = "Yacht" | "Deploying" | "Looting" | "Boarding" | "Results"

export type PlayerRaidState = {
	raidId: string,
	raidNumber: number,
	phase: RaidPhase,
	occupation: OccupationId,
	inventory: RaidInventory?, -- only between deployment and settlement
	pierRevealed: boolean,
	raidStartedAt: number, -- workspace:GetServerTimeNow() on both sides
	boardingEndsAt: number?,
}

export type RaidOutcome = "Extracted" | "Died" | "DeployFailed" | "Shutdown"

export type SettlementResult = {
	kept: { ItemInstance },
	banked: { ItemInstance },
	lost: { ItemInstance },
}

export type RaidSummary = {
	outcome: RaidOutcome,
	cause: string?,
	survivedSeconds: number,
	items: SettlementResult,
}

export type ActionResult = {
	requestId: string,
	action: string,
	ok: boolean,
	reason: string?,
}

export type PierMarker = {
	visible: boolean,
	position: Vector3?,
}

return {}
