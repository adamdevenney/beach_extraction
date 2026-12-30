# Sun-Bleached Resort | Project instructions

Read only the relevant GDD.md sections. It governs design. ARCHITECTURE.md describes implementation. Verify against source before editing. RESEARCH.md is historical.

- Build one playable resort first. Yacht lobby → one-tap Deploy → raid → individual results → yacht. One free insured slot, unlimited loaner kit, cosmetics only. Support touch and keyboard throughout.
- Follow existing mappings. Rojo owns runtime Luau. Keep repeatable map construction under tools/blockout. Preserve hand-built objects. Confirm the active Studio place before writes.
- Use --!strict first, the two-line project header and fewer than 300 lines per Luau file. Use task.wait, task.spawn and task.delay. No redundant comments, docstrings, banners or change logs. Explain only non-obvious constraints.
- Keep remote events under ReplicatedStorage.Shared.Remotes. Validate permissions, inputs, rates, hits, item ownership and settlement on the server. Keep secrets server-side. Deny admin access by default. Make retries safe.
- Make one focused change. Avoid unrelated rewrites and full scene dumps. Add regression tests for fixes and distinguish observed results from estimates. Report changes, failures and untested risks briefly. Never publish or push without approval.
- Before reporting completion, run `tools/check.ps1` (see DEVELOPMENT.md). Every check must pass. Never weaken, suppress or exempt a check to get a pass.
- Automated Studio playtests use an isolated `TestProfileId`, never the developer's own profile. Remove the attribute afterwards.
- Create a recoverable checkpoint before destructive Studio changes.
- No docstrings. Keep comments minimal. Keep formatting changes separate from functional changes where practical.
