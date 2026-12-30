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
powershell -ExecutionPolicy Bypass -File tools/check.ps1                  # everything
powershell -ExecutionPolicy Bypass -File tools/check.ps1 analyze          # one check
powershell -ExecutionPolicy Bypass -File tools/check.ps1 lint,format      # several
powershell -ExecutionPolicy Bypass -File tools/check.ps1 -Ratchet         # what CI runs
```

Checks: `tools`, `sourcemap`, `build`, `blockout`, `analyze`, `lint`, `format`. Exit code 0 passes, 1 has findings,
2 is a setup error. `-Show 50` prints more findings. Full logs are in `tools/build/check/`. Studio is not needed.

To format a file you have changed: `stylua path/to/file.luau`. Do not format the whole repository in a feature change.

## Baseline

`tools/check-baseline.json` records the existing debt. With `-Ratchet` (CI), a check fails only if its count rises.
Lower a number whenever you fix findings, never raise it. Counts can hide one new finding that replaces a fixed one,
so read the output for files you changed.
`analyze` is one total across both passes, and `format` counts files, so new issues in an already unformatted file pass. Delete the file and the `-Ratchet` flag once every count is zero.

## Studio runtime tests

Neither `check.ps1` nor CI runs them. Start a playtest and run on the server:

```lua
require(game:GetService("ServerStorage").Tests).run()
```

See `ARCHITECTURE.md`, Tests.

## Update tools

1. Change one version in `rokit.toml`, then `rokit install`.
2. For luau-lsp, also update `$defsTag` and `$defsHashes` in `tools/check.ps1` (`Get-FileHash` on the new files).
3. For Rokit, update the version and hash in `.github/workflows/check.yml`.
4. Run all checks and re-record the baseline if the new version counts differently.

`selene generate-roblox-std` (0.33.0) fails here with the same `UnknownIssuer` error, and its documentation gives no option
for a local API dump or another certificate store. Until a pinned `roblox.yml` can be generated elsewhere, Selene uses
`roblox_project.yml`, a small hand-kept list of Roblox globals that works offline. If it reports a real
Roblox global as undefined, add it there. `luau-lsp` checks Roblox API types.

## Cursor

Install the extensions recommended in `.vscode/extensions.json`. Format on save stays off. The editor uses
`default.project.json`, so files in `tools/blockout` are only fully resolved by `check.ps1`.
