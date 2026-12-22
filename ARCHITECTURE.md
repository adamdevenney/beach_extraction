# Architecture: first-raid vertical slice

GDD.md governs design and CLAUDE.md governs working rules. This file describes what is implemented.

## Layout (Rojo, `default.project.json`)

| Source | Studio location | Contents |
|---|---|---|
| `src/shared` | `ReplicatedStorage.Shared` | `Types`, `Remotes`, `Configs/Items`, `Configs/Occupations`, `Configs/LootTable` |
| `src/server` | `ServerScriptService.Server` (Script) | `init.server.luau`, `Services/*` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` (LocalScript) | `init.client.luau`, `Controllers/HudView`, `Controllers/BagView`, `Controllers/CameraView` |
| `tests` | `ServerStorage.Tests` | Test runner and `*.spec` modules. Never replicated to players |

The client is nested under `Client`. A folder containing `init.client.luau` becomes a LocalScript, and `StarterPlayerScripts` itself can't be turned into one.

## Rules

- `--!strict` on every module. Each file stays under 300 lines and starts with a 2-line header comment.
- Remotes are created and looked up only through `Shared/Remotes.luau`.
- The client owns input and feedback. The server owns hits, ownership, loot, extraction, unlocks and purchases.
- Occupation stats, loot odds, the recovery loadout and the insured slot are the same for every player. They are never sold.

## Server services

- **RaidService**: per-player state machine, deployment, timers, death, extraction and results. Picks the outcome, never the item result.
- **CharacterService**: loads, places and removes raid characters. Players outside a raid have no character.
- **Inventory**: one player's stash, loadout and active raid items. Every ownership change goes through it.
- **Settlement**: pure rules that turn a raid inventory and an outcome into kept, banked and lost items.
- **LootService**: suitcase claims and the insurance request.
- **RequestGuard**: per-player `requestId` cache. A resent request replays its result and never runs twice.
- **ProfileService**: raid and extract counts, and the player's holdings. In memory only for now.
- **WorldQuery**: read-only lookups for characters and named landmarks.

The client side has `init.client.luau`, which handles input, requests and feedback, plus `Controllers/HudView` (layout and palette), `Controllers/BagView` (carried items and insurance) and `Controllers/CameraView` (temporary lobby shot and the handover to the gameplay camera).

## Raid flow (per player)

```
Yacht ──Deploy──▶ Deploying ──spawned──▶ Looting ──StartExtract @ Pier 3──▶ Boarding ──5s──▶ Results
  ▲                   │                     └──────── death / removed character / disconnect ─────▶ Results
  ├──── failed or 15s timeout ◀──┘
  └──────────────── ReturnToYacht ◀── Results
```

Joining enters `Yacht`; nothing deploys automatically. Deploy uses `Occupations.DEFAULT` and the free recovery loadout. A failed deployment returns to `Yacht` and does not count as a raid. Times below start when the character reaches the beach.

| Time | Event | GDD target |
|---|---|---|
| 0s | Spawn at `Spawns.Beach`, facing `Landmarks.Yacht` | spawn facing the yacht |
| ~35s | Coral suitcase gives the gold watch on raid 1 | watch by 35s (depends on level layout) |
| ~45s | One tap insures it | insured by 45s (depends on level layout) |
| 50s | Pier 3 marker revealed | by 60s |
| 2–4 min | Extraction | 2–4 min |

## Items and ownership

Occupation (who you are) and equipment (what you carry) are separate. Item instances are `{ uid, itemId, ownership }`; names, values and categories come from `Configs/Items`.

| Ownership | Meaning |
|---|---|
| `Personal` | In the stash, or reserved from the loadout for the active raid |
| `Loaner` | Free recovery loadout, issued on every deployment. Cannot be insured or banked. Removed at raid end |
| `Scavenged` | Found this raid. Uses a bag slot. Becomes `Personal` if kept |

- `Inventory.beginRaid` moves the loadout out of the stash, so an item is never in both places. The stash is uncapped.
- Insurance is a mark on one carried item, so replacing it moves nothing. A nil uid insures the most valuable eligible item.
- A full bag rejects the find and leaves the suitcase unclaimed.
- `Inventory.selectLoadout` has no remote or screen yet, because players cannot obtain personal equipment yet.

## Settlement

| Outcome | Personal equipment | Finds | Insured item |
|---|---|---|---|
| `Extracted` | Kept | Banked | Kept or banked |
| `Died` | Lost | Lost | Kept |
| `DeployFailed` | Restored | None | None |
| `Shutdown` | Restored as committed at deployment | Discarded, even if insured | Follows its type |

- Provisional: disconnecting during a raid counts as `Died`. Disconnecting while still deploying counts as `DeployFailed`.
- `BindToClose` settles active raids as `Shutdown`. Roblox may remove players before it runs, so persistence must settle leftover raids on the next join instead of relying on it.

## Payout safety

1. Transport: `RequestGuard` replays results for repeated `requestId`s.
2. Items: each `uid` is created once on the server. Each suitcase claim key pays once (per raid if instanced, per world round if shared).
3. Raids: `Inventory.settle` needs the active `raidId` and clears the raid. The first of death, extraction or shutdown wins; later calls do nothing.

Handlers that grant anything must not yield between check and write.

## Tests

Specs live in `tests/*.spec.luau` and use plain `assert`. Start a playtest, switch to the server view and run this in the command bar (or through Studio MCP on the Server data model):

```lua
require(game:GetService("ServerStorage").Tests).run()
```

It prints each failure and a total, and returns the report. Use a playtest, because edit mode caches old module versions. Restart `rojo serve` after changing `default.project.json`.

## Studio contract

- `workspace.Spawns.Beach`, `workspace.Landmarks.Yacht`, `workspace.Extracts.Pier3`: any Part or Model.
- Suitcases are tagged `CoralSuitcase`, with string attribute `SuitcaseId` and a `ProximityPrompt` inside. The beach suitcase sets `Instanced = true`.
- Optional sounds: `SoundService.RaidCues.ClaspClick`, `SoundService.RaidCues.PouchSnap`.
- The blockout builder in `tools/blockout` (outside the Rojo runtime project) generates all of the above, plus the level geometry. To rebuild it, see `tools/README.md`.

## Not built yet

- Persistence and failed-save handling. Profiles live in memory and are lost on leave.
- The guard and its telegraphed patrol, combat and hit validation.
- Final art for the resort (only a blockout exists), the yacht interior, stash and loadout screens, occupation choice, crew, repairs, the shop.
- Server-side movement checks. WalkSpeed is set on the humanoid, which the client can override.
- Automated tests for the lifecycle and remotes. Only item rules have specs.
