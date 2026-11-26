# 31 — Task System

**A plan claims one unit (2026-11-15):** log torches are kept 24 to a crate as fruit is (doc 62),
so a placement plan no longer claims a whole loose crate.
- `FurnitureGhostComponent.ensure_claim` and `reserve_fetch` take one unit out of a loose crate
  (`ItemDropManager.reserve_unit`): the unit becomes a crate of one lying where its crate lies,
  reserved for the plan or its worker, and the rest stays loose and unreserved.
  - Every plan waiting on one crate holds a unit of its own, so each gets a worker at once.
  - Haulers may store the remainder while plans wait.
  - A plan no dwarf can reach holds one torch, not the crate.
- A claim given up (the plan cancelled, or a reachable supply taken in its place) puts its unit
  back into a free crate of its kind and material on the same cell (`release_unit`). With no such
  crate it stays a loose unit, free for anyone.
- Claims are never saved. A unit set aside is saved as the loose goods it is, and after a load its
  plan claims a unit again.
- Cuttings and tree seeds follow the same rule (doc 42). Until this change their plan reserved the
  whole crate until pickup split one unit, and the planting plan added the crate's spare units back
  to Place's count, so plans on one loose crate were served one after another.
- Stored crates were never claimed: a withdrawal hands over one unit (`withdraw_stack`).
- `TorchCrateTest` (furniture, storage) and `PlacementHaulPriorityTest` (gate) cover it.

**Storage priority and storage furniture (2026-11-02, 294):** every store (`StorageComponent`)
has a `priority` from 1 (filled first) to 5 (last). Ground zones start at 5, storage furniture at
its JSON `storage.priority` (the tool rack 4), and a project's materials crate is 0.
- A store's HAUL skips loose goods that a better store accepts and has room for
  (`StockpileManager.better_store_takes`). A better store doesn't count while every haul lease it
  has posted is waiting out reach failures or is paused for attention until the player retries it
  (`hauling_blocked`), so a walled-off store never holds goods back. A paused lease's retry time
  has long passed, and it once counted as free: zones refused loose food that rotted outside
  (2026-11-09; `StoragePriorityTest`). The answer is cached per hauling revision, for at most a second.
- Relocation (`StockpileManager.moves_to`): goods leave a store that stops taking them, or move
  to a store of better priority; never between equal ones. Withdrawals stay nearest-first.
- A zone cell whose floor block is removed leaves the zone (`StockpileManager.remove_zone_cells`): its
  goods fall loose, all that zone's hauls are cancelled and its claims released, and the next
  hauling pass posts what is still wanted (doc 43).
- Storage furniture (`ContainerStorageComponent`) registers with StockpileManager beside the zones
  (`register_container`). `get_stores()` lists both; `get_zones()` lists only zones, for callers
  that need cells.
- A container's goods are set down, reserved, on the stand nearest their slot
  (`withdrawal_item_cell`), and every pickup plans from that cell: fetches, promotions and
  relocations. A relocation's hidden handoff marker keeps that cell as its floor (`floor_cell`
  meta, read by both `item_floor_cell`s), while the hands reach for the hook.
- A container's slot may hold several of one good (`storage.per_slot`: the raw materials crate's
  quarters hold 3). A relocation fills a trip like a ground haul (owner, 2026-11-02: "dwarves
  carry only one unit per load to it when they can carry four stones"; "make quarters leaving
  the crate carry full loads too"): `_reserve_relocation` takes the nearest stored good, then
  others stored within `pouch_bundle_radius` of it, each paying its `carry_cost`, up to
  `carry_capacity`. A slot of several goods gives several: each good, or each crate of produce,
  is a portion of the slot's outgoing claim (`portions`, as meals and the construction crate
  use them), with its own transfer and handoff marker (`pull.transfers`, keyed by marker). So
  four stockpiled stones move up to a crate in one trip, and a quarter of three stones moves
  out in one. `withdraw_stack` still hands over one good, or one crate, per portion. While a
  slot has an outgoing claim, other hauls pass it by. A skipped good (its walk failed, or its
  store refused it) gives its claim back at once (`skip_item`). Its marker stays hidden in
  the trip, as a picked one does, until the trip ends; the end (`cancel_haul`, which a
  delivery also runs) frees every marker. A marker freed mid-trip broke the trip's own loops.
  A good tops up its own slot before it takes another, so a crate whose four quarters hold four
  kinds has no room for a fifth.
- A piece's `storage` block (`data/furniture/`) gives what it accepts (material tags), its
  `capacity` in slots, `per_slot`, `slot_word` ("hooks", "quarters"), `priority`, the `anchors`
  its goods show on (footprint-local blocks from the back-left floor corner) and `hang` (tools
  hung upright from their top).
  - `per_slot_of` gives goods with a storage tag their own number to a slot, where that is more
    than `per_slot` (the finished goods pallet: `stockpile_metal` 3, `stockpile_plank` 4). A slot
    holds the largest of `per_slot`, the good's `crate_capacity` and its tag's `per_slot_of`
    (`ContainerStorageComponent._slot_capacity`).
  - `slot_good` is the capacity bar's words for what one slot takes ("One crate of food").
- When the piece goes (uninstalled, packed for a Move, or its wall mined), its goods drop loose
  in front of it, each slot's at the stand nearest it. Marked for uninstall, it takes nothing
  more. Its stacks, filter and priority save with the installed piece (`FurnitureStorage`), and
  a Move keeps the filter and the priority.
- **Food on storage furniture** (2026-11-06, doc 299, the food shelf). A slot holds one crate of
  produce. Its stack carries `spoil` as a zone's does: on deposit (`spoil_band`), on the way out, in
  saves and when the piece's goods drop. `FoodSpoilage` walks every store, not just the zones (doc
  42, "Spoilage"), and each store names itself for Events (`place_words`). `edible_only` keeps a
  piece's filter to goods dwarves eat (hops, grapes, plump helmet and pig tail carry the same storage
  tag but aren't eaten), and `straight` stands its goods all one way, for a deck too shallow for a turned
  crate. A meal's reach goes up to 2 blocks, for the upper deck at 1.94 (`DwarfFoodBehavior`).
- **Standing beside the place.** A hauler first tries the stands beside the places its load goes to
  (`stands_beside_load`): across a row of places rather than at its ends, on any side of a block of
  them. If none has a route it takes any stand, as the scheduler's proof allows, so it may reach from
  a shelf's end, through its frame. The hands reach for a place with goods on their way, so on a shelf
  they go to the right deck (`delivery_contact`). Without this a hauler stopped at the nearest side and
  its hands flew up to two blocks to a far place.
- `StoragePriorityTest`, `ToolRackTest`, `CrateTest` and `FoodShelfTest` (storage area) cover them.

**Pickup searches by direction (2026-10-30, 286):** one HAUL pickup search now covers
the quoted load and the nearest other eligible loads lying the same way, and ends at
whichever it reaches first. Before, every dwarf searched every load separately. With
logs on a shelf reached by a long detour, that rotation took over a minute at 60 fps
before anyone moved, while idle dwarves showed Ready for work.
- **The group** (`StorageComponent.pickup_group`): the quoted load first, then up to
  `hauling.pickup_search_cells` (16) of the nearest loads that keep the search's distance
  estimate at least half the quoted load's. A load on the dwarf's other side or on a level
  below it keeps a search of its own, so a load without a route still only gets its turn
  (milestone 213's fairness rule). A group yields, waits and is ruled out as a whole.
- **The claim follows the proof.** The assignment carries the load the search reached
  (`haul_pickup_cell`), and `reserve_haul` builds the bundle round it.
- **Searches survive other claims.** Loads claimed since a search began leave its goals
  (`TaskScheduler._prune_pickup_goals`). Every lease on a shared search holds one goal
  dictionary, and `_advance_haul_probe` drops a cache entry whose search no longer
  matches its key instead of restarting it in place. A quote landing in a group the dwarf
  already searches continues it (`_pickup_route_key`).
- **A finished proof whose load was claimed** carries on to the group's next load
  (`NavGrid.reopen_search`, about 0.3 ms for a typical search), or the pickup is planned
  again. It is never handed to a dwarf.
- **The route back to storage** was still searched once per pickup stand; since 2026-11-26
  it rides the way the pickup found ("Far hauls", below).
  `HaulingFarLoadsTest` (hauling area) covers the shelf: the first dwarf is sent at wake 78
  and all three by 208, where the rotation of 2026-10-30 took 158 and 395.

**Far hauls (2026-11-26, doc 326):** goods a long walk from the store are carried in. In the
season run of 2026-11-25 the starter settlement's wood lay 160 to 212 steps from the store,
and 35 logs came in all spring while 65 lay where they fell. Watched on a day-11 save: in 90
seconds the scheduler opened 384,000 cells, enough for nineteen such hauls, and gave out
none; every free dwarf was held for planning at 269 of 275 looks.
- **Why none was given out.** Up to 24 pickup searches ran at once (three to five free
  dwarves, six to eight groups of loads each), each needing 6,000 to 10,000 cells, and each
  haul needed as many again for the way back. A search belonged to the cell its dwarf stood
  on, so it was lost when the dwarf ate, slept or took other work. And six bushes marked
  across the river sent every free dwarf's search to the limit of 24,000 cells, over and
  over.
- **What changed** is in the grid, not in the matching (doc 32, "Known ways", "Long searches
  take turns", "No way found, remembered"):
  - the way a search finds is kept, and the next search between places near its ends rides
    it for a few hundred cells: the way back to the store, the next dwarf's way out, the
    next load's;
  - one long search advances at a time, so the first ends in seconds and leaves its way for
    the rest;
  - a search that ends without a way is remembered for a minute and answers the next one
    from the same ground.
- **On the same save:** the first far haul is given out after 8 to 10 seconds from nothing
  known, and later ones as dwarves come free. Every free dwarf has work within about ten
  seconds. The scheduler opens a fifth of the cells it did in the first minute and a
  twentieth in the second.
- **A proof that outlived its load.** With every dwarf riding the same way to the same log,
  a fault in the shared proofs showed (`TaskScheduler._advance_haul_probe`). A proof that
  had ended at a load's stand kept that end after the load was claimed and its stands
  pruned from the search's goals. Another lease still holding the search took it up again
  under the pruned goals, was sent to the claimed load, quoted afresh and met the same proof
  again, for as long as each wake lasted, and nobody was sent. A shared proof whose end is
  no longer one of its goals is now dropped. `HaulingFarLoadsTest` stalled on it.
- **Planning holds.** A job that has already been given up for want of a way is looked at
  again without holding its candidates (`TaskScheduler._hold_for`, the job's
  `blocked_count`), since its answer is mostly remembered and comes at once. A search that
  makes progress still holds its dwarf, and now begins that hold if there is none; one that
  has outgrown a walk's 6,000 cells no longer does (`NavGrid.outgrew_walk`), since it is the
  grid's by then and goes on without its dwarf. On the same save the dwarves stood beyond
  the settlement were held at 23 to 36 of 151 looks, where it had been 130 to 150.
- **Not changed:** the matching itself, a haul's bundle, and the walk (doc 31, "Proven
  routes"). A dwarf that turns hungry or sleepy on a long haul still lets it go and drops
  its load where it stands; the next haul for it is shorter (`00_todo.md`, "Long hauls are
  given to dwarves about to eat or sleep").

**Proven routes (2026-11-25, doc 325):** a haul with a long way walks it as the scheduler
proved it. The scheduler proves the way to the first load and from there to the store with
searches of up to `supervision.maximum_search_nodes` (24,000) cells and hands both over
(`haul_pickup_path`, `haul_delivery_path` in the task's payload). The executor used to walk
by `NavGrid.find_path`, which opens 6,000 cells at most, and found the proofs only through
the path cache, which keeps them five seconds. A load a long way round took longer than
that to reach, the walk back was searched afresh and found no way, the load was dropped at
the dwarf's feet and the haul given up after three tries, with the dwarf left standing
there. In the season run of 2026-11-25 a dwarf walked 189 steps to three strawberries and
was stranded so nine times.
- **Which hauls.** A way of `hauling.proven_route_steps` (64) steps or more. A shorter one
  is searched afresh as ever, to the stand nearest the load's place
  (`DwarfCarryWork._proven_way`).
- **To the load:** the proven way is walked when the dwarf stands at its start and it ends
  at a stand of the first load, as a fruit haul's planned pickup already was.
- **To the store** (`_walk_proven_delivery`): from the proven way's own cell if the dwarf
  stands on one, else by a short search to its start (`hauling.proven_join_nodes`, 400),
  for a load lifted from another side. The way ends at a stand of the store. Where that is
  not a stand for this load's place, the dwarf walks on from there by the ordinary short
  search (`_haul_approaching`).
- **On the way** a blocked step is walked round and the way kept (doc 32, "A walk keeps its
  way").
- **A fetch for a placement or a fire** walks its second leg, from the load to the work
  stand, the same way (`DwarfCarryWork._walk_proven_fetch`). The fetch planner's plan
  holds that way (`route_query`); the source keeps it with the stand it leads to
  (`FurnitureGhostComponent.delivery_route`) and the walk takes it when it ends at the stand
  the dwarf is going to. A fetch taken with no plan has none and searches afresh.
- **Other jobs.** Fetches for crafts and for building still find their second leg through
  the five-second cache (`00_todo.md`, "Proven routes a worker cannot walk").
  `DwarfLongWayTest` (dwarves and hauling areas) has a load whose way to the store needs
  more than 6,000 cells, with the cache emptied as the load is lifted, and a log carried
  the same way to a fire.

**Lighting nightly fires (2026-10-28, 279):** at dusk each cold campfire or fire stone adds
one FETCH_BUILD source (`FireLightingComponent`, a placement fetch owned by
`FurnitureFires`) that brings any log and sets it in the fire; completion lights it, and
dawn retires the source, so a worker caught carrying drops the log intact. The source's
`fetch_keys()` lets `FurnitureFetchPlanner` quote every log key, loose or stored, and the
chosen quote fixes the wood. Unlike a placement it never redirects a storage haul. A
fire stone's worker stands in front of its fire when it can. Sources are not saved: a restored
or skipped clock (`WorldClock.hour_changed`) and the per-frame check post them again, and
installing at night posts at once, so a save taken right away holds the order.

**Feeding a hearth (2026-11-24, doc 34 "The hearth"):** the same source with `keeps_fuel`
set. A hearth holds one while it has room for a piece, by day too: "Bring fuel to the
hearth". Its `fuel_keys` are one fuel at a time, coal where the player has switched it on and
the colony has any, else every log; a job nobody has taken is retired and posted again when
that changes (`FurnitureFires._want_fuel`, on supply changes), while a worker on the way keeps
the piece it carries. Completion sets the piece in: it lights a cold hearth whose room needs
it, or waits its turn. A hearth marked for uninstall retires its job.

**Fruit hauling (2026-10-19, 253):** HAUL reuses the scheduler’s successful
pickup/delivery proofs to plan bounded matching-fruit top-ups. A load whose one
item is edible produce (crate capacity above 1, no unique instance) may fill that
basket up to the item's `crate_capacity` (24 for current fruit) from other loose
baskets of the same item key and material. Forbidden, claimed, unique-instance
and unreachable goods are skipped, and the basket keeps its normal crate carry
cost. `StorageComponent.plan_fruit_haul` and `FruitHaulPlanner` take sources
reached by short out-and-back spurs from legal ground-handling stands on the
proven route, bounded by `task_config.json` `hauling`: `fruit_detour_blocks` (8
extra steps per load), `fruit_planning_budget_usec` (750), `fruit_probe_nodes`
(128), `fruit_route_cells` (512) and `fruit_candidate_limit` (16). A distant or
costly basket waits for another trip. Storage owns each source's exclusive claim
and exact destination quantity tokens, which may span partial and empty slots.
At hand contact only the reserved portion leaves a source and joins the one
carried basket (one hand holds it while the other gathers); leftovers stay on
the ground. Delivery validates every token before distributing the basket, and
cancellation releases all claims and drops the actual contents once. Saves keep
real counts on either side of contact; routes and reservation groups are
transient. Planning also runs at completed-pickup boundaries; it is not a
per-frame loose-item scan. A missing proof or exhausted optional budget falls
back to ordinary delivery. `fruit_pickup_path` returns a typed empty
`Array[Vector3i]` when nothing is cached: `Dictionary.get`'s untyped `[]` fails
that typed return and once broke the fallback. HARVEST_TREE 50 and HAUL 40
remain unchanged, so a batch may be picked before it is hauled; consolidation is
an optimization, not a harvest-to-haul continuation.

**Mining planning holds (2026-10-19, 246):** mining renews the temporary leisure
hold while its bounded route search expands nodes, using the same helper as
pickup/delivery planning (`TaskScheduler._extend_planning_hold`). This prevents
strolling from repeatedly changing a long search's start cell; before it, mixed
work left mining pending with no worker assigned. Checks without progress and
completed searches never renew the hold, so it can expire; budgets, priorities
and navigation invalidation remain unchanged.

**Shared hauling geometry (2026-10-17, 215):** identical pickup/delivery searches
and their planning quanta are shared across storage leases in a bounded cache.
Inventory changes refresh quotes without discarding valid navigation progress;
terrain/occupancy/ladder changes still invalidate proofs. Physical claims and
capacity remain source-owned.
- The cache (`TaskScheduler._haul_route_cache`) is keyed by start, target and
  approach cells and holds `hauling.route_cache_entries` (64) searches. Sharing the
  quantum matters: otherwise each storage lease spent a fresh full quantum on the
  same hard pickup before any lease tried the next load.
- Eviction ends sharing, never a lease's own unfinished frontier, which rejoins the
  cache on its next turn. A finished proof is reused while its navigation
  dependencies are current. A search that ran out of allowance (reachability
  unknown) is retried only after the maximum backoff (`backoff_max_seconds`, 30 simulated
  seconds).
- Load, New game and quitting to the title clear it with the rest of the
  scheduler's runtime state (`TaskManager.reset_runtime_state`).

**Hauling fairness (2026-10-17, 213):** pickup/delivery searches retain one
context per worker/start/pickup group (286) within a lease. Long searches yield after the
existing planning quantum so reachable alternatives can run. Idle-pool changes
re-rank workers while preserving unchanged searches; repeated personal-need
checks cannot continually erase progress. Proximity, navigation validation,
budgets and contact-time inventory ownership remain authoritative. A pickup
deferred after its quantum is not unreachable: once every alternative has had a
turn, deferred pickups become eligible again and resume their retained searches
(`TaskScheduler._yield_haul_candidate`). This also helps a lone worker whose
nearest pickup is hard to reach. Before, every storage lease chose the same hard
pickup first and need checks kept resetting the search, so reachable loads were
never assigned. Completed pickup proofs are rechecked against their navigation
dependencies before reuse, and goods are claimed only after both legs are proven.
`HaulingRouteFairnessTest` and `HaulingSharedRoutesTest` (hauling area) cover
this and the shared geometry above.

**Furniture Move (2026-10-12, 132):** installed furniture posts its normal
UNINSTALL job after the player confirms a destination. The destination reserves
the resulting exact item and posts FETCH_BUILD when it exists. The packer gets
the same continuation preference as shrub Move. Interrupted workers preserve
cargo; destination cancellation releases claims and either cancels uninstall or
leaves the packed piece for storage. Invalid destinations never consume it.
The reliability gate includes FurnitureMoveTest (30 fixtures).

**Food self-care (2026-10-12, 131):** hungry dwarves release work using the normal
NEED_INTERRUPT protocol. The personal food component uses bounded supply/route
searches, reserves one stored portion without withdrawing remotely, collects it
at a legal access cell and consumes it only after eating. All assignment and
reconciliation paths exclude active eaters. Failure releases claims, preserves
cargo and returns the dwarf to work until the game-time retry. There is no public
EAT job. The reliability gate now includes food and shrub regrowth (29 fixtures).

**Stone construction (2026-10-17):** an area owns `ConstructionWork` and a
`ConstructionMaterials` storage destination. Up to two HAUL leases stage real
stone in its temporary crate using the existing carrying budget, and their
reservations never exceed the stone still needed. Loose goods
reuse normal bundles; stored portions are reserved, collected at legal source
stands and deposited together. Once all remaining stone is delivered, one
FETCH_BUILD lease proves access and performs three seconds of hammer work per
voxel at normal labor speed, without another pickup. The builder works from stands
outside unfinished blueprint cells, so later blocks cannot bury it, except beside a boxed-in
block (below). Final support/occupancy and
worker contact checks precede consumption. Release preserves project stock and
per-cell progress. Cancellation drops unused stock at the crate; completed blocks remain.
Cells are internal units, not tasks (doc 205). Since 2026-10-26 a plan stages its
material's own good (rough stone, soil or logs). The crate keeps goods by item, then
material, so a crate of mixed logs builds each block from the log it used, and blocks taken
out of a plan drop the goods it no longer needs beside the crate
(`ConstructionMaterials.refund_excess`).
- **A placed blueprint is one plan** whose blocks can need different goods (doc 276). Each block
  keeps its own kind and wood where they differ from the plan's (`ConstructionWork.own`).
- **Staging:** the crate takes each good only up to what that good's unbuilt blocks still need,
  less what is delivered or on the way (`ConstructionMaterials.room_for`). Up to two haulers work
  for each good still short.
- **Building:** a good's blocks are built once all of that good is in, so a cabin's walls go up
  while its roof's soil is still arriving. Each block takes its own good, and one builder works
  the plan.
- A plan of one good, as Build and Shapes make, behaves exactly as above.
- **Boxed-in blocks** (doc 276), in every plan: Build, Shapes and blueprints.
  - Each unbuilt block has a depth at its own layer (`ConstructionWork.depths`): 1 beside open
    space, 2 when its four sides are its plan's unbuilt blocks or solid, and so on inward.
    Examples at 2 or more: a log cabin's crossed corners, a terrace's inside, the middle of a
    platform two or more layers thick.
  - The builder works the deepest blocks first, from the middle outward (`work_stands` keeps
    the floors for each depth; the route search tries the deepest first and moves to the next
    when none can be reached). It keeps on from the same floor only at the same depth
    (`continue_staged_build`).
  - Beside a boxed-in block, the builder may stand under the plan's own unbuilt blocks, but
    only blocks nearer the edge than the one it builds (`_stand_allowed`). So it always has a
    way out, and nothing deeper is closed off. Nothing is ever built into a dwarf.
  - A block waits while it may be the way in to a deeper boxed-in block that can't be built
    just now but soon can: its good is not all in, or a dwarf or a loose item is in it
    (`_keeps_access`). A block too high to reach holds nothing back, so working middle first
    never stalls the rest.
  - **Way out** (`ConstructionWork._work_floors`): the plan floods inward from just beyond itself,
    every unbuilt block counted as built, to find the floors it will seal off. A block is worked
    from a floor that stays open whenever it has one, so a builder inside a doorless room walks
    out through the gaps and finishes from outside. A sealed floor serves only a block with no
    other floor, such as the inside of a roof, and those can still be left unreachable once the
    last gap closes. Other dwarves inside aren't warned, and a wall across a dead-end tunnel has
    open floors on both sides.
  - Not helped: a block walled in by finished blocks, a block boxed in by another plan's blocks
    (it can wait on the other plan's order), and blocks more than 5 above every floor a
    builder can reach.
- **Reach:** a builder works a block from a floor at most 5 below it or 1 above it (`reach_up`,
  `reach_down` in `data/construction/blocks.json`; `ConstructionController.stands_for`).
  Nothing lifts it higher, and ladders give no work floors, so a tall plan's upper layers need
  Shapes stairs to stand on, or DEV: Finish construction. The reach stays at 5 (the owner,
  2026-11-09: "dwarves reaching 5 blocks is good"); taller plans wait for scaffolding
  (`00_todo.md`, "Builders reach only 5 blocks up").
- **Replace plans** (2026-10-29, doc 285): Build's Replace plans solid blocks, staged and leased
  as above. The same FETCH_BUILD work first digs the old block with the pick for its mining
  time (`MiningZoneWork.get_block_work`, at base speed), then hammers the new block in; the
  commit swaps one solid block for another in one terrain write and drops the old block's goods
  at the builder's feet. Nothing changes before the commit, so a release keeps the cell as it
  was and keeps its progress. Every block is depth 1, since a swap closes nothing off. A block
  mined out or made to match under the plan leaves it (`ConstructionController._sweep_replaced`).
- The crate is automatic packaging, placed on level, walkable ground within six blocks
  of the blueprint (`materials_crate_radius` in `data/construction/blocks.json`, beside
  `cost`, `work_seconds` and the builder's reach). It needs four walkable sides and
  keeps clear of plans, storage, furniture (fences included) and access structures. It
  occupies one voxel, so nothing is built into it.
  The search starts from the floor under the plan's lowest block, which for a placement is its
  base (a Replace plan starts from a builder's floor), and looks at most 2 blocks up or down
  (`ConstructionController.place_materials_crate`). So a Build or Shapes plan that starts high,
  such as a slab off a ledge, may find no site.
- With no site the project reports **No delivery access** and keeps looking. If the
  crate loses its floor or fills with water, its delivery leases are cancelled, the
  staged stone drops there and a new site is chosen.

**Shared lifecycle implemented (2026-10-11, 126):** the contract proposed by the
jobs and dwarves architecture review (doc 125).
Sources own persistent work and physical inventory; the saved journal owns order
identity/diagnostics; attempts own transient fencing and meaningful progress.
The simulation-time supervisor releases stalled work safely, and repeated stalls
become Needs attention in Dwarf development's Job inspector. Fetch planning checks
pickup and delivery, including later craft ingredients. Searches retain frontiers
across family/order yields and distinguish budget exhaustion from proven no route.
Runtime commit receipts prevent stale/duplicate/reentrant effects; source state
and current save snapshots remain the recovery authority. Timing limits,
configuration and boundaries are in
[Orders, attempts and supervision](#orders-attempts-and-supervision).

**Permissions (updated 2026-10-11, 110):** disallowed goods outside storage are excluded
from haul, material and tool queries and rejected at reservation/pickup/commit.
Stored goods are always available colony stock; storage filters control acceptance
and relocation, independently of outside-item permission.
Toggling Disallow releases affected work and reservations, returning carried
goods to the worker's feet intact, flag included. Placed water stones are never
automatic haul targets: explicit packing reuses UNINSTALL (`WaterStonePacking`),
while Move reserves the resulting exact-instance item
for a FETCH_BUILD plan. Packing progress survives interruption; the water effect
stays active until the physical item is packed. The stones' rules are in doc 33.

> **Implemented.** `TaskManager` autoload + `Task` class. The implementation **refines** this spec:
> tasks are **intent-sized leases posted by work sources** (a mining zone posts ≤ `MAX_WORKERS`
> zone leases, never per-block tasks — O(intents), not O(blocks)); storage is **per-type sorted
> buckets** with resumable scan cursors; the scheduler is **event-driven with a heartbeat**,
> time-budgeted (1 ms/wake) and probe-capped so overload degrades into assignment latency, never
> frame time; `priority` stores only the **static** value;
> unreachable tasks carry `retry_at`/`blocked_count` exponential backoff (BLOCKED is a status,
> not a separate queue). Tunables live in `data/tasks/task_config.json`. Release protocol:
> releasing a task is always cheap and always legal (see Release Protocol). The tables below remain the
> design source for priorities and skill mapping; colony-state bonuses are planned only.
>
> **HAUL live:** stockpile zones are the
> second work-source family, proving the lease pattern generalises. A zone posts ≤
> `max_haulers` HAUL leases; the `DwarfAgent` executor pulls bundles within the JSON
> `hauling.carry_capacity` budget (4 points: rock/ore/raw log 1, crate 4)
> from `ItemDropManager`'s loose-item index, with owner-guarded item
> reservations and the release protocol (any interrupt drops the whole pouch at the
> dwarf's feet as loose items). When mining takes away support,
> `ItemDropManager` coalesces the changed columns and settles only the loose items
> in them; a settling item's pickup reservation is invalidated, and stored or
> carried goods are never moved. Stockpile source ids live at `1_000_000 + zone_id`
> (`StockpileManager`); hauling tunables in `task_config.json` `hauling`. Workshops are next.
>
> **FETCH_BUILD + UNINSTALL live:** the furniture pipeline's two
> first-class types (SH parity — placement is a dedicated task group whose band TOPS
> restock, hence FETCH_BUILD 45 > HAUL 40). A ghost posts ONE type-matched fetch lease; a
> 📤-flagged piece posts ONE uninstall lease. Source ids for new families come from
> `TaskManager.allocate_source_id()` (monotonic from 10M). The zone re-based onto the shared `StorageComponent` contract with containers as
> the second face; five work-source families now ride one scheduler unchanged.
>
> **Placement over storage hauling (doc 87):** storage hauling never hides owned
> goods from placement. Goods a HAUL pull has reserved, is carrying or is moving
> between storage areas still count as ready in Place and in the colony inventory:
> `TaskManager.placement_haul_offers()` adds `StorageComponent.placement_haul_items()`
> to `FurniturePlacementController.get_catalog_stock()`, with outgoing stored claims
> counted once. Plants and ladder sections share that stock. Only live
> HAUL pulls qualify, never crafting, fetching or another plan, and an exact
> instance promised to another plan stays out.
> - Browsing Place and choosing a design leave hauling alone. Once a designation
>   exists, `FurnitureGhostComponent.update_lease()` takes the nearest matching offer
>   through `TaskManager.redirect_haul_to_placement()`, also while paused. The haul
>   is cancelled and releases its storage tokens, so the same unit cannot be taken
>   twice.
> - Before pickup the ghost claims the item and the normal fetch collects it. A
>   hauler already carrying a single packed object keeps it
>   (`DwarfAgent.detach_placement_cargo`) and starts the fetch at its
>   travel-to-install phase: no storage detour, no second pickup. Other cargo, such
>   as a multi-unit cutting crate, drops loose so the plan can take one unit out of it
>   ("A plan claims one unit", 2026-11-15).
> - Cancelling, sleep or a lost site follow the release protocol and keep the item.
>   No extra inventory store or save field is involved. `PlacementHaulPriorityTest`
>   (gate) covers the handoff.

**2026-10-11 furniture dispatch fix:** an unreachable idle dwarf no longer puts
an entire furniture order into backoff. Ordinary work-source probes retain failed
worker/lease pairs across budget yields and try every other eligible idle dwarf
before delaying the order, using the same rule as mining. Worker movement,
navigation changes and idle-pool/work-permission changes invalidate those failures.
Completed or cancelled leases discard their records. `FurnitureAssignmentTest`
covers a campfire with an isolated first worker, bounded one-probe wakes, fully
blocked backoff, item conservation and recovery after a route opens.

**2026-10-11 scheduling fairness:** a fresh pass starts in priority order, but a
bucket that exhausts its wake yields to the next nonempty job type on the next
wake. Ordinary and surface searches retain separate frontiers per type; haul,
craft and Move retain their existing comparisons. This lets reachable access
construction proceed while higher-priority mining routes are still unproven.
The 1 ms budget, probe limits, worker eligibility and assigned-work ownership
are unchanged. Completed passes and a newly available idle pool start at the
highest priority again. What broke before: higher-priority mining searches above an
unfinished ladder spent every wake, so the ladder job that would open their route
never got a turn (roadmap 88; `LadderSchedulingTest`).

> **FELL_TREE live (2026-10-04):** each designated tree posts one lease at
> priority 50. `SurfaceFloraSpawner` owns persistent work and felled records;
> `TreeFellingComponent` owns the transient lease/reservation and trunk-side stand
> candidates. `DwarfAgent` tries one full route per frame, works only from a valid
> adjacent floor cell, and releases safely on interruption. Saved work survives
> cancellation, sleep, seasonal model changes and reload; task IDs do not.

> **CRAFT live (2026-10-07):** scene-owned `CraftingManager` posts one
> lease per runnable Worker order at priority 46. `WorkerCraftOrder` owns recipe,
> quantity, allowed wood and partial progress; it reuses physical fetch/work/
> set-down and cheap release. Only current Workers receive these starter jobs.
> First benches are made at the ingredient pickup spot; workshop recipes use
> a reachable open side of a claimed stump. The lease's
> placeholder `target_pos` is not the worksite: routing and inspection use the
> order's actual `work_cell`.

> **CRAFT pickup selection fixed (2026-10-09, doc 98):** compare every eligible
> idle Worker at the first physical ingredient (the recipe's first
> `additional_ingredients` entry, such as Rough Stone, else an allowed log). Rank
> read-only loose/storage quotes by Manhattan pickup distance, with idle order only
> breaking ties (`TaskScheduler._try_assign_crafts`). Bounded, resumable searches
> prove a handling stand and a free workbench edge before reservation; a recipe
> without a workshop works at the pickup stand. Execution receives the exact quoted
> material, pickup stand and delivery stand; a blocked candidate does not hide other
> workers/materials/benches. Priorities and work permissions run first. Idle-pool,
> work-policy, goods, storage and workbench changes restart a pending comparison, and
> terrain edits along either proven leg (a finished pickup leg included) clear it. An
> assigned Worker retains the current batch, including later inputs
> (`CraftIngredientPlanner`); the next batch returns to normal selection.

> **Craft queue order (2026-10-30):** craft leases follow the player's queue, so the next
> free bench goes to the top-most order that can start. `CraftingManager._refresh` keeps
> unassigned leases in queue order: a lease that would go before an earlier order is
> posted again behind it, as when the earlier order's wood arrives late or the player
> moves an order. A pick no longer moves the craft scan's cursor: the scan starts at the
> top and returns there after each assignment, and only a search yielding after its
> planning quantum moves it past the top until then. Before, the scan kept the index of
> its last pick, so after
> one pick below the top (the orders above it in backoff) later orders went first
> (`CraftingQueueTest`). An order waiting only for a claimed bench holds no lease; its
> status is its turn ("Next in line"), not a missing bench (doc 44, "The queue").

> **The best crafter (2026-11-22, doc 318):** an order for a good that carries quality (a
> copper tool or one of the ten pieces of furniture; doc 44, "Quality") is offered only to the
> best of its trade: the crafters with Craft ticked whose
> work is of the best tier any of them gives (`CraftingManager.makers`). The order answers
> for itself (`WorkerCraftOrder.takes_crafter`), and `TaskScheduler.crafts` asks it, so the
> craft matcher, a career's work order and `has_idle_crafter` all follow the one rule.
> Because `has_idle_crafter` is false while the master is busy, the order is skipped as a
> Ranger's is and the orders under it go ahead: an apprentice melts bars and draws nails
> while the master is away. The order's line names who it waits for ("Waiting for Durin")
> when another of the trade stands by. A master with Craft unticked is passed over, and the
> next best is then the best.

> **Interrupted crafts keep their goods (2026-10-30):** a craft order's staged goods are
> reserved under the order's own claim (`WorkerCraftOrder.claim_owner_id`, the furniture
> ghost's scheme), not the Worker's. A Worker's release frees its own reservation and the
> bench claim; the order keeps the goods, and the ingredient the Worker carried once it
> lands beside the bench (`DwarfCarryWork._finish_fetch_state` calls `keep_dropped`).
> With no Worker, the order waits its turn for that bench only, and its next Worker is
> quoted for the next missing ingredient there, or for the last staged log when every
> ingredient is there (`CraftingManager.advance_worker_quote`). `CraftingManager._refresh`
> releases the goods once the order can no longer use them (doc 44, "Interruption";
> `CraftInterruptTest`). `DwarfWorkExecution.clear_task_state` tears the fetch state
> down before the haul state, so a fetch drops its own cargo and a craft can keep a
> whole trip's load; the haul teardown's drop stays the catch-all.

> **Craft trips carry a load (2026-10-30):** a craft trip carries up to the hauling
> carrying limit (doc 44, "Trips"). Only the trip's first ingredient goes through the
> scheduler's quote and `CraftIngredientPlanner`; the rest are reserved one at a time
> after each pickup, nearest first within the pouch radius, by a bounded quote
> (`CraftingManager.reserve_nearby`, `supervision.trip_extra_budget_usec`).
> `WorkerCraftOrder.carried` holds the load; `stage_ingredient` sets it down and keeps
> the batch's last log in hand (`held_item`) when the load completes it
> (`CraftTripTest`).

## Overview

**FARM live (2026-11-14, doc 309):** a field's work is surface work. Each field keeps
`max_farmers_per_field` places (`FarmFieldWork`), and a place posts one priority-48 lease
while the field has work for it, so a field of 256 tiles posts two tasks, never one a tile.
The Farmer who takes a lease is given the nearest job it may do (pull, hoe under, sow, hoe),
stands beside that tile and works it; the lease ends with the job and the field posts the
next (`WorkSourceTable.on_gone`). The work done on a tile is kept on the tile, so a release
loses none (Hard Rule 12), and a job's last stroke checks the tile again as it is then. A
tile nobody can stand beside is left alone for half a minute. Rules:
[42 §Fields](../40_economy_colony/42_farming_brewing.md#fields).

**Idle leisure live (2026-10-09):** available dwarves can stroll locally or sit
on an installed stool or bench without creating an IDLE lease or leaving
`_idle_dwarves`. `receive_task` cancels leisure movement and releases any seat
before the work executor starts. Existing priority, profession, permission and
proximity rules remain responsible for selecting workers. Sleep still removes
a dwarf from availability. Leisure rules: `41_dwarf_agents.md`, Idle activity
(doc 99).

**2026-10-17 planning hold correction (216):** read-only work checks retain stationary
leisure timers and seated poses. Only an owned leisure walk is cancelled to
stabilize the route start, with the existing privacy-exit exception. Repeated
unproductive holds must allow idle progress between checks; they cannot restart
the start delay forever. Actual assignments still cancel leisure and release
chairs through `receive_task`. Active bounded route searches retain their
progress-based hold extension.
- `TaskManager.hold_for_planning()` holds an available dwarf the scheduler is
  considering for `supervision.planning_hold_seconds` (4 simulated seconds). A new
  hold starts only 2 s after the last one ended (a constant in that function).
  While held, `DwarfIdleBehavior` freezes its timers and pose; between holds they
  run on. A chat (doc 41, "Company") is leisure: a hold stops the walk over to it as it
  stops a stroll, and a chat under way talks on through the hold.
- Only a bounded search that expands nodes renews the hold: haul pickup/delivery,
  surface work, exact-item Move and mining. A dwarf holding a task, or on a walk
  leisure does not own (such as a DEV walk), is never held.
- Since 2026-11-26 (doc 326; "Far hauls", above) a job that has already been given up for
  want of a way is assessed without that first hold, a search that makes progress begins
  the hold if there is none, and a search past a walk's 6,000 cells no longer renews it.
- The chair is validated before the hold, so uninstalling it, lost support or
  changed access still frees the seat at once.
- Before this, each hold cancelled all leisure, so the 2.5–5 s start delay
  restarted in every gap and never finished: a dwarf could stand Looking around
  while planning never assigned it work. `DwarfIdlePlanningTest` (gate) guards it.

**HARVEST_TREE live (2026-10-09, 84):** appended priority-50 hand-picking work for
juniper, extended to apples in 252. The existing adjacent-work source respects the actual trunk footprint
and nearest eligible worker selection. One source per marked tree prevents
simultaneous picking/felling. Separate progress and saved crop cycles prevent
work transfer or duplicate yields; leaving the season cancels harvest leases.
Only stages with an authored `fruit_harvest.work_seconds` post the job; the crop
rules are in [42 §Fruit Trees](../40_economy_colony/42_farming_brewing.md#fruit-trees).

**CLEAR_PLANT live (2026-10-08):** appended priority-50 adjacent hand-work lease
for decorative flower and reed clearing. JSON defines 1.5 seconds and no item yield.
It shares cheap release and source-level partial progress with other surface
details. Construction/support displacement retires work without rewards.

**CLEAR_BOULDER live (2026-10-08):** one priority-50 lease per marked stone.
`SurfaceDetailManager` owns removal and partial work; the adjacent work component
shares tree felling's side routing/release protocol with a separate task type and
tombstone key. Dwarves use the mining pick and stone feedback. Cancellation,
sleep and reload retain progress; completion awards two Rough Stone by JSON.

**GATHER_SCREE live (2026-10-08):** a priority-50 adjacent work lease collects one
walkable loose-stone clump by hand in three seconds for one rough stone. It uses
the same source-level progress/release contract; displacement cancels without
loot.

> **HARVEST_SHRUB / CLEAR_SHRUB live (2026-10-08):** appended priority-50
> types use the adjacent work/release contract and hand-gathering pose. Harvest
> retains the plant and grants one saved crop per eligible calendar season;
> completed clearing permanently removes it and yields one cutting. Partial work is separate per
> action. Season end cancels harvest leases safely.
>
> **Woodland food (2026-11-21, doc 316)** is picked through HARVEST_SHRUB too, so the same
> pose, priority, field rule and Farmer's experience apply. Its one picking takes the plant: the
> source is retired and the record erased when the goods land. A plant that goes by itself (its
> days over, its season ended) cancels its lease, and the dwarf is released with nothing lost.

**UPROOT_SHRUB live (2026-10-08):** appended priority-50 adjacent hand
work lifts a mature shrub without fruit/cutting rewards. Partial work belongs
to its persistent plant record. Replanting uses the existing priority-45
`FETCH_BUILD` pipeline with a `ShrubPlantingComponent` destination plan and
saved work progress. Move reserves one exact plant identity through interruption;
generic Place accepts any available whole shrub of that species. Release drops
the intact plant, and destination validity is checked before consuming it.
Despite the names, UPROOT_SHRUB and `ShrubPlantingComponent` also lift and replant
wildflowers, matched by their per-shape packed item (doc 85).

**Move continuation (doc 82):** exact-plant Move fetches compare workers at the
packed plant's pickup sides. The uprooter is preferred among workers already at
a side, while higher-priority work and sleep still take precedence. Both pickup
and destination routes are checked before claim transfer, with resumable ranking
and probes. Interrupted Moves clear worker preference and immediately reclaim the
dropped plant for the plan; nearby replacements can finish. Ordinary Place and
other fetch sources retain their existing selection contract.
- `move_worker_quote()` (`ShrubPlantingComponent`; `FurnitureMovePlan` for
  furniture) lists the claimed item's walkable pickup sides without changing the
  claim. Its signature (claim, cell, preference, sides) and the idle-pool version
  invalidate a stale comparison.
- Candidates rank by Manhattan distance, then continuation, then idle order. The
  preference counts only for the uprooter standing at a side, so it never pulls a
  dwarf off other work, wakes a sleeper or recalls a distant former worker.
  `continuation_worker` is transient: it clears when the fetch is reserved or
  released and is never saved.
- The winner receives the proven pickup and delivery stands (`prefer_fetch_plan`).
  The rest of the pass skips a worker a Move comparison has just assigned, so a
  second job cannot replace the Move.
- Pickup and delivery searches renew the worker's planning hold while they expand
  nodes (doc 134), so leisure strolling cannot keep restarting a long route.

**Cutting planting live (doc 80):** the same planting source uses `FETCH_BUILD`
with one cutting as its input. The plan claims one cutting out of its crate ("A plan
claims one unit", 2026-11-15); the remainder stays in place, free for other standing
Place requests. (A craft order still reserves a loose crate whole until pickup takes
one unit, `WorkerCraftOrder.take_planting_item`, doc 289.) Cancelling before pickup keeps
the stock, cancelling while carrying drops the intact cutting at the worker's
feet, interruption retains plan work, and removing the plan abandons its work
without spending a cutting. Completion creates one young player plant after the
final site check. Calendar-driven growth needs no worker lease. Tree seeds (doc 284) use
the same plan with one seed: the final check is `SurfaceFloraSpawner.planting_reason`, and
completion plants a sapling through `plant_tree` (doc 42, "Planting Seeds").

**Planting animation (doc 83):** planting work drives reach/lower/release from
arrival (or at once if the dwarf already stands at the site), then commits
directly without a second `FETCH_DEPOSIT`. Mature shrubs and flowers take 1.25
seconds (`transplant.plant_seconds`) and cuttings three (`wild.planting.work_seconds`);
the registry hands either to the plan as `planting_seconds`, so the set-down lies
inside that time. The packed plant's base meets the destination ground while the
feet stay planted; pause and clock speed scale work and pose together.
Interrupted work resumes an animated reach over its remaining duration; cargo
stays worker-owned, and saves record its exact identity as carried goods, until
the final valid-site commit.

The Task System is a **global asynchronous job queue** that decouples player designations from dwarf agent execution. Players issue high-level orders (mine this zone, haul these goods); the Task System assigns work to available dwarves. Orders are represented as **intent-sized tasks** (zone leases, future item-batch hauls) — the atomic block-level unit of work never exists as a queued Task object.

Every task needs a work source whose executor performs it (a MINE or HAUL lease
carries its `zone_id`; other families carry `source_id`). There is no generic
walk-and-wait executor: a task that reaches `DwarfAgent.receive_task` without one
is failed at once (`fail_dwarf_task`, "No work source can perform this task") so
it can neither hang the worker nor cycle through PENDING. Tests that need
stand-in work post a one-block mining designation instead.

The executors live in the dwarf's work-execution component (doc 258 step 8):
`receive_task` hands the lease to `DwarfWorkExecution.start`, which runs the
MINE zone lease, UNINSTALL and adjacent clearing itself; its base script
`DwarfCarryWork` holds the HAUL and FETCH_BUILD/CRAFT executors and the shared
pickup/carry/set-down presentation. Walk results, aborts, sleep and
`force_interrupt` reach them through `walk_finished`, `abort` and
`clear_task_state`.

**Shared work-source table (doc 258 step 6, 2026-10-22).** Ladders, tree
felling/harvest (`SurfaceFloraSpawner`), surface details (`SurfaceDetailManager`) and
furniture ghosts and uninstall leases (`FurniturePlacementController`) keep their
sources in one helper, `scripts/components/WorkSourceTable.gd` (a plain `RefCounted`,
not an autoload). It owns the owner key ↔ source map, source-id allocation,
`register_work_source`/`unregister_work_source`, retiring, and the routing of
TaskManager events:

- completed → `work_task_gone(task, -1)`; cancelled/failed →
  `work_task_gone(task, assigned_to)`. The source may re-post its lease.
- released → `work_task_released(task, dwarf)` only. The lease stays PENDING,
  so only the worker's transient claim is freed and nothing is re-posted
  (Hard Rule 12).
- `retire(key, cancel_tasks)` forgets the source *before* cancelling its tasks, so
  cancellation cannot re-post, then unregisters it and calls
  `work_source_retired()` (ghosts release their item claim).

`FurnitureGhostComponent`, `InstalledFurnitureComponent` and `TreeFellingComponent`
implement the three hooks, and the ladder sources inherit them. The table
saves nothing: owners save their own records and rebuild their sources on restore,
which gives each source a fresh id. Mining, stockpiles, construction, crafting and
water stones keep their own routing. The work-journal key
(`WorkSourceAdapter.locator`) names the task type (`task_type=FELL_TREE`), not its
enum number, so reordering `Task.Type` does not orphan saved journal entries.
`WorkSourceTableTest` (gate) covers the contract.

**A source answers for itself (2026-11-16, doc 312).** A source that keeps a worker's
claim (`reserved_by` and the like) also answers `claimed_workers() -> Array`, the dwarves
that hold it now. `TaskManager.lifecycle_errors` reads it through
`WorkSourceAdapter.claimed_workers` and reports "Orphan source claim" when a dwarf holds a
source without a matching lease. Storage, furniture plans, mining zones, trees, craft
orders, fishing spots, farm tiles and hanging batches all answer. Before this the adapter
knew five kinds by class or file name, and the last three were never checked. A new kind of
source needs no line in the adapter.

## Task Object Schema

```gdscript
# scripts/systems/Task.gd — as shipped
class_name Task extends RefCounted

enum Type   { MINE, HAUL, FETCH_BUILD, UNINSTALL, FELL_TREE, CRAFT, CLEAR_BOULDER, GATHER_SCREE, HARVEST_SHRUB, CLEAR_SHRUB, CLEAR_PLANT, UPROOT_SHRUB, HARVEST_TREE, FISH, COLLECT, FARM }   # SMELT/FORGE later (doc 44)
enum Status { PENDING, ASSIGNED, IN_PROGRESS, BLOCKED, COMPLETED, FAILED, CANCELLED }

# Task-type categories, listed only here (doc 258 step 6):
const SURFACE_WORK := [...]  # tree, boulder, scree, shrub and plant work, fishing spots, finished batches on a workshop and a field's tiles: one executor, the surface matcher
const GATHER_WORK  := [...]  # surface work done by hand (gather pose and contact)
const SHRUB_WORK   := [...]  # HARVEST_SHRUB, CLEAR_SHRUB
const COMMON_WORK  := [...]  # what every career takes before permissions unless it names its own `work` (the Ranger); careers with a `craft_section` add CRAFT, and a career's `work_first` adds what it names (the Farmer's FARM)

var id:            int           # unique auto-incremented ID
var type:          Task.Type
var status:        Task.Status
var priority:      int           # STATIC base priority
var target_pos:    Vector3i      # representative position (zone stand cell for leases)
var payload:       Dictionary    # type-specific data; MINE lease: { "zone_id": int }
var assigned_to:   int           # dwarf id, or -1 if unassigned
var source_id:     int           # owning work source (zone id), or -1
var created_at:    int           # Time.get_ticks_msec()
var retry_at:      int           # msec; BLOCKED tasks invisible to the scheduler until then
var blocked_count: int           # consecutive blocked probes (backoff + task_unreachable)

# Lifecycle (see Orders, attempts and supervision):
var order_key:        String     # stable journal key ("order:N")
var order_locator:    String     # WorkSourceAdapter.locator of the owning source
var wait_reason:      String     # why a pending order waits (Job inspector)
var attempt:          RefCounted # WorkAttempt.gd for the current assignment; replaced on each assign
var planning_context: Dictionary # per-worker route frontiers, kept across yields
var recovery_paused:  bool       # Needs attention: skipped until retried
```

A wait reason is words, set by the scheduler, its supervision and a release, and shown as
they are in the DEV job inspector and in a building plan's details. Nothing compares them,
with two exceptions that go by a constant: whether a pass has looked yet is
`task.wait_reason == Task.NOT_ASSESSED`, and a job nobody can walk to is `Task.NO_WAY` ("No
way found", below).

## Global Task Queue

`TaskManager` (Autoload) holds the authoritative tables (per-type buckets, not one global queue):

```gdscript
var _tasks: Dictionary            # id -> Task                (authoritative store)
var _pending: Dictionary          # Task.Type -> Array[int]   (ids, sorted by static priority desc)
var _active: Dictionary           # dwarf_id -> task_id
var _idle_dwarves: Array[int]     # event-maintained, never rebuilt by scanning
var _completed_log: Array         # ring buffer, last 200
```

The matching itself runs in `scripts/components/TaskScheduler.gd` (doc 258
step 8), which receives these same table objects. It owns the resumable scan
cursors (`_scan_cursor`, Task.Type -> int), the specialised haul/craft/surface/move
comparisons, worker rejections and the lease handoff (`assign`). Attempt
supervision — progress samples, `_recover_attempt`, `_reconcile_workers`,
retries and job diagnostics — runs in `scripts/components/TaskSupervision.gd`.
`TaskManager` keeps the public API, tables, signals and config. `open_count(type)` says how
many tasks of a type still have work left (waiting, taken, under way or blocked); the first
steps read it to know an order was given (doc 23, "First steps").

> **Agent note:** pending buckets must remain sorted at all times. Insert new tasks using binary search on static `priority` rather than appending and re-sorting each frame. Dwarves hold task **IDs**, never Task references — lookups go through the manager so a cancelled task can be freed safely.

### Orders, attempts and supervision

The lifecycle contract (docs 125 and 126): every accepted order is progressing,
waiting for a named reason, completed, cancelled or visibly failed. No order or
assigned dwarf may sit in unexplained inactivity. Completion still depends on a
feasible world, eligible workers, available supplies and fair scheduling, so a
permanent obstruction needs the player. Recovery never invents supplies,
teleports a dwarf, creates prerequisite work (no automatic ladders or crossings) or
marks unfinished work complete.

- **Orders.** The work source owns the order and its physical progress (mined
  blocks, staged ingredients, installed furniture, paid ladder sections), which is
  authoritative between attempts. `WorkJournal` (`TaskManager.journal`, saved as
  the `jobs` section, doc 13) holds identity and diagnostics only.
  `WorkSourceAdapter.locator` derives the order from the source's saved ID
  (`zone_id`, `ghost_id`, `installed_id`, `id`; craft orders save theirs for this)
  or stable coordinates, so a ladder keeps one order as its sections advance. The
  journal gives each order a key (`order:N`) and each assignment a monotonic
  attempt generation that a load never reuses. It keeps 200 transitions and at
  most 200 retired records; paths, claims and executor phases are never journaled.
- **Attempts.** `TaskScheduler.assign` gives each assignment a fresh `WorkAttempt`:
  phase, work unit, last useful progress, phase deadline and commit receipts. It
  is never an inventory or a second owner of world state.
- **Fencing.** An executor's complete, release, fail and commit calls carry its
  task id and attempt generation (`matches_attempt`), so an old attempt's
  completion cannot finish a newer one. `commit_step` marks a work unit
  committing *before* it calls the world owner, so a duplicate or reentrant
  callback cannot repeat the effect; a rejected validation clears the receipt. Receipts are runtime guards, not a
  durable log: commits are synchronous, a load rebuilds attempts from source and
  inventory state, and crash durability is the last successful save. Durable
  orchestration with event replay (Temporal) was considered and rejected in 125: a
  retry cannot fix a route, geometry, a missing material or a logic error.
- **Supervision.** `TaskSupervision` runs on simulation time, honours pause and
  loading, and checks a bounded set of active attempts per pass. Useful progress
  is a shorter remaining route, finished handling or more source work
  (`DwarfAgent.work_sample()`); a running `_process` is not progress. An attempt
  with no useful progress for `no_progress_seconds`, or past its phase deadline
  (expected duration × 2 + `no_progress_seconds`), is aborted and released with
  `NO_PROGRESS`: cargo returns intact, claims are freed and the order replans.
  After `recovery_limit` such failures without a successful commit, the order
  shows **Needs attention** (`recovery_paused`) with the reason. A commit resets
  the count; **Retry selected order**, a ladder change or, for mining, a nearby
  obstruction change lifts the pause. Ordinary route changes and resource races
  are not quarantined.
- **Reconciliation.** Each pass also checks four registered workers: a missed idle
  notification is repaired, and an orphan executor drops its cargo before the
  dwarf rejoins the pool. `worker_availability` reports a code: `available`, `working`,
  `self_care`, `recovering_access`, `trapped` (no navigable footing) or `unavailable`.
- **Job inspector.** DEV only (Development → Dwarf tools → DEV: Job inspector,
  `JobInspectorPanel`), refreshed only while open: orders, waiting reasons, the
  active worker, attempt, phase and progress age, rejected-worker counts and the
  last 12 transitions. **Retry selected order** (`TaskManager.retry_order`) clears
  an unassigned order's plans, backoff and attention and reassesses the real
  world; it never bypasses validation or finishes work.

**Two-leg planning.** No physical claim is made until the plan proves worker →
pickup stand → work stand.
- `FurnitureFetchPlanner` quotes supplies read-only, then tries other items and
  every legal approach rather than trusting the nearest cell. Of a piece that carries quality
  it quotes the best-made one that matches before the nearest (doc 44, "Quality"); goods
  without quality are all of one tier, so the nearest is quoted, as before. The source receives
  the material, exact instance and both stands; reservation and physical transfer
  validate them again. A ladder section installs from the floor or the section
  below; ladder sources keep paid sections and safe departure.
- Hauling proves pickup access and the route on to storage. Opportunistic bundle
  extras check their own access during execution and can be skipped
  (`StorageComponent.skip_item`).
- Crafting proves both legs for the first ingredient of every trip.
  `CraftIngredientPlanner` (the `FETCH_PLANNING` phase) keeps the batch's staged
  goods and bench while it searches. A trip's later ingredients lie within the
  hauling pouch radius and check their own access during execution, like hauling's
  bundle extras; one out of reach is skipped (`WorkerCraftOrder.reserve_trip_extra`,
  `DwarfCarryWork._fetch_skip_extra`). An interruption frees the Worker and the bench
  through `WorkerCraftOrder.cancel_fetch`; the staged goods stay with the order.
- Mining keeps its exact multi-stand search (doc 32), surface work its stands, and
  uninstall revalidates its source at commit.

**Search fairness.** An expensive search yields to other job types and, after
`planning_quantum_slices` yielded slices, to other orders of its family. Frontiers
survive the yield: ordinary searches per worker in `task.planning_context`,
specialised ones per order (`TaskScheduler._family_frontiers`). Relevant nav-chunk
dependencies, the ladder revision and supply revisions invalidate plans;
unrelated terrain edits keep rejected-worker evidence. Exhausting the finite
allowance means reachability unknown, never a proven missing route, though the
player reads both as "No way found" (below): the allowance doubles from 6,000 nodes up to
`maximum_search_nodes`, keeping the frontier (`WorkRouteProbe` names the ceiling,
`NavGrid` widens), and only then does the order back off with that reason (doc
32). Long searches of every job type take turns in the grid, and one that ends
without a way is remembered for a minute (doc 32, "Long searches take turns", "No
way found, remembered"). Construction changes wake route assessment;
blocked mining waits while existing access orders get their planning time.

**Configuration.** Only `TaskManager` reads `data/tasks/task_config.json`; other
components use `get_config_section()`. Its `supervision` section:

| Key | Default |
|---|---:|
| `interval_seconds` / `budget_usec` / `attempts_per_pass` | 0.5 simulated s / 500 µs / 8 |
| `no_progress_seconds` | 12 simulated s |
| `recovery_limit` | 3 supervised failures |
| `planning_hold_seconds` | 4 simulated s (then a 2 s gap, in code) |
| `planning_quantum_slices` | 8 yielded slices |
| `maximum_search_nodes` | 24,000 |
| `ingredient_planning_budget_usec` / `ingredient_planning_node_cap` | 250 µs / 32 nodes per tick |

Budgets are cooperative: one bounded query or operation can cross its deadline,
and preparation, final validation and assignment run synchronously, so a wake can
exceed the 1 ms scheduler budget. Ingredient planning adds up with active
crafters. Scheduler retry timestamps and backoff use wall-clock milliseconds: they
bound how often a route is searched again, so they protect frame time and do not follow
the game's speed. Work deadlines, handling and planning holds use simulated time
(`WorldClock.game_seconds`), and pausing stops execution and supervision even when a
retry falls due. `JobLifecycleTest`,
`JobPlanningTest` and `JobMixedWorldTest` (gate) cover the contract.

## Action Weight Priorities

Static priority values come from `data/tasks/task_config.json`. Player overrides
through a Labor window remain planned.

| Task Type | Default Priority | Rationale |
|---|---|---|
| `MINE` | 50 | Core progression, moderate urgency |
| `FELL_TREE` | 50 | Player-designated raw timber supply |
| `HARVEST_TREE` | 50 | Pick seasonal fruit from a standing juniper or apple tree |
| `CLEAR_BOULDER` | 50 | Clear a marked surface stone; modest rough-stone yield |
| `GATHER_SCREE` | 50 | Gather a walkable loose-stone clump; one rough stone |
| `COLLECT` | 47 | Take a finished batch down from its workshop: the drying rack's dried fish (doc 292), the mushroom rack's dried mushrooms (doc 316), the basic smelter's copper bar (doc 297). Only the career whose page made the batch takes it (`WorkshopBatch.allows_worker`): Rangers the fish and the mushrooms, Blacksmiths the copper. Every crafting career takes COLLECT; before new crafts, so the workshop comes free |
| `CRAFT` | 46 | Craft orders, each made by its page's career; after mining/felling, before placement/hauling. A Carpenter or Stonemason takes an order of their own page before any other work (doc 293) |
| `FETCH_BUILD` | 45 | Install finished furniture; bring the night's log to a cold fire |
| `FARM` | 48 | A job on a field's tile (doc 42, "Fields"): pulling a ripe tile, hoeing a plant under, sowing or hoeing ground. Farmers only, before any other work |
| `FISH` | 42 | A catch at a Fishing zone's spot (doc 42, "Fishing"). Rangers only, after drying and before hauling |
| `UNINSTALL` | 40 | Pack marked furniture for storage |
| `HAUL` | 40 | Keeps workshops fed; slightly less urgent than mining |

Brewing and patrol have no task types yet; each gets its type and
priority when its feature arrives (doc 52 plans `PATROL` at 60). Dwarves idle
without a queued task.

**Planned, not implemented:** colony-state bonuses added to the static priority:

```
+20  if ale stockpile < 10 and task type == BREW
+15  if food stockpile < 20 and task type == FARM
+30  if collapse risk detected near task target and task type == MINE (remove blocks to relieve stress)
```

## Scheduler — Event-Driven with a Heartbeat

**2026-10-06 — proximity when assigning HAUL:** previously the idle queue's
first reachable dwarf claimed a storage lease. A cutter finishing a tree was
appended behind older idle dwarves, so distant workers could reserve all the
lumber first. New assignments compare available dwarves by distance to an actual
accepted pickup, after each dwarf has considered higher-priority work. Pickup and
storage reachability are checked before assignment. Failed nearby workers or
piles do not hide reachable alternatives. Existing assignments are preserved.
Successful bundle delivery completes the HAUL lease and returns the worker to
matching. Returning haulers cannot pull their next load directly, bypassing nearby
idle workers or higher-priority jobs. Storage replenishes its bounded intake leases
through the normal coalesced wake; no per-item task queue is introduced.

Every eligible idle worker receives a read-only pickup quote
(`StorageComponent.advance_haul_quote`) before one is chosen; quotes never
reserve goods, and `reserve_haul` still owns claims and bundling
(`TaskScheduler`). Distance is a floor-cell Manhattan estimate from the worker to
the quoted pickup, followed by bounded pickup and delivery reachability probes; it
is not an optimal assignment or a shortest-path comparison. Equal distances keep
idle-queue order. A pickup group (286) that fails its probe is excluded for that
worker only and the candidates are ranked again, so a farther worker or other
supplies can still win. The chosen executor receives that worker's exclusions and
the load its search reached, so its reservation matches the proof.

> **As implemented (supersedes the original pure-polling engine).** The
> scheduler runs on **wake events** (task added, dwarf idle, zone destination changed, chunk
> dirtied near a blocked target), flushed at most once per frame; the `POLL_INTERVAL = 0.5 s`
> heartbeat survives as the safety net that catches `retry_at` expiries. Every wake is bounded
> by `scheduler_budget_usec` (1 ms) and `max_probes_per_wake` (8); the loop stops mid-scan and
> resumes from the per-type cursor on the next wake.

**2026-10-09 — proximity for adjacent surface work (doc 81):** the
`Task.SURFACE_WORK` types (tree felling and fruit picking, stone/scree
collection, shrub harvesting/clearing/uprooting and decorative plant clearing)
compare all eligible idle dwarves against valid adjacent work cells. Candidates
are ranked by Manhattan distance, then idle order, and checked with bounded route
probes. Failed sides/workers do not back off the job until alternatives have
been exhausted. Ranking is read-only: the source's `stand_cells(from)` neither
reserves work nor turns its retry cursor, and only the successful side reaches
`prefer_work_stand()` before the normal reservation. Each probe proves that exact
work stand, not a cell beside it, and caches the route
(`NavGrid.remember_reachable_path`) for the worker's approach, so assignment and
execution agree without a second full search. While a probe expands nodes it
renews the worker's planning hold (doc 134). Ranking and probing resume across
wakes, and idle membership/navigation changes invalidate stale comparisons. An
assigned job never moves to a closer worker who becomes free later; this is a
proximity heuristic, not a global shortest-route optimizer.

Matching loop per wake for non-hauling work:

```
1. Order pending type buckets by static priority desc, type ID for ties
2. For adjacent surface types and exact-plant Move fetches, compare eligible idle workers as above.
   For other types, visit compatible idle workers and scan from _scan_cursor[type]:
     skip if status != PENDING, or now < retry_at
     reachability probe (capped A*, node cap from task_config.json — default 1200)
     reachable   → assign; remove this dwarf from the idle pool
     unreachable → blocked_count += 1; retry_at = now + backoff(blocked_count); continue
3. Budget exhausted mid-scan → remember cursor, stop; next wake resumes there
4. No compatible reachable task → dwarf stays idle (IDLE is agent behaviour, not a queued task)
```

`backoff(n) = min(2^n, 30)` seconds. After 3 consecutive blocked probes → `task_unreachable(task)` fires for the UI; the task keeps retrying on its backoff schedule, re-armed early when `chunk_dirtied` touches terrain near its target.

**No way found (2026-11-26, owner: "D3 A").** A job that no dwarf who may do it can walk to
says so, where before it waited without a word.
- **On the job.** Its reason is `Task.NO_WAY`, "No way found", in the job list and in an
  order's window. One name covers the three cases the scheduler knows: every eligible worker's
  search ran out of ground, a search reached the jobs' ceiling of 24,000 cells, and a dwarf
  on the way gave the job up at that ceiling (`ReleaseReason.SEARCH_BUDGET_EXHAUSTED`).
  Code asks by the constant, as with `Task.NOT_ASSESSED`.
- **Once in Events.** `task_unreachable` fires for a job turned away three times in a row,
  whatever the reason. `EventLog` listens and says only the ones whose reason is
  `Task.NO_WAY`: a haul waiting for room in a store is not news. It is a plain warning with
  the job's place for Locate, not a pinned one: "No way found to a tree marked for felling."
- **One line for a burst.** Jobs of one kind that follow within `no_way_gather_seconds` (8,
  `event_log.json`) share the line, with a count and the first one's place: six bushes
  marked across a river read "No way found to 6 plants marked for harvest." The kinds'
  words are in `event_log.json`'s `jobs`, by task type.
- **Not again while it waits.** The signal fires when the count reaches three, so a job is
  said once for as long as it goes on being turned away; a job reached and lost again is
  said again.
- **Checked** by `TreeFellingTest` (a walled-in tree: its reason, one line, not a second)
  and `EventLogTest` (two of a kind as one line, a full store left out, every task type
  has words).

Mining leases also recover when nearby placed-entity occupancy changes. The
mining controller invalidates the zone's cached work positions immediately,
then coalesces footprint changes into a deferred target refresh. It calls
`retry_order(order_key, "Nearby obstruction changed")` for pending leases,
clearing stale plans, worker rejections, backoff and attention state. The retry
API's optional reason defaults to `"Retry requested"`. Active ownership and
distant orders are preserved; this is not a global retry reset. The refresh is
deferred rather than throttled because a Move removes and installs a footprint in
the same frame; the terrain hook's 250 ms throttle would drop the removal (doc 174,
`MiningZoneWork.on_occupancy_changed`).

When HAUL leases are pending, matching uses three passes: compatible types above
HAUL's current bucket priority, the HAUL comparison, then remaining types.
Priority buckets and scan cursors remain; eligible workers are considered within
each bucket so proximity cannot bypass higher-priority work. HAUL compares read-only
pickup quotes for every eligible idle dwarf, ranked by Manhattan distance to the
pickup; queue order breaks equal-distance ties. It is a proximity heuristic with
reachability checks, not a global shortest-route optimizer.

Quotes scan incrementally under the wake deadline. The comparison, quote cursor,
and separate pickup/delivery probe stages survive a budget yield. Goods and slot
reservations only occur through the chosen dwarf's normal hauling executor.
Changed inventory/claims/rules, newly idle dwarves, and changed navigation
invalidate stale comparisons. A failed pickup is excluded for that dwarf's
comparison; the executor receives those exclusions for its initial pull. A task
backs off only after its worker/pickup alternatives are exhausted.

### Skill Compatibility

**Runtime update (2026-10-09):** Workers retain normal mining speed; the older
0.7 off-profession proposal below is not applied. Miner levels shorten digging
duration by 0/5/10/15/20 percent. Idle Miners get first refusal within the existing
mining bucket, without bypassing higher priorities or reachability. Work permissions
filter eligibility and safely release disallowed current jobs. A career that names its
own `work` does it in that order: every matcher asks `TaskScheduler.takes`, which keeps an
idle Ranger from fishing or hauling while an available drying order waits for them (doc
292). Without it a craft search spanning several wakes lost the Ranger between wakes, every
time, to the bucket after it: the fishing spot at their feet. A failed search backs its
order off, which frees the Ranger for later work meanwhile. A career that takes the common
work may name what comes before it (`work_first`): the Carpenter and the Stonemason craft
their own page's orders first (doc 293), and only orders they could make hold them. The
Farmer's fields come first the same way (doc 309), and a field whose only work is sowing a
crop above a Farmer's level does not hold that Farmer (`FarmFieldWork.allows_worker`). An
unreachable Miner
never holds a lease back from a reachable Worker. Profession rules:
`41_dwarf_agents.md`, Profession System (doc 96).

Each `Task.Type` maps to a preferred dwarf skill. A dwarf without the preferred skill can still take the task at reduced efficiency (×0.7 speed multiplier).

| Task Type | Preferred Skill |
|---|---|
| MINE | `skill_mining` |
| HAUL | `skill_hauling` |

**2026-10-14 — construction work-position cost:** a synchronous
`ConstructionWork.work_stands` call captures dwarf bounds and loose-item cells
once and shares them across candidate blocks. The snapshot ends with the call;
route yields and final construction commitment never reuse it. Other build
constraints remain live. This reduces repeated obstacle scans without changing
scheduler budgets, priorities or reservations (`ConstructionController.obstacle_snapshot()`,
doc 187). Before, `build_reason` enumerated every dwarf and loose item for each
candidate block; with hundreds of loose items that preparation used up the 1 ms
wake before the route search expanded a node, so construction was never assigned.

**2026-10-14 — planning progress at 30 dwarves:** hauling comparisons now share
one incremental eligible-item snapshot across workers for the same source and
inventory revision. Item-key acceptance/capacity checks happen once per key;
distances and route exclusions remain per worker. Inventory, claims, filters,
storage capacity, idle-pool and navigation invalidation remain authoritative.
Quotes make no physical claims. The shared snapshot is the `pickup_snapshot` that
`StorageComponent.advance_haul_quote` passes to
`ItemDropManager.advance_nearest_haul_query`. Before it, each worker repeated the
full eligibility scan, and with inventory changes restarting the scans a 30-dwarf
work yard never finished ranking a haul.

Fetch/build planning retains prepared delivery goals across route-search
slices, preventing stand preparation from consuming every slice before A*
can advance (`FurnitureFetchPlanner`'s `delivery_goals`;
`ConstructionWork.advance_fetch_plan` likewise prepares its goals in one slice
and searches in the next). Before accepting a reachable plan it refreshes legal stands and
the construction target mapping; invalid endpoints replan. Final reservation
and construction commitment retain live checks. The obstacle snapshot itself
still lasts only for one synchronous `work_stands` call. No transient planning
data is saved, and priorities and the soft 1 ms budget are unchanged.

The 30-dwarf yard now completes construction and hauling, but later frame
times are higher and some planning waits remain (doc 188). This is not a runtime
population cap or a guarantee against starvation in every settlement.

**Probe results are not stored as lasting data.** A failed reachability probe
either backs the task off or, while other idle workers remain, records a worker
rejection that is valid only for the current navigation and idle-pool revision.
Backoff (`retry_at`/`blocked_count`) is the only negative result that outlives
those changes.

**Runtime is not deterministic.** Only dwarf generation is seeded (doc 41).
Scheduler and agent behaviour depend on frame timing and wake order, so do not
chase replay determinism here.

## Release Protocol (Hard Rule 12)

Releasing a task is always cheap and always legal. No task type may be designed
so that abandoning it mid-way corrupts state. The dwarf decides *when* to
interrupt (doc 41); `TaskManager.release_dwarf_task(dwarf_id, reason, requeue_dwarf)`
decides what happens to the work:

- The task returns to `PENDING` with `assigned_to = -1` and is re-inserted in its
  type bucket. Its static priority is unchanged. Release reasons that prove a dead
  end (`PATH_INVALID`, `NO_PROGRESS`, `MATERIAL_UNAVAILABLE`, `PLAN_CHANGED`,
  `SEARCH_BUDGET_EXHAUSTED`) also apply backoff.
- Reservations are freed by the work source on `task_released`. A mining lease's
  reserved block returns to the zone's destination set.
- Source-level progress is never lost (completed blocks, saved per-source work, a
  craft order's staged ingredients, which stay under the order's own claim).
  Progress on the current atomic unit, such as a partial swing on a block, is
  discarded.
- A carried item is dropped at the dwarf's feet as a normal loose item.
- The dwarf rejoins `_idle_dwarves` only after its interrupt behaviour finishes
  (sleep, eating, combat). A dwarf holding a task releases with
  `requeue_dwarf = false`; one holding no task calls
  `TaskManager.notify_dwarf_unavailable`, and both return with
  `notify_dwarf_idle`. An assignment that lands in the same frame the dwarf became
  unavailable is bounced straight back to `PENDING` by `DwarfAgent.receive_task`.
- A newcomer walking in (doc 320) is registered at once but held out of the pool the same way, so no job
  sends it across the map; it joins the pool when it is within reach of the flag.

`Task.ReleaseReason` values: `NEED_INTERRUPT`, `COMBAT`, `PLAYER`, `PATH_INVALID`,
`SOURCE_EMPTY`, `NO_PROGRESS`, `MATERIAL_UNAVAILABLE`, `PLAN_CHANGED`,
`SEARCH_BUDGET_EXHAUSTED`.

Planned combat pre-emption (priority-85 combat work interrupting economy work,
doc 52) will call this same release path.

## Signals

```gdscript
signal task_assigned(task: Task, dwarf_id: int)
signal task_released(task: Task, dwarf_id: int, reason: int)   # see Release Protocol
signal task_completed(task: Task)
signal task_failed(task: Task, reason: String)
signal task_unreachable(task: Task)
```

---

*Prev: [23_user_interface.md](../20_player_interface/23_user_interface.md) | Next: [32_navigation_3d.md](./32_navigation_3d.md)*
