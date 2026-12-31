# Architecture: first-raid vertical slice

GDD.md governs design and CLAUDE.md governs working rules. This file describes what is implemented.

## Layout (Rojo)

`default.project.json` is the Combined development place. `lobby.project.json` and `resort.project.json` map the same source, without the tests, for the future places. See Server roles.

| Source | Studio location | Contents |
|---|---|---|
| `src/shared` | `ReplicatedStorage.Shared` | `Types`, `Remotes`, `Reach`, `RoleInfo`, `Configs/MarkerConfig`, `Configs/Items`, `Configs/Occupations`, `Configs/LootTable`, `Configs/RaidConfig`, `Configs/MatchConfig`, `Configs/SpawnConfig` |
| `src/server` | `ServerScriptService.Server` (Script) | `init.server.luau`, `Services/*` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` (LocalScript) | `init.client.luau`, `Controllers/HudView`, `Controllers/RaidView`, `Controllers/BagView`, `Controllers/CameraView`, `Controllers/RaidClock`, `Controllers/Messages`, `Controllers/LootView`, `Controllers/ExtractView`, `Controllers/BoardButton`, `Controllers/ResultsView`, `Controllers/ExitMarker`, `Controllers/PromptReach`, `Controllers/StashView` |
| `tests` | `ServerStorage.Tests` | Test runner and `*.spec` modules. Never replicated to players |

The client is nested under `Client`. A folder containing `init.client.luau` becomes a LocalScript, and `StarterPlayerScripts` itself can't be turned into one.

## Rules

- `--!strict` on every module. Each file stays under 300 lines and starts with a 2-line header comment.
- Remotes are created and looked up only through `Shared/Remotes.luau`.
- The client owns input and feedback. The server owns hits, ownership, loot, extraction, unlocks and purchases.
- Occupation stats, loot odds, the recovery loadout and the insured slot are the same for every player. They are never sold.

## Server roles

`init.server.luau` calls `Bootstrap`, which asks `ServerRole` what this server is and starts only what that role needs. Role modules are required at that moment, never earlier.

| Role | Starts | Never does |
|---|---|---|
| `Combined` | Repeating `RaidCycle`, `RaidService`: yacht and island in one place, as before | Uses the board or a transfer |
| `Lobby` | `LobbyService`: profile, stash and release. Deploy answers `DeployUnavailable` | Loads a raid module, runs a raid cycle or needs island geometry |
| `Raid` | `RaidServer`: one raid, see Dedicated raid | Loads a profile the way a lobby does, or runs a second raid |

- **Which role.** `Places.luau` lists each place under its universe, with its role and destination. Profile and board storage read the same list, so a place that is not listed has no persistence either. An unknown universe, unknown place, missing role or missing destination starts nothing: players are told and removed. Clients never choose. `RoleInfo` tells them the role for display only.
- **Local files** (universe 0) are Combined, in Studio only.
- **Playtests.** In Studio, `TestServerRole` and `TestDestination` on `ServerStorage` replace the role and destination of a listed place. Live servers ignore them.
- **Startup.** `ServerHost` is the only module that connects `PlayerAdded`, `PlayerRemoving`, `BindToClose` and the remotes, once each. `WorldCheck` looks once for the objects a role needs and names what is missing. A Raid server then refuses to start. The others warn and carry on.

## Server services

- **Bootstrap**, **ServerRole**, **Places**, **ServerHost**, **WorldCheck**, **LobbyService**: see Server roles.
- **RaidServer**, **RaidLifecycle**, **RaidArrivals**, **RaidReporter**, **RaidGateway**: see Dedicated raid.
- **RaidService**: per-player state machine and requests on a Combined server.
- **RaidDeploy**: one deployment, from saving the reservation to standing in the raid, and how it fails.
- **RaidCycle**: the raid shared by the server: clock, admission, capacity and timeline events.
- **RaidExit**: every way a raid ends. Picks the outcome, never the item result, and waits for the save.
- **ExtractionService**: the current raid's extractions: drawn once, scheduled, called by radio. Shared state only.
- **ExtractionPlan**: pure rules for the draw and for what an extraction is doing at a given time.
- **ExtractionWorld**: finds extraction markers and shows their status on the map.
- **Boarding**: one player's boarding attempt, and whether it finished.
- **StudioOverrides**: playtest shortcuts. Always empty outside Studio.
- **Clock**: time, scheduling and random spread, so tests can replace them.
- **CharacterService**: loads, places and removes raid characters. Players outside a raid have no character.
- **Inventory**: one player's stash, loadout and active raid items. Every ownership change goes through it.
- **Settlement**: pure rules that turn a raid inventory and an outcome into kept, banked and lost items.
- **LootService**: contents of each shared raid, claims and the insurance request.
- **LootWorld**, **SpawnWorld**: read containers and arrival points from the map. They hold no rules.
- **StashService**: sends a player their own stash when they ask for it on the yacht.
- **SpawnService**: scores and reserves arrival points.
- **RequestGuard**: per-player `requestId` cache. A resent request replays its result and never runs twice, even while the first is still saving. Each player has a budget of 12 requests, refilled at 4 a second. Anything beyond it is dropped without an answer.
- **RaidStates**: the current lifecycle state of each player and the messages that show it.
- **Profile**, **ProfileSchema**, **ProfileSession**, **ProfileStorage**, **ProfileService**, **Departure**: see Persistence.
- **RaidBoard**, **BoardStore**, **Matchmaker** and the modules around them: see Matchmaking rules. No live caller yet.
- **WorldQuery**: read-only lookups for characters and named landmarks.

The client side has `init.client.luau`, which handles input, requests and feedback, plus `Controllers/HudView` (layout and palette), `Controllers/RaidView` (builds the raid views, or none in a lobby), `Controllers/BagView` (carried items and insurance), `Controllers/RaidClock` (countdown), `Controllers/Messages` (player-facing text), `Controllers/LootView` (container prompts), `Controllers/ExtractView` (extraction list and radio), `Controllers/ExitMarker` (one world marker), `Controllers/PromptReach` (hides prompts behind walls), `Controllers/StashView` (yacht stash), `Controllers/BoardButton` (boarding and its progress), `Controllers/ResultsView` (results text) and `Controllers/CameraView` (temporary lobby shot and the handover to the gameplay camera).

## Raid flow (per player)

```
Yacht ──Deploy──▶ Deploying ──spawned──▶ Looting ──StartExtract in a zone──▶ Boarding ──8–18s──▶ Settling ──saved──▶ Results
  ▲                   │                     └── death / removed character / deadline ──▶ Settling
  ├──── failed or 20s timeout ◀──┘
  └──────────────── ReturnToYacht ◀── Results
```

Joining enters `Yacht`; nothing deploys automatically. Deploy is available once the profile has loaded. It saves the equipment reservation, holds an arrival point, asks for that area to be streamed, then loads the character. It uses the saved occupation and the free recovery loadout. A failed deployment returns to `Yacht` and does not count as a raid. Times below start when the character reaches the beach.

| Time | Event | GDD target |
|---|---|---|
| 0s | First raid: spawn at `Spawns.Beach`, facing `Landmarks.Yacht` | spawn facing the yacht |
| ~35s | Coral suitcase gives the gold watch on raid 1 | watch by 35s (depends on level layout) |
| ~45s | One tap insures it | insured by 45s (depends on level layout) |
| 50s | First raid: extraction list and markers shown. Later raids show them at once | by 60s |
| 2–4 min | Extraction | 2–4 min |

### Streaming before arrival

`CharacterService.stream` calls `RequestStreamAroundAsync` and waits at most 5s, always leaving 5s of the 20s timeout for the character.

- A slow or failed request only logs a warning and deployment continues. Finishing does not prove that everything arrived, so `PauseOutsideLoadedArea` still protects a client standing on missing ground.
- After every wait the deployment stops if its state is no longer the player's current one. A timeout restores the reservation, and a character that turns up later is removed.
- The arrival point is checked again after loading. If it changed, the new area is requested without waiting.
- The player has no character while waiting, so a cinematic can later play there. It must not extend the timeout.

## Destinations

`Configs/Destination` returns the destination this place runs, currently `Destinations/Resort`: extractions and how many each raid gets, curated first-raid spawn, arrival landmark, first-raid hint and loot pools. Services and the client take names and rules only from there.

## Extractions

The numbers are provisional balance settings in `Destinations/Resort`.

| Extraction | Kind | Available | Boarding | Zone radius |
|---|---|---|---|---|
| Pier 3 | Always, guaranteed | The whole raid | 12s | 14 |
| Hotel rooftop | Scheduled | Opens 150–270s in, announced 60s before, stays 90s | 8s | 11 |
| Smuggler's Cove | Always, if drawn | The whole raid | 18s | 12 |
| Service dock | Activated, if drawn | 30s after a radio call, until the deadline | 12s | 11 |

- **Draw.** Each raid has Pier 3 and two of the other three, each pair equally likely. `ExtractionService` draws once per `cycleId`, when the first deployment needs it, from a private seed. A marker missing from the map is left out with a warning.
- **Status** (`Later`, `NeedsRadio`, `Incoming`, `Open`, `Closed`) is worked out from fixed server times, never stored. One timer waits for the next change and only announces it, so a late or stale timer cannot open or close anything.
- **Clients** get the raid's extractions in `RaidStateUpdated`, on arrival and at each change, with positions, because the marker may not be streamed in. They count down locally. A scheduled opening time is sent only once it is announced.
- **Markers.** `MarkerConfig` holds four distance bands: icon only beyond 200 studs, then distance, name, and status within 30. A band is left only 6 studs past its edge, so it cannot flicker. Overlapping markers are raised above the nearest one. A closed extraction keeps its list row but loses its marker.
- **Radio.** The radio stands about 35 studs from the dock's boarding zone, so the dock's marker and arrow lead to the radio until the boat is called, then to the dock. `CallExtract` checks the raid, the extraction, life, distance (12 studs) and obstruction. The first call counts and later ones get `AlreadyCalled`. It is refused when arrival plus boarding would pass the deadline.
- **Boarding.** `StartExtract` carries an extraction id and the `raidId`. The server checks the raid, that this is the character the player arrived with, that the extraction is open and that they are in its zone, an upright cylinder. It must be able to finish by the time the extraction closes, exactly on time included. The zone is checked every 0.25s, and leaving it cancels. Damage does not. Any number of players can board at once.
- **Settlement** is the same `RaidExit.finish` for every extraction.
- **Studio only.** Attributes on `ServerStorage` shorten playtests: `TestExtracts` (comma-separated ids to draw from) and `TestOpensAfter` (seconds). Remove them afterwards.

## Shared raid

This describes a Combined server. Dedicated raid lists what differs on a raid server.

Each server runs one raid at a time. `RaidCycle` owns it and knows players only by `UserId`. Its id (`cycleId`) is separate from each player's `raidId`, which is what settles and is saved. Timings, capacity and events are in `Configs/RaidConfig`.

| Time left | Event | Effect |
|---|---|---|
| 480s | `DeploymentOpen` | The first player to reach the beach starts the clock |
| 390s | `DeploymentClosed` | No new deployments |
| 240s | `WeatherDeteriorating` | Message only |
| 120s | `EvacuationWarning` | Message, ivory clock |
| 60s | `FinalEvacuation` | Message, amber clock |
| 30s | `CriticalBoarding` | Message, red clock |
| 0s | `RaidExpired` | Everyone still in play is settled |

- **Clock.** Every check compares `workspace:GetServerTimeNow()` with a fixed deadline that never moves. A late check fires each missed event once, in order. Other systems subscribe with `RaidCycle.on(eventId, handler)`.
- **Admission.** Deploy holds a place before it saves anything, so at most 12 players are deploying or in play. A failed deployment gives its place back. A player admitted in time may arrive after deployment closes. Anyone who was in play cannot enter the same raid again, even by rejoining the server.
- **End.** The raid ends when nobody is deploying or in play, which may be early. Containers refill and a new raid with a new id waits for its first player. Anything still holding the old id is ignored. Saves that are still retrying belong to the player, so they do not hold up the next raid.
- **Order at the deadline.** Boarding must be able to finish by the deadline, otherwise it is refused as `TooLate`. Boarding that finished in time wins over a later death, disconnect, removed character or expiry, even if its timer runs late. The player must have been alive at that moment and in the zone. If the server was too busy to look within 0.5s of it, the last check before it decides. Otherwise a death that happened first stays a death, and everyone else gets `MissedExtraction`.
- **Clients.** The raid is part of `RaidStateUpdated`, so new arrivals get the current deadline. The countdown runs locally. `RaidEvent` is sent once per event to players in play. Yacht players are told only when admission changes.

On a Combined server a blocked player is told to wait.

## Dedicated raid

A Raid server runs one raid, whose `cycleId` is the board's raid id, and then retires. Each player keeps a separate `raidId`. `RaidLifecycle` holds the pure rules, and `RaidServer` checks them every second and after every change.

| Phase | Until |
|---|---|
| `AwaitingInitialization` | The board confirms that this server runs the raid. Gives up after 45s |
| `AwaitingArrivals` | The first player's entry is saved. Ends when no reservation can be left |
| `Active` | 90s after the start |
| `AdmissionClosed` | 480s after the start, or when nobody is inside and nobody is expected. Only reservations still get in |
| `Finishing` | The board entry is closed, results are saved and players have left. Results show for up to 60s. The phase never lasts more than 300s |
| `Retired` | For good. Remaining players are removed and later answers are ignored |

- **Proof.** `RaidGateway.claim` must supply the raid id, destination, job id and proof that this job owns the raid. Anything missing or wrong retires the server, and nobody is admitted. There is no gateway yet, so today every Raid server retires at once with `NoGateway` and turns everyone away without touching a profile.
- **Clock.** The start is fixed just before the first player's entry is saved and committed once that is confirmed, so the profile, the board and the raid agree. It is kept in both clocks: whole `os.time` seconds for records, server time for play.
- **Arrivals.** Identify, verify with the board, hold a place, accept the profile, prepare a spawn, save the entry, then give control. A player has 30s. On timeout, leaving or shutdown the place is free at once, and an accepted profile is given back when the step under way returns.
- **Late reservations.** The board offers the raid for 75s and a seat lasts 45s from its ticket. A seat issued at second 74 is good at 94 and refused from 119.
- **Capacity.** At most 12 deploying or in play, counted by the raid server itself. Finished players use no place, so results or spectating can be added without changing the count. Nobody enters the same raid twice.
- **Reports.** Each has a new number and carries the whole state. One is sent after every change and every 15s. If the board cannot be read, the transfer's `arriveBy` decides, except for seats known to be revoked.
- **Waiting while empty.** A started raid stays until the board says nobody is coming, or 125s after the start. If nobody has entered for 75s, heartbeats stop, so the lease lapses and no lobby sends anyone else. That raid then ends within about 3 minutes.

## Matchmaking rules

Built and tested in Milestones 4.4.3 and 4.4.3A. `BoardStore` runs them on a shared board and `Matchmaker` searches with it, but nothing in the game calls it: every raid still runs in the server the player joined. The rule modules are pure. They call no service, never yield, and take the time and every id from the caller. Each operation is the body of one MemoryStore `UpdateAsync`: it gets the stored value and returns the board to write, or nil to write nothing, plus an outcome.

| Module | Job |
|---|---|
| `Configs/MatchConfig` | Timings, limits, protocol version, playable destinations |
| `RaidBoard` | Lobby side: `pool`, `allocate`, `cancel`, `expire` |
| `RaidBoardReport` | Raid server side: `report` (heartbeat, arrival, departure), `verify` (may this player still arrive?), `close` |
| `RaidRanking` | Which raids a party may join, and which is best |
| `RaidBoardState`, `RaidBoardSchema` | The board's form, counting and expiry. Validation and copying |
| `RaidHistory` | The raids one player entered recently, and reading them from a saved record |

**Pools.** One board per destination, protocol version and Roblox `MatchmakingType`, such as `SunBleachedResort:1:Default`. The board also stores this name, so it is refused under any other key. A new destination needs an entry in `MatchConfig.DESTINATIONS`. Raise `PROTOCOL_VERSION` whenever old and new servers must not share raids.

**Board.** `{ pool, raids, spent }`. A raid is `{ id, createdAt, startedAt, leaseUntil, jobId, revision, mix, tickets }`. `mix` counts the players inside who came alone, in pairs and in threes. A ticket is one party's reservation: `{ id, expiresAt, users, gone }`. `spent` keeps the ids of finished tickets until they would have expired. Every time is already over at exactly its value.

Four questions are kept apart:

| Question | Answered by | Ends |
|---|---|---|
| May the raid be offered? | `State.phase`: Starting or Open, not Unlisted | 75s after the start, or when the lease lapses. Never returns |
| Is a reservation valid? | The ticket on the board | 45s after the ticket was issued, or when used, cancelled, revoked, or its server closes the raid |
| Is the server alive? | `leaseUntil`: 45s from creation, then 40s from each report | When it lapses. This proves nothing about the server, so it does not cancel reservations |
| May this player come in? | The raid server, after `verify` | Its decision is final |

Standard admission closes 90s after the start. `verify` marks anyone arriving after that as `late`: only a reservation lets them in. A ticket issued just before 75s is good until just before 120s, which is the latest anyone can arrive.

| Ticket issued 74s after the start | Offered to others | This ticket |
|---|---|---|
| 74s to 75s | Yes | Valid |
| 75s to 90s | No | Valid |
| 90s to 119s | No | Valid, `late` |
| From exactly 119s | No, and the raid leaves the board | `Expired` |

An Unlisted raid stays on the board only while somebody holds a valid reservation for it. So `NoRaid` and `Retired` also tell the server that nobody is still expected. A raid also leaves when its server closes it, or when the last seat of an empty Starting raid is cancelled. Nothing puts it back: only `allocate` adds a raid, and only under a new id. A lapsed raid can still settle seats but is never offered again.

### Allocation

The first line that applies decides.

| Check | Result |
|---|---|
| Malformed request, duplicate member, more than 3 players, issued in the future | `BadRequest` |
| Stored board damaged or from another pool | `Malformed`, nothing written |
| Ticket already holds seats, same party and issue time | The same raid again, nothing written |
| Ticket already holds seats, anything else | `Contradictory` |
| Ticket used up, cancelled, revoked or lost with its raid | `Spent` |
| Ticket 45s old | `Expired` |
| A member holds a seat under another ticket | `AlreadyReserved` |
| A member entered 16 raids that started in the last 105s | `TooManyRecentRaids` |
| One or more raids are eligible | The whole party gets seats in the best one |
| None is | The whole party gets seats in a new Starting raid (`RaidIdInUse` if its id is not new) |
| The result would exceed the storage budget | `BoardFull`, nothing written or evicted |

- **Eligible:** Starting or Open, room for the whole party, and no member who entered it recently.
- **Best:** the lowest band of average difference in party size (bands of 0.5), then the most players and reservations, then the latest start, then the oldest, then the lowest id. A raid with nobody in it comes last. Preferences never exclude a raid, so a small population still meets.
- **Outcome.** `arriveBy` is when the ticket expires. `live` is false when a repeated ticket belongs to a raid whose lease has lapsed.

### Invariants

- Players inside plus live reservations never exceed 12. A report turns seats into occupants in the same write that counts them.
- A player has at most one live reservation per board, and a party is always seated in one raid.
- **Tickets.** Cancelling and settling name the ticket, so a late one cannot touch a newer reservation. Cancelling a whole ticket the board has never seen marks it as spent, so a reservation still on its way cannot land afterwards.
- **Reports.** The first server to report owns the raid. Other servers get `NotOwner`. Its reports are numbered: an equal number is a `Duplicate`, a lower one is `Stale`, and neither extends the lease. The lease runs from when the report was sent.
- **Overfull.** The raid server is right about who is inside. If that leaves too few places, the newest reservations are revoked, complete parties first. Each entry returned names the seats lost and the whole `party`, so the server can see when someone inside has been separated from the others. If that answer is lost, the repeat says only `Duplicate`, but `verify` and `allocate` both answer `Spent`.
- **No orphans.** Only four things end a valid reservation: use, cancellation, revocation and `close`. The last two return the seats.
- The re-entry rule is below.
- The board says nothing about who owns a profile or its items. That stays with `TransferRules`.

### Re-entry

A player who entered a raid must never be given a new reservation for it. `RaidHistory` records the raid when they enter, not when they reserve, and keeps it until 105s after the raid *started*.

- **Why that is enough.** No new reservation can be made from 75s after the start. If the board never hears of the start, the last lease ends at most 45s after it. Unlisted is permanent and raid ids are never reused, so no later path exists. The other 30s cover clock differences. The raid itself runs for 480s: the entry ends because the raid can no longer be offered, not because it is over.
- **Old reservations.** A player holds one per board, and entering uses it up. If the report of that entry was lost, `verify` still says yes, so the server must check its own list of who has been inside.
- **Late arrivals** enter raids that are already unlisted. After 105s there is nothing to record.
- **Restarts.** A restarted raid server has a new JobId and gets `NotOwner`. A restarted lobby reads the history from the profile record.
- **Saved** as `played` in the profile record, next to `admission`, in the same write that confirms the entry (`ProfileTransfer.enter`). See Persistence.
- **Unreadable history.** The profile still loads, but matchmaking refuses the player until 105s after loading. By then no raid it could have named can be offered any more, although some may still be running. Nothing is guessed, and nobody is locked out of their items.
- **Limit.** 16 entries. Reaching it takes 16 raids that all started within 105s, one every 7s with two teleports each, so real play should not. It was 8 raids in 120s, which a fast player could have reached. A full list blocks the player until an entry expires, because dropping one could send them back.

### Storage

`RaidBoardState.cost` counts what cannot change exactly, and what can still grow at its longest: server id, start time, revision and partly used parties. It is never less than the JSON size, now or after any later report or cancellation. Reservations stop at 24 KB of the 32 KB limit. Cancelling a ticket the board has never seen may go on to 28 KB, because otherwise a full board would refuse the one thing that makes an uncertain reservation safe. Reports and other cancellations only lower the cost and are never refused for size. MemoryStore's own accounting has not been measured.

### Stored board

Built in Milestone 4.4.4A and called by nothing yet.

| Module | Job |
|---|---|
| `BoardStore` | One pool as a server uses it: `allocate`, `cancel`, `report`, `close`, `verify`, `expire`, `stop`. Holds no rules of its own |
| `BoardCall` | One operation: tries, back-off, deadline, and what is certain at the end |
| `BoardStorage` | The only module that touches `MemoryStoreService`. Nil outside the development experience |
| `BoardMetrics` | Counts, delays and board size, in `BoardStore.metrics`. Fixed names only, nothing logged |

**Where.** A `MemoryStoreHashMap` named `RaidBoards_Studio_v1` or `RaidBoards_Dev_v1`, one key per pool. A hash map was chosen over a sorted map because its `UpdateAsync` is equally atomic for one key, nothing needs sorting, and later shards would spread over partitions. An update costs at least 2 request units, `verify` costs 1.

**Expiry.** 120s, renewed by every write. Nothing on a board is valid for more than 45s after the write that put it there, so only a board where everything ended at least 75s ago can disappear. An empty board is never removed early: a late write must find that the board has changed. An unsound board is refused as `Malformed`, never overwritten, and goes when it expires.

**Results**

| Result | Meaning |
|---|---|
| `Answered` | The board's own answer: success, `Expired`, `Spent`, any other refusal, or `Malformed`. `recovered` means an earlier try may have done the work, so a `Duplicate` can hide `revoked` seats |
| `Unavailable` | Nothing was written, and nothing from this call can still arrive |
| `Unknown` | It may have been written, or may still be |
| `Fault` | A bug, or a value the service will not take. `uncertain` says whether an earlier try is in doubt |

- **Certainty.** `UpdateAsync` promises that a run of the transform which lost to another write was discarded, but only once it returns. If it fails or runs out of time after a run offered a board, the write may exist or still be on its way. That is `Unknown`, whatever the error says. If no run offered one, it is `Unavailable`.
- **Settling.** After `Unknown`, only an answer for which `BoardCall.settles` is true ends the doubt: any success, or `Spent`, `Expired`, `AlreadyReserved`, `NoRaid`, `NotOwner`. These need a changed board, which the service will not let the old write replace, or time that has ended it. `BoardFull` or a `NoTicket` from `verify` proves nothing.
- **Tries.** At most 3, after 0.5s and 1s, each shortened at random by up to half. Only throttling, conflicts and passing failures are repeated, with the same request. The default limit is 3s including retries, the longest 15s.
- **Late answers.** A service call cannot be cancelled. Once its time is up its answer is ignored, and its transform writes nothing if it runs again.
- **Shutdown.** After `stop`, `allocate` starts nothing and offers no board. Everything else gets one try.

Documented by Roblox: the atomic update, 32 KB a value, 128 characters a key, 1000 + 120 units a minute per player, 64 KB + 1.2 KB of memory per player, about 5,000 write units a minute on one key, and separate data for Studio. `tests/BoardLive.luau` passed in Studio, from one server: 266–284ms for a write, 134ms for an update that writes nothing, 134–149ms for a read. Eight rivals got 24 seats in two raids with 26 transforms, the slowest after 2,784ms. A board of 23,821 bytes cost 28,639 by our own count. Independent servers have not been measured.

### Searching

Built in Milestone 4.4.4B and called by nothing yet. One `Matchmaker` per lobby server, for all destinations.

| Module | Job |
|---|---|
| `Matchmaker` | The API: `begin`, `cancel`, `leave`, `take`, `failed`, `revoked`, `close`. Decides who owns the seats |
| `MatchRequest` | One party's request: phases and which may follow which. Pure |
| `MatchSearch` | The loop that finds seats, one ticket at a time |
| `MatchPolicy` | Time limits, back-off, and what each `BoardStore` answer means. Pure |
| `MatchRelease` | Gives seats back until that is certain or they have expired |
| `MatchIndex`, `MatchCooldown` | Which request each player is in. When a new search may start |

| Phase | Meaning | Who owns the seats |
|---|---|---|
| none | Idle | Nobody |
| `Searching` | A new ticket is being tried, or the next one is waiting | The search, while a call is under way |
| `Resolving` | An answer was `Unknown`. The same ticket is repeated | The search |
| `Reserved` | The whole party has seats | `Matchmaker` |
| `HandedOff` | `take` returned them, once | The caller of `take` |
| `Cancelling` | They are being given back. The party stays `Busy` | `MatchRelease` |
| `Cancelled`, `Expired`, `Failed` | Over, with a `reason` and sometimes `retryAfter` | Nobody |

Every change of phase makes a new generation. A search that wakes up in another generation stops, so a late answer changes nothing. Only `take` gives permission to deploy.

| Limit | Seconds | Then |
|---|---|---|
| Search | 3 | No new ticket. An answer still on its way is waited for |
| One `BoardStore` call | 6, or what is left of 12 | `Unknown` or `Unavailable` |
| Whole search | 12 | `Failed`, `TimedOut`, and the seats are given back |
| Reservation | 45 from its ticket | `Expired`. `take` refuses with less than 15 left |
| Giving back | 50 from the ticket | Over by itself, clock differences included |
| `close` | Chosen by the caller | One more try for everything, then left to expire |

- **Speed.** The first answer ends the search at once. No player waits for others to appear.
- **Repeats.** An uncertain ticket is repeated after 2s, 4s and so on, unchanged. Only `BoardCall.settles` ends the doubt. A definite refusal gets a new ticket after a pause of 1–2s, if the 3s allow it.
- **Pauses.** After `Full` or `Unavailable` that party starts no new search for that destination for 2s, doubling to 15s, each shortened at random by up to half. Everyone on the server is held back in the same way only once a second, unrelated party has been refused with no success in between. That points to the board and not to one request. Any reservation ends all these pauses at once, and failures are forgotten 15s after their pause. Nothing is shared between servers or destinations. After a player cancels, that party waits 5s, because each cancelled ticket stays on the shared board for 45s.
- **Parties.** One to three players of this server, supplied by the server. Everyone's history must be known. All are avoided. Before the hand-over, one member leaving cancels the request for all, and the others can deploy again. After it, only the seats of the given UserIds are given back, under the ticket and issue time of the reservation, because the others may have arrived.
- **Leaving after the hand-over** counts as travelling, so the seat is kept. If they really quit, it expires.
- **Counts.** `metrics` covers requests, tickets, phases and time to a reservation, `releases` whole releases, and `BoardStore.metrics` single calls. `outstanding` gives what is open now.

**Measured** with `tests/MatchLive.luau` on 2026-12-31, on the real memory store from Studio. Two lobbies in one server, one run, all four parts passed.

| Step | Time |
|---|---|
| First search | 300ms |
| Joining from the other lobby | 300ms |
| Cancelling 0, 100 and 250ms into a search | 300ms, 701ms, 267ms |
| Eight parties of three at once, all reserved | 2,899ms until the last |

It took 35 calls and 66 transforms. These are single samples, not percentiles. The crowd finished just within the 3s search, so a busier board will pass it, and then the 6s call limit matters. Not measured: independent servers, live servers, real clock differences, and how many players one board can serve.

**Simulated delays** from `MatchFuzz`, not from Roblox. A write takes 0.15–0.3s, now and then 2–4s, with 20 parties on 5 yachts. A working service: p50 0.25s, p95 0.85s, longest 1.5s, all seated. With 20% of calls failing, 90% during 10s of every 40, and 30% of parties giving up: p50 0.75s, p95 8.6s, longest 10.2s, 623 of 708 seated, and 61 of the rest gave up on purpose.

### Playing alone during an outage

Not built. When the store is down the search fails, and the player keeps everything and can try again. At low population nothing is needed: a lone player gets a new raid at once. A raid outside the board is only safe if all of this holds:

- No ticket of the player is in doubt. After an `Unknown` that takes a confirmed cancellation or 50s.
- It is a new reserved server with a new id that is never put on a board, so nobody else can be sent there.
- The profile store works. The usual offer, acceptance and entry are still required, and the entry is still recorded.
- That server proves from its own reserved server id that it runs the raid, because it has no board to report to.
- Starts are limited per server, or an outage opens one server for every player.

### Simulated capacity

These figures come from `tests/BoardSim.luau`, not from Roblox services. The model assumes that writes are instant and never conflict; 60% solo, 25% duo and 15% trio parties; 6–18s of travel (3% take 25–55s); 40–420s in the raid and 5–40s on the yacht; 3% failed and 1% lost teleports; 2% lost answers; 5% lost reports; back-off from 2s to 15s; and 120s of patience. Each run is 900s with one seed. "At once" means everyone's first deployment falls within 5s, "staggered" within 300s.

| Players | Refused / requests | Gave up | p95 delay | Players at once per raid | Largest board | Updates a minute, mean / peak |
|---|---|---|---|---|---|---|
| 1 staggered | 0 / 4 | 0 | 3s | 1.0 | 329 | 1 / 5 |
| 1 at once | 0 / 4 | 0 | 3s | 1.0 | 329 | 1 / 5 |
| 8 staggered | 0 / 22 | 0 | 0s | 3.9 | 529 | 6 / 12 |
| 8 at once | 0 / 19 | 0 | 0s | 3.5 | 729 | 6 / 16 |
| 30 staggered | 0 / 82 | 0 | 0s | 9.1 | 1,322 | 14 / 28 |
| 30 at once | 0 / 99 | 0 | 0s | 8.8 | 2,727 | 18 / 64 |
| 60 staggered | 0 / 119 | 0 | 0s | 10.6 | 1,529 | 23 / 37 |
| 60 at once | 0 / 134 | 0 | 0s | 10.6 | 4,446 | 27 / 104 |
| 100 staggered | 0 / 195 | 0 | 0s | 11.6 | 1,779 | 38 / 52 |
| 100 at once | 0 / 223 | 0 | 0s | 11.1 | 7,410 | 45 / 191 |
| 250 staggered | 0 / 535 | 0 | 0s | 11.9 | 4,845 | 103 / 139 |
| 250 at once | 0 / 609 | 0 | 0s | 11.7 | 18,940 | 119 / 472 |
| 400 staggered | 0 / 838 | 0 | 0s | 11.9 | 6,521 | 160 / 218 |
| 400 at once | 222 / 1,193 | 0 | 13s | 11.8 | 22,505 | 204 / 959 |
| 500 staggered | 0 / 1,042 | 0 | 0s | 11.9 | 9,355 | 201 / 305 |
| 500 at once | 560 / 1,800 | 0 | 30s | 11.9 | 23,041 | 274 / 1,374 |
| 1,000 staggered | 0 / 2,061 | 0 | 0s | 11.9 | 15,488 | 406 / 532 |
| 1,000 at once | 2,750 / 5,042 | 0 | 92s | 11.9 | 22,993 | 636 / 3,294 |
| 1,500 staggered | 46 / 3,257 | 0 | 0s | 11.9 | 22,247 | 623 / 862 |
| 1,500 at once | 6,396 / 9,004 | 406 | 102s | 11.9 | 22,994 | 923 / 5,366 |

The median delay was 0s in every run, and no run broke a rule. Between 0% and 2.7% of seats expired unused. Every refusal was `BoardFull`. Retrying every second instead of backing off turned 1,500 players at once into 40,647 updates in the busiest minute.

- **Storage** holds about 250 players deploying at once, or about 1,200 deploying again steadily (4 seats a second). Three more seeds each agreed: none refused at 1,200, a few at 1,350.
- **Conflicts** are not in the model, and they probably come before storage. Updates to one key take turns. Reads from Studio took about 150ms, and an update is a read and a write, so one key may manage only 200 to 400 a minute. The model peaks at 218 for 400 players, so treat a few hundred players per board as unproven until `BoardLive` and live servers have been measured.

### Sharding later

One board per pool is enough until live figures say otherwise. Recommended design:

- **Keys.** Add a shard number to the pool name. Raid ids are unique, so history and reports work unchanged. A raid, its tickets and its reports stay in one shard, so parties stay whole.
- **Choosing.** Publish the number of active shards and keep it at 1 for a small population. Each lobby server has a home shard, from a hash of its JobId. It tries home first, so neighbours meet.
- **Before creating a raid** at home, look for one to join in one other shard, using a copy cached for a few seconds. This needs a join-only option on `allocate`, which does not exist yet.
- **No duplicates.** The board only guarantees one reservation per player within a shard. A lobby must therefore resolve a ticket in one shard before trying another. If that fails, the profile record still allows only one transfer, so the worst case is a wasted seat for 45s.
- **Full.** Try at most two shards per attempt, then back off as below. When all are full the player keeps waiting on the yacht with nothing reserved. Never start a raid outside the board.
- **Shrinking.** Stop allocating to a shard, then drop it after 120s.

Add a shard when any of these lasts 5 minutes: `BoardFull` above 0.5% of requests, a board above 17 KB, more than 5% of updates retried because of conflicts, or a p95 allocation above 1s. Updates to one key run one after another, so conflicts may come before storage: at 5 updates a second and 100ms each, the key is busy half the time.

### Contract for Milestone 4.4.6

**Tickets and retries**

| What the lobby knows | Next step |
|---|---|
| `Reserved` | Travel. If `live` is false, cancel and use a new ticket |
| `Unavailable` | Nothing is held, unless an earlier call for this ticket was `Unknown`. Try again later |
| `Unknown`, or `Fault` with `uncertain` | Repeat the same ticket with the same `issuedAt`, `newRaidId` and party until `BoardCall.settles` |
| Uncertain, and the lobby wants to stop or start again | Cancel the whole ticket until that is confirmed, or wait until 45s after `issuedAt` plus the clock allowance. Only then make a new ticket |
| `BoardFull`, and no earlier try was uncertain | Nothing is held. Back off, then use a new ticket, so that the next reservation gets its full 45s |
| `Spent`, `Expired` | Over. Use a new ticket |
| `AlreadyReserved` | A member still has another ticket. Cancel it first |
| `Contradictory`, `BadRequest`, `RaidIdInUse` | A bug. Log it and stop |

- A new attempt always gets a new ticket and a new `newRaidId`, both GUIDs made on the server.
- After `BoardFull`, back off from 2s, doubling to 15s, with random jitter. Allow one unresolved ticket per party.
- `BoardStore` already repeats failed calls. Do not wrap it in another quick retry loop: pass it the time that is left, and repeat an `Unknown` ticket no faster than every 2s.

**BoardStore** (built, see Stored board)
- Make one per server and pool with `BoardStore.new(BoardStorage.deps(storage), ...)`. Use `Clock.utc` for `issuedAt` and `sentAt`.
- Call `stop` from `BindToClose`, then cancel what is still held.
- Read `metrics` for board size, `BoardFull`, conflicts and delays. These are the sharding triggers.

**Matchmaker** (built, see Searching)
- Make one per lobby with every playable store. `played` is `ProfileService.played`, `id` a new GUID, and the clocks are those of `BoardStorage.deps`. Never pass on users or histories that came from a client.
- Call `take` when a request is `Reserved`. Then begin the raid in each profile and offer it, with the reservation's `arriveBy` as the end of the offer, not 45s from then. Teleport only players whose offer is confirmed.
- The raid id is also the `TeleportOptions.ReservedServerId` and the `cycleId`, so the board needs no access codes. `RaidHistory` depends on `cycleId` being the raid id.
- For every player whose offer or teleport failed, take the offer back and call `failed` with the reservation's `requestId` and their UserId. The two are independent, so do both. Never cancel the ticket as a whole.
- Call `leave` from `PlayerRemoving` and `close` from `BindToClose`, at the same time as the profiles are released.
- Members are accepted one by one. If one arrives and another does not, the first plays on alone. The other returns to the yacht and may be sent to the same raid later, because they never entered it.

**Raid gateway**: implement `RaidGateway.Gateway` and pass it in `Bootstrap`
- `claim`: `PrivateServerId` shows which raid this is, but it stays the same when Roblox starts another server for it, so it does not prove that this job owns the raid. `cycleOwner` needs its own durable proof. Refuse VIP servers (`PrivateServerOwnerId` is not 0). `JobId` is empty in Studio.
- `identify`: read the transfer from the server's own records. Teleport data can be changed by the client. The board's `Admissible` answer has no party size, but reports need one, so the transfer must carry it.
- `accept`: take over the transfer. `ProfileService` can only load as a lobby, which would cancel it, so a raid-side load has to be written.
- `prepare`, `play`: the spawn and character steps of `RaidDeploy`, with the `RaidStates` entry and `RaidExit.watch`.
- `enter`: `ProfileTransfer.enter` with the `startedAt` it is given. Return true only once it is saved.
- `abandon`: may run after the player left during `play`, so settle only if `RaidExit` has not.
- Also needed: `LobbyService` deploying through `Matchmaker`, the return to the yacht, and real places in `Places.luau`.
- A second destination needs `Configs/Destination` to choose by place. It always returns the resort now.

## Arrival points

`SpawnConfig` holds every distance and weight. The map has 23 points: `Spawns.Beach` and 22 parts tagged `SpawnPoint`.

- **Never used:** within 45 studs of an opponent or of another held point, within 70 studs of an opponent who has a clear view of the head or chest, within 120 studs of any extraction this raid has, blocked or without ground, or used in the last 10s.
- **Preferred:** far from opponents and extractions, unseen, with solid cover close by, near loot and not used recently, plus a small random share.
- **Reservations.** `SpawnService.reserve` never yields, so simultaneous deployments get different points. The point is held until the player arrives, leaves or fails to deploy, and is checked again once the character has loaded.
- **Nowhere safe.** Deployment retries every second for 12s, then returns the player to the yacht with everything restored (`NoSafeSpawn`). It never lowers the safety limits.
- **Beginners** (`raidsStarted == 0`) get the beach facing the yacht. If it is unsafe, they get the safe point nearest their suitcase.
- **Routes** to loot and to every extraction are checked by pathfinding when the map is built, not at runtime.
- **Squads.** The caller supplies the list of opponents, so squad members can be left out of it later. Placing a squad together still needs a group reservation.

## Loot

60 shared containers: Beach 5, BeachClub 5, Reception 4, Hotel 6, Shops 5, Villas 8, Gardens 8 (with the spa), Maintenance 11 (with staff quarters), Tunnels 3, Marina 5. That is 5 each for 12 players with 6 bag slots, so a full raid stays contested. Each always holds one item, whatever the population. `LootTable` rolls a rarity first (base 55/27/12/5/1, with overrides per location), then an item of that rarity from the location's pool of the 26 valuables. A rarity missing from a pool has no chance there.

- **Contents** are rolled on the server from a private seed, on the first valid request of each shared raid. They are sent to nobody until claimed, and unclaimed loot is never saved.
- **Claims.** `OpenContainer` carries only a container id and the `raidId`. The server checks the phase, the shared raid, the `raidId`, the container, distance and life, then adds the item before marking the container as claimed. A full bag uses nothing up.
- **Obstruction.** `Shared/Reach` casts rays from the chest and eyes to the container, and over low cover. Walls, floors and terrain block. Non-colliding decor, invisible guards, characters and the container itself do not. The server refuses with `Obstructed`. Clients run the same rule only to hide prompts, by changing `MaxActivationDistance`, because the server owns `Enabled`. The radio uses it too. Boarding zones do not need it: they are open areas with a height limit.
- **Opened containers** lose their lid and prompt on the server, so every client sees it. They refill when the shared raid ends.
- **Starter suitcase.** The coral suitcase holds one gold watch for each player's first raid only, tracked by the saved `raidsStarted`. Reaching the arrival point uses up that raid, so a player who dies or leaves without opening it does not get another. A failed deployment does not count.

## Items and ownership

Occupation (who you are) and equipment (what you carry) are separate. Item instances are `{ uid, itemId, ownership }`; names, values and categories come from `Configs/Items`.

| Ownership | Meaning |
|---|---|
| `Personal` | In the stash, or reserved from the loadout for the active raid |
| `Loaner` | Free recovery loadout, issued on every deployment. Cannot be insured or banked. Removed at raid end |
| `Scavenged` | Found this raid. Uses a bag slot. Becomes `Personal` if kept |

- `Inventory.beginRaid` moves the loadout out of the stash, so an item is never in both places. The stash is uncapped.
- Insurance is a mark on one carried item, so replacing it moves nothing. A nil uid insures the most valuable eligible item.
- The choice is saved in the raid reservation before the player sees it confirmed. Until then the previous item stays protected. Changes are limited to one every 2s, and an unchanged choice writes nothing.
- A full bag rejects the find and leaves the container unclaimed.
- **Stash screen.** Read-only. `OpenStash` works only on the yacht and answers with `StashUpdated`: item counts from the last write the store confirmed (`ProfileService.confirmed`), not from memory. It is never part of `RaidStateUpdated`. An open stash asks again when the last raid is confirmed.
- `Inventory.selectLoadout` has no remote or screen yet, because players cannot obtain personal equipment yet.

## Settlement

| Outcome | Personal equipment | Finds | Insured item |
|---|---|---|---|
| `Extracted` | Kept | Banked | Kept or banked |
| `Died` | Lost | Lost | Kept |
| `MissedExtraction` | Lost | Lost | Kept |
| `DeployFailed` | Restored | None | None |
| `Shutdown` | Restored as committed at deployment | Discarded | Kept |

- Disconnects, shutdowns and crashes are covered under Persistence.

## Payout safety

1. Transport: `RequestGuard` replays results for repeated `requestId`s.
2. Items: each `uid` is created once on the server. Each container pays once per shared raid, and the starter suitcase once per player.
3. Raids: `Inventory.settle` needs the active `raidId` and clears the raid. The first of extraction, death, the deadline or shutdown wins; later calls do nothing.
4. Saves: the items, statistics and settled raid id change in one write. A raid id that has settled cannot start or settle again.

Handlers that grant anything must not yield between check and write. Insurance yields, so it checks the raid again after its save.

## Persistence

Native `DataStoreService:UpdateAsync`, no dependencies. ProfileStore was considered. It documents no success result for an individual save, no way to simulate failures, and it ends sessions itself at shutdown. This design needs all three under its own control: results wait for a confirmed save, and a disconnect has to be told apart from a shutdown before the last save.

| Module | Job |
|---|---|
| `Profile` | One player's data in memory. Settlement and crash recovery |
| `ProfileSchema` | Saved form, migrations, validation. Pure |
| `ProfileUpdate` | One atomic change to one record, with bounded retries. Reports whether a failed write may still have landed |
| `ProfileSession` | Lock, claim, revision and write order for one saved profile. Storage and clock are passed in |
| `TransferRules` | Who may claim, accept, cancel or recover a saved record. Pure, and run again on every `UpdateAsync` attempt |
| `ProfileTransfer` | Moves a profile between a lobby and a raid server. No live callers yet |
| `ProfileStorage` | Chooses the store. The only module that uses `DataStoreService` |
| `ProfileService` | Loads, autosaves and releases each player's profile |
| `Departure` | Decides between disconnect and shutdown |

**Stores.** Only the development place in `Places.luau` is configured. Live development servers use `Profiles_Dev` and Studio uses `Profiles_Studio`, both keyed `User_<UserId>`. Any other published place gets errors, so nobody can deploy there until a production store is chosen. A local file with no universe keeps profiles in memory and warns.

**Record.** `{ data, revision, writer, claim, lock = { id, renewedAt }, transfer, admission, cancelled, played }`. The last four are optional: see Handoff. `claim` is missing from records saved before 4.4.2A, which load normally. `data` holds the version, currency, occupation, statistics, stash, loadout, the last 20 settled raid ids, and `raid = { raidId, committed, insured }` during a raid. Uninsured finds and loaned items are never saved while a raid is active.

**Ownership.** Each load has a unique session id. Claiming the lock, migrating and recovering an old raid are one atomic write. That write also saves a `claim`, a GUID made on the server for every call, so two sessions that share an id are told apart and only the newest is valid. Every later write checks inside `UpdateAsync` that the record still holds its claim. If not, the write is cancelled and the player is kicked. Unlocking removes the claim, so nothing written afterwards can be confirmed. A lock expires 150s after its last renewal, and every save renews it.

**Handoff.** Built and tested in Milestones 4.4.2 and 4.4.2A, but nothing calls it: every raid still runs in the server the player joined.

| Step | One write does | Lock afterwards |
|---|---|---|
| `offer` | Reserves the equipment and adds `transfer` | None |
| `accept` | Replaces `transfer` with `admission`, `entered = false` | Raid server |
| `enter` | Sets `entered` and adds the raid to `played`. Must be confirmed before control, loot or insurance | Raid server |
| `cancel`, or loading on a yacht | Removes `transfer`, restores the equipment, remembers the id in `cancelled` | Lobby |
| Settlement | Removes `admission` | As for any save |

- Accept and cancel compete for the same record, so only one can win. Neither waits for a lock to expire.
- A crash before `entered` recovers as `DeployFailed`, after it as `Shutdown`.
- A save that finds its own unanswered offer closes the session instead of overwriting it. Every save carries over record fields it does not change.
- A record whose ownership fields are malformed or contradict each other is refused and left alone, also by unlocking.
- **Sealing.** An offer seals the profile in the same step that copies it. `Inventory` then refuses finds, insurance and settlement, even through references taken earlier, and `ProfileService.get` returns nil. Fields outside `holdings` are protected only by `get`, so do not keep a profile across a yield to change them. The seal is lifted when the offer certainly failed, or when a later save lands, because then the offer never can. Finding no offer in the record is not enough: a request without an answer may still land.
- **After a failed offer** the caller repeats the same offer, or commits and then settles `DeployFailed` if `get` returns the profile. An autosave also resolves the doubt. If the offer had landed, the session closes and `cancel` takes it back.
- **Raids played.** `played` holds `{ raidId, expiresAt }` for the last raids entered, 16 at most, about 1.3 KB. Only `enter` changes it, so offers, acceptances, failed teleports and Combined raids never count. It costs no extra request. It is kept beside `data` because servers from 4.4.2 on carry over record fields they do not know, but drop unknown fields of `data`. So no new schema version is needed. Servers older than 4.4.2 drop it, like the handoff itself.
- An entry that lands without an answer, and is then settled as `DeployFailed`, stays in `played`. The player avoids that raid for up to 105s, which is the safe side.
- **Entry without an answer** is not confirmed. Repeat it, or settle as `DeployFailed`. A crash in between recovers under either label with the same items, because nothing can be insured before entry is confirmed. No extra request is spent on telling the labels apart.

**Before anything calls the handoff.** None of this is built or proven yet:

- **Rollout.** Servers older than 4.4.2 drop the handoff fields and recover the raid as `Shutdown`. Items stay safe, but the deployment and the cancellation evidence are lost. A new schema version prevents this, because older servers refuse the record and write nothing. It is not raised yet: it would lock players out of older servers and rule out a rollback, for a feature nothing uses. Order: (1) release this layer and restart all servers; (2) release an empty migration together with the integration, with offers switched off; (3) confirm that no older server is left; (4) switch offers on. To roll back, switch offers off, wait until open offers have expired and raids have settled, and never go below the version from step 2.
- **Clock skew.** Lock expiry, offer expiry and `StaleClaim` compare `os.time()` between servers. A load from a server whose clock runs ahead can cancel a newer offer, which returns the equipment but loses the deployment. A clock 150s ahead can take a live lock, and the old owner is then fenced off. Measure the skew between live servers. If it matters, compare a counter in the record instead of times.
- **Budget and contention.** Test 12 players deploying at once against the real store, including a new raid server, whose request budget starts small, and throttling. Log `GetRequestBudgetForRequestType` and spread acceptances out if needed.
- **Identifiers.** Session, transfer and raid ids must be new GUIDs made on a server for each attempt. Never build them from a player or cycle, and never read them from a client or teleport data.
- **Cycle ownership.** `cycleOwner` must be server-side evidence of which JobId runs the cycle. Without it every acceptance is refused as `CycleUnproven`.
- **Raid-side loading.** `ProfileService` can only load as a lobby, which cancels an offer. A raid server needs its own load that accepts and adopts the session for autosave and release.
- **Entry before authority.** Control, loot and insurance wait for `ProfileTransfer.enter` to return true. The store refuses early insurance, but only the caller can hold back control and loot.
- **Real failures.** Crashes, lost teleports and slow responses have only been simulated. Test them with separate live servers, including whether a late `UpdateAsync` ever replaces a newer record.

**Writes.** One at a time per profile, in order. Each has its own revision within the claim. Only a record with exactly that claim and revision, or the offer itself, proves that a write landed. Five attempts, with backoff from 0.5s to 4s plus jitter. A bug inside a write is not retried and makes the profile invalid. Autosave runs every 30–45s, at random per player. Data is validated before every write, and invalid data is never written. An unexpected error in one write cannot block the next.

**Loading.** A failed load, damaged data or a newer schema version never produces an empty profile and writes nothing. The lobby shows loading, waiting for another session, or a retry button. Deploy stays blocked until the profile is owned.

**Invalid data.** Never retried. If a loaded profile becomes invalid, it stops being usable, the player is asked to rejoin, and the last valid save is kept and unlocked. If saved data cannot be read, the lobby says so and Deploy stays blocked. Logs name the session id, which is the record's `writer`, not the player.

**Leaving.** The profile stays in memory until its final save is confirmed, another server owns it, or 5 minutes pass. Retries back off from 2s to 30s. A quick rejoin to the same server waits for that save. At shutdown all profiles are released side by side with one 25s deadline. Any waiting retry wakes at once, and later ones wait 1s at most.

**Schema changes.** Append to `MIGRATIONS` in `ProfileSchema`. The version follows from its length. Do not remove an item definition that players may own without migrating it: profiles with unknown items are refused.

### Failure policy

| Event | Result |
|---|---|
| Reservation not confirmed | Deployment fails and the equipment is restored |
| Raid result not confirmed | Shown as "not saved yet" and retried every 5s. Items are listed as saved, and appear in the stash, only once confirmed |
| Disconnect mid-raid | `Died` (provisional) |
| Disconnect while deploying | `DeployFailed` |
| Insurance not confirmed | Refused, and the previous choice is saved again |
| Server shutdown | `Shutdown`: equipment and the insured item kept, other finds discarded |
| Server crash, or the last save never landed | Treated as `Shutdown` on the next load, once the lock expires |

`PlayerRemoving` and `BindToClose` can run in either order, so a mid-raid departure waits up to 5s for a shutdown notice before it counts as a disconnect. `CloseReason.ServerEmpty` means the last player left by choice, so it still counts as a disconnect.

A character can also be removed before `PlayerRemoving` fires. Only `Humanoid.Died` counts as a death straight away. A removed character waits 1s, and if the player is leaving by then, the departure rules decide. `PlayerExitReason` is not used, because it cannot reliably tell a disconnect from a shutdown.

### Known limits

- A lost connection, a client crash and quitting on purpose look the same to the server. All count as death.
- If players are removed more than 5s before the shutdown notice, the raid settles as a death.
- A death that could not be saved before the server stopped is recovered as a shutdown, which gives equipment back. This favours the player on purpose.
- After a server crash, uninsured finds are lost, and the player may wait up to 150s to load.
- If a replacement was being saved when the server crashed, either the old or the new item may be the protected one, never both.
- If the store stays down for 5 minutes after a player leaves, or for the whole shutdown, their last confirmed save stands.
- Statistics and other changes since the last confirmed save are lost in a crash.

## Tests

Specs live in `tests/*.spec.luau` and use plain `assert`. Start a playtest, switch to the server view and run this in the command bar (or through Studio MCP on the Server data model):

```lua
require(game:GetService("ServerStorage").Tests).run()
```

It prints each failure and a total, and returns the report. Use a playtest, because edit mode caches old module versions. Restart `rojo serve` after changing `default.project.json`.

Persistence specs use `tests/FakeStore.luau`, a simulated store with a manual clock, scripted failures and contention. It counts committed writes apart from requests, and can drop a write and deliver it late. All its servers share one clock, and it has no request budget. `Fencing` covers obsolete sessions and lost answers, `HandoffSeal` changes during an offer. `Lifecycle`, `Insurance`, `RaidCycle`, `Expiry`, `Boarding`, `Extraction`, `ExtractBoarding`, `Loot`, `Spawn`, `Stash` and `Markers` specs use `tests/FakeServer.luau`, which runs a cloned copy of the real services on that store. `ProfileDamage` loads malformed profiles through both and checks that the record is left as it was. `RaidBoard`, `RaidBoardReport`, `RaidBoardLate`, `RaidBoardRetry`, `RaidRanking` and `RaidBoardSchema` specs cover the matchmaking rules. `RaidBoardFuzz` runs seeded random operations and checks every rule after each. `RaidBoardSim` plays whole populations through `tests/BoardSim.luau` and prints the figures. They are a model with assumed travel and play times, not performance measurements. `BoardStore`, `BoardStoreFailure` and `BoardStoreLimits` specs run several servers on `tests/FakeMemory.luau`, a simulated hash map with latency, versions, expiry, lost answers and late writes. `BoardStoreFuzz` runs lobbies and raid servers on it with random faults and clocks a second apart, and checks that nothing the store called over ever returns. `Matchmaker`, `MatchCancel`, `MatchClose` and `MatchUncertain` specs run lobbies from `tests/MatchHelpers.luau` on that board. `MatchHistory` covers the saved history. `MatchJourney` takes one player through search, handoff, raid and return with failures at every step, and compares items and history. `MatchFuzz` runs whole populations through `tests/MatchSim.luau`. `ServerRole`, `Bootstrap` and `Lobby` specs cover roles and what each one starts. `RaidLifecycle` and `DedicatedCycle` cover the rules of a dedicated raid. `RaidServer`, `RaidServerFailure` and `RaidServerPlay` run a whole raid server through `tests/RaidHelpers.luau`, with reservations made by a real `BoardStore` on `FakeMemory` and a scripted gateway. None of these specs touch real data stores or the running game. `Reach` specs build temporary parts and terrain 3,000 studs up and remove them. `Countdown` specs run the client refresh loops in real time on detached UI. Simulated failures print warnings, which are expected.

Studio playtests save to `Profiles_Studio`. To use a separate profile, set the string attribute `TestProfileId` on `ServerStorage` before pressing Play, and remove it afterwards. Each player in a multi-client test gets their own profile under that id. A new id is a new player, so nothing ever needs clearing. The output shows the item and raid counts of each profile as it loads.

## Studio contract

- `workspace.Spawns.Beach`, `workspace.Landmarks.Yacht`, `workspace.Extracts.<marker>`: any Part or Model. An extraction's pivot is the centre of its zone, on the ground.
- Optional parts inside an extraction: `Beacon` (a lamp), `StatusBoard` (with TextLabels) and `Radio`, tagged `ExtractRadio`, with string attribute `ExtractId` and a `ProximityPrompt`.
- `workspace.Spawns.*` parts tagged `SpawnPoint`, with string attributes `SpawnId` and `Area`. The front face is where the player looks.
- Containers tagged `LootContainer`, with string attributes `ContainerId` (unique) and `Location` (a `LootTable` pool), a `ProximityPrompt` inside and an optional `Lid` part.
- The starter suitcase is tagged `CoralSuitcase`, with string attribute `SuitcaseId` and a `ProximityPrompt` inside.
- Optional sounds: `SoundService.RaidCues.ClaspClick`, `SoundService.RaidCues.PouchSnap`.
- The blockout builder in `tools/blockout` (outside the Rojo runtime project) generates all of the above, plus the island terrain and level geometry. To rebuild it, see `tools/README.md`.

## Known limits of deployment, spawns, loot and the map

As of Milestone 4.3.1. Persistence limits are listed above.

- **Streaming** has only been tested with simulated slow and failed requests, not on a poor connection.
- **Spawns.** Two pairs of points can see each other: Beach and Forecourt (118 studs), and CourtyardWest and StaffDormitory (166). Neither beach point has hard cover.
- **Load.** 12 players have only been simulated. The largest multiplayer test used two Studio clients.
- **Movement is not verified.** Clients own their character physics, so a cheat can teleport into a zone or to a radio. Boarding time, visibility to others and one settlement per raid still apply. The server checks positions, not how a player got there.
- **Server stalls.** Movement and deaths during a stall are only seen when it ends. A boarding that finished during one is judged by the last check before it, or by the current position when there was none. A death that happened in the stall, just before boarding finished, can count as an extraction. No movement history is kept.
- **Rooftop.** It has one stair, so it can be camped.
- **Service dock** lies on the sheltered route to Pier 3, about 93 studs from it. Playtest whether one group can control both.
- **Rollback.** A server without the Milestone 4.2.2 items rejects a profile that holds one, so do not roll back after release.
- **Devices.** Tunnel traversal, loot, extraction and redeployment passed on an iPhone 17 Pro, before the last canopy and vine corrections. Those were confirmed visually afterwards. Frame rate and memory have not been measured on any phone, and no low-end device has been tried.
- **Performance.** Desktop frame time in Studio was unchanged, but CPU and GPU times and triangle counts rose over the audit baseline and the cause is not known. Measured before the last corrections, which only shortened vines and thinned one slab.
- **Tooling.** CI enforces builds, analysis, lint and formatting but does not run the Studio tests. Selene uses a hand-kept Roblox global list (`DEVELOPMENT.md`).
- **Cosmetic.** Deferred foliage intersections are listed in `ART_BACKLOG.md`.

## Not built yet

- A production data store. Currency is saved but nothing grants it.
- Deletion on request: register the `User_{UserId}` key template for each store in Creator Hub before launch.
- Squad spawning. Loot amounts that scale with population.
- Weather, disaster effects and teleporting. Matchmaking has rules, storage and a search, and raid servers have a lifecycle, but nothing connects them in a live game. Extraction vehicles, their sounds and cinematics: only signs and lamps exist. Timeline events only show messages.
- The guard and its telegraphed patrol, combat and hit validation.
- Final art for the resort (only a blockout exists), the yacht interior, loadout screen, occupation choice, crew, repairs, the shop.
- Server-side movement checks. WalkSpeed is set on the humanoid, which the client can override.
- Automated tests for remotes, characters and most of the client.
