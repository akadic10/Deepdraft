# 32 — 3D Navigation

**Tile fences (2026-10-27, 277):** an installed fence post blocks its own tile as
ordinary occupancy in `PlacedEntityRegistry`, and so do a gate's end posts; the gate's
open tile stays walkable. Rails lie inside post tiles and add nothing. The tiles beside
a fence stay walkable, and no-corner-cutting closes the gap between diagonal posts.
Dwarves, ground animals and route smoothing need no fence-specific checks: the thin
barriers of the old grid-corner fences (`register_barrier`, `barrier_blocks_segment`,
`edge_clear`) were removed with them. Plans have no occupancy. Terrain cells remain
owned by WorldData, and three-block dwarf clearance is unchanged.

**Wall-light access (2026-10-12, 129):** wall lights (the log torch) install and
uninstall from a reachable walkable floor below the bracket or beside it, never
behind the wall, up to five blocks below its cell (`furniture.wall_reach_up_blocks`
in `task_config.json`; `WallFurnitureMount.work_stands`). Normal three-block
clearance and a clear reach to the mount are required. The planner searches all
candidate floors; the worker checks actual reach again at commit, and losing access
releases the work while keeping the carried item. Rungs are not work floors and
access ladders are not created automatically.

**Bedroom leisure privacy (2026-10-11, 122):** Normal work navigation still passes
through rooms and doors. Bed searches may supply a per-search floor filter to
avoid other colonists' bedrooms and take a public detour. These routes bypass
the shared work-path cache; sleep string pulling honors the same privacy rule.
Idle/ground-rest visitor exits use bounded checked segments (`DwarfPrivacy.leave`):
at most 64 floor cells a tick and 4,096 an attempt, a two-second wait after a failed
attempt, a fresh search after any navigation change, and never a teleport. Privacy
adds no permanent navigation obstacle. Who may use which room is in doc 41.

## Overview

Dwarves navigate using a **custom 3D A\* (A-Star) grid** tailored to the block world. Godot's built-in NavigationServer is not used — the voxel structure requires custom walkability rules that a navmesh cannot easily express.

## Grid Parameters

| Parameter | Value |
|---|---|
| Block / node size | One terrain block |
| Grid dimensions | Mirrors world grid: 1024 × 128 × 1024 nodes |
| Graph scope | Lazy queries across loaded terrain and deterministic generated terrain |
| Heuristic | Maximum of slope-adjusted octile and vertical lower bounds; see cost function below |

> **Agent note:** Walkability is cached lazily per chunk. Terrain `chunk_dirtied`, placed-entity `occupancy_changed`, and live water-level changes invalidate affected chunks and their clearance dependencies. Ladder changes invalidate route caches.

## Walkability Rules

**2026-10-04 mining commit timing:** WorldData's `chunk_dirtied` subscription is
deferred for thread safety. After a main-thread mining void write,
`MiningDesignationController` also calls `NavGrid.refresh_mined_block(block)` to
invalidate that chunk and the chunk below (clearance dependency) immediately.
This lets the worker snap to the new floor and choose its next block in the same
frame without stale floor/path caches. Rebuilds remain lazy; the general deferred
invalidation path is unchanged.

**2026-10-11 support recovery:** DwarfAgent also checks footing before every
unpaused tick, including idle/sleeping actors whose floor another dwarf mined.
It settles onto the first physical solid/deck below and releases stale work and
routes before pathfinding resumes. Physical support is distinct from walkability:
water or blocked headroom must never make a dwarf fall through a solid floor.
Existing rung traversal and ordinary step interpolation remain supported.
Feet embedded in a one-block raised floor (a block built where a dwarf stands, for
instance) recover onto it when the standing space above is clear (2026-10-12). Idle dwarves with no flat
stroll can take an adjacent one-block step up out of a shallow excavation.
Both use the existing clearance rules; no pathfinding rules were relaxed
(doc 115; `DwarfMovement.snap_to_floor` and `lift_from_raised_floor`).

**2026-10-11 bridge-corner movement correction:** the saved colony at seed
471286621 placed Bogorn and Ralrek at floor `(807,41,814)`, just outside a deck
at Y=43. Replaying walks from Bogorn's earlier autosave position reproduced the
same fall. String-pulling approved a line from the current cell centre while the
actor was already near its edge; the actual segment crossed unsupported water.
The support handler then correctly settled the actor onto the submerged riverbed,
where navigation could not find an exit.

`NavGrid.line_walkable_flat_from()` accepts the actual world position. Dwarf
shortcut selection, active-segment validation and leisure walks use it; static
cell-to-cell queries retain `line_walkable_flat()`. Returning to the centre of
the same walkable cell is allowed, so a task interrupt near an edge can safely
recentre instead of repeatedly failing the corner margin. Step/climb rules,
physical support and the existing clearance margin are unchanged.

`BridgeCornerWalkingTest` covers four orientations, both directions, four frame
steps, interruption at the failing fractional position and leisure rejection.
Since the log bridge was retired (2026-10-27), its deck is two rows of solid
blocks over a trench, as a crossing of built logs is.
The copied player world completes all 27 reachable test crossings without falls
(four reproduced falls before the correction). NavigationRegressionTest,
DwarfSupportTest, DwarfIdleBehaviorTest, LadderTest and
HaulingAnimationTest also cover surrounding movement. Investigation copies and
traces live in `tmp/bogorn_bridge_20261011/`; player saves are not rewritten by
this movement fix, and already submerged actors still need recovery.

A navigation node at `(x, y, z)` is **walkable** if and only if:

1. The block at `(x, y, z)` is **solid** (the floor to stand on).
2. The block at `(x, y+1, z)` is **air** (dwarf's feet level is clear).
3. The block at `(x, y+2, z)` is **air** (dwarf's mid-body).
4. The block at `(x, y+3, z)` is **air** (dwarf's head).

This constitutes the **3 empty air layers** clearance envelope above every floor cell.

### Clearance Envelope Summary

```
y+3  [ AIR ]   ← head clearance
y+2  [ AIR ]   ← mid-body clearance
y+1  [ AIR ]   ← feet clearance
y    [SOLID]   ← floor node
```

## River crossings

Dwarves cross water on built blocks: a row of horizontal logs from Build (doc 23,
"Build"; doc 31, "Stone construction") is solid floor like any other, with the same
clearance, step and corner rules, and no structure-owned supports. Each block needs
a solid neighbour, so a deck grows out from a bank, and a builder stands on the last
finished block to lay the next. Construction never builds into standing water, so
where a river is level with its banks the deck goes one block higher, with a log on
each bank as a one-block step (`LogCrossingTest`). The log bridge furniture, which
registered deck supports over the water, was retired on 2026-10-27.

A crossing does not hold the river back while the water runs free under it (doc 33,
"Under a deck"). The starter settlement has one: two logs wide, where the river is five
blocks across beside the camp (doc 13, "The starter settlement"). A job across water with
no crossing reads "No way found" (doc 31).

## Entity Obstacles

Placed entities (trees, workshops, boulders, furniture — see `12_world_grid.md`) are **not** stored in the terrain grid. The A* walkability check must therefore query two sources:

```gdscript
func _is_air(pos: Vector3i) -> bool:
    var block_is_air = WorldGrid.get_block(pos) == "deepdraft:air"
    var entity_clear = not PlacedEntityRegistry.occupies(pos)
    return block_is_air and entity_clear
```

All existing walkability rules (the 3-air-layer clearance envelope above every floor node) apply equally to entity-occupied cells. A tree trunk at `(x, y+1, z)` fails the same clearance check as a solid stone block at that position.

**PlacedEntityRegistry.occupies(pos)** returns true if any registered entity's occupancy box contains that grid coordinate. Boxes are registered on placement and unregistered on removal (see `12_world_grid.md`). Its `occupancy_changed` signal invalidates the affected nav chunks, extending downward by the three-block clearance height; walkability is recomputed lazily.

Mining maintains a separate cache of workable blocks. Its controller also
listens to occupancy changes, invalidates nearby zone destinations and refreshes
pending lease targets after the footprint updates settle. NavGrid invalidation
alone does not refresh that work cache. This distinction caused the moved-bed
failure fixed in doc 174 (`MiningZoneWork.on_occupancy_changed`).

For loose goods, explicit route goals are the usable pickup stand cells, not
the item's potentially unwalkable support cell: a work probe with explicit stands
(`NavGrid.advance_reachability`, `exact_goals`) validates the stands, while ordinary
walking still needs a navigable destination. Validate those actual goals
with live occupancy. Adjacent pickup reach can extend to a support two blocks
above the stand floor, from a cardinal neighbour only, when the item's space and
the space over the lip are clear in live terrain and placed occupancy
(`StorageComponent.ground_access_cells`, `ledge_reach_clear`); it does not increase
step height or reduce three-block clearance. Haul and fetch contact recheck that
reach before the goods change hands; a blocked reach releases the claim and leaves
the goods where they lie (doc 173).

> **Design note (verified against Stonehearth):** Stonehearth's engine handles this via a `navgrid` system that unifies terrain blocks and entity `region_collision_shape` components into a single walkability query. Our `PlacedEntityRegistry.occupies()` call is the functional equivalent — the nav grid sees one coherent obstacle space, the two data sources just live in separate registries.

---

## Vertical Path Mechanics

### Step-Assist (Upward)

Dwarves can step up a **maximum of 1 block** (0.5 m) without a jump animation:

- The neighbour node at `(x±1 or z±1, y+1)` is considered a valid lateral-plus-up connection if:
  - The destination block at `y+1` is solid.
  - Air clearance at `y+2`, `y+3`, `y+4` is met.
- Step-assist is **not** a jump — no arc, no jump physics. The agent's Y position is smoothly interpolated upward over the horizontal step duration.
- Maximum auto-step height: **0.5 m** (exactly one block). Anything taller requires stairs, ramps, or a ladder structure.

### Step-Down (Downward)

Dwarves step down up to 1 block without special animation, symmetrical to step-up.

### Between shelves (2026-11-22)

Every natural cliff is 8 or 12 blocks, taller than a step. Shelves are joined by the world's
cliff passes ([doc 43](../40_economy_colony/43_mining_materials.md), "Cliff passes"), by
ladders, and by what the colony digs or builds.
- A pass is ordinary ground: a floor three columns wide that rises one block a column.
  NavGrid knows nothing about passes and needed no change.
- `PassLayoutTest` walks a route through every pass of two worlds, up and down.
- With the shelves joined, work on another shelf is within a walk. The search limits are
  unchanged, so a job may now be reached by a long route where it used to be unreachable.

### Steps finish on their waypoint

`current_cell()` rounds height, so from halfway through a step or rung the actor already counts as
on the new floor. String pulling waits until the actor is level, so a step ends on its own waypoint
before the walk shortcuts ahead. Otherwise the last of the height spreads over the whole line and the
step pose runs for all of it. The pose also caps a step's ground at `LONGEST_STEP`, so no line can draw
a foot far from the dwarf (`DwarfStepFeetTest`).

### Ladders (live 2026-10-09); stairs and ramps deferred

Player-built wooden ladders register explicit rung supports and vertical edges
in NavGrid. They are scene-owned structures, not terrain block types.
`is_walkable()` retains solid-floor rules; `is_navigable()` additionally accepts
clear installed rungs. Only completed height is registered, so builders extend
tall routes from below without granting early access to the top. Vertical
movement costs reflect the slower climbing speed; ordinary floor smoothing
cannot skip over air. Hauling uses these same paths. A ladder's
`climb_speed_multiplier` is a share of the pace in hand (doc 41, "Pace"), so a
hurrying dwarf climbs faster too and the cost stays true at either gait.

Closing routes allow occupants to leave and workers to dismantle from the top,
while rejecting new through traffic. Interruptions/sleep return an actor to a
floor first. Route changes invalidate path caches and re-arm blocked tasks.

**Sections and cost.** A Worker makes one section from one raw log in six seconds
at a crude workbench (`data/recipes/recipes.json`). Each section installs
exactly four blocks (`data/furniture/crude_ladder.json` → `ladder`, which also holds
the install/removal times and the 0.45 climbing speed), so 4/8/12-block ledges take
1/2/3 sections. An uneven ledge rounds up to whole sections (a five-block ledge gets
an eight-block ladder) with nothing added above the last one; preview,
installation, navigation and recovery all use that height. Placement waits until
every section of the quoted route is in stock.

**Placement.** Ladders are always placed by the player; dwarves never make their own
access. A ladder climbs a continuous terrain cliff from a walkable floor at
its base to a walkable landing; a one-block rise uses step-assist instead. The whole
climbing column, including the part above a rounded-up final section, needs three
air blocks of body clearance and stays reserved while the route exists. Water,
occupied clearance, other ladders, furniture and queued
placements, plants or stones within their 3×3 spacing, and storage zones reject
placement with a reason (`LadderSystem.describe`); the upper landing must be inside
the slice.

**Building and recovery.** Workers carry each section to the route, build from the
bottom and climb the finished sections to add the next (two seconds each). Pausing
keeps the paid sections, partial work and the reserved column, and shows only the
installed sections; cancelling a route
with nothing built releases its claim. Dismantling works down from the top at 1.5
seconds per section, waits for climbers to leave, drops each section as a loose item
and can be cancelled. Terrain damage closes a route, waits for its occupants, then
drops only the installed sections. The route is rechecked after any chunk change near it, and
any failure of that check (`describe()`), not only damage to its own blocks, closes it. If a lower support is mined away, an occupant
settles down the clear column to the surviving ground; this never registers unpaid
rungs. The `ladders` save section keeps each route's height, installed height,
mode, section materials and partial work (roadmap 86).

## A\* Cost Function

```
G cost (move)     = 1.0   (cardinal)
                  = 1.414 (flat diagonal)
                  = 1.2   (step up +1 block)
                  = 0.9   (step down -1 block — slightly preferred)
For ordinary ladders (climbing cost >= 1.2) or no ladders:
horizontal bound  = octile(XZ) + 0.2 × ascent - 0.1 × descent
vertical bound    = 1.2 × ascent + 0.9 × descent
H cost (heuristic) = max(horizontal bound, vertical bound)
```

A cardinal step can make horizontal and vertical progress for one cost, so
adding full horizontal and vertical costs would overestimate. The horizontal
bound instead adds only the uphill surcharge or subtracts the downhill discount;
the vertical bound handles height differences larger than horizontal distance.
Ladder edges cost `1 / max(0.1, climb_speed_multiplier)`. Faster installed ladders
lower the vertical bound and cap the slope adjustment. If climbing plus a
downhill step becomes cheaper than a flat step, the horizontal cardinal bound
also drops to that combined cost. Both bounds are consistent, as is their maximum,
so closed A* nodes need not be reopened. Multiple-goal and adjacent-goal searches
minimise each bound over an enclosing box of acceptable endpoints: the horizontal
bound uses the lowest goal for its descent discount, while the vertical bound
uses the nearest goal height.

> **Diagonal movement ENABLED (Alen, 2026-06-10 — supersedes the original
> "disabled" rule).** Cardinal-only A* produced L-shaped routes that read wrong in
> play. Rules: diagonals are **flat only** (vertical ±1 steps remain cardinal) and
> **never cut corners** — both cardinal in-between cells must be walkable, so agents
> cannot clip past tree trunks or wall corners. Implemented in `NavGrid._astar()`.

## Path Reuse and Caching

- Completed paths are cached keyed by `(start_block, goal_block)` with a TTL of `5.0` seconds.
- Terrain, occupancy and water changes invalidate cached routes touching affected chunks, including diagonal corner and head-clearance dependencies.
- Active dwarf walks also revalidate their current segment when navigation or
  the target waypoint changes. Flat shortcuts check every sampled floor along
  the segment; steps and ladders retain exact waypoints. A blocked segment
  is walked round (next point), else replans to the same destination, or reports
  failure through the normal task cleanup. Failure clears the old walk before callbacks run, preserving any
  replacement route assigned by a callback. Unrelated changes do not start a
  fresh A* search when the current segment remains clear.
- **A walk keeps its way** (2026-11-25, doc 325; `DwarfMovement._rejoin_route`). A replan
  is a search begun afresh, and `find_path` opens 6,000 cells at most. A way proven by a
  longer search (a meal's, a haul's, the walk home) was lost that way at the first changed
  cell, or at a corner cut too fine: string-pulling approves a straight line by samples a
  quarter block apart, the same line is sampled again from wherever the dwarf stands when
  anything on the map changes, and beside running water something changes every frame.
  In the season run of 2026-11-25 a dwarf found its 215-step way to a meal three times
  and lost it at once each time. A blocked segment is now walked round and the rest of the
  way kept:
  - The walk looks at its own way's cells, from the last waypoint it stood on to
    `REJOIN_PAST` (8) past the one it was walking to, nearest first, and searches to each of
    the nearest `REJOIN_CELLS` (3) that can be stood on, opening `REJOIN_NODES` (600) cells
    at most. The first it reaches is joined to the rest of the way as it was proved. Where a
    cell of the way is itself blocked, the walk rejoins past it, never before.
  - It keeps the walk's leisure rooms (`_floor_filter`) and its owner: a meal, a haul or a
    game hears nothing. It keeps the stop-short spot unless the way round now ends in a step
    up or down, which a dwarf may not stop short of.
  - It gives way to the replan when the walk's end is itself blocked (a walk with no way to
    keep stops at once, as before), when no way cell is reached, or when the walk has gone
    round `REJOIN_TRIES` (2) times without reaching a waypoint.
  - The walk home (doc 41, "Going home") has no replan: leisure hears that it failed and
    asks again later.
  `DwarfLongWayTest` puts a rock on a dwarf's line 200 steps from its meal.
- A ladder change clears the path cache, but a walk replans only if its remaining route
  crosses a rung that changed (`NavGrid.ladder_change_touches`). Adding or removing a section
  changes only those rungs, so a new ladder reroutes only a walk through them. The ladder's
  foot cell is logged as changed too, so a walk through the foot also replans, needlessly
  (known limit, the project review 2026-11-09). A
  replan keeps the meal, game or promotion that owns the walk (`DwarfMovement._repath_walk`),
  which hears only if no route is left. It keeps a walk's stop-short spot (doc 41) only when
  the new route's last stretch is level.
- A component that searched its own route (meals, foraging, games, a promotion's tool) starts
  the walk with `DwarfAgent.start_route`, never by writing the path fields: that resets the
  walk as `walk_to` does.
- Task reachability uses **resumable A\* searches**. The configured
  `scheduler.probe_node_cap` (**1200**) limits one slice; the scheduler's time
  budget can yield earlier. An unfinished search resumes next wake without
  marking work blocked: a tall ladder's slower climbing cost makes A* explore wide
  lower ground before it commits to the climb, so a spent slice proves nothing.
  The forward limit matches ordinary walking (**6000**),
  with up to 64 extra nodes for a quick reverse check that rejects a sealed
  destination pocket. That check is skipped while any ladder is closing,
  because a closing route is one-way (`NavGrid._new_approach_probe`). Reaching the
  forward limit means reachability unknown (`ProbeResult.BUDGET_EXHAUSTED`), not a proven
  missing route. A search whose caller names a ceiling (`search_ceiling`, set by
  `WorkRouteProbe` from `supervision.maximum_search_nodes`, 24,000) widens instead: the grid
  doubles its limit each time it is reached, keeping the frontier, and only at the ceiling
  is it unknown (doc 31, "Search fairness"). A search records
  every chunk it examines, rejected neighbours and clearance cells included, so
  relevant chunk/occupancy edits (even one that opens an approach it rejected) and
  ladder changes invalidate it; unrelated terrain changes preserve progress
  (milestone 88).
- A finished exact-goal search can carry on past the cell it stopped at
  (`NavGrid.reopen_search`). Hauling uses it when the load a proof reached is claimed
  before the dwarf gets there (doc 31, milestone 286). It returns a copy, so a finished
  proof that other leases share never changes under them.
- Mining searches all valid working positions together, requiring an exact
  reached stand. An isolated cliff shelf cannot reject the whole zone. All
  alternatives share the same search bound, and the chosen worker receives
  the proven block, stand and cached route. That hint is transient: the zone
  revalidates the block before reserving it, release and cancellation discard it,
  and terrain changes invalidate the proof.

**2026-10-11 regression coverage:** `NavigationRegressionTest.gd` covers obstacles
placed after smoothing, changed terrain, rising water, a blocked later step,
unreachable destinations, replacement routes from failure callbacks, unrelated
edits, and diagonal corner dependencies across chunk boundaries.
It also compares A* costs against zero-heuristic searches on seeded terraces in
both directions and on ordinary/faster ladders. This coverage did not establish
the cause of the original mining-face visual-overlap report (issue 002, its write-up now in
git history). Alen provisionally closed that report on 2026-10-12; reopen only if the player
reports it again.

## Known ways (2026-11-26, doc 326)

A long way that a search has found is kept, and later searches between places near its two
ends ride it instead of crossing the same ground again. Before, every search began from
nothing: in the starter settlement, with wood felled 200 steps from the store, each free
dwarf searched 6,000 to 10,000 cells to each group of logs and as many again back to the
store, for every trip, and up to 24 such searches shared the scheduler's one millisecond a
frame. None ended, and no log was carried in (doc 31, "Far hauls").

- **Which ways are kept** (`NavGrid.remember_way`). Any way of `ways.min_steps` (48) steps or
  more that a search finds: a job's, a dwarf's own, or a walk's. Sixteen at most
  (`limit`), the least lately ridden dropped first. A way that adds fewer than `new_cells`
  (24) cells to one already kept renews that one. Only searched ways are kept, never one
  put together from a ride, so every stretch of a kept way was the shortest there was when
  it was found.
- **Who rides.** The caller says so (`WorkRouteProbe.advance_job`, `advance_walk`):
  - a job's search: the scheduler's probes and the fetch, craft and construction planners;
  - a dwarf's own long walk: to a meal, to bed, home (doc 41);
  - a walk of full allowance (`find_path` with 6,000 cells), far goals first and near ones
    after the plain search has failed, so a walk back along a known way costs a few hundred
    cells where it used to open 6,000 and find nothing.
  A search that measures a distance does not ride: a meal's seat, home ground, foraging, a
  game, a fruit spur, a promotion's tool, a newcomer's road. Neither does a search with a
  small allowance of its own (a join, a way round).
- **How.** Every `station_step`-th (8th) cell of a way, and each end, is a station.
  - A way is taken when the search's start and its goals each lie within `join_reach` (48)
    blocks, by the estimate, of one of its stations, with `min_ride` (24) or more of the way
    between the two. Of several ways the shortest by the estimate is taken.
  - Each end is joined by a small search to the cells within eight of one station: forwards
    from the start, backwards from every goal at once. Its size follows the distance (12
    cells a block and 64 more, `join_cells` 600 at most).
  - The nearest station by the estimate may lie across a cliff, so up to `join_tries` (3)
    are tried, nearest first, none beside one already taken.
  - The answer is the join from the start, the stretch of the way between, and the goal's
    join walked backwards, with any loop cut out. It ends at a goal that still stands: a
    hauler's search loses the stands of loads claimed while it runs.
  - A way that cannot be joined is left and the search goes on as if it were not there. An
    end that could not be joined is not tried again for `join_retry_seconds` (30).
- **When a search looks at the ways.** At once when its goal lies `far` (32) blocks or more
  off; after it has opened `try_after_cells` (300) when the goal is nearer; and again
  whenever a way is kept or dropped.
- **A ride is a walk, not the shortest walk.** It is longer by its two joins at most. In the
  test's pocket a ride of 180 steps is within 30 of the shortest. A caller that needs the
  shortest does not ask for ways.
- **How long a way is kept.**
  - `keep_seconds` (300 real seconds), so that a shorter way opened since is found by the
    next search. A way renewed by a fresh search starts its time again.
  - A ladder added or removed drops them all, and none is kept while a ladder is closing,
    since a kept way is walked both ways.
  - Ground that changes in a chunk the way crosses only marks it. Before its next use each
    of its steps is checked again by the search's own rules (`_step_ok`), and it is dropped
    only if one is broken. A tree felled beside it or water rising and falling in a river
    nearby leaves it.
- **A search that rode** depends on the way's chunks as on its own, so a proof made by a
  ride falls out of date like any other.

### Long searches take turns

- A job's search is long once it has opened `long_search_cells` (400), or from the start
  when its goal lies `long_search_far` (48) blocks or more off (`NavGrid.is_long_search`).
- **One long search advances at a time.** Another that asks gives the holder its slice
  instead and waits for what it finds. Before, the scheduler's turns went round every
  search equally, so twenty searches each took twenty times as long and the dwarf each
  was begun for had moved on before any ended.
- **The turn passes on** when the holder ends or falls out of date. To a search it would
  not answer, it also passes after `long_turn_cells` (6,000) cells or when nobody has
  advanced the holder for `long_search_idle_seconds` (2). So a search for a place out of
  reach, which runs to 24,000 cells, cannot keep a search for wood waiting for long.
- **A long search is the grid's.** One set aside unfinished is kept (four of them) and taken
  up again by a search it would answer: one that starts on ground it has covered, for the
  same goal or one within `no_way_reach`. So the ground a long search has covered is not
  lost when the dwarf it was begun for walks on or takes other work, and what it finds
  serves whoever asks next.
- A dwarf's own search (a meal, a bed, the way home) takes no turns. A need never waits
  behind the scheduler's work.

### No way found, remembered

- A job's search of `no_way_cells` (400) or more that ends without a way is remembered for
  `no_way_seconds` (60 real seconds), eight of them at most (`NavGrid._remember_no_way`).
- **What it answers.** A job's search that starts on ground the remembered one covered, for
  the same goal or for a goal within `no_way_reach` (32) blocks that it did not reach
  either, has the same answer at once and opens nothing.
  - A search that ran out of ground altogether (a sealed place) answers for every goal it
    did not reach.
  - A goal it did reach is searched as ever.
- **Why.** In the starter settlement six bushes were marked across the river. Each free
  dwarf, from each cell it stood on, searched to the limit of 24,000 cells for each of
  them, again after every backoff. That took most of the scheduler's search time and held
  every free dwarf for planning at 269 of 275 looks.
- **What it does not know.** A search stopped at its limit proved only that the goal is not
  within the ground it covered. A goal beside it could be reached by a search of its own
  that goes a little further. The answer is given all the same and lasts a minute; the
  goals of a group then take turns at being the one searched for.
- **Ground that changes does not drop it.** Only its time and a ladder do. A crossing built
  to a marked tree is noticed within the minute and the job's own backoff.

`KnownWaysTest` (navigation area) covers the ride and its walk, changed ground, the turns,
the remembered answers and a search taken up again, in the long-way fixture's walled
pocket and a sealed yard. Settings: `ways` in `task_config.json`, handed to the grid by
`TaskManager`.

---

*Prev: [31_task_system.md](./31_task_system.md) | Next: [33_water_simulation.md](./33_water_simulation.md)*
