--!strict
-- SpawnConfig.luau: when a deployment position is safe, and what makes one better than another.
-- Distances are in studs and times in seconds.

return {
	-- A position that breaks any of these is never used.
	MIN_ENEMY_DISTANCE = 45,
	MIN_UNSEEN_DISTANCE = 70, -- closer than this, no opponent may have a clear view of it
	MIN_EXTRACT_DISTANCE = 120,
	REUSE_SECONDS = 10,

	-- Preferences among safe positions. Each is worth up to its weight.
	ENEMY_DISTANCE = { weight = 3, best = 250 },
	EXTRACT_DISTANCE = { weight = 1, best = 300 },
	COVER_WEIGHT = 1.5, -- for a place with something solid close by on every side
	LOOT_DISTANCE = { weight = 1, worst = 80 },
	SEEN_PENALTY = 1, -- for each opponent with a clear view, however far
	RECENT_PENALTY = { weight = 1.5, seconds = 90 },
	RANDOM = 1, -- keeps a lone player from always arriving in the same place

	-- With nowhere safe, a deployment waits, then is called off with everything returned.
	WAIT_SECONDS = 12,
	RETRY_SECONDS = 1,
}
