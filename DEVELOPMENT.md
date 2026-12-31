# Development checks

Run everything from the repo root in PowerShell.

## Install

1. Install [Rokit](https://github.com/rojo-rbx/rokit) 1.2.0.
2. `rokit install` installs the versions pinned in `rokit.toml`.

`UnknownIssuer` or `Request failed after 3 retries` means the tool does not trust the certificate it was given. The likely
cause is software that inspects HTTPS and signs traffic with its own certificate, which Windows trusts but Rokit and Selene
do not. This is unresolved on the main development PC. Tools that are already installed keep working. Do not turn off
HTTPS scanning or certificate checks, or edit Rokit's cache. Install on a network or machine without inspection, such as CI.

The first `analyze` run downloads Roblox type definitions into `tools/.cache/` and verifies their hashes.

## Run checks

```powershell
powershell -ExecutionPolicy Bypass -File tools/check.ps1                  # everything, the same as CI
powershell -ExecutionPolicy Bypass -File tools/check.ps1 analyze          # one check
powershell -ExecutionPolicy Bypass -File tools/check.ps1 lint,format      # several
```

Checks: `tools`, `sourcemap`, `build`, `blockout`, `analyze`, `lint`, `format`. Every finding fails: there is no
baseline. Exit code 0 passes, 1 has findings, 2 is a setup error. `-Show 50` prints more findings. Full logs are in
`tools/build/check/`. Studio is not needed.

To format a file you have changed: `stylua --verify path/to/file.luau`, then run it again. One pass can leave
nested calls that a second pass rewraps.

## Studio runtime tests

Neither `check.ps1` nor CI runs them. Automated playtests must not use your own developer profile. Before pressing
Play, set a test profile in the edit-mode command bar:

```lua
game:GetService("ServerStorage"):SetAttribute("TestProfileId", "qa")
```

Start a playtest and run on the server:

```lua
require(game:GetService("ServerStorage").Tests).run()
```

Stop the playtest and set the attribute back to `nil`. See `ARCHITECTURE.md`, Tests.

### Trying another server role

With `TestProfileId` set, also set `TestServerRole` to `Lobby` or `Raid` before pressing Play:

```lua
game:GetService("ServerStorage"):SetAttribute("TestServerRole", "Lobby")
```

`Lobby` shows the yacht with deployment unavailable. `Raid` removes you at once, because nothing can prove a reservation
yet. Set both attributes back to `nil` afterwards.

### Real memory store check

`tests/BoardLive.luau` runs `BoardStore` against Roblox's memory store. `Tests.run` never calls it. In the development place,
in the edit-mode command bar of a freshly opened Studio (edit mode caches old modules):

```lua
require(game:GetService("ServerStorage").Tests.BoardLive).run()
```

It takes about 15 seconds, uses a new map that nothing else reads, spends about 100 request units and removes its keys. Studio
data is separate from live servers. All its rivals run in one server, so it says nothing about independent servers. Through
Studio MCP it also needs the `memory-store.hash-map:write` permission, which is off by default.

### Real matchmaking check

`tests/MatchLive.luau` does the same for `Matchmaker`, with two lobbies in one server and made-up players:

```lua
require(game:GetService("ServerStorage").Tests.MatchLive).run()
```

It takes about 15 seconds and about 80 request units, uses a new map of its own and removes its key. Four lines must begin
with `PASS`. It reads no profiles. Like `BoardLive`, it cannot run through Studio MCP without the write permission.

## Projects and places

| Project | Place | Port |
|---|---|---|
| `default.project.json` | Combined development place, with the tests | Rojo's default |
| `lobby.project.json` | Future yacht place | 34873 |
| `resort.project.json` | Future resort place | 34874 |

All three share `src`. The `build` check builds each one and fails if the lobby or resort project maps anything other than
the shared source, or names the Combined place. Their `servePlaceIds` are empty until the places exist. Never connect them
to the Combined place. None of them contains the map, so a built file is not a playable place.

To set up the places, by hand and only when Milestone 4.4.6 needs them:

1. In the development experience, add a yacht place and a resort place. Leave the start place as it is.
2. Copy the hand-built objects each one needs: `Landmarks.Yacht` for the yacht, the whole map for the resort.
3. Give the resort place 12 players per server or more, and turn off direct access if possible. The server refuses direct joins either way.
4. Add both place ids to `src/server/Services/Places.luau` with their role and destination, and to `servePlaceIds` in the matching project.
5. Serve the matching project to each place, then run the checks and the Studio tests.

## Update tools

1. Change one version in `rokit.toml`, then `rokit install`.
2. For luau-lsp, also update `$defsTag` and `$defsHashes` in `tools/check.ps1` (`Get-FileHash` on the new files).
3. For Rokit, update the version and hash in `.github/workflows/check.yml`.
4. Run all checks and fix anything the new version reports.

`selene generate-roblox-std` (0.33.0) fails here with the same `UnknownIssuer` error, and its documentation gives no option
for a local API dump or another certificate store. Until a pinned `roblox.yml` can be generated elsewhere, Selene uses
`roblox_project.yml`, a small hand-kept list of Roblox globals that works offline. If it reports a real
Roblox global as undefined, add it there. `luau-lsp` checks Roblox API types.

## Cursor

Install the extensions recommended in `.vscode/extensions.json`. Format on save stays off. The editor uses
`default.project.json`, so files in `tools/blockout` are only fully resolved by `check.ps1`.
