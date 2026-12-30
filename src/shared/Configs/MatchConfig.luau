--!strict
-- MatchConfig.luau: timings, limits and preferences for matching parties to raids. Nothing in the live game reads it yet.
-- Every time is in seconds. Changing what a saved board means needs a new PROTOCOL_VERSION, which starts a separate pool.

local RaidConfig = require(script.Parent.RaidConfig)

local MatchConfig = {}

MatchConfig.PROTOCOL_VERSION = 1
MatchConfig.DESTINATIONS = { SunBleachedResort = true } :: { [string]: boolean }

MatchConfig.MAX_OCCUPANTS = RaidConfig.MAX_PARTICIPANTS
MatchConfig.MAX_PARTY = 3

-- Both run from the start of the raid, not from its creation. A reservation outlives both and ends only with its ticket.
MatchConfig.ADVERTISE_SECONDS = 75 -- no new reservations from here on
MatchConfig.ADMISSION_SECONDS = RaidConfig.ADMISSION_WINDOW -- arriving later than this takes a reservation
MatchConfig.STARTING_LEASE_SECONDS = 45
MatchConfig.SEAT_SECONDS = 45 -- from when the ticket was issued
MatchConfig.HEARTBEAT_SECONDS = 15
MatchConfig.HEARTBEAT_LEASE_SECONDS = 40

-- How long after its start a raid is remembered by those who entered it. No board offers it after ADVERTISE_SECONDS, and
-- the rest is clock skew. Filling the list would take a new raid every 7 seconds, two teleports included.
MatchConfig.PLAYED_SECONDS = MatchConfig.ADVERTISE_SECONDS + 30
MatchConfig.MAX_PLAYED = 16

MatchConfig.MIX_BAND = 0.5 -- differences in average party size below this do not outweigh a fuller raid

MatchConfig.MAX_ID_LENGTH = 36 -- a GUID without braces

-- RaidBoardState.cost, out of the 32 KB that one MemoryStore key holds. Reservations stop first, so that a cancellation
-- whose reservation may still land always finds room. Reports and other cancellations never add to the cost.
MatchConfig.MAX_BOARD_BYTES = 24 * 1024
MatchConfig.MAX_CANCEL_BYTES = 28 * 1024

return MatchConfig
