# Sun-Bleached Resort • Design decisions and island baseline

Companion to GDD.md at commit 0e128ea. These are design commitments and proposals. ARCHITECTURE.md tracks implementation.

## Permanent yacht progression

Extract valuables → bank or sell → renovate the yacht → display achievements → choose the next raid. Ownership and renovations survive every season. Yacht size and tier are earned. All upgrades are cosmetic.

| Collection | Only acquisition route | Example |
|---|---|---|
| Prestige | Levels, challenges and achievements | Hull tiers, boss trophies, earned flags |
| Standard | Earned in-game currency | Teak decking, lounge renovations |
| Premium | Robux | Original designer interiors, themed lighting, transport liveries |

No paid skips, prestige copies or near-identical recolours. Keep premium designs distinct even at a distance. A proposed renovation challenge could require recovering a cocktail shaker for the yacht bar.

- Keep one-tap Deploy available in the interactive yacht lobby. Let friends visit and inspect trophies. A party can gather on the host's yacht while everyone keeps personal progression.
- Show each participant's lightweight yacht exterior offshore. Keep anchorages outside play, independent of spawn and exit positions. Keep the fleet stable through the raid so departures cannot reveal deaths or extracts. Show how a visible reward is earned.
- Begin each skippable arrival on the customised yacht. Transfer to destination transport. Successful extraction gets a short skippable return shot. Never delay results, expose an idle character or make squadmates wait. Test late entry against the shared raid clock.

## Three destinations over time

One yacht, inventory and progression track. Start with the resort. Add separate destinations when demand supports healthy raids. Vary loot, patrols and events on repeat visits. Give earlier destinations exclusive contract items so returning remains worthwhile.

| Working destination | Arrival | Distinct challenge |
|---|---|---|
| Sun-Bleached Resort | Speedboat | Choose between open pool deck and service routes |
| Emerald Heights | Helicopter | Vertical jungle routes and hillside ambushes |
| Blackwater Atoll | Inflatable boat | Storms, exposed crossings and elite security |

## Resort direction

Keep the coastline. Add usable interiors, vertical routes and underground links. Weathered plaster, terracotta, layered palms and trailing bougainvillea should suggest an abruptly abandoned luxury resort. Preserve player silhouettes and equal concealment at low graphics. Test one villa before repeating layouts. Use the beach and reception for the first near-final art sample.

## 4.2.2 baseline from the Studio audit

One desktop client, Ryzen 9 5900X, RTX 5070 Ti, 2111 × 1132, automatic graphics. Pass two after 4 seconds warm-up and 8 seconds sampling per view. Frame intervals in ms.

| View | Median / p95 / max | Draws | Triangles |
|---|---|---:|---:|
| Beach | 16.8 / 18.0 / 18.2 | 406 | 435k |
| Pool | 16.9 / 18.0 / 18.7 | 323 | 199k |
| Roof | 16.9 / 18.1 / 18.6 | 365 | 477k |
| Botanical | 16.9 / 18.1 / 18.3 | 266 | 183k |
| Villas | 16.9 / 18.1 / 18.5 | 290 | 132k |
| Tunnels | 16.9 / 18.0 / 18.2 | 314 | 84k |
| Marina | 16.9 / 18.0 / 18.7 | 255 | 94k |
| Spa | 16.9 / 18.1 / 18.5 | 313 | 217k |
| Beach to Pier 3 walk, 29 seconds | 16.8 / 18.1 / 19.7 | peak 513 | peak 796k |

Use the original audit camera poses for repeat runs. First-pass shadow work differed from cached views. No reliable standalone memory or physics figure. The walk bypassed Deploy. Desktop timing cannot establish phone performance.

## Next checks

1. Reproduce terrain clipping through the south tunnel wall. Fix locally in the generator if confirmed. Back up the place before any rebuild.
2. Test actual yacht Deploy on a cold client using a development profile. Check ground, controls, loaded geometry and failure recovery. Repeat on a physical phone.
3. Establish a fixed-quality baseline before and after one villa. Compare both passes. Target 60 FPS desktop and 30 FPS mobile. Test sustained play for 15 minutes on a phone and multiplayer separately.
4. Populate neglected districts and retest seven exposed spawn pairs. Keep the first watch route intact. Recheck spawn visibility with real cover and multiple viewing angles.
