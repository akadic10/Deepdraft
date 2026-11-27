# 33 — Water, Rivers & Flooding

**Falls have a body (2026-11-26):** from the owner's look at clear water: "Water looks good but
waterfalls feel like a thin line against the backwall". A fall was one sheet lying on its cliff's
face, and a camera that looks down on a sheet, or along it, sees a line. Falling water is now a
block that stands out from its lip, a quarter as far as it drops and half a block at most, with a
crest that tips over a brink; the white water of a step is one too ("Falls" under "Voxel
presentation"). Only how falling water is drawn changed: no terrain, no water, no save.

**Clear water (2026-11-26, 327):** the second half of the owner's pick "B then C". The owner's three
calls, from a sheet of pictures: "Call 1 c / Call 2 a / Call 3 a". Water is see-through where it is
shallow and painted as before from four blocks down, a stone under water shows, and falls stay solid
white. Only how water is drawn changed: no terrain, no water, no save. The rules are under "Clear
water", the last part of "Voxel presentation".

**Shallower water is a shore (2026-11-23, 314):** from the owner's second look, in a new game of seed
1822805816: "the water transition from river to lake has some sharp edges compared to the remaining
water implementation". A tone was chosen for each column by its own depth, so wherever water of one
level changed depth the tone ended along the square edge of a column, beside shore bands that curve.
The river met its lake in a rectangle two columns by two: a shelf one block deep, cut from the lake's
dry lip, in water seven deep. Water now lightens toward shallower water of its own as toward a bank
("Tones" under "Voxel presentation"). Only the look changed: no terrain, no water, no save.

**Fixes from the owner's first look (2026-11-22, 314):** three faults of the painted water, seen
in a new game of seed 2637052590. Rules under "Voxel presentation" and "Current implementation".
- **The lake climbed its river.** The river's long lowland reach is cut two blocks into a shelf that
  stands one block over the lake, so its bed lies below the lake's surface, yet it was seeded 0.35 to
  0.95 deep. The lake flooded it from the mouth upstream, about half a column a second at first, and
  the drawn current ran from the lake up the river against the river's own, meeting it in a dead gap.
  A channel below the lake now starts at the lake's level (`RiverLayout.LAKE_LEVEL`).
- **A lake at the world's edge was a flat sheet** over the ground's grey face, with a shore band and
  foam along the edge. It is now drawn in section ("The edge of the world").
- **Streaks at a bend flipped axis per pixel,** which cut cells in slivers and flickered. The way a
  current runs is now read once for each 1/16 cell, so the seam is a staircase of whole cells.

**Painted water (2026-11-20, 314):** the owner picked a new look for water ("B then C":
painted first, see-through after). Water was still opaque then. It is now drawn in tones by
depth with a lighter shore, foam along its banks, streaks that ride the current, white
falls with a churning foot and mist, and a quiet lake with a breeze on it. The rules are
under "Voxel presentation" below. Four things under the look changed with it:
- **The colours are the ones the file names.** They were never converted the way terrain
  colours are, so `#58AFC4` drew near white in sun.
- **The clock water is drawn by moves every frame** (`WaterManager.smooth_elapsed`). The
  solver's own clock moves a tick at a time, so everything on the water stepped ten times a
  second.
- **The drawn current is a steady one.** The solver moves a river's water in bursts some
  seconds apart (about eleven in the owner's colony), with no transfer at all between them.
  `WaterSurfaceMotion` now averages the measure over 24 water seconds for what is drawn.
- **A fall whose top the cut hides is drawn from the cut down,** with its foot, its mist and
  its sound. It was not drawn at all.

**Dry-ground skip for area queries (2026-10-22):** `WaterManager.water_columns`
records every column that has held water since load. It is filled at initialise
and restore, and from each flush, and it never shrinks. Area scans such as the
ambience scan skip other columns, because a first `flow.spans()` lookup per
column is costly and fills the solver's cache with dry ground. Single-cell
queries (`depth_at`) still ask the solver.

**Water redraws only visible movement (2026-10-22):** a water tile's mesh keeps
its last build until a cell it draws (or holds in its one-column border halo) has
moved by `rendering.redraw_level_step` (1/32 block) since that build, or crossed
standing depth. Since 2026-11-20 water that comes or goes (crosses standing depth) also
redraws every tile within six columns, because banks, falls and their foam are measured
that far (`WaterMeshBuilder.HALO`). Since 2026-11-23 so does water that redraws in another
tone, because the bands of the deeper water round it move with it ("Tones" below).
Small moves add up against the last build, so slow drift still
gets drawn. `WaterRenderer` decides this from `WaterManager.surface_changed`;
`dirty_tiles` now only marks whole-world (re)initialisation. Faces on a tile
border reach one step below a wet neighbour's level, under its surface, so a
neighbour waiting to redraw never opens a crack. Solver, navigation, flooding and
saves keep using exact levels. `tools/performance/WaterMeshChurnProbe.gd` measured
the owner's quicksave: 73% of per-tick tile changes were under 1/1024 block;
redraw demand fell from 100 to about 5 tiles per second. In the camera benchmark,
water rendering fell from 3.2 to 0.55 ms per frame, the mesh backlog from about
860 ms to 14 ms, and frames over 16.7 ms from 116 to 32 of about 540.

**Water ticks spread across frames (2026-10-22):** live play (`WaterManager.advance`)
no longer runs a whole 0.1 s tick in one frame. Sources and the tick's cell count
(up to 384) are fixed when a tick starts, and its cells run in proportion to the
time elapsed toward the next tick. Changes and moisture still flush once, when
the tick closes: flushing mid-tick would restart soil moisture for a cell whose
level crossed a threshold and came back. A save finishes the open tick first, so
saves stay on tick boundaries and the format is unchanged. `step()` still runs a
whole tick at once for tests. `WaterTickSpreadTest` requires identical water,
queue, totals, moisture and clock to whole ticks. On the 2026-10-20 quicksave the
worst water frame falls from 13 ms to 6 ms and running-game frame p95 from 26 ms
to 20 ms.

**Water flow loop (2026-10-14, 184):** `WaterFlow` reuses quantities
within ordered transfers, stores receiving ceilings with invalidated terrain
connections, and traverses the live wet prefix of cached reach geometry without
building temporary key arrays. Each cached connection keeps its receiving
ceiling; the terrain-edit invalidation that drops a connection refreshes both
sides, and restore clears them. Live quantities, dry boundaries, the integer
remainder split and current flux stay authoritative. A per-tick notification
cache was tried and dropped: its controlled gain was small and its native runs
mixed. The prior solver matches across 3,200 differential ticks; all 16
final-source fixtures pass. Tick cadence, rounding, sources, queue
order, offscreen activity and saves are unchanged. Controlled full-world water
CPU falls 21%; matched uninterrupted native pans show 15–22% cheaper water
updates and 8–12% lower frame P95, with occasional larger stalls still present.

**Water current animation (2026-10-14, 183):** removes periodic
whole-field current-update stalls. Cosmetic samples own accumulated flux and
compact volume snapshots, then drain across frames within a soft 1 ms budget.
The solver records later telemetry separately and continues unchanged, including
offscreen water. No mass, solver schedule, queue or saved state is modified.
`WaterSurfaceMotion` takes the solver's `surface_flux` dictionary (the solver
starts a fresh one) and copies only the volumes of flowing or still-decaying
currents, so later simulation cannot change a sample. It works in batches of 16,
checking `rendering.motion_budget_ms` (1.0) between batches; the capture itself is
atomic. One sample runs at a time, at least 0.2 simulation seconds apart, and
newer flux waits for the next sample with its real elapsed time. Pause lets a
captured sample finish, then freezes. Reload, a clock reset or a new solver
discards pending work and clears the current field, but keeps the mesh slots.

**Damp-ground rendering (2026-10-14, 182):** removes the
periodic whole-mesh rebuild. Soil contact and fractional water notifications
feed a disposable tile index; rendering proceeds within a soft 1 ms frame
budget. Wetting/drying equations, water amounts and persistence are unchanged.
The renderer's rules are in doc 24 ("Damp-ground scheduling").

**Water solver performance (2026-10-14, 181):** `WaterFlow` caches valid space
ceilings and flat-reach geometry, and skips redundant neighbor wake work.
Wet/dry boundaries remain live; terrain edits and reloads invalidate geometry.
The caches hold topology only, never water levels. Any terrain edit clears every
cached reach (a reach can start up to `level_reach` columns from the edit) and
the edited column's ceilings; restore clears every cache, and a changed
`level_reach` clears the reaches. Cached reaches are capped at 8,192
(`MAX_CACHED_REACHES`). Waking a neighbour checks the queue first, so insertion
order is unchanged. `WaterManager.advance` closes at most four ticks a frame and
carries the rest as time owed. Simulation cadence, cell budget, transfer order,
conservation, moisture and save formats are unchanged. Native fresh-world average water-update cost falls by
about one third; the original solver and final code match in 1,400 differential
ticks. Optional stage timers are disabled during normal play.

**Water mesh scheduling (2026-10-14, 179):** moves geometry
construction to workers with private snapshots. Coalesced, camera-prioritized
requests use at most two jobs and a 2 ms soft main-thread preparation/upload
budget. Slice/reload epochs reject old results; unseen water still simulates.
Water heights, flooding, appearance and save formats are unchanged.
`WaterRenderer` copies one tile plus its halo into private containers: one ring of
columns whatever they hold, and five more of water only, read from
`WaterManager.water_columns` so dry ground is never asked about (2026-11-20).
`WaterMeshBuilder` turns that copy into geometry and waterfall/splash sites on a
worker, reading no live node, solver, terrain or GPU state; the main thread polls
finished jobs (never waits for one) and builds the `ArrayMesh`. The budget and job
count are `rendering.mesh_budget_ms` (2.0; one capture or upload is atomic) and
`rendering.mesh_jobs` (2). The nearest pending tile goes first, tiles outside the
frustum after those inside; every eighth dispatch takes the oldest, so distant
water still updates, and a tile marked again while waiting keeps its first
timestamp. A changed tile keeps its old mesh until the new one is ready, an
exactly unchanged capture reuses it, and a tile with no visible water captures
empty, so hidden pools and films never rebuild it. An empty capture keeps which of its
water stood unseen (`hidden`), so hidden water that only changes level is not captured
again; before 2026-11-20 a cut over the river captured its hidden tiles about three
times a second. A slice or view change hides
the old meshes at once; scene teardown joins outstanding jobs.

Status: **Water simulation, river generation, voxel presentation and soil moisture
implemented 2026-10-10.** Physical brewing-water hauling and production remain
planned. This supersedes the earlier permanent-water-block and no-flood rules.

## Current implementation

Rivers are crossed on built logs (doc 32, "River crossings"). Construction never
builds into standing water, so a deck sits above the surface. The log bridge furniture,
whose deck left the water untouched, was retired on 2026-10-27.

### Under a deck

**A deck does not hold a river back while the water runs free beneath it** (2026-11-26).
- **The rule.** A column's water shares its level with the columns along its reach that
  stand on the same floor, whatever is over them (`WaterFlow._reach_geometry`). A deck's
  blocks are solid terrain, so water cannot rise through it: when the level those columns
  would share stands above a lower roof among them, only the stretch under the root's own
  ceiling shares it, and the ordinary transfers between neighbours carry the rest
  (`_level_wet_reach`, `_reach_rooms`). So a deck that the water reaches still holds a flood
  back, and blocks set in the channel still dam it.
- **Why.** Until then a reach stopped at any column whose roof differed from the root's, so
  a deck cut the river's levelling in two and only the slow transfers crossed under it. In
  the starter settlement a crossing two logs wide over water 0.8 deep, level with the banks,
  raised the river from 0.8 to 1.7 upstream and dropped it to 0.55 downstream in four minutes
  at double speed; a deck one block higher did the same. Measured in the owner's colony on
  2026-11-16: a stone deck four blocks long, one block over a bed at 41, held the river at
  44.1 above it against 42.1 below. With the rule above, the same crossing leaves the river
  as it runs without one: 0.73 to 0.86 along the reach in both.
- **Checked** by `WaterFlowTest` ("a deck over free water", "water rose through a deck").
  The owner had left open whether a deck should let a river through; this is my answer to
  it, made because the starter settlement's crossing would otherwise have flooded its camp.

**A long flat reach carries almost no current** (measured 2026-11-22, seed 2637052590). The solver
equalizes the levels of neighbouring columns, so it conducts like diffusion, in a time of length² over
its conductance, not like a wave. The lowland river there runs 885 columns on one bed (a shelf crossed
two blocks down, below the lake's surface), and a slope of 0.3 block seeded along it stood where it was
for twenty minutes of water time (column 600: 19.22 at 100 s, 19.23 at 1,300 s), while the spring's
water piled up at the reach's head (19.32 to 19.55). Such a river is standing water near
its lake and shows twinkles, not streaks; its current shows where it falls or runs steep upstream.
That is the river's look, not a fault: the owner saw it as clear water on 2026-11-27 and found it
fine. Whether the head goes on rising to its banks was never watched (to-do, "The lowland river's
head rises").

Duck navigation reads live water levels and excludes unsafe waterfall approaches
and cave water. Ducks do not add/extract volume, irrigate soil or change terrain;
their wakes/splashes are cosmetic. See [45 — Wildlife](../40_economy_colony/45_wildlife.md)
for swimming, shore access, drainage escape and flights.

`WorldGenerator` loads `data/world_gen/water.json` and carves a guaranteed downhill
river from a high rock face to the main lake, after validating the macro shelves
and before placing caves. The Y115 summit and bedrock stay protected. Channels
vary with the seed and include collection pools, quiet reaches and cascades.
Normal reaches have a two-cell carving radius (about five voxels across), with
short one-cell-radius narrows and a small spring mouth. Pools remain wider, and
waterfall landings (drops of two blocks or more) widen into plunge pools
(`river.pool_radius`). Each quiet reach starts with a shallow downhill depth
gradient: a brim-full flat channel would make the spring wait for a drawdown wave
to cross the whole terrace before supplying the stream.
The first four cells outside the cave continue its three-cell stream straight
ahead before joining the seeded bends. The cliff lip has real air clearance
across that opening; dry ledges cannot pinch the outlet with an immediate turn.
Existing optional tarn basins remain finite stores; they are not required sources.
River beds also account for the actual dry perimeter after cliff detailing,
carrying lower cuts downstream to retain banks and downhill exits.

`WaterManager` seeds finite volume once, then uses `WaterFlow` to exchange integer
millionths of a block cubed between solid-separated vertical spaces. Open basins
rise, equalize and spill at terrain sills. Mining can connect surface water to
underground pools. Solid placement retains displaced water rather than deleting it.
A bounded active queue sleeps quiet lakes; simulation time follows clock pause/speed.
Free waterfalls prefer the lowest receiving surface; they do not distribute flow
equally onto higher neighboring terraces while the lower channel is open
(`WaterFlow.lowest_receiving_level`; duck navigation asks it too). The picture does
not follow that choice: a fall is drawn over its whole drop ("Falls" under "Voxel
presentation").
Spaces come from terrain solidity alone (`WaterManager._spaces`), so furniture and
doors are not watertight. Standing water (at least 1/16 block,
`simulation.standing_depth`) reads as a water block in `WorldData.get_live_block`,
so new navigation and placement avoid it; flooding never damages or removes
existing plants, including on load. `levels_changed`, which NavGrid and wildlife
navigation hear, fires only when a space's occupied top crosses a voxel boundary,
not on every fractional change.

The spring's wet stone adds at most 2 blocks³ per simulation second,
inside a real cave with a pool and dry access ledges. It stops at the existing
maximum discharge level. A loose dry stone rests on the lakebed at the existing
intake, replacing the decorative shoreline arch/fissure. It removes at most
8 blocks³/s, only above surface level 19
(the top of old water-block Y18), so its depth cannot empty the lake. The rates
are `simulation.spring_rate` and `outlet_rate` in `water.json`.
Both are one-block rock models from the furniture art pipeline (`wet_stone` and
`dry_stone` in `tools/art_data/voxel_furniture.json`), the wet one darker. The wet
stone rests on the ledge beside the pool; the dry stone sits on the lakebed.
`WaterStones`, a child of `WaterRenderer`, renders and inspects these models with
normal underground lighting and slice/discovery visibility. Water does not hide a
stone (the owner's call, 2026-11-26): clear water shows it by how little water lies
over it, and it can be picked through the water. Its model is drawn 0.01 block into
its bed (`WaterStones.SUNK`): a stone is a block high and a wet stone fills its water
exactly to its top, so the top would otherwise lie in the surface. Natural stones start
disallowed: inspection and their water effects continue, while colony interaction
is blocked. Allow alone does not auto-haul a placed stone. Deliberate
Pack/Move/Place uses real worker jobs and individually identified items (doc 110).
Packing is two seconds of UNINSTALL work (`stones.*.packing_seconds`) from a
walkable dry stand beside the stone, and a Move destination needs one too, so a
stone under deep water cannot be collected. Packing progress survives
interruption, and the effect runs until the item exists. Disallowing a stone
cancels its packing and Move orders. Packed, carried and stored stones are inactive.
Relocated wet stones supply their new base up to their top; relocated dry stones
retain the receiving surface at placement (at least their top). Removing support
settles both a placed stone and its effect. The spring's natural wet stone feeds the river's
mouth, a cell of its own, so mining its ledge drops the stone while the spring keeps its
mouth and level (2026-11-09; before, the spring moved into the stream floor and stopped).
A stone settles its effect only when its water comes in at the stone itself. Models add no water displacement or
navigation occupancy. `WaterManager.grant_stone(kind, cell, disallowed=true)` makes
one more inactive loose stone with a new `water_stone:N` identity for a future
scenario, using the same work, permission and save paths; placed stones act each
tick in a fixed order (wet stones first, then by id). The acquisition scenario
remains future work.
The `base:terrain:water:source` key is an occupancy identity, never an inexhaustible
block. `WorldData.get_live_block` overlays current water on authoritative terrain.

Soil irrigation reaches up to three cells by Manhattan distance, with weaker
coverage farther away. Water must intersect the nearby root elevation; it cannot
irrigate through an entire rock shelf. Nearby soil wets gradually (two game hours
for full saturation) and dries over 24 game hours. The sparse analytic moisture
history is saved separately from liquid volume. `SoilMoisture` is read at a given
time, so queries and rendering never advance it, and wetting soil takes no water
from the source. No crop damage is applied. The radius and hours are `irrigation`
in `water.json`: initial balancing values, not final crop requirements.

Water uses fractional-height voxel surfaces painted by depth, banks, current and
falls and see-through where it is shallow, with mist at falls and local water
ambience ("Voxel presentation" below).
Damp soil and a soil-only moisture overlay explain irrigation. Cave discovery, slicing,
underground lighting and the shared sound bus still apply.
A fall is drawn wherever water drops more than one block onto a lower floor, down every
such side of the water it leaves. It is a body of water that stands out from its cliff,
from the lip at the surface's own edge down to under the pool, or onto the ground, it lands
on ("Falls" under "Voxel presentation").
Depths below 1/16 block are conserved surface films: damp ground rather than blue
standing water, without blocking navigation/placement or producing waterfall
effects or sound. Under a fall the picture may lay a wash over such ground, which is
drawn as water and is none ("Falls"). A rule that asks whether ground is under water asks
`WaterManager.has_standing_water`, never `depth_at(...) > 0`: the fishing spot and the
field rules asked the second until 2026-11-16 and refused damp ground (docs 42, "Fishing"
and "Fields"; `FishingTest`, `FarmingTest`). A film stays once it lies: in a copy of the
owner's colony the banks were still damp two minutes after the river that wet them had
fallen back.

Development → **DEV: Water** offers feature locations, spring stop/start,
a test dam/removal, a measured lake withdrawal and the moisture overlay. The dam
uses real terrain edits and survives saving. It is a developer control; ordinary
construction jobs and brewery/container hauling are separate planned systems.
`WaterManager.extract(cell, requested)` supplies measured finite withdrawals for
those future jobs; callers must handle access, transport and container ownership.

Current saves require the `water` owner (restore priority 11, after mining). Its
volume deltas, active queue, displacement, source/outlet switches, simulation time,
soil history and solid terrain edits survive JSON exactly using integer units
(millionths of a block cubed, and microseconds for time). Spring input, outlet loss
and extraction keep separate totals (`added_units`, `drained_units`,
`extracted_units`). Stone identity, permissions, placed state, effect location/head
and packing progress are also saved here. Physical inactive items save with their
loose/cargo/storage owners, and Move destinations with furniture plans. Validation
rejects negative or over-full volumes, negative totals or times, and duplicated or
out-of-range cells before the world changes. It requires the natural `wet` and
`dry` identities and one physical owner for each stone identity, allows a packing
order only on a placed, allowed stone, and at most one Move plan per stone.
Water layout version 6 adds channels below the lake's surface that start full to it (5 identified the
aligned spring outlet, real cave and wider, bank-aware terrain); saves using the earlier river bed are
rejected rather than applying incompatible deltas.
Raise `RiverLayout.VERSION` whenever generated river terrain or initial volumes
change; changes to stone art or water appearance keep it. There are no migrations
for older development saves.

The spring cave (doc 106) is a real chamber cut by `SpringCaveLayout`, 8–10 cells
into the mountain (`spring_cave` in `water.json`), reaching up to 22 where rough
cliff ledges would otherwise leave its back without a rock roof two blocks thick.
Terrain blocks form every wall, floor and roof: a three-cell stream between raised
dry ledges, widening into a pool at the back. The spring's source is that back pool, and its maximum head is the
mouth's level. The cave is open to the surface, so generation reveals it
(`InteriorTracker.reveal_surface_caves()`, again on each load) without mining
deltas, and it then uses the discovered-cave shell, slice, picking, navigation and
lighting paths; daylight follows its real entrance.
The cave reserves terrain separately from enclosed cave systems. Fractional water
interfaces are closed even below 0.002 block; steps below 1/8 block use surface
lighting, while real drops retain vertical faces. Sky access follows solid terrain,
so water cannot leave black cells by masquerading as an opaque voxel roof.

## Agreed water supply and geography

**High rock spring → stream/cascades → optional pools or tarn → lowland lake → outlet**

- Guarantee a natural spring on an upper mountain face, emerging from a visible
  crack or small cave. Its seeded position and elevation follow the terrain;
  the old Y54 tarn is not the required origin. Place it high enough to supply
  useful mountain terraces without promising gravity-fed water above the source.
- Guarantee a descending river connection to the main lake. Vary the route,
  channel widths and drops by seed. Preserve the world's voxel shelves and
  protected summit/bedrock constraints when planning the route.
- Include useful quiet stretches between waterfalls. These provide sites for
  collection points, farms, reservoirs and future workshops.
- A tarn is optional: a natural basin along the route can retain water before
  spilling over its lip. Other seeds may have several small pools and cascades.
- Springs and outlets begin as disallowed natural stones. Following milestone
  110, players may deliberately allow, pack and relocate them through dwarf work.
  Later scenarios may award additional stones without changing the water model.

## Finite storage, renewable flow

Ordinary water has finite volume. Lakes, pools, reservoirs, channels and cisterns
store water; transferring it does not create more water. Only an explicit source
adds water, at a configured, limited rate. Demand can exceed replenishment and
lower stored reserves, but the colony does not face inevitable exhaustion of a
fixed world-generation supply.

The spring's elevation defines its maximum discharge level. Submerging its mouth
with backed-up water stops further discharge until the level drops. It does not
keep creating water above its own maximum level. This still permits extensive
flooding below the spring.

The lowland lake has a dry stone on its bed with a defined retained surface level.
It drains excess above that level, rather than constantly deleting stored water.
The user chose a loose stone instead of a decorative shoreline opening.
Interrupting upstream supply must not cause the outlet to empty the lake below
its threshold. Water drawn by dwarves or released through a lower excavation
can still lower the lake.

Source rates, outlet capacities, elevations and storage volumes need later
balancing. Do not use matching constant source/sink rates as a substitute for
water levels and available volume.

## Channels, dams and real flooding

Water follows terrain and connected openings. Players may divert part of the
river into farm channels or storage while allowing the main course to continue.

| Terrain change | Required behavior |
|---|---|
| Block a channel | Incoming water accumulates upstream and raises the surface. |
| Water reaches a low bank | It spills over and seeks another downhill route. |
| Excavate into a reservoir | Stored water escapes through the opening and can flood excavations. |
| Build a suitable dam | A reservoir forms; the lowest spillway controls overflow. |
| Open a drainage route | Water leaves the flooded area according to available volume and elevation. |

Flooding must develop at a readable rate. Rising waterlines, stronger flow at
constrictions, wet banks and changing waterfall sound should give players time
to respond. Natural source limits must not prevent ordinary bank overflow.

Drowning, crop damage and floating goods are separate decisions. Terrain flooding
is approved; those additional consequences are not implicitly included. Pumps,
pressurized pipe networks, rainfall replenishment and drought
events are also outside the agreed first version.

Gravity and water levels drive this system. No mechanism should move water above
its supplying head without a separately designed lifting system. The old
"downward then sideways per cell" pseudocode is not a settled implementation:
the implemented conservative column-space solver is tested for backed-up water,
rising reservoirs and spillways. It does not implement a pressurized pipe network;
Stonehearth's pressure-channel implementation was not copied.

## Farming and brewing connection

The primary challenge is obtaining, storing and delivering enough water for
agriculture and alcohol production.

- Soil moisture is separate from standing-water volume. Filled ditches gradually
  hydrate nearby suitable soil over a short, visible distance; moisture fades
  gradually when the ditch dries. Larger fields can benefit from internal channels.
- Damp-soil visuals and a moisture overlay should explain coverage. Exact reach,
  crop requirements, consumption and drying rates remain balance decisions.
- Dwarves draw and transport measured water to brewing storage/workplaces. Hauling
  distance, access, source throughput and storage capacity should matter.
- Gravity cannot supply a farm or brewery above the source. Settlement elevation
  and hauling remain meaningful choices, including on the Y115 summit.
- Reconcile planned brewing recipes with water's agreed role before implementing
  production. Longbeard Ale currently lacks a water input; quantities and container
  handling are still to be designed. This agreement does not edit recipe data.
- **Fields** (doc 309; the rules are in doc 42, "Fields"). Live since 2026-11-14: soil counts
  as damp from 0.3 of full moisture (`farming.damp_from`), damp soil grows every crop a
  quarter faster, and pumpkins are sown and grow only in damp soil. A day of rain or storm
  makes every open field damp; rain adds no water to the world. Tilled soil is `dirt` to the
  moisture rules, so it wets, dries and shows damp as dirt does. Fields only read
  `soil_moisture_at` and `has_standing_water`; a tile under standing water is left alone, and
  flooding takes no plant.
- **Fishing** (doc 289; the rules are in doc 42, "Fishing"). The lake, the tarn, the river and
  the spring cave's pool each hold a fish stock that catches lower and that regrows; water the
  player makes holds none. Fishing only reads `depth_at`, the live blocks between a bank and
  its water, and the generated footprints (`lake_columns`, `tarn_columns`,
  `river_layout.columns`, `spring_cave.water`), and never moves water.

## Voxel presentation

**Painted water (2026-11-20, 314; the owner's pick of three shown looks).** One
look for rivers, lakes, pools and floods, everything on the models' 1:16 cell grid. Since
2026-11-26 it is see-through where it is shallow ("Clear water", the last part of this section).
`rendering` in `water.json` holds what the owner may want changed: the seven colours
(`colors`), where the tones change (`tone_depths`), how wide the shore bands are
(`shore_bands`), how many streaks a current carries (`streak_density`), how much
sunlight water keeps in a cast shadow (`shade_keep`) and how far falling water stands out
from its cliff (`fall_body`, `fall_body_share`).

- **Tones.** Four tones by depth (shallow under 0.3 block, mid under 1.5, deep under 4,
  abyss beyond). Water within 0.75 block of a bank is one tone lighter, and the deepest
  water has a second band out to 2.5 blocks, so a lake has a shore. A slow breeze lays
  wide lighter patches on still water. Painted water (drawn while a view dims the world)
  gives a film under 0.35 block some of the colour of the ground under it, so a flooded
  bank reads as wet ground; clear water shows the ground itself.
- **Shallower water is a shore.** Water lightens toward shallower water of its own (the
  same water, at the same level) as toward a bank, by the same bands, so a tone never ends
  along the square edge of a column:
  - within 0.75 block of water a tone or more shallower, water takes the next lighter tone;
  - the deepest water takes mid there and keeps its second band, deep, out to 2.5 blocks;
  - beside deep water the deepest stays deep for 0.75 block more, as if the deep water stood
    where that second band starts;
  - along a bank the rim is the shallow tone wherever the water is mid or shallower, and it
    carries on 0.75 block past the end of such water, rounded off; elsewhere the rim is mid.

  So a river's water runs into its lake's shore band with no seam, a shelf under a lake is a
  soft patch with the lake's bands round it, and a river that deepens changes tone along a
  curve. Water of one depth looks as it did. Shadows the banks cast on water are the world's
  own and stay square.

  The shelves themselves stay. The river's cut takes the lake's dry lip down to its own bed,
  which leaves a shelf one block deep in deep water at the mouth, and lake shores have such
  shelves every few columns. Taking them out would change generated terrain and end saves; the
  look hides them instead.
- **Banks.** Foam one to three cells wide along every edge of a water (a bank, or other
  water at another level), broken into dashes. It piles up where a current runs and
  slides along with it; on quiet water it comes and goes, with a faint second line that
  walks out and fades.
- **Current.** Thin runs of cells and a few two-cell flecks ride the current along its
  main axis, faster and denser in faster water and white where it quickens toward a lip.
  Still water has none, only a few twinkles. Two sets of runs crossfade, so the pattern
  never tears where the pace changes. The way they lie, along x or along z, is read from the current at
  the middle of each 1/16 cell (`water_current_at_cell`, from the screen derivatives of the mean
  current), so at a bend the two ways meet on a diagonal staircase of whole cells, with no sliver.
- **Falls.** Falling water is a body, not a sheet on its cliff: a sheet is a line to a
  camera that looks down on it or along it, which is how the game is played. The body is as
  wide as the water that feeds it and stands out from the lip a quarter as far as the water
  drops (`fall_body_share`), half a block at most (`fall_body`): a drop of one block stands
  out a quarter of a block, and one of two blocks or more the full half.
  - Its top, the **crest**, carries the water from the lip out to the **brink** it drops
    from, and sinks a quarter as far as it runs out (`WaterMeshBuilder.CREST_SLOPE`).
  - Its **face** stands under the brink, and an **end** closes it at each side.
  - All of it reaches down to a little under the lowest corner of the pool it lands in.
  - How far it stands out is worked out at each end of the lip, from where the water lands
    there. Bodies side by side so meet in one face, and where a drop runs out to nothing at
    a corner the body runs out with it.

  A fall's body is paler water with white dashes that run over the crest and down the face,
  white along the brink, churn at its foot, and on the pool below foam at the foot and rings
  that walk out and fade. The crest is lit as a surface and each upright part by the way it
  looks, so the body reads as a block from any side. Small white cubes of mist lift off a
  quarter of a block before the face (`WaterRenderer`, one batch, at most 2,048, only for
  falls in view within 120 blocks).

  **A step is a body too.** A step of an eighth of a block or more that is not a fall is
  broken white water in the same shape, by the same rule. A river's bed drops a block at a
  time, and whether the water there counts as a fall or a step turns on which side is a few
  hundredths deeper, so along one drop the two lie side by side and change places as the
  water moves. Drawn alike they are one ledge of white water. A step smaller than that is
  part of the surface, as before.

  **A fall covers its whole drop (2026-11-27).** From the owner, on a fall that left its
  cliff as three thin strands with bare rock between them: "I wish it would populate the
  entire fall"; and after playing what follows, the same morning: "huge improvement". The
  solver pours a water down its lowest side only. Of a river three wide
  the two outer columns so poured off the sides of their ledge and the middle one down its
  front, onto a step whose ends stayed dry. The picture does not follow that choice:
  - **Every open side falls.** A fall is drawn down each side where the water drops more
    than a block onto a lower floor, whether the solver pours it there or not, down to the
    water or the ground it lands on.
  - **A fall wets what it lands on.** Where it lands on ground that holds no standing
    water, a **wash** is laid there: a sheet of water 0.1 block deep
    (`WaterMeshBuilder.WASH_DEPTH`) that carries the foam of the fall's foot. A wash falls
    on in its turn, down every open side of its own, for three ledges
    (`WaterRenderer.WASH_LEDGES`). So a river leaves a stepped cliff as one curtain as wide
    as itself, tier under tier, with white water on each step.
  - **A wash is no water.** It has no volume, and the solver, the save and every rule of
    the game know nothing of it: a dwarf walks over it, it waters no soil, no duck swims in
    it and no fishing spot stands in it. Water that comes to stand there takes its place.
    It is laid only where the colony knows the air, under the open sky or in a cave it has
    found, by the test water itself passes (Hard Rule 11).
  - **Mist and sound follow a current,** and a wash has none, so a fall that leaves a wash
    is listed under the water that feeds it (`fall_sites`).
- **One surface.** Neighbouring columns whose levels are within 0.6 block
  (`WaterMeshBuilder.JOIN_STEP`) are one water: they share the height of each corner
  where they meet (the mean of their levels), so a river slopes from column to column
  instead of stepping, and nothing is drawn between them. Water more than that apart
  keeps a face between its levels. Nothing is drawn against solid ground.
- **The cut.** Water whose floor is above the cut is not drawn, as before. Where it
  falls to water or ground under the cut, the fall's body is drawn from the cut down, by
  the tile it lands in, and its foot foams. The cut closes it level, as a crest with no
  brink: the brink is hidden above. So does a cut that runs through the water a fall
  leaves. A wash above the cut is hidden as water above it is, and what falls from it
  shows from the cut down. `WaterSound` hears a fall while more than a block of it shows.
- **The edge of the world.** Water that reaches the edge is drawn in section: a wall standing on the
  edge from its surface down to its floor (`WaterMeshBuilder.CUT`), a tone for each depth under the
  surface by the same four tones and depths as the top, so a lake shows how deep it is where the world
  ends. Beyond the edge counts as more water, so there is no bank, shore band or foam along it. The wall
  leans out 0.025 block at its foot, clear of the ground's own face; the ground's grey wall shows below
  the floor. Under a cut it runs from the cut down. `WaterEdgeCutTest` covers it.
- **Light.** Water is lit like everything else (`water_surface.gdshader` is the shared
  lighting include with `WATER_SURFACE` defined; other materials no longer carry any
  water code). It has no gloss. In a cast shadow it keeps 45% of its sunlight, so a
  river in a gorge still shows its foam.

**How it is built.** Nothing is drawn from a map of the world; each tile's mesh carries
what its shader needs, so it stays inside the worker pipeline above and stacked pools
stay separate. `WaterMeshBuilder` documents the layout at its top: a quad's kind
(surface, fall, step, edge, cut), its depth or height, the ground under a film, which
of its eight neighbours are not its water, and at its four corners the distance to the nearest
bank, fall foot and fall lip and the motion slots of the columns meeting there. A body of
falling water is four quads of the kind fall or step (`_body`). Its upright parts count down
from the brink. Its crest is the part lit from above, which is how the shader knows it: it lies
flat, so it says itself where along the lip each corner is and how far back from the brink, and
the dashes that run down the face run on over it. Banks
are measured by two sweeps over the tile and its halo; feet and lips spread from each
fall through the water that joins it. Beside its bank's distance each corner carries the
distance to the nearest shallower water of the same water, its shallows: the two are bytes
in one number, so that channel is four floats. Shallows are measured only in a tile that
holds more than one tone, out from the shallower columns through the deeper water and once
for each tone that water may lie under (`_under`). Every water at a corner reads the same
distance, so a band's edge crosses from deep water into the deepest with no jog. Which tone
a depth is has one place, `WaterPalette.tone_index`; the shader reads a depth the same way. The vertex shader reads the current of the
columns meeting at each corner and the surface interpolates it, so the current runs
smoothly across a river with no remesh.

**Washes are found with the tile's capture** (`WaterRenderer._capture`, `_washes`), on the
main thread, where it can be asked which air the colony knows. From each water shallower
than 1.5 blocks (`POURING_DEPTH`: water that pours off a ledge runs shallow over its lip, and
a lake's deep water is not asked) every open side is followed down. The washes go to the
builder apart from the water's own amounts (`washes` beside `mass`), each with the water that
feeds it, so what the renderer later compares with the solver is the solver's alone; the
builder gives them their depth in a table of its own. A wash is filed as water is: above
the cut, around the tile or in it, with the colour of its ground and no current (motion
slot zero). Falling water is drawn down to whatever ground it lands on, so ground that
changes beside drawn water asks for its tile again though no water moved
(`_on_block_changed`). `WaterSurfaceMeshTest` covers a water with two open sides: both
falls, the washes under them, each cut, and that the solver's water is unchanged.

**What it costs** (the owner's colony, their camera, the river running; 2026-11-20 and
2026-11-23). The water view takes 0.34 ms a frame on the main thread with the cut at 47 and
0.46 with it off (0.32 and 0.38 before the painted look). A full tile's build on a worker takes
22 to 26 ms where it took 10 (the river's mouth 25.3, open lake 26.2, a river tile 4.3, falls
7.0). The view draws about 62,000 vertices with the cut on and 71,000 off (150,000 and 168,000
before), since nothing is drawn against solid ground. On the graphics card the prototype cost
about 0.06 ms more than the old water at 3840×2160; the shallows' extra sums per pixel were not
measured. A tile's capture, the main thread's share of a redraw, takes 1.3 ms for a river tile
and 2.5 for a tile of open lake since it finds the washes (0.9 and 2.1 before; 2026-11-27,
thirty captures each).

**Tried and dropped.** At a bend: streaks lying eight ways, with diagonal runs (the diagonal
stipple reads as another texture), and one way for each column (the corner squares off). At a
river's mouth: blending the tone between the middles of columns (the rectangle keeps its shape,
its corners a quarter of a block round), blending between corners (shapes two columns wide come
to a point and one column wide vanish), and a smoother blend with shallow water limiting how far
a bank may seem (the lake's deep band narrows round the mouth, with a notch).

**The current that is drawn (2026-11-20).** `WaterFlow` records transfers only as
optional telemetry (`surface_flux`), which the solver, mass accounting, queues and saves
never read. `WaterSurfaceMotion` makes two currents of it, by water space (so stacked
pools stay separate):
- `velocities`, the measure a second or so behind (0.85 s). It follows the solver's
  bursts: in the owner's colony the whole river reach moves about every eleven seconds
  and records nothing between. `WaterSound` follows this one, as before.
- `steady`, the same measure averaged over 24 water seconds (`STEADY_SECONDS`), brought
  up to date every two (`DRAW_SECONDS`). It starts as a plain mean, so a new current shows
  with its first burst. `current(key)` and the lookup texture hold this one; the marks
  and the mist follow it. Only currents strong enough to register in `velocities` are
  gathered, so a lake's thousands of tiny exchanges never join the pass.
Both respect pause and speed, never change mass or saved state, and are discarded on
load. All motion runs on the water clock (`smooth_elapsed`, wrapped every 3,600 s for
the shader's arithmetic: once an hour of running water the marks jump for one frame).

Two things follow from the average. A current that stops is drawn for about a minute more
(water that drains away stops at once), and a burst cycle much longer than eleven seconds
would show as streaks slowing and quickening. The river's voice follows `velocities`, not
`steady`, so it may swell with each burst. Why the solver moves a reach in bursts was not
traced; the likely cause is its bounded queue (`max_cells_per_tick`, 384 cells a tick) coming
round to a reach once a cycle (`00_todo.md`, "The river runs in bursts").

**X-ray** draws its own still water (doc 24); it takes the tone for its depth from the
same colours (`WaterPalette.tone`).

**Water ambience (2026-10-10, 108; recordings 2026-10-28):** recorded waterfall
rush and gentler brook water replace the former synthesized loops. The two
mono PCM assets live in `assets/audio/ambience/water/`; their paths are configured
under `audio` in `water.json`. `WaterAudioBank` loads and caches them, while
`WaterSound` prepares streams on a background thread. River loops for 29 seconds
and waterfall for 31, with two-second crossfades. CC0 source masters, processing
and credits are in `tools/audio_sources/water/`, rebuilt offline by
`tools/generate_water_audio.py`. Two bounded spatial voices follow visible measured
currents, fade with camera focus/zoom, and use the shared Work volume/mute
controls. Quiet lakes, hidden or drained water stay silent; pause/loading stops
playback. Stream caches and playback are transient. Its rules are in doc 13,
under `WorkFeedback` (`WaterSound`).

Keep blocky shorelines, readable depth and visible changing water levels. Falling
water gets separate block-shaped effects responding to actual flow.
The high spring should read as a landmark: dark rock opening, bright moving water
at the mouth, and a small splash pool where appropriate.

Use batched geometry, never a scene node per water cell. Separate water materials
or effects may be needed alongside the chunk pipeline. Normal lighting, slicing
and undiscovered-resource concealment must remain correct. Effects display the
simulation; they do not create water or determine authoritative terrain state.

### Clear water

**Built 2026-11-26 (327) on the owner's three calls,** made from a sheet of pictures: clear to
four blocks with the painted tones kept, a stone under water shows, falls stay solid white. It
changes only how water is drawn. The owner looked the same day: "Water looks good", "Depth,
clarity look good", and the falls read as a thin line, which gave them their body ("Falls").

- **What is clear.** The painted tones, bands and breeze are the water's own colour, and the
  ground shows through it by how little water lies over it. With `d` the depth in blocks, water
  is `film_solid + (1 − film_solid) × (1 − (1 − d / solid_depth)²)` solid: a film 42%, half a
  block 56%, one block 67%, two 86%, three 96%. From four blocks down it is wholly solid, so a
  deep lake is painted water as before. The curve ends level, so nothing marks where clear
  ends. The numbers are `clear` in `rendering` (`film_solid`, `solid_depth`, `mark_solid`),
  handed over by `WaterPalette`.
- **What stays solid.** Foam; a streak or a twinkle, at 80% (`mark_solid`); the body of a fall
  or of a step, and the section at the world's edge.
- **The depth is measured straight down,** not along the eye's line through the water. The
  shader rebuilds the point behind each pixel from the depth the solid pass drew and takes how
  far that point lies under the water's surface. A river so looks the same however the camera
  is tilted, and anything solid in the water (a stone, a duck's hull, a good, a flooded plant,
  a dam's wet face) is tinted by the water over it.
- **Nothing bends.** What is seen through water is seen where it is. Bending it needs a copy of
  the screen and misdraws whatever stands in front of the water.
- **Two shaders, one paint.** `water_clear.gdshader` is `water_surface.gdshader` with
  `WATER_CLEAR` defined (`blend_mix`, `depth_draw_always`). The depth read
  (`water_depth_texture`) and the clear numbers are declared inside `#ifdef WATER_CLEAR`. A
  material that reads the depth texture is drawn among the see-through ones, so that read must
  never leave the block. `WaterLookTest` pins it by the clear numbers declared beside the read,
  which neither ordinary materials nor painted water may carry: a shader's list of uniforms
  does not name the depth read itself.
- **Where it is drawn.** Render priority −50 (`WaterRenderer.CLEAR_PRIORITY`): after a view's
  dim (−100) and before every other see-through thing (0 and up). It writes its depth, so rain
  and its rings, zones, build plans, ghosts, mining marks and work dust lie over the water or
  hide under it as they did while water was solid. A see-through thing added later must not
  take a priority under −50.
- **Painted while a view dims the world.** The Appeal and Temperature views repaint the screen
  from what the solid pass drew (`WorldDim`, one part for both). Clear water is not in that
  picture and would stay bright over a greyed world. While a dim is in the tree `WaterRenderer`
  puts the painted shader on the water's material, and the clear one back after. X-ray's own
  view draws no water tiles.
- **The skirts are a mesh of their own.** The skirt under a tile's border lies under the next
  tile's surface. Painted water hid it; through clear water it was a pale line across the river
  at every border. `WaterMeshBuilder` hands the skirts over apart (`result.skirts`) and each tile
  draws them in a child, `Skirts`, whose `sorting_offset` (`SKIRTS_AFTER`) puts it after every
  tile's surface. A skirt then shows only through a crack, which is what it is for.
- **Hard Rule 11 holds.** Clear water shows the bed and the banks' walls, which the terrain mesh
  already drew as if the water were absent. Natural beds and basin walls hold no ore or gem by
  generation, and water in a cave not yet found is not drawn. Newly visible, and allowed: the
  bed of a pool the colony has found, and of a channel it dug and flooded. Two things must stay:
  the revealed-air test in `WaterRenderer._capture` before any water is drawn, and no bed
  colours or faces made for the water from live block ids.
- **Looks that are known and left.** Shadows fall twice, on the surface and on the bed, a
  block or so apart: the sky's midday sun stands 60° up. The bed in shadow is near black, so
  clear water in shade is darker than painted water was. Over brown earth clear water is a
  greyer blue. The bed's steps show as blocks, as at a river's mouth.
- **Cost, measured 2026-11-26** on the owner's card (Radeon RX 9070 XT), GPU time for a picture
  of 7680 × 2160, painted then clear: the colony's river 6.1 and 6.7 ms, a river close up 5.8
  and 6.4, a lake's shore 5.5 and 7.2, a lake filling the screen 5.7 and 8.6. Every water pixel
  is shaded twice, once for the bed under it. Deep water as a solid mesh of its own would bring
  a lake back to painted's cost; it is not built (`00_todo.md`, "Clear water left for later").
- **Order cannot be tested without drawing.** After a change to any see-through thing, check it
  by pictures: a build plan over a river, rain, each dimming view, and a tile border from a low
  camera.

## Simulation and persistence requirements

- Conserve transferred volume. Account explicitly for spring input, outlet loss,
  extraction and any later consumption; do not refill every wet cell as a source.
- Work on affected regions/bodies and active flow, not the entire world grid.
  Quiet stored water can sleep; a flowing river still requires bounded work even
  when its overall level is steady.
- Respect WorldClock pause/speed. Tick frequency, cell precision and threading
  are implementation choices requiring profiling, not locked values from the old spec.
- React to terrain edits and actual water levels independently of visible or
  streamed meshes. Audit consumers of today's immutable `waterline_map`.
- Persist authoritative water changes, source/outlet state and future stored water
  or soil moisture. Loading must not regenerate drained lakes or erase diversions.
  Update SaveManager's owner contract and validation when adding saved state.

Before shipping, verify several seeded source-to-lake routes, steady flow without
volume creation, reservoir drawdown/refill, an interrupted inflow with a retained
lake, blocked-channel bank overflow, an excavation breach, drainage, submerged
source shutoff, pause/speed behavior, and exact save/load restoration. Review the
spring, calm channels, falls and rising floodwater in the native renderer.

## Saved-world restoration

SaveManager opens a synchronous terrain restore context before installing final
terrain differences. During that context WaterManager records edited columns but
does not run per-voxel flow displacement, irrigation or notifications. Its existing
owner restore then installs authoritative saved volumes and queues, clears topology
and soil-kind caches, rebuilds moisture contacts and navigation tops, and notifies
consumers once. The context ends before simulation resumes and is cleared by reset.
Live mining, construction, dam breaches and water conservation use the normal path.
The context is `WaterManager.begin_terrain_restore()`; running water for each restored
voxel made saved worlds load several times slower than fresh ones (doc 247).

## Stonehearth reference reviewed

The local `P:\stonehearth` base-game source was inspected on 2026-10-10:

- `components/water/water_component.lua` models regions, volume and water height.
- `services/server/hydrology/hydrology_service.lua` responds to terrain edits and
  transfers water; `channel_manager.lua` uses level differences and cross-sections.
- `components/wet_stone/wet_stone_component.lua` explicitly adds or removes water
  at configured rates. Ordinary water bodies are separate from these generators.
- `components/growing/growing_component.lua` advances crops using timers and
  seasonal/town modifiers. No channel-based irrigation was found in this base-game
  farming implementation; old soil-moisture references are migration remnants.
- `renderers/water/water_renderer.lua` follows fractional surface height;
  `renderers/waterfall/waterfall_renderer.lua` supplies flow-responsive voxel effects.

This review informs the design; no Stonehearth code or assets were copied.

---

*Prev: [32_navigation_3d.md](./32_navigation_3d.md) | Next: [34_temperature.md](./34_temperature.md)*
