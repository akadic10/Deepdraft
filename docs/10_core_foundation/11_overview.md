# 11 — Game Design Overview

**Implementation checkpoint — 2026-10-17:** the playable foundation includes
seasonal weather, finite water, wildlife, underground rooms, rudimentary
furniture/recreation, staged stone construction with hammer work, dwarf need
indicators, fullscreen panoramic loading, and discovered-interior Full/Flat
X-ray with cached slice views. Save schema 2 records final terrain overrides
and exploration separately (doc 220; the schema is at version 4 today, doc 13). Current
behavior lives in the design doc for each
area, and later work in the [changelog](../00_dev_roadmap/00_changelog.md).
Farming is built since 2026-11-14: a Farmer's fields and seven vegetables
([42](../40_economy_colony/42_farming_brewing.md), "Fields"). Brewing, physical
brewing-water hauling and the trade loop below
remain design goals. Gems remain finished drops without a Jeweller/polishing stage.

1. Core Vision

**Deepdraft** is a modern, high-performance voxel colony management simulation focused on a subterranean dwarven settlement. The player acts as a high-level overseer, issuing global commands, managing production infrastructure, and orchestrating trade rather than directly controlling a single avatar.

**Visual direction — Hearthblock (2026-10-20):** cozy, warm, friendly chibi voxels
built from squares and rectangles at a native **1:16** object-to-world ratio. Each
object cell is 1/16 of a world block along each axis, so sixteen cells span one
world-block edge. Characters and animals have big square heads, bead eyes and chunky
hands, boots and paws. Furniture is Tier 1 · Axe-Hewn: split, notched and lashed
timber. The simple world blocks are the backdrop, with a quiet one-cell dressing on
stone, grass and earth (a lit edge on coal), and the scene is lit like a hearth.
[64](../60_asset_creation/64_hearthblock_art_direction.md) defines the look, and
[63](../60_asset_creation/63_shared_art_standard.md) defines the technical authoring,
material and shadow rules.

**Colony scale — 2026-10-14:** The intended maximum is **30 dwarves**.
Design progression and performance around that population, including a mature
settlement's rooms, loose goods, production and wildlife. Routine benchmarks
use 5, 20 and 30 dwarves; 50/100 are optional stress cases. Smooth camera and
slice interaction, reliable job progress and long-session stability at the
intended scale take priority. The newcomers' provider enforces the maximum since
2026-11-22: no visit comes at 30 dwarves (`population_cap`;
[51](../50_world_events/51_visitors.md), "Newcomers"). The DEV spawn button is not
held to it. **A new settlement starts with three dwarves**
(`data/colony/founding.json`, 2026-11-22, doc 320), so the first year is slower
and the rest of the colony arrives later, as newcomers who walk in.

2. Setting & Theme

- **The World**: An unforgiving, dangerous surface wilderness forces a desperate group of dwarven refugees to tunnel deep into a massive mountain in search of prosperity, safety, and shelter.
- **The Vibe**: Industrial, industrious, and cozy. The atmosphere emphasizes mechanical efficiency, heavy stone masonry, underground isolation, and the warm, comforting hum of dynamic brewery taverns.
- **The Contrast**: The title "Deepdraft" evokes both the act of drawing something up from deep underground and the pour of a hard-earned dwarven ale — the reward waiting at the end of every tunnel.

---

3. Core Gameplay Loop: "Dig, Brew, Trade"

The game operates on a continuous, interconnected economic loop that fuels both colony progression and dwarf morale:

```
 [ Mining Surface ] ──> Carve out Tunnels, Hidden Caverns & Precious Ore Veins
         │
         ▼
 [ Infrastructure ] ──> Construct Mushroom Farms, Water Wells & Brewing Vats
         │
         ▼
 [ Production ]     ──> Process Subterranean Crops into Premium Ales & Stouts
         │
         ▼
 [ The Economy ]    ──> Sell Beverages along the Trade Road for Luxuries & Migrants
```

- **Dig**: Tunnel through solid rock layers to expose open caverns, find vital water pockets, and discover rich veins of coal, iron, gold, and rare mithril crystals.
- **Brew**: Cultivate cave wheat and glowing fungi in moist underground soil. Mix crops with fresh water inside constructed brewing vats to ferment various tiers of dwarven alcohol.
- **Trade**: Maintain the mountain's fixed, un-minable trade road threshold. Sell your premium beverages, brilliant mined gems and crafted goods to seasonal caravans in exchange for surface resources, seeds, and new hopeful dwarf recruits.

**The first years' loop (2026-11-22).** Work (chop, gather, dig, forage) makes shelter and a store: a bed for each, a pantry, a fire. A camp with a spare bed, days of food and a good mood is the welcome a traveler stays for, and a newcomer is new hands and a tool for them to earn. This much is built ([51](../50_world_events/51_visitors.md), "Newcomers"). Dig, Brew and Trade ride on it: Dig makes bedrooms and a cool cellar; Brew, when it is built, adds drinks to the mood the welcome reads; Trade, when it is built, adds wealth, which draws raiders, and a caravan's hopefuls under the same welcome (doc 51, "Caravan Special Events"). Growth is comfort; danger is wealth.

---

4. Invariant Design Constraints (Non-Negotiable)

To ensure structural focus and guarantee optimal performance targets, the engine strictly enforces five core development boundaries:

1. **RTS Perspective Only**: Gameplay is strictly viewed through a top-down, smooth-orbiting god-view camera rig equipped with vertical layer slicing. Direct keyboard WASD character manipulation or third-person traversal is entirely excluded.
2. **Uniform Data Grid**: The underlying world simulation tracks space via a uniform 0.5m data array matrix. Individual terrain tiles do not utilize separate textures or polygon meshes; they are generated dynamically as flat-shaded, single-color voxel cubes.
3. **Entity Decoupling**: Terrain remains on the world-block simulation grid. Characters, flora, wildlife, furniture and loose goods use separate 1:16 voxel art baked into optimized meshes. Their finer visual cells do not create a finer terrain, navigation or occupancy grid; existing gameplay definitions own those dimensions.
4. **Absolute Safety Nets**: The baseline array floor layers (Y = 0..3) consist of un-minable bedrock across the entire 1024 × 1024 plane, preventing physics logic loops or characters clipping into an empty void.
5. **Whole World, Always**: The full 1024 × 1024 map stays present and the camera can reach all of it. Never shrink the world or lock the camera to a local patch as a performance fix; fix the cost instead.

---

5. World Calendar & Seasonal Clock

The game world runs on a unified calendar managed by the `WorldClock` Autoload. All time-sensitive systems — flora growth, a field's crops, wildlife and newcomer arrivals, needs and moods, and the planned caravans — read from this single source.

### Time Scale

| Unit | Real time | Notes |
|---|---|---|
| 1 in-game hour | 30 real seconds | Base rate; the player can choose ×1 or ×2 speed |
| 1 in-game day | 24 in-game hours (12 min real) | Full light/dark cycle on surface (cosmetic only underground) |
| 1 season | 21 in-game days | ~4.2 hours real at ×1 |
| 1 year | 4 seasons = 84 in-game days | ~16.8 hours real at ×1 |

Owner decision 2026-10-29 (doc 281): the old 24-minute days and 28-day seasons felt long.
Comparable colony sims use 10–17-minute days and 3½–5-hour seasons; this pace matches
RimWorld's season and year almost exactly. Timings counted in days (growth, regrowth,
wildlife arrivals) were scaled to ¾ with the season so they keep their place in it.
Needs and moods count game hours, so they kept their numbers and follow any pace; the sleep
drain counted real seconds until then (doc 41). Day counts not tied to the season kept theirs
too: the colony page's 10-day food goal, the 10 days the event log and journal keep, and the
planned invader frequencies. Work, walking and eating take real seconds.

```gdscript
# WorldClock Autoload — public interface
var day:     int       # 1–21 within the current season
var season:  String    # "spring" | "summer" | "autumn" | "winter"
var year:    int       # starts at 1
var hour:    float     # 0.0–23.99

signal season_changed(new_season: String)
signal day_changed(new_day: int)
```

### Season Transition Order

```
spring → summer → autumn → winter → spring → …
```

**A new world starts on spring, day 1, at 10:00** (`start` in `data/calendar/calendar.json`; it
started in summer until 2026-11-22, doc 320). At the spring equinox the sun rises at 8:00 (solar
noon 14:00 less half of 12 hours of daylight), so the first screen is two hours into the day, as
the summer start's 08:00 was. The colony has 63 days before its first winter, against 42 from a
summer start, and the first autumn's harvest (apples, juniper berries) is the food that keeps for it.

### Per-Season Effects

| System | Spring | Summer | Autumn | Winter |
|---|---|---|---|---|
| **Flora growth rate** | ×1.2 (thaw boost) | ×1.0 (baseline) | ×0.8 (slowing) | ×0.0 (dormant — no new growth) |
| **Flora model** | Spring variant if defined, else summer | Summer (primary) | Autumn variant if defined, else summer | Winter variant if defined, else summer |
| **Crop yield** (planned, not built) | +10% bonus | Baseline | −10% penalty | No growth; existing crops freeze in place |
| **Caravans** (planned, not built) | Small Merchant (always) | Travelling Fair (70%) | Trade Expedition (always) | Emergency Supplies (conditional) |
| **Mood thought** (planned, not built) | `base:thought:warm_spring` (+0.04, 30 d) | none | `base:thought:harvest_plenty` (+0.03, 30 d) if food > 100 | `base:thought:winter_dark` (−0.04, 30 d) |

The first two rows are live. What the seasons do beyond them today:
- **Fields.** A crop is sown in its own seasons and gives the same yield in each; nothing grows in winter but kale's pickings ([42](../40_economy_colony/42_farming_brewing.md), "Fields").
- **Arrivals.** Wildlife and newcomers come by a chance for each season, and no newcomer comes in winter ([51](../50_world_events/51_visitors.md)).
- **No thought follows a season.** The live thoughts are in [41](../40_economy_colony/41_dwarf_agents.md), "Mood Events".

### Day/Night Cycle with Seasonal Day Length — Implemented

Day length must vary by season and transition smoothly — no sudden jumps at midnight or season boundaries.

**Day-length range:**
- Summer solstice: ~16 in-game hours of daylight, ~8 of night
- Winter solstice: ~8 in-game hours of daylight, ~16 of night
- Spring / Autumn equinoxes: ~12 / 12 (midpoint between extremes)

**Implementation approach:** Drive daylight duration with a cosine curve keyed to the day-of-year rather than snapping per season. Day-of-year runs 0–83 (84-day year). Summer solstice sits at day 21 (end of spring / start of summer); winter solstice at day 63 (end of autumn / start of winter). `WorldClock.solstice_cosine()` gives this curve's cosine; the rooms' seasonal temperature swing follows it too.

```gdscript
# Returns daylight hours (float) for a given day-of-year (0–83)
func daylight_hours(day_of_year: int) -> float:
    const MEAN   := 12.0   # average daylight hours
    const AMPL   :=  4.0   # amplitude (±4 h gives 8–16 h range)
    const PERIOD := 84.0
    # Shift so day 21 = peak (cosine maximum)
    var angle := (day_of_year - 21.0) / PERIOD * TAU
    return MEAN + AMPL * cos(angle)   # ADD: cos=1 at day 21 (summer solstice) = longest day (16 h)
```

> **Correction (2026-06-02):** an earlier revision of this block used `MEAN - AMPL * cos(angle)`,
> which inverts the seasons (shortest day at the summer solstice). The sign is `+`. This is the
> form implemented in `WorldClock.daylight_hours()` and consumed by `SkyController`.

Within each in-game day, `SkyController` interpolates sun/moon and sky-gradient curves against `WorldClock.hour`, with one-hour twilight shoulders around sunrise and sunset. Surface ambient light follows the sky. `UndergroundLighting` gates daylight by physical sky access, while local lights illuminate covered interiors.

> **Implemented:** `WorldClock.daylight_hours()` supplies seasonal day length; `SkyController` drives the live sky, sun/moon and surface ambient lighting from `data/sky/sky_settings.json`. See [24 — World rendering](../20_player_interface/24_world_rendering.md) §Fog & Sky System for the sky and fog rules.

### Implementation Notes

- Flora growth ticks are driven by `WorldClock.day_changed`. Each tick, every live flora entity reads `WorldClock.season` and applies the growth rate modifier.
- Dormant winter plants do not advance their growth-stage timer. The timer is paused, not reset.
- Planned, not built: caravan spawning is triggered on `WorldClock.season_changed`, and the caravan system ([51](../50_world_events/51_visitors.md), "Merchants") rolls its probability check on receiving this signal. The arrivals that exist, wildlife and newcomers, are scheduled by `WorldEventDirector` from the calendar's elapsed days (doc 51).
- `WorldClock` is authoritative. No other system should track its own day/season counter.

---

*Next: [12_world_grid.md](./12_world_grid.md)*
