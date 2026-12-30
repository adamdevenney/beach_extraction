# tools/: resort blockout builder

`tools/blockout/` generates the Sun-Bleached Resort playable blockout in the open Studio place. It is outside
`default.project.json`, so it never ships with the game and Rojo's runtime sync never touches it.

## Rebuild

1. Package the builder (from the repo root):

   ```powershell
   New-Item -ItemType Directory -Force tools/build | Out-Null
   rojo build tools/blockout.project.json -o tools/build/ResortBlockout.rbxm
   ```

2. In Studio (edit mode, not during a playtest), drag `tools/build/ResortBlockout.rbxm` into `ServerStorage`.
   Replace any older copy first, because `require` caches the module it was given.
3. Run in the command bar, or through Studio MCP's code runner:

   ```lua
   require(game:GetService("ServerStorage").ResortBlockout).build()
   ```

   `build()` returns the number of validation issues and prints the report to Output.
   It is one undoable step (Ctrl+Z reverts the whole rebuild).

Alternative to steps 1–2: `rojo serve tools/blockout.serve.project.json` and connect the Rojo plugin. This syncs the
builder into `ServerStorage.ResortBlockout` only. Reconnect to `default.project.json` afterwards.

Studio MCP alternative to the drag in step 2: copy the `.rbxm` into Studio's `content` folder, then in
`execute_luau` (Edit) use `game:GetObjects("rbxasset://ResortBlockout.rbxm")[1]` and parent it to `ServerStorage`
(destroy any older copy first). Delete the copied file from `content` afterwards.

Other entry points: `.survey()` measures the island (see below). `.place()` rebuilds only the arrival points and loot containers (`Placement.luau`) and leaves the
level geometry untouched. `.extracts()` rebuilds only the rooftop, cove and service dock markers and the radio. `.clear()` removes all generated content. `.validate()` re-runs QA without rebuilding.

## What a rebuild replaces

- Only instances with attribute `GeneratedBy = "ResortBlockout"`: the `workspace.ResortBlockout` model, the `SpawnPoint` markers and the
  contract objects below. Rebuilding never duplicates geometry, and nothing else in the place is deleted.
- If a hand-made object already sits at a contract path, it is moved to `ServerStorage.ResortBlockoutDisplaced` with a
  warning, so `WorldQuery` resolves exactly one instance.
- The Baseplate template's `Baseplate` (top at Y 0, which buries the beach) and `SpawnLocation` (inside the arcade) are
  moved to the same folder. `SpawnService` chooses where characters arrive, so no SpawnLocation is needed.
- Terrain is generated. A rebuild clears and rewrites all of it, so hand sculpting is lost. The builder marks its terrain
  with the attribute `ResortIsland` and refuses to run if it finds terrain it did not make. It owns material slots 40–46
  and sets the four water properties in `Ground.luau`. Lighting and streaming settings are left alone.

## Studio contract it satisfies

| Path | Built as | Used by |
|---|---|---|
| `workspace.Spawns.Beach` | invisible 8×1×8 part on the sand | `SpawnWorld` (pivot + 3 studs), first-raid arrivals |
| `workspace.Landmarks.Yacht` | model, `PrimaryPart = Hull` | spawn facing; streaming set to Persistent |
| `workspace.Extracts.Pier3` | model, `PrimaryPart = ExtractPad` on Pier 3 | boarding zone, client marker |
| `workspace.Extracts.Rooftop`, `.Cove`, `.ServiceDock` | models with a lamp, status board and corner posts, built by `Extraction.luau`. The dock also has a radio | `ExtractionWorld`, client radio prompt |
| `ResortBlockout.Terrace.CoralSuitcase` | tag `CoralSuitcase`, `SuitcaseId = "BeachTerrace"`, one-tap `ProximityPrompt` | `LootService` (12-stud reach), client prompt handler |
| `workspace.Spawns.<SpawnId>` | 22 invisible markers, tag `SpawnPoint`, attributes `SpawnId`, `Area` | `SpawnWorld` |
| `ResortBlockout.Loot.<ContainerId>` | 60 models, tag `LootContainer`, attributes `ContainerId`, `Location`, one-tap `ProximityPrompt` | `LootWorld` |

## Island and districts

`Land.luau` holds the island as data: coastline, hills, building sites, paths, rocks and tunnel voids. `Shape.luau` turns
that into a height for any point, and `Ground.luau` writes it as terrain and walls the coast with invisible guards.
Change the island in `Land.luau`, then rebuild. Builds are deterministic.

| Module | District |
|---|---|
| `Beach`, `Plaza`, `Arrival`, `Hotel`, `HotelUpper`, `Service`, `Marina` | the original resort |
| `Garden`, `Tunnels` | botanical courtyard and upper terrace; maintenance tunnels below them |
| `Promenade`, `Villas` | seven shops with rear alleys; four villas (Arcade, Tower, Court, Roof) |
| `Staff`, `Spa` | laundry, kitchen, dormitory, delivery yard; cliffside spa, cove, grotto, cliff lookout |
| `Flora`, `Greenery`, `Build` | planting kit, seeded planting, shared construction helpers |

- **Extractions:** `Extraction.luau` holds their centres and radii. Keep them in step with `Configs/Destinations/Resort.luau`.
- **Future sites:** `ResortBlockout.FutureSites` holds invisible markers with attribute `FutureSite` = `Extraction`.
  Nothing in the game reads them yet.
- **Vegetation:** plant models carry `VegetationRole` = `Decor`, `Concealment` or `Landmark`. A graphics preset may thin
  `Decor`, but must keep `Concealment` for every player.
- **Measuring:** `.survey()` prints the island size and the walking distance from each district to Pier 3, and warns about
  any district or future site that cannot be reached.

## Layout and metrics

Metrics live in `blockout/Metrics.luau`. Routes are timed at walk speed 16, the slowest kit. Doors are 9 studs high
and main openings 10. Corridors are 10 wide, the ground storey is 14 high and upper storeys 12. Low cover is 3.5
studs. Anything players must not stand on sits above jump height (7.2).

- **Critical path:** beach spawn → beach-club terrace suitcase (about 125 studs, roughly 8 s of walking).
- **Exposed route:** terrace → pool deck south lane (watched from the hotel arcade) → quay → Pier 3 from the west.
- **Protected route:** forecourt → reception → service corridor (dog-legs through the goods-lift hub) → maintenance
  courtyard → service dock → pontoon walkway around the yacht's bow → Pier 3 from the east.
- **Flanks:** lobby ↔ arcade, kitchen ↔ breakfast hall ↔ arcade, courtyard gate ↔ pool bar, terrace ↔ promenade.
- **Expansion connections** (`ResortBlockout.Expansion`, attribute `ExpansionConnection`): west cove, east breakwater and
  marina mouth. All are closed today.

Change a route's geometry and you must update `Metrics.Routes` too; `Validate` walks those waypoints.

### Hotel ground floor (`Hotel.luau`)

Podium x -90..70, z -70..-12. The arcade (z -12..0) sits under the level-2 slab.

| Room | x | z | Openings |
|---|---|---|---|
| Lobby | -88.5..-42 | -68.5..-13.5 | entrance west (z -38..-24), doors north (x -76..-64) |
| Corridor A | -40.5..9.5 | -68.5..-58.5 | from the lobby service door (z -66..-60) |
| Hub | 9.5..28 | -68.5..-40 | goods-lift core x 14..22, z -56..-48 |
| Kitchen | 9.5..28 | -38.5..-13.5 | door to hub (x 14..20), door to hall (z -30..-24) |
| Breakfast hall | -40.5..8 | -57..-13.5 | doors to arcade (x -30..-20, -8..2) |
| Corridor B | 29.5..68.5 | -52..-42 | exits east to the maintenance courtyard |

## Validation (runs after every build)

`Validate.luau` checks the contract paths and duplicates. It checks the floor and clearance at spawn, the sightline
from spawn to the yacht, the suitcase reach and prompt, and how much of the extract radius stands on solid deck. It
walks each reference route for floor, steps that need a jump, unclimbable rises and character-box headroom. It also
lists solid blocks that overlap. This is a static check: it does not replace a playtest on real devices.

`Placement.validate` checks that each container rests on the ground, touches nothing and can be reached on foot from the
beach, and that each arrival point is clear and has a walking route to the extraction. It fails points closer than 45 studs
and lists the pairs that can see each other.

`Extraction.validate` checks that every extraction zone has standing room, and can be reached from the beach and from
every arrival point. Each alternative also needs a route on to Pier 3. It lists the arrival points each one rules out.

`Clearance` checks that terrain does not rise through floors and stairs or into the covered routes in `Land.VOIDS`. Terrain
renders about 2 studs past its last solid cell, so level a building site at least one 4-stud cell past its floor.

`Clearance` also checks the hotel roofs: nothing hangs through the reception canopy, no vine hangs through the level-2
slab, and the canopy's two pieces share no face. `Flora.restOn` trims long vines to lie on both. Vines elsewhere are not
checked; known cases are listed in `ART_BACKLOG.md`.

The coast guards have `CanQuery = false`, so raycasts pass through them. Turn it on temporarily to test for gaps.
