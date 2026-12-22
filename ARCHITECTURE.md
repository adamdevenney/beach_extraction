# Architecture: first-raid vertical slice

GDD.md governs design and CLAUDE.md governs working rules. This file describes what is implemented.

## Layout (Rojo, `default.project.json`)

| Source | Studio location | Contents |
|---|---|---|
| `src/shared` | `ReplicatedStorage.Shared` | `Types`, `Remotes`, `Configs/Items`, `Configs/Occupations`, `Configs/LootTable`, `Configs/RaidConfig`, `Configs/SpawnConfig` |
| `src/server` | `ServerScriptService.Server` (Script) | `init.server.luau`, `Services/*` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` (LocalScript) | `init.client.luau`, `Controllers/HudView`, `Controllers/BagView`, `Controllers/CameraView`, `Controllers/RaidClock`, `Controllers/Messages`, `Controllers/LootView` |
| `tests` | `ServerStorage.Tests` | Test runner and `*.spec` modules. Never replicated to players |

The client is nested under `Client`. A folder containing `init.client.luau` becomes a LocalScript, and `StarterPlayerScripts` itself can't be turned into one.

## Rules

- `--!strict` on every module. Each file stays under 300 lines and starts with a 2-line header comment.
- Remotes are created and looked up only through `Shared/Remotes.luau`.
- The client owns input and feedback. The server owns hits, ownership, loot, extraction, unlocks and purchases.
- Occupation stats, loot odds, the recovery loadout and the insured slot are the same for every player. They are never sold.

## Server services

- **RaidService**: per-player state machine, boarding and requests.
- **RaidDeploy**: one deployment, from saving the reservation to standing in the raid, and how it fails.
- **RaidCycle**: the raid shared by the server: clock, admission, capacity and timeline events.
- **RaidExit**: every way a raid ends. Picks the outcome, never the item result, and waits for the save.
- **Clock**: time, scheduling and random spread, so tests can replace them.
- **CharacterService**: loads, places and removes raid characters. Players outside a raid have no character.
- **Inventory**: one player's stash, loadout and active raid items. Every ownership change goes through it.
- **Settlement**: pure rules that turn a raid inventory and an outcome into kept, banked and lost items.
- **LootService**: contents of each shared raid, claims and the insurance request.
- **LootWorld**, **SpawnWorld**: read containers and arrival points from the map. They hold no rules.
- **SpawnService**: scores and reserves arrival points.
- **RequestGuard**: per-player `requestId` cache. A resent request replays its result and never runs twice, even while the first is still saving.
- **RaidStates**: the current lifecycle state of each player and the messages that show it.
- **Profile**, **ProfileSchema**, **ProfileSession**, **ProfileStorage**, **ProfileService**, **Departure**: see Persistence.
- **WorldQuery**: read-only lookups for characters and named landmarks.

The client side has `init.client.luau`, which handles input, requests and feedback, plus `Controllers/HudView` (layout and palette), `Controllers/BagView` (carried items and insurance), `Controllers/RaidClock` (countdown), `Controllers/Messages` (player-facing text), `Controllers/LootView` (container prompts) and `Controllers/CameraView` (temporary lobby shot and the handover to the gameplay camera).

## Raid flow (per player)

```
Yacht ──Deploy──▶ Deploying ──spawned──▶ Looting ──StartExtract @ Pier 3──▶ Boarding ──5s──▶ Settling ──saved──▶ Results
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
| 50s | Pier 3 marker revealed | by 60s |
| 2–4 min | Extraction | 2–4 min |

### Streaming before arrival

`CharacterService.stream` calls `RequestStreamAroundAsync` and waits at most 5s, always leaving 5s of the 20s timeout for the character.

- A slow or failed request only logs a warning and deployment continues. Finishing does not prove that everything arrived, so `PauseOutsideLoadedArea` still protects a client standing on missing ground.
- After every wait the deployment stops if its state is no longer the player's current one. A timeout restores the reservation, and a character that turns up later is removed.
- The arrival point is checked again after loading. If it changed, the new area is requested without waiting.
- The player has no character while waiting, so a cinematic can later play there. It must not extend the timeout.

## Destinations

`Configs/Destination` returns the destination this place runs, currently `Destinations/Resort`: extraction names, curated first-raid spawn, arrival landmark and loot pools. Services take map names only from there. Every extraction affects spawning, but boarding and the marker still use the first one. Some player messages in `RaidConfig` and the client still say "Pier 3".

## Shared raid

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
- **Order at the deadline.** Boarding must be able to finish by the deadline, otherwise it is refused as `TooLate`. Boarding that finished in time wins over a later death, disconnect, removed character or expiry, even if its timer runs late. The player must have been alive at that moment and last seen at the pier. Otherwise a death that happened first stays a death, and everyone else gets `MissedExtraction`.
- **Clients.** The raid is part of `RaidStateUpdated`, so new arrivals get the current deadline. The countdown runs locally. `RaidEvent` is sent once per event to players in play. Yacht players are told only when admission changes.

For reserved servers, matchmaking would replace the choice of raid in `RaidService.deploy`. For now a blocked player is told to wait.

## Arrival points

`SpawnConfig` holds every distance and weight. The map has 23 points: `Spawns.Beach` and 22 parts tagged `SpawnPoint`.

- **Never used:** within 45 studs of an opponent or of another held point, within 70 studs of an opponent who has a clear view of the head or chest, within 120 studs of any extraction, blocked or without ground, or used in the last 10s.
- **Preferred:** far from opponents and extractions, unseen, with solid cover close by, near loot and not used recently, plus a small random share.
- **Reservations.** `SpawnService.reserve` never yields, so simultaneous deployments get different points. The point is held until the player arrives, leaves or fails to deploy, and is checked again once the character has loaded.
- **Nowhere safe.** Deployment retries every second for 12s, then returns the player to the yacht with everything restored (`NoSafeSpawn`). It never lowers the safety limits.
- **Beginners** (`raidsStarted == 0`) get the beach facing the yacht. If it is unsafe, they get the safe point nearest their suitcase.
- **Routes** to loot and to the extraction are checked by pathfinding when the map is built, not at runtime.
- **Squads.** The caller supplies the list of opponents, so squad members can be left out of it later. Placing a squad together still needs a group reservation.

## Loot

60 shared containers: Beach 5, BeachClub 5, Reception 4, Hotel 6, Shops 5, Villas 8, Gardens 8 (with the spa), Maintenance 11 (with staff quarters), Tunnels 3, Marina 5. That is 5 each for 12 players with 6 bag slots, so a full raid stays contested. Each always holds one item, whatever the population. `LootTable` rolls a rarity first (base 55/27/12/5/1, with overrides per location), then an item of that rarity from the location's pool of the 26 valuables. A rarity missing from a pool has no chance there.

- **Contents** are rolled on the server from a private seed, on the first valid request of each shared raid. They are sent to nobody until claimed, and unclaimed loot is never saved.
- **Claims.** `OpenContainer` carries only a container id and the `raidId`. The server checks the phase, the shared raid, the `raidId`, the container, distance and life, then adds the item before marking the container as claimed. A full bag uses nothing up.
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
| `ProfileSession` | Lock, revision, retries and write order for one saved profile. Storage and clock are passed in |
| `ProfileStorage` | Chooses the store. The only module that uses `DataStoreService` |
| `ProfileService` | Loads, autosaves and releases each player's profile |
| `Departure` | Decides between disconnect and shutdown |

**Stores.** Only the development universe (`DEV_UNIVERSE_ID` in `ProfileStorage`) is configured. Live development servers use `Profiles_Dev` and Studio uses `Profiles_Studio`, both keyed `User_<UserId>`. Any other published experience gets errors, so nobody can deploy there until a production store is chosen. A local file with no universe keeps profiles in memory and warns.

**Record.** `{ data, revision, writer, lock = { id, renewedAt } }`. `data` holds the version, currency, occupation, statistics, stash, loadout, the last 20 settled raid ids, and `raid = { raidId, committed, insured }` during a raid. Uninsured finds and loaned items are never saved while a raid is active.

**Ownership.** Each load has a unique session id. Claiming the lock, migrating and recovering an old raid are one atomic write. Every later write checks inside `UpdateAsync` that this session wrote last. If not, the write is cancelled and the player is kicked. A lock expires 150s after its last renewal, and every save renews it.

**Writes.** One at a time per profile, in order. Each has a revision, so repeating a write that may already have landed changes nothing. Five attempts, with backoff from 0.5s to 4s plus jitter. Autosave runs every 30–45s, at random per player. Data is validated before every write, and invalid data is never written. An unexpected error in one write cannot block the next.

**Loading.** A failed load, damaged data or a newer schema version never produces an empty profile and writes nothing. The lobby shows loading, waiting for another session, or a retry button. Deploy stays blocked until the profile is owned.

**Invalid data.** Never retried. If a loaded profile becomes invalid, it stops being usable, the player is asked to rejoin, and the last valid save is kept and unlocked. If saved data cannot be read, the lobby says so and Deploy stays blocked. Logs name the session id, which is the record's `writer`, not the player.

**Leaving.** The profile stays in memory until its final save is confirmed, another server owns it, or 5 minutes pass. Retries back off from 2s to 30s. A quick rejoin to the same server waits for that save. At shutdown all profiles are released side by side with one 25s deadline, and any waiting retry wakes at once.

**Schema changes.** Append to `MIGRATIONS` in `ProfileSchema`. The version follows from its length. Do not remove an item definition that players may own without migrating it: profiles with unknown items are refused.

### Failure policy

| Event | Result |
|---|---|
| Reservation not confirmed | Deployment fails and the equipment is restored |
| Raid result not confirmed | Shown as "Not saved yet" and retried every 5s. Items are listed as banked only once saved |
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

Persistence specs use `tests/FakeStore.luau`, a simulated store with a manual clock, scripted failures and contention. `Lifecycle`, `Insurance`, `RaidCycle`, `Expiry`, `Boarding`, `Loot` and `Spawn` specs use `tests/FakeServer.luau`, which runs a cloned copy of the real services on that store. They never touch real data stores or the running game. Their simulated failures print warnings, which are expected.

Studio playtests save to `Profiles_Studio`. To use a separate profile, set the string attribute `TestProfileId` on `ServerStorage` before pressing Play, and remove it afterwards. Each player in a multi-client test gets their own profile under that id. A new id is a new player, so nothing ever needs clearing. The output shows the item and raid counts of each profile as it loads.

## Studio contract

- `workspace.Spawns.Beach`, `workspace.Landmarks.Yacht`, `workspace.Extracts.Pier3`: any Part or Model.
- `workspace.Spawns.*` parts tagged `SpawnPoint`, with string attributes `SpawnId` and `Area`. The front face is where the player looks.
- Containers tagged `LootContainer`, with string attributes `ContainerId` (unique) and `Location` (a `LootTable` pool), a `ProximityPrompt` inside and an optional `Lid` part.
- The starter suitcase is tagged `CoralSuitcase`, with string attribute `SuitcaseId` and a `ProximityPrompt` inside.
- Optional sounds: `SoundService.RaidCues.ClaspClick`, `SoundService.RaidCues.PouchSnap`.
- The blockout builder in `tools/blockout` (outside the Rojo runtime project) generates all of the above, plus the island terrain and level geometry. To rebuild it, see `tools/README.md`.

## Known limits of deployment, spawns, loot and the map

As of Milestone 4.2.2. Persistence limits are listed above.

- **Streaming** has only been tested with simulated slow and failed requests, not on a poor connection.
- **Spawns.** Two pairs of points can see each other: Beach and Forecourt (118 studs), and CourtyardWest and StaffDormitory (166). Neither beach point has hard cover.
- **Load.** 12 players have only been simulated. The largest multiplayer test used two Studio clients.
- **Extraction.** Boarding and the marker use the first extraction only, and some messages still say "Pier 3".
- **Rollback.** A server without the Milestone 4.2.2 items rejects a profile that holds one, so do not roll back after release.
- **Devices.** Tunnel traversal, loot, extraction and redeployment passed on an iPhone 17 Pro, before the last canopy and vine corrections. Those were confirmed visually afterwards. Frame rate and memory have not been measured on any phone, and no low-end device has been tried.
- **Performance.** Desktop frame time in Studio was unchanged, but CPU and GPU times and triangle counts rose over the audit baseline and the cause is not known. Measured before the last corrections, which only shortened vines and thinned one slab.
- **Tooling.** No strict Luau type-check has been run, because no analyser is installed.
- **Cosmetic.** Deferred foliage intersections are listed in `ART_BACKLOG.md`.

## Not built yet

- A production data store, and a stash screen. Currency is saved but nothing grants it.
- Deletion on request: register the `User_{UserId}` key template for each store in Creator Hub before launch.
- Squad spawning. Loot amounts that scale with population.
- Weather, disaster effects, further exits, matchmaking and teleporting. Timeline events only show messages.
- The guard and its telegraphed patrol, combat and hit validation.
- Final art for the resort (only a blockout exists), the yacht interior, stash and loadout screens, occupation choice, crew, repairs, the shop.
- Server-side movement checks. WalkSpeed is set on the humanoid, which the client can override.
- Automated tests for remotes, characters and the client.
