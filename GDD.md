# Sun-Bleached Resort | Game design v1

A mobile and desktop PvPvE extraction shooter. Leave a quiet yacht for an evacuated luxury resort. Every valuable find asks the same question — leave now or risk the bag for something better?

## 1. Scope and current build

This document defines intended behaviour. It supersedes older beach-first, two-slot and villa-first design notes in RESEARCH.md. Keep that file for research and pricing ideas. Use ARCHITECTURE.md to understand the implementation.

The prototype has a resort blockout, kit selection and a pouch HUD. The last reported profiles were in memory. Verify the current repo before changing it. Screenshots establish appearance only. End-to-end extraction, persistence and multiplayer fairness still need testing.

Launch with one destination. Keep the existing hotel, beach, pool, service corridor and marina. Expand only after a full raid is enjoyable solo and with rivals.

## 2. Yacht and onboarding

- Frame the equipped character and squad on deck. Show the destination, one active contract and a dominant Deploy button. A first-time solo player can depart in one tap with the resort and free kit selected. No forced tour or countdown.
- Offer a skippable, replayable tutorial. Move the existing kit choices into optional loadout selection. Later add Locker, Workshop, Traders, Yacht and Store as their features become usable. Collapse secondary navigation on phones.
- After deployment, face the yacht from the beach. Target the first watch in a coral suitcase by 35 seconds, one-tap insurance by 45 seconds and a clear Pier 3 route by 60 seconds. Measure these from gaining control on the beach. Measure join-to-deploy separately.
- Give each beginner their own starter watch. Use it to teach the pouch before danger. Confirm storage with a snap and a visible slot change. Let the player display the recovered watch on the yacht.

## 3. Raid and squad rules

| Decision | Target |
|---|---|
| Population | 1–12 players, squads of 1–3. Prefer solo opponents for solos when population permits. |
| Start | Fresh timed instance with a 90-second deployment window from the first arrival. Nobody re-enters a raid they have finished. Start with one player. No full-lobby requirement. |
| Arrival | Spread players over the resort, out of sight of opponents and away from the exit. Never arrive in danger: wait, or return to the yacht with nothing lost. A first raid starts on the beach when it is safe. |
| Party | Choose a destination as a squad. Spawn together, away from hostile sightlines. Friendly fire off. Teammates can revive downed players before elimination. |
| Duration | 8 minutes for a full raid, shared by everyone in it. Joining, leaving and dying never change the deadline. Anyone who has not extracted at zero is left behind, with the same losses as death. Allow an early first escape in 2–4 minutes. |
| Extraction | Pier 3 is always open. Each raid adds two of three alternatives: a scheduled rooftop helicopter, a concealed cove boat and a service dock boat called by radio. All are free, need no occupation or squad, and take any number of players. Everyone sees the same schedule. Faster boarding goes with a narrower chance. |
| Finish | Resolve each player independently. Show kept, lost and banked items immediately. Offer redeploy, yacht or optional squad spectating. |

Provisional extraction timings to test: Pier 3 boards in 12 seconds. The rooftop opens 150–270 seconds in, is announced 60 seconds before, stays 90 seconds and boards in 8. The cove boards in 18. The service dock boat arrives 30 seconds after a call and boards in 12.

Keep the geography learnable. Vary loot, patrols, accessible rooms and exit availability. Scale resources and spawn spacing with population. Test these phases as pacing targets.

1. **0–0:20** — Orient at the beach and spot the first objective.
2. **0:20–3:30** — Take the fast exposed pool deck or longer sheltered service route. Noise raises local security alert. Show suspicion before pursuit and allow escape.
3. **3:30–6:00** — A forecast squall or blackout changes which route is attractive. Signal hazards visually and audibly. Keep a reachable exit.
4. **6:00–8:00** — Final boarding. Boarding takes 8–18 seconds inside a marked area, with clear progress and cancellation. Avoid a position that controls two exits.

## 4. Ownership and loss

- Yacht stash stays safe. On deployment, reserve only the selected items for that raid. Show what is at risk before leaving.
- Everyone gets one free insured slot. The player chooses its contents. On death, disconnect, server shutdown or crash, keep the last item confirmed as insured. On death or disconnect, lose unsecured carried gear and loot. Retire the old staged loss rules. Use the free kit and tutorial watch to soften the first loss.
- Free kit always available without cooldown. Trial contents are a pistol, two spare magazines, knife, bandage and six-slot bag. No armour. Loaned items cannot be sold, traded, insured or banked. Return them at raid end. Keep scavenged items on successful extraction.
- Loot is shared and contested. One player gets each item, and everyone sees an opened container. Loot is fresh every raid. Only the first-raid gold watch is personal: it cannot be stolen, and it is offered once.
- Settle each raid once per player. Repeated boarding, retries and reconnects cannot issue a second reward. Distinguish a failed transfer from a confirmed death. Restore reserved gear if deployment never starts. Decide disconnect grace and timeout rules before live testing.

## 5. Combat and equipment

Switch freely between first person and close, fixed-distance third person. Support shoulder swap, camera collision, aim-down-sights, bounded FOV and touch controls. Preserve aim across switches. Verify the muzzle has a clear firing path even when the camera sees around cover.

Build one satisfying firearm and melee attack first. Prioritise responsive feedback, readable recoil, reload timing, directional audio and hit confirmation. Expand into custom weapons, suppressors, quick melee, stamina and stealth takedowns against unaware NPCs.

Acquire gear by scavenging, crafting and buying from traders. Trade protection for mobility, capacity for bulk and quiet handling for other weapon stats. No durability at launch. Keep starter weapons viable.

## 6. Progression and economy

- Loot has five rarities: Common 55, Uncommon 27, Rare 12, Epic 5, Legendary 1. Locations adjust these and have their own themed items. Odds are the same for everyone. Salvage values are provisional.
- Earn salvage for equipment and upgrades. Keep premium currency cosmetic-only. Level milestones, trader reputation and contracts unlock destinations. Harder maps offer rarer components and tougher encounters. Keep useful exclusive materials in the resort.
- Offer achievements, personal stats, active-play milestones, daily gifts and weekly objectives. Let rewards accumulate off-screen. Avoid punishing missed days. Use group rewards and codes for cosmetics.
- Show offers after two successful extracts. Sell outfits, weapon finishes, poses, boat liveries and yacht décor. No paid rescues, combat supplies, extra insurance, salvage multipliers, paid spins or extra votes.
- Later consider bosses, rotating hazards, moving exits, guilds, seasonal cosmetic tracks and a social harbour with shops and a café. Defer player trading until the economy and duplicate prevention are proven.

## 7. Art and performance

Aim for grounded realism. Use human proportions, curved ivory balconies, salt-worn steel, faded coral canvas and deep petrol lettering. Reserve rescue orange and a boat symbol for exits, whatever vehicle serves them. Repeat the punched corner of a ferry ticket on keycards and menus. Suggest a hurried evacuation with interrupted activities such as an abandoned breakfast.

Check silhouettes and scale at player height before repeating assets. Compare fixed views from beach, hotel, pool and pier. Test touch reach, adjustable controls, reduced camera shake, subtitles and non-colour cues.

Offer Low through Ultra settings. Scale decorative foliage, particles, reflections and motion. Preserve concealment, hazard cues, cover and enemy visibility. Target 30 FPS on mid-range phones and 60 FPS on desktop. Profile the same route on real devices.

## 8. Delivery and acceptance

1. **Inventory and raid design review.** Trace the current join, kit, loot, death and extraction paths. Define who owns each item during transfers, retries and failed saves. Decide how the squad handles partial deployment failure.
2. **First complete loop.** Yacht → Deploy → beach → watch → pouch → Pier 3 → results → yacht. Verify on touch and keyboard. No automatic redeployment or duplicate rewards.
3. **Persistence.** Rejoin after success and death. Test interrupted saves, repeated settlement and two players contesting one ordinary pickup. Each item must have exactly one owner.
4. **Combat and co-op.** Add a guard, firearm, melee and revive. Test solo, squad and rival encounters. Confirm both routes remain viable.
5. **Replayability.** Add one changing event. Measure first-minute quits, voluntary second raids and day-1, day-7 and day-28 returns by device and party size.

Treat timings, capacities and hardware targets as playtest hypotheses. Record observed results separately.
