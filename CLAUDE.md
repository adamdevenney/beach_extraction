# Sun-Bleached Resort | Roblox PvPvE extraction

Build one polished, replayable raid before expanding the island. Support touch and keyboard from the first build.

## First raid

- Spawn on the beach facing the yacht. Target kit selection by 15s, a gold watch in a coral suitcase by 35s and one-tap storage in a free two-slot waterproof pouch by 45s.
- Reveal Pier 3 by 60s. Give players a choice between an exposed pool deck and a longer service corridor. Telegraph the guard’s patrol. Target extraction in 2–4 minutes.
- Protect starter gear and the souvenir on raid one. Introduce optional risk on raid two. From raid three, death costs unsecured contraband.
- Display the watch in the villa. Offer a crew invite and weekly yacht repairs. Sell cosmetics only after two successful extracts.

## Art and game feel

- Picture a luxury hotel evacuated halfway through breakfast. Use curved ivory balconies, turquoise pools, faded coral canvas and petrol lettering. Reserve rescue orange for exits. Pair it with a boat symbol.
- Repeat the punched corner of a ferry ticket on keycards and menus. Keep combat UI quiet, readable and thumb-friendly. Avoid generic neon panels and constant motion.
- Model from references. Approve one modular piece at player height before repeating it. Check silhouette, scale, topology, UVs, normals, pivots, collision and triangle cost after import.
- Give actions weight through timing and sound. Match the clasp click to hand contact and the pouch snap to confirmed storage. Pair audio cues with visible feedback.

## Engineering and QA

- Use strict Luau for new modules. Keep input and feedback local. Validate hits, ownership, extraction and purchases on the server. Retries must never grant rewards twice.
- Test contested pickups with two clients, death during boarding, disconnects, failed saves and repeated purchase receipts. Add a regression test for each fixed bug.
- Compare fixed camera views and profile the same route on real hardware. Target 60 FPS on desktop and 30 FPS on mid-range phones. Preserve cover and enemy visibility at low settings.
- Track first-minute exits, first extraction, voluntary second raids and day-28 returns by device. Treat targets as hypotheses.

## Working style

Read only relevant files. Make one focused change, run local checks and inspect failures. Summarise changes, evidence and untested risks briefly. Never claim a playtest you didn’t run.
