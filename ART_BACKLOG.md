# Environment art backlog

Cosmetic faults deferred to the environment art milestone. None affects collision or traversal.

## Foliage intersecting roofs and walls (deferred in Milestone 4.2.2)

Vine strands that pass right through a part, found by a bounding-box scan of the generated map. **Not yet checked by eye**, so confirm each in Studio before changing it. Counts are strand and part pairs.

| District | Module | Where | Pairs |
|---|---|---|---:|
| Shops | `Promenade` | Bakery eaves and lintels | 11 |
| Shops | `Promenade` | Gallery roof | 2 |
| Shops | `Promenade` | Jeweller roof | 2 |
| Shops | `Promenade` | Perfumery eaves | 4 |
| Shops | `Promenade` | Swimwear shop lintels | 4 |
| Spa | `Spa` | Crescent lintels, from the terrace planting | 7 |
| Garden | `Garden` | Stair landing sides, from the retaining wall planting | 2 |

The hotel canopy and level-2 slab cases are fixed. `Flora.restOn` trims strands onto a roof without changing the seeded planting, and `Clearance.luau` shows how to check one.
