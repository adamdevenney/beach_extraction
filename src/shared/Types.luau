--!strict
-- Types.luau: shared type definitions for the first-raid vertical slice.
-- Types only, no runtime logic. Required by both server and client.

export type KitId = "Lifeguard" | "Bellhop" | "Groundskeeper"

-- Only "Contraband" can be lost on death, and only when it is outside the pouch.
export type ItemCategory = "Souvenir" | "Valuable" | "Contraband"

export type LootItem = {
	uid: string, -- server-generated; one item, one payout
	itemId: string,
	displayName: string,
	category: ItemCategory,
	value: number,
}

export type PouchState = {
	capacity: number, -- identical for every player (Configs/Kits.POUCH_CAPACITY)
	slots: { LootItem }, -- waterproof: never lost on death
}

export type RaidPhase = "Lobby" | "KitSelect" | "Looting" | "Boarding" | "Extracted" | "Dead"

-- Raid 1 protects everything, raid 2 risks contraband only if the player opts in,
-- raid 3+ loses unsecured contraband on death.
export type LossPolicy = "ProtectAll" | "OptionalRisk" | "LoseUnsecuredContraband"

export type PlayerRaidState = {
	raidId: string,
	raidNumber: number,
	phase: RaidPhase,
	kitId: KitId?,
	lossPolicy: LossPolicy,
	riskOptIn: boolean,
	carried: { LootItem }, -- unsecured
	pouch: PouchState,
	pierRevealed: boolean,
	raidStartedAt: number, -- workspace:GetServerTimeNow() on both sides
	kitSelectEndsAt: number,
	boardingEndsAt: number?,
}

export type DeathRecap = {
	raidNumber: number,
	lossPolicy: LossPolicy,
	lostItems: { LootItem },
	keptItems: { LootItem },
	survivedSeconds: number,
	cause: string,
}

export type ExtractUnlockState = {
	successfulExtracts: number,
	cosmeticsUnlocked: boolean, -- only after two successful extracts
	crewInviteOffered: boolean,
	yachtRepairsOffered: boolean,
	villaWatchDisplayed: boolean,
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
