--!strict
-- ProfileTransfer.luau: moves one saved profile between a lobby and a raid server. Every step is one atomic write.
-- Steps are named by the transfer id, so repeating one is safe and an old one cannot touch a newer transfer.

local Profile = require(script.Parent.Profile)
local ProfileSession = require(script.Parent.ProfileSession)
local RaidHistory = require(script.Parent.RaidHistory)
local TransferRules = require(script.Parent.TransferRules)

type Deps = ProfileSession.Deps
type Session = ProfileSession.Session

export type Offer = {
	id: string, -- never reused for another deployment
	raidId: string, -- already begun in the profile
	placeId: number,
	cycleId: string,
	lifetimeSeconds: number,
}

local ProfileTransfer = {}

local function owns(deps: Deps, record: any, claimant: TransferRules.Claimant): boolean
	return TransferRules.decide(record, claimant, deps.now(), ProfileSession.LOCK_EXPIRY_SECONDS).kind == "Owned"
end

-- Finds are not saved, so a raid that is already being played must not be handed on.
local function readyToOffer(profile: Profile.Profile, raidId: string): string?
	local raid = profile.holdings.raid
	if not raid or raid.raidId ~= raidId then
		return "NoRaid"
	elseif raid.inventory.insuredUid or raid.inventory.pendingInsuredUid then
		return "RaidStarted"
	end
	for _, item in raid.inventory.items do
		if item.ownership == "Scavenged" then
			return "RaidStarted"
		end
	end
	return nil
end

-- Yields. Saves the reserved equipment, records the transfer and drops the lock. True once it is known to have landed.
-- The profile is sealed from the moment it is copied. On failure, while the session is Open, repeat the same offer or give
-- up: save, which either unseals the profile or finds that the offer had landed, and then settle the raid as DeployFailed.
-- If it had landed the session closes and `cancel` takes it back.
function ProfileTransfer.offer(deps: Deps, session: Session, offer: Offer): (boolean, string?)
	local owner: TransferRules.Claimant =
		{ role = "Lobby", userId = session.claimant.userId, sessionId = session.id, startedAt = 0, cancels = nil }
	local ok, reason = ProfileSession.apply(deps, session, {
		closes = true,
		seals = true,
		prepare = function(profile)
			return readyToOffer(profile, offer.raidId)
		end,
		amend = function(record, new)
			if not owns(deps, record, owner) then
				return "NotOwned"
			end
			local offeredAt = deps.now()
			new.transfer = {
				id = offer.id,
				userId = owner.userId,
				placeId = offer.placeId,
				raidId = offer.raidId,
				cycleId = offer.cycleId,
				offeredAt = offeredAt,
				expiresAt = offeredAt + offer.lifetimeSeconds,
			}
			return nil
		end,
		proof = function(record)
			local move = record.transfer or record.admission
			return move ~= nil
				and move.id == offer.id
				and move.userId == owner.userId
				and move.raidId == offer.raidId
				and move.placeId == offer.placeId
				and move.cycleId == offer.cycleId
		end,
	})
	if ok then
		session.offered = offer.id
	elseif session.offered == offer.id then
		return true, nil
	end
	return ok, reason
end

-- Yields. Takes the profile over on a raid server. The caller must have proved that its JobId runs this cycle.
function ProfileTransfer.accept(deps: Deps, key: string, claimant: TransferRules.RaidClaimant): (Session?, string?, boolean)
	return ProfileSession.claim(deps, key, claimant)
end

-- Yields. Takes back one unclaimed transfer and restores its equipment. `id` must be new, not that of the closed session.
function ProfileTransfer.cancel(deps: Deps, key: string, id: string, userId: number, transferId: string): (Session?, string?, boolean)
	return ProfileSession.claim(
		deps,
		key,
		{ role = "Lobby", userId = userId, sessionId = id, startedAt = deps.now(), cancels = transferId }
	)
end

-- Yields. Must be confirmed before the player gets control, loot or insurance. It saves the whole profile, so changes that
-- belong to entering the raid can be made just before. False means not confirmed: repeat it, or settle as DeployFailed.
-- A crash meanwhile returns the same items whether or not it landed, because nothing can be insured before it is confirmed.
-- The same write adds the shared raid to the player's history. `startedAt` is when that raid began, nil when this player is
-- the one who starts it. If it then begins later than that, enter again: the entry is extended, never doubled.
function ProfileTransfer.enter(deps: Deps, session: Session, startedAt: number?): (boolean, string?)
	local history = session.history
	local ok, reason = ProfileSession.apply(deps, session, {
		closes = false,
		amend = function(record, new)
			if not new.admission or not owns(deps, record, session.claimant) then
				return "StaleOperation"
			end
			local now = deps.now()
			local saved = RaidHistory.read(new.played, now)
			local played = RaidHistory.record(saved.entries, new.admission.cycleId, startedAt or now, now)
			if not played then
				return "TooManyRecentRaids"
			end
			new.played, history = played, { entries = played, unknownUntil = saved.unknownUntil }
			new.admission = table.clone(new.admission)
			new.admission.entered = true
			return nil
		end,
	})
	if ok then
		session.history = history
	end
	return ok, reason
end

return ProfileTransfer
