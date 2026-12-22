# Architecture: first-raid vertical slice

GDD.md governs design and CLAUDE.md governs working rules. This file describes what is implemented.

## Layout (Rojo, `default.project.json`)

| Source | Studio location | Contents |
|---|---|---|
| `src/shared` | `ReplicatedStorage.Shared` | `Types`, `Remotes`, `Configs/Kits`, `Configs/LootTable` |
| `src/server` | `ServerScriptService.Server` (Script) | `init.server.luau`, `Services/*` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` (LocalScript) | `init.client.luau`, `Controllers/HudView`, `Controllers/CameraView` |

The client is nested under `Client`. A folder containing `init.client.luau` becomes a LocalScript, and `StarterPlayerScripts` itself can't be turned into one.

## Rules

- `--!strict` on every module. Each file stays under 300 lines and starts with a 2-line header comment.
- Remotes are created and looked up only through `Shared/Remotes.luau`.
- The client owns input and feedback. The server owns hits, ownership, loot, extraction, unlocks and purchases.
- Kit stats, loot odds and pouch size are the same for every player. They are never sold.

## Server services

- **RaidService**: per-player state machine, deployment, timers, death, extraction, results and hooks.
- **CharacterService**: loads, places and removes raid characters. Players outside a raid have no character.
- **LootService**: suitcase claims, item creation and pouch transfer.
- **RequestGuard**: per-player `requestId` cache. A resent request replays its result and never runs twice.
- **ProfileService**: stash, raid and extract counts, the settle-once gate, loss policy by raid number, unlocks and hooks. In memory only for now.
- **WorldQuery**: read-only lookups for characters and named landmarks.

The client side has `init.client.luau`, which handles input, requests and feedback, plus `Controllers/HudView` (layout and palette) and `Controllers/CameraView` (temporary lobby shot and the handover to the gameplay camera).

## Raid flow (per player)

```
Yacht ──Deploy──▶ Deploying ──spawned──▶ Looting ──StartExtract @ Pier 3──▶ Boarding ──5s──▶ Results
  ▲                   │                     └──────── death / removed character / disconnect ─────▶ Results
  ├──── failed or 15s timeout ◀──┘
  └──────────────── ReturnToYacht ◀── Results
```

Joining enters `Yacht`; nothing deploys automatically. Deploy uses `Kits.DEFAULT_KIT`. A failed deployment returns to `Yacht` and does not count as a raid. Times below start when the character reaches the beach.

| Time | Event | GDD target |
|---|---|---|
| 0s | Spawn at `Spawns.Beach`, facing `Landmarks.Yacht` | spawn facing the yacht |
| ~35s | Coral suitcase gives the gold watch on raid 1 | watch by 35s (depends on level layout) |
| ~45s | One tap stores it in the 2-slot pouch | pouch by 45s (depends on level layout) |
| 50s | Pier 3 marker revealed | by 60s |
| 2–4 min | Extraction | 2–4 min |

## Loss policy (by personal raid count)

| Raid | Policy | On death |
|---|---|---|
| 1 | `ProtectAll` | Keep everything, including starter gear and the souvenir |
| 2 | `OptionalRisk` | Keep everything. The risk opt-in was removed with the kit screen |
| 3+ | `LoseUnsecuredContraband` | Lose contraband outside the pouch |

Starter gear and pouch contents are never lost. A disconnect counts as a death.

The GDD retires these staged rules. They stay until the ownership milestone replaces them.

## Payout safety

1. Transport: `RequestGuard` replays results for repeated `requestId`s.
2. Items: each `LootItem.uid` is created once and moves once. Each suitcase claim key pays once (per raid if instanced, per world round if shared).
3. Raids: `settle()` marks a `raidId` settled exactly once. Extraction and death race through the same gate, which covers death during boarding.

Handlers that grant anything must not yield between check and write.

## Unlocks

After each extraction the server sends `ExtractUnlockState`.
- Crew invite and weekly yacht repairs: offered from the 1st extract.
- Villa watch display: when the gold watch is in the stash.
- Cosmetics: offered from the 2nd extract.

`RaidService.Hooks` (`onVillaWatchDisplayed`, `onCrewInviteOffered`, `onYachtRepairsOffered`, `onCosmeticsUnlocked`) is where the villa, crew, yacht and shop systems will plug in.

## Studio contract

- `workspace.Spawns.Beach`, `workspace.Landmarks.Yacht`, `workspace.Extracts.Pier3`: any Part or Model.
- Suitcases are tagged `CoralSuitcase`, with string attribute `SuitcaseId` and a `ProximityPrompt` inside. The beach suitcase sets `Instanced = true`.
- Optional sounds: `SoundService.RaidCues.ClaspClick`, `SoundService.RaidCues.PouchSnap`.
- The blockout builder in `tools/blockout` (outside the Rojo runtime project) generates all of the above, plus the level geometry. To rebuild it, see `tools/README.md`.

## Not built yet

- Persistence and failed-save handling. Profiles live in memory and are lost on leave.
- The guard and its telegraphed patrol, combat and hit validation.
- Final art for the resort (only a blockout exists), the villa scene, crew, yacht repairs, the shop.
- Server-side movement checks. WalkSpeed is set on the humanoid, which the client can override.
- Regression tests. A test runner hasn't been chosen.
