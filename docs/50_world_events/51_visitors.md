# 51 — Visitors & World Events

## Arrival preparation update — 2026-10-15

`WorldEventDirector._process()` supplies one soft 2 ms deadline across providers.
`prepare_arrival(event, plan, director, deadline_usec = 0)` may return `pending`;
this preserves the current attempt and draws no new random decision. Duck
planning resumes between water-pool batches, habitat probes and swept flight
segments. Direct synchronous callers can omit the deadline. Terrestrial probes
and actual member entry remain synchronous, so this is not a hard callback cap.

Providers may implement `cancel_arrival_preparation(event_id)` to discard partial
work on expiry or restore. Private search state is not saved. Restoring the
saved event seed/attempt starts it again; accepted routes and issued ordinals
retain their existing schema. Pause stops planning. Each member still validates
live conditions before entering. Spreading the work keeps the seeded decision a
synchronous run would make on the same world; it only delays entry, and a world
that changes meanwhile may pick a different candidate (doc 193).

## Newcomers — 2026-11-22 (doc 320)

The first provider that is not wildlife: dwarves walk in through the same scheduler. `DwarfDirector` is the
provider (`arrival_provider_key()` is `dwarves`), `scripts/components/NewcomerArrivals.gd` does what it answers,
the tuning is the `newcomers` event of `arrivals.json`, and `scripts/components/ColonyVitals.gd` reads the colony
the welcome asks about. The player's side (the Colony page's row, the guide, the tip) is in
[23](../20_player_interface/23_user_interface.md).

- **What it is for** (targets, unplayed). A thriving colony is seven to nine dwarves by its first winter, a middling
  one four to six, and a struggling one stays at three or four and is told why. The old five-dwarf start is earned in
  the first month. The first visit is due about day 14, after the First steps card's days and long enough for a bed and
  a pantry; the gaps are 9 to 13 days against wildlife's 1.5 to 9, because people are rarer. Three Workers eat 9 portions
  a day and the first spring's forage is thin, so the first newcomer needs a store the player has to make (fish, a field,
  apples in autumn) and may wait for the autumn harvest.
- **When.** The schedule starts at the founding: the first visit is due `first_days` (12 to 16) after it, each later
  one `interval_days` (9 to 13) after the last was consumed, a Joyful colony's gap `joyful.pace` (0.67) as long.
  Spring, summer and autumn are open; `season_chance.winter` is 0, so a visit due in winter passes by and is recorded
  as `season`.
- **The welcome** (`ColonyVitals.welcome`), counted with the newcomers at the table. *A bed waiting:* the beds standing
  (a piece with a `sleep_surface`, not packed away) minus the dwarves, `beds_each` for each newcomer. *A bite in store:*
  days of food for the dwarves and the newcomers, at least what the Colony page does not call Short
  (`rows.food.short_days` of `settlement_page.json`, the one place it is typed). *A good mood:* the colony's average
  happiness at least mood step `mood_step` (2, Content). The group is the drawn `group_size` (1 to 3) cut to
  `group_by_population` (1 under 6 dwarves, 2 from 6, 3 from 12), to the room under `population_cap` (30) and to what
  the welcome allows (`largest_group`). Comfort draws newcomers; wealth (the planned `wealth_score` and
  `trade_reputation`) is to draw raiders, and nothing here reads either. The three tags on the Colony page are the
  whole rule: no reputation and no number the player cannot see decides a visit. All three are asked because each
  alone is a loophole: beds alone bring people to an empty larder, food alone to the bare ground, and both to an
  unhappy camp.
- **A visit that finds the welcome wanting waits.** `prepare_arrival` answers `pending`, which keeps the opportunity open
  until its `expiry_days` (3) without counting an attempt; the welcome is looked at once a second. Events says what is
  missing once for each need, first need first (`newcomers_wait_beds`, `_food`, `_mood`), and again if the first need
  changes; when the visit expires with nobody, `arrival_missed("newcomers", "expired")` makes `newcomers_left`, and
  `no_corridor` (every entry failed) makes `newcomers_no_way`. A full camp ends the visit as `full`, with no line: the
  Colony page says the hall is full.
- **The way in.** One entry cell at a time is tried, until one reaches the camp.
  - **Where.** A cell on a ring `entry_distance` (60 to 140 blocks) round the flag, seeded by the visit's seed and
    attempt, on a floor that is not a lake and `keep_away` (30) from every dwarf. An attempt looks at up to six
    spots on the ring before it is given up (`SPOTS_PER_ATTEMPT`), since a lake or a cliff costs nothing to see and
    a search costs seconds.
  - **The search.** The one a job's way is found by (`WorkRouteProbe.advance`): the grid's resumable search, which
    widens past one walk's 6,000 cells ([32](../30_simulation_systems/32_navigation_3d.md), "Path Reuse and
    Caching"). It runs a slice a frame under the scheduler's 2 ms deadline, never whole in one frame. It rides no
    known way; the way it finds is kept as one, like any other.
  - **How far a try searches.** `search_nodes` (16,000) cells, and never past the jobs' ceiling
    (`supervision.maximum_search_nodes`, 24,000). Ground or water that changes in a chunk the search has looked at
    makes it begin again. At the starter settlement water levels change about four times a second, and a search
    that had looked at the river was begun again up to ten times in one try. Every cell opened counts, so a try
    always ends.
  - **How many tries.** Up to `entry_attempts` (32). The first entry that reaches a cell beside the flag gives the
    route, saved in the active plan as an animal's is.
  - **No way found.** After the last try the visit ends as `no_corridor` and Events says "A traveler looked for a
    way to the camp and found none." The next visit comes on its own date.
  - **Why 16,000** (the owner's decision of 2026-11-26, a larger search for each try; it was 4,000). Measured at
    the starter settlement over its first eight visits, 256 entries:
    - Before the log crossing over its river (the settlement of the season runs), 12 entries had a way within
      4,000 cells, 42 within 8,000 and 50 within 16,000. The spring's one visit had none within 4,000 and ended
      `no_corridor`. With 16,000 every visit has four to ten.
    - With the crossing: 60, 90 and 111.
    - Past 4,000 the ways come in groups of about 6,000, 13,000 and 23,000 cells. 24,000 adds 5 entries of the 512
      and makes every failed try half as long again. 16,000 leaves a 6,000-cell way room for one search begun
      again.
    - The rest of the ring (140 entries with the crossing, 206 without) needs more than 24,000 cells or has no
      way at all. Those wait for the route planner.
  - **What it costs** (measured the same day, headless, 60 frames a second):
    - A visit takes 2.0 ms of each frame in which it searches. The worst was 3.0 ms in 5,705 frames; with tries of
      4,000 cells it was 3.1 ms in 2,148.
    - A try that fails takes 2 to 6 seconds. A visit that finds no way at all searches for about 95 seconds, where
      it searched for 36.
    - That spring visit now finds its way at the third try, in 11 seconds, and the dwarf walks in by 163 steps.
  - **Earlier probes** (2026-11-22, with tries of 4,000 cells). In new worlds A* from the map's edge to a flag found
    none of 21 routes within 24,000 nodes, but about half of the cells on a ring 60 to 100 blocks out reached the
    camp (a rocky plateau about one in five). Walked on real ground: at an easy site the newcomer walked 60 blocks
    to the camp; on a rocky plateau (the flag at height 91) the visit needed 14 tries, then the dwarf climbed a
    cliff pass from height 80 to 92 and arrived.
- **Entering.** One dwarf at a time, `member_seconds` apart, and only between `entry_hours` (8 to 14): a dwarf waits for the
  morning. Each entry looks at the welcome again for one more. A way found is handed to the scheduler at its next
  look, so the frame in which the first dwarf enters carries no search: the entering alone (the welcome's look, the
  dwarf, the line in Events) takes about 4 ms. `DwarfDirector.spawn_newcomer(path, arrived_near)` makes the
  next dwarf off the roster's stream (a Worker; the same name, looks and traits for the same world), registers it with the
  task manager and holds it out of the idle pool (`notify_dwarf_unavailable`) while it walks the route. Within
  `arrive_distance` (8 blocks) of the flag, or once its route has ended (one more walk is ordered first),
  `notify_dwarf_idle` makes it a dwarf of the camp. Walkers are saved (`dwarves.arriving`) and walk on after a load.
  Events: `newcomer_walks_in` names the dwarf and the side they come from, and Locate follows them. A welcome that
  fails after the way is found does not send the traveler off: the entry answers `wait` and the visit runs out its days.
- **What the scheduler asks of a provider now.** `arrival_pace(event)` answers `{"base", "scale"}`: the day its first
  wait is counted from (-1 while it cannot count: the newcomers before the founding have no schedule at all) and a
  factor for the later gaps. An event with `"announces": false` words its own arrivals. The director emits
  `arrival_missed(event_id, reason)` when an opportunity ends with nobody entering. Each event draws from a stream of its
  own, seeded by the world, the event and its count of draws (`schedules.<id>.draws`, saved), so the moment the player
  founds never changes another event's dates; the shared generator and its `rng` are gone from the save.
  `WorldEventDirector.find(tree)`, `event_definition(id)`, `days_until_next(id)` and `is_open(id)` answer for the
  Colony page.
- **Not built:** a walk from the map's edge (it needs a route planner over the passes, which would also serve the
  entries whose way is longer than a try may search), the trade road, dwarves who
  leave, and a trade for a newcomer (they are Workers: a trade is earned by collecting its tool, doc 41, "The
  profession path", so a new pair of hands is a reason to make the next tool). What is left is in `00_todo.md`
  ("Newcomers left for later").

## Implementation status — 2026-10-10

The shared arrival scheduler is live with rabbit, deer, wolf and duck wildlife providers and, since
2026-11-22, the dwarves' own provider for newcomers (above); merchant,
traveler and invader behavior below remains planned. WorldEventDirector owns
saved calendar opportunities, group progress and expiry; scene providers own
entry rules and actor creation. Terrestrial wildlife uses validated wilderness
edges; ducks enter by air and land in calm water after a checked flight. A future
trade-road adapter can preserve merchant road access, while
goblin/orc groups can use their own wilderness eligibility and navigation.
The earlier single-entry assumption below describes the visitor proposal,
not a restriction on the live framework. VisitorManager is not registered.
Each species' routes, journeys, groups, predator food limits and duck flights are
in [45 — Wildlife](../40_economy_colony/45_wildlife.md) (docs 94, 95 and 111);
tuning is in `data/world_events/arrivals.json`, which only the director loads.

- **Scheduling.** Each event's next opportunity (due date, group size, chance roll
  and route seed) is drawn in advance from the event's own seeded stream: the world, the
  event and its count of draws seed it, and the director's one shared RNG is gone since
  2026-11-22 ("Newcomers", above), so one event's dates never move another's. Deaths,
  population and hunting never change those draws: wiping out a species neither
  hastens nor enlarges the next group, and a group is an opportunity, not a
  guaranteed replacement. A due opportunity is consumed once and the next is drawn
  from that moment; a failed seasonal roll skips it. An accepted group expires
  `expiry_days` (six game hours for wildlife, three days for newcomers) after its due
  time, and one a clock jump has
  overtaken is recorded as missed, so there is never a catch-up wave. Pause stops
  preparation, entry and travel; game speed scales entry spacing and travel.
- **Provider contract.** Providers join the `arrival_provider` group and implement
  `arrival_provider_key()` (the event's `provider`), `arrival_ready()`,
  `prepare_arrival(...)` and `spawn_arrival_member(event, batch, director)`.
  `prepare_arrival` makes at most one bounded candidate search per frame and returns
  `ready` with the accepted `route`, `edge` and `count` (plus `member_routes` when a
  group spreads out), `blocked` with a reason, `pending`, or an empty result to
  retry; after `entry_attempts` tries the group ends with `no_corridor`.
  `spawn_arrival_member` enters one member atomically and returns `spawned`, `wait`
  (try again after `member_seconds`) or a reason that ends the group. Entry types
  today are `wilderness` and `air` for wildlife and `walk` for the newcomers' ring. A new
  visitor needs its own provider and entry
  adapter (merchants a `trade_road` one; goblins and orcs their own eligibility,
  navigation and post-entry AI): a JSON row alone implements nothing.
- **Hunting pressure.** `WildlifeManager.remove_animal(animal, "player_hunt")` is the
  hook for future player hunting; predation and invalid or repeated removals add
  nothing. Pressure gathers per 64-block region: one point per kill, at most six,
  fading 0.5 per game day. Arrival routes and homes stay more than 80 blocks from
  the centre of any region at 0.5 or more, so one kill keeps arrivals away for about
  a day and repeated hunting for longer. It is local danger, not a population score,
  and never changes dates, group sizes, rolls or RNG (`hunting_pressure` in
  `arrivals.json`).
- **Saves.** The `world_events` section (priority 66, after wildlife) holds the serial
  counter, each event's schedule (its next decision, its count of draws and its active
  group: attempt, accepted routes, issued count, entry timer), the last 12 results and the
  pressure. It held the shared RNG as text until 2026-11-22; there is none now.
  Saving never draws or advances anything. Members are named `<group id>:member:<n>`
  and issued ordinals never rewind, so a half-entered group carries on after a load
  without repeating a member or its announcement. Scheduling waits until SaveManager
  has restored the calendar; an event missing from a save gets its own delayed first
  opportunity, leaving existing decisions alone.
- **Presentation.** When a group stops entering, complete or cut short, the members
  who entered are posted once to the event log
  ([23](../20_player_interface/23_user_interface.md#toasts-and-the-event-log)).
  Development → Arrival status shows each species' next opportunity and latest
  result for six seconds; it never forces an arrival.

## Overview

**Planned, not built:** merchants, travelers and invaders, the trade road, the world-edge entry node and
`VisitorManager` (no such autoload is registered, and nothing keeps a `wealth_score` or a `trade_reputation`).
What is live is the arrival scheduler with its wildlife and newcomer providers, above, and the cliff passes'
walk, below. The rest of the doc from here on is the design.

The colony is not isolated. Three categories of visitor enter the map from the world edge along the surface trade road: **Merchants** who buy and sell goods, **Travelers** who seek rest and drink, and **Invaders** who attack. Each type has distinct spawn conditions, infrastructure requirements, and AI behaviour.

All visitors share the same entry point — the surface trade road — and are to be managed by a `VisitorManager` Autoload (planned).

```gdscript
# VisitorManager Autoload
var active_visitors: Array[VisitorAgent]

signal visitor_arrived(visitor: VisitorAgent)
signal visitor_departed(visitor: VisitorAgent)
signal invasion_started(wave: InvasionWave)
```

Visitors enter from a fixed **world-edge entry node** placed by the world generator at the mountain's lowest accessible surface point. They must be able to pathfind from that node to their destination or they abort and turn back.

**The walk exists since 2026-11-22.** Cliff passes
([doc 43](../40_economy_colony/43_mining_materials.md), "Cliff passes") join the shelves, so
ground at the map's edge leads on foot to every shelf but the summit. In the owner's Torvik
world the walk from the map's edge to the colony's site is 418 blocks (measured on the built
ground, 2026-11-22; the planning sheets had about 530). That was about two minutes at the
pace of the day, 3.4 blocks a second, and is about a minute and a quarter at today's hurry
of 5.5 (doc 41, "Pace"). What is still not built:
- **Visitors that walk in from the map's edge.** The newcomers (above) walk in from a ring round
  the flag; no visitor enters at the edge and no entry node is placed. When one is, it must stand
  in the walking area the colony is in: in 4 of 160 seeds a small pocket of lowland behind water
  stays apart from the rest (`WorldGenerator.pass_layout.left`).
- **Wider walkers.** A pass is three columns wide with treads one column deep. Anything that
  needs level footing wider than one column, as deer and wolves do, cannot climb one; a cart
  or a large invader would need wider and deeper treads. Only the width is a dial today
  (`floor_width` in `data/world_gen/passes.json`); a tread's depth is fixed in `PassLayout.gd`,
  where the floor rises one block a column, so deeper treads are code first. Either changes
  the ground a seed makes, so saves end.

## Planned: trade road

The trade road is not built: `WorldGenerator` has no road logic. The player now chooses where
to settle, so "a buildable area" names no place: decide with the road whether it becomes the
marked way through the cliff passes to wherever the flag stands. The planned shape is a
deterministic mask (derived from `world_seed`, Hard Rule 8) that runs from a map edge to a
buildable area and is surfaced as packed dirt, with an un-minable road threshold (the
overview's Trade pillar). The road strip excludes flora (`SurfaceFloraSpawner` must skip its columns; see `42_farming_brewing.md`, World
placement).

Open question, decide with implementation: is the road visible at worldgen as packed dirt,
or does it appear only once caravans start using it?

---

## Merchants

Trade is the third pillar of the core loop. Merchant caravans arrive periodically and conduct fully automated transactions with the colony's **Shop** room.

### The Shop Room

A **Shop** is a sealed room (enclosed walls + one or more doors) containing a `base:furniture:trade_counter` (Trade Counter). The room designation is emergent — place a Trade Counter and the room becomes a Shop; remove it or add an incompatible furniture item and it reverts to an undesignated room.

Full Trade Counter schema: `data/furniture/trade_counter.json` (planned: no such file or piece is in the game).

**Visit condition:** A caravan will only stop if the colony has an active Shop with at least one item in storage OR at least one active buy order on the Trade Counter. A shop with no stock and no buy orders is treated as closed — the caravan passes without stopping.

**Route requirement:** There must be a navigable surface path from the world-edge entry node to the Shop room entrance.

### Caravan Schedule

Caravans arrive on a seasonal cadence (21 in-game days per season since 2026-10-29, doc 11; this plan was written for 28):

| Season | Caravan Type | Frequency |
|---|---|---|
| Spring | Small Merchant (3 traders) | Always |
| Summer | Travelling Fair (luxury focus) | 70% chance |
| Autumn | Trade Expedition (bulk goods) | Always |
| Winter | Emergency Supplies (if colony starving) | Conditional |

Caravans depart after **5 in-game days** if they arrive and the shop is inactive, or immediately after the automated trade resolves.

### How Trade Works

Trade is fully automated. When a caravan reaches the Trade Counter, both sides of the transaction resolve without player intervention:

**Sell side** — the merchant checks every item in the shop room's storage against their want list. For each matching item, the merchant buys as much stock as available. The colony receives gold coins equal to units sold × price.

**Buy side** — the colony's active buy orders are checked against the merchant's catalog. For each matching item the merchant carries, the colony buys up to `max_count` units at or below `max_price_per_unit`. If the colony's coin balance is insufficient for the full order, **partial fill** applies: the colony buys as many units as coins allow. Purchased goods are placed in available shop room storage first; if storage is full, goods are dropped on the shop floor and dwarves haul them to appropriate colony stockpiles.

**Net coin transfer** — coins received from sales and coins spent on buy orders are settled in a single transaction. Gold coins are deposited into the nearest `stockpile_currency` stockpile, or dropped at the Trade Counter if none exists.

**Trade notification** — on completion a toast is posted: *"Trade complete — sold X items, bought Y items, net +Z coins."* The full transaction log is accessible from the Trade Counter inspect panel.

### What Merchants Buy

Merchants prioritise goods in this order:

| Priority | Item category | Example items |
|---|---|---|
| 1 | Dwarven alcohol | Ale, stout, mead, wine, gin, aged variants |
| 2 | Precious gems | Jade, amethyst, ruby, sapphire, emerald, diamond — finished when mined |
| 3 | Precious metals | Gold ore, silver ore |
| 4 | Crafted goods | Forged equipment and furniture |

Merchants will not buy raw stone, soil, or basic ore — only processed or high-value goods.

### Pricing

Every item has a base trade value in Trade Points (TP; 1 TP = 1 gold coin). Actual trade prices fluctuate ±20% based on caravan type and recent transaction history.

**Planned, not implemented.** No trade code exists yet, so these values live here
rather than in `items.json`. When the merchant system is built, move them into
the item data that owns them.

| Group | Base trade value (TP) |
|---|---|
| Stone, soil, misc | Rough stone 1 · Soil 1 · Water bucket 1 · Gold coin 1 · Fossil fragment 10 |
| Tools | Ranger's kit, stone hammer 3 each; the copper pick, saw, chisel and hoe (doc 306) need values when the merchant system is built |
| Ore | Tin 2 · Coal 2 · Copper 3 · Iron 4 · Silver 10 · Gold 12 |
| Gems | Jade 22 · Amethyst 25 · Ruby 40 · Sapphire 40 · Emerald 45 · Diamond 80 |
| Wood | Pine log 2 · Apple log 3 · Juniper log 3 · Oak log 5 · Oak stave 8 |
| Produce | Plump helmet 2 · Pig tail 2 · Apple 3 · Hops 3 · Blueberry 4 · Juniper berry 4 · Elderberry 5 · Grapes 5 · Wild strawberry 6 · Honey 6 · Pig tail cloth 6 |
| Seeds, cuttings | Pine cone 2 · Pig tail seed 2 · Apple seed 3 · Blueberry cutting 3 · Oak acorn 4 · Elderberry cutting 4 · Hops cutting 4 · Wild strawberry cutting 5 · Juniper seed 5 · Grape cutting 6 |
| Drinks | Ale 3 · Mead 5 · Stout 5 · Cider 5 · Wine 7 · Gin 8 · Aged stout 10 · Reserve gin 12 · Vintage wine 15 |
| Packed furniture | Log torch 2 · Ladder section 3 · Campfire 4 · Log stool 4 · Fence post 4 · Gate 4 · Bench 6 · Log door (2 wide) 8 · Crude workbench 8 · Plank dining table 8 · Board-game table 10 · Log door (3 wide) 12 · Log bed 12 · Fire stone 14 (it was priced as the Hearth, its name until 2026-11-24) · Double log door (4 wide) 16 |
| Not for sale | Settlement flag, uprooted plants, water stones: 0 / no value |

Ingots, forged goods and armour (doc 44) still need values in the trade balance pass, and so do
the pieces made since this list: the hall's hearth of 2026-11-24 among them.

### Demand Decay

If the colony sells the same item in 3 consecutive trade sessions, a demand modifier applies:

```
demand_modifier = max(0.5, 1.0 - (consecutive_sells × 0.15))
```

This encourages product diversification. The modifier resets when a different item is sold in its place.

### Buy Orders

The player configures buy orders on the Trade Counter via the UI. Each order specifies:

```
item_id            — namespaced item key, e.g. 'base:item:iron_ore'
max_count          — maximum units to buy per visit
max_price_per_unit — colony will not pay above this price in gold coins
```

Buy orders are persistent standing orders — they re-evaluate on every merchant visit.

### Merchant Catalogue (planned stub)

**Planned, not implemented.** These are the goods caravans may sell to the colony.
The list is a stub: a design session still has to settle the full set of
surface goods, which caravan types carry which categories, pricing tiers, rarity
weights and reputation-gated items. Each entry gives a sell price in gold coins
(±20% by caravan type and demand), the caravans that carry it, the units per
visit and the minimum `trade_reputation`. Bought goods take stockpile tags from
their category (food, misc/luxury, seed).

| Item | Description | Price | Caravans | Stock | Min rep. |
|---|---|---|---|---|---|
| Surface Provisions | Dried fruits, hard cheese and travel bread from the lowland farms. | 2 | Small Merchant, Trade Expedition, Emergency Supplies | 3–10 | 0 |
| Exotic Spice | Fragrant dried spices from distant lowland markets; dwarves don't cook with them, but they trade well. | 15 | Travelling Fair, Trade Expedition | 1–4 | 0 |
| Rare Seed | A seed packet of unknown lowland origin. Plant it and see what grows. | 20 | Travelling Fair | 1–3 | 25 |

Still to design: lowland tools, cloth and textiles, livestock (future pasture),
maps and manuscripts (lore/quests), metal ingots the colony cannot smelt yet,
reputation-gated luxuries (silk, dyes, glassware) and Emergency Supplies
exclusives (medicine, salted meat).

### Merchant Profession (planned)

A dwarf promoted to **Merchant** (from Worker) staffs the Trade Counter in a Shop:
`STAFF_TRADE_COUNTER`, `COLLECT_SHOP_COINS` and `RESTOCK_SHOP_STORAGE`, falling
back to hauling when idle. Instead of work speed, each experience level above 1
adds **+2% to sale prices** in the assigned shop (+8% at level 5, +10% at level 6),
stacking with the ±20% caravan demand. Level perks: level 3 slows demand decay,
level 4 makes caravans slightly more likely to visit, level 5 grows trade
reputation faster, level 6 (with the Merchant's Tongue trait) attracts a rare
caravan type.

### Trade Reputation

A hidden `trade_reputation` score (0–100) accumulates across all merchant interactions:

```
+5   per completed trade session (at least one item sold or bought)
+10  if net coins gained > 50 in a single session
−5   if a caravan visits but the shop is inactive (no stock, no buy orders)
−10  if a caravan departs without trading due to no matching inventory
−20  if a caravan is attacked (future)
```

Reputation unlocks new caravan types and better prices at thresholds 25, 50, and 75.

### Caravan Special Events

Beyond standard trade, caravans may trigger special events:

| Event | Trigger Condition | Effect |
|---|---|---|
| Hopefuls | A caravan trades and the camp's welcome holds (Newcomers, above) | 1–3 dwarves come with it, on top of the walk-ins; never past 30 dwarves. Replaces the old Migrant Wave (population under 10 and `trade_reputation` over 50), which would have stopped growth at ten |
| Diplomatic Message | Random, weighted by trade activity | Lore message, optional quest hook |
| Hostile Raid | Low colony defence rating (future) | Caravan is attacked en route |
| Supply Crisis | Colony has zero food for > 3 days | Emergency caravan with food only |
| Luxury Craving | Random in Summer | Merchant pays 2× price for a specific luxury item that visit |

### Merchant Signals

```gdscript
signal caravan_arrived(caravan: CaravanData)
signal caravan_departed(caravan: CaravanData, traded: bool)
signal trade_completed(sold: Dictionary, bought: Dictionary, net_coins: int)
signal caravan_attacked(caravan: CaravanData)   # future
```

### Merchant AI States

```
APPROACHING  → pathing to shop room entrance from world edge
TRADING      → at Trade Counter; automated transaction resolves (no player input)
DEPARTING    → pathing back to world edge after transaction or timeout
```

### Colony Wealth Score

`VisitorManager` maintains a hidden `wealth_score` (0–100) that also gates invader spawns. A colony that trades heavily and hoards gems will attract increasingly dangerous visitors — prosperity has a cost.

```
+1   per completed trade session
+2   per gem deposited into any stockpile
+3   per 10 gold coins net gain in a single trade session
−5   per successful invader raid (wealth was taken)
```

---

## Travelers

Travelers are individual wanderers passing through the mountain region. They carry little coin but provide passive income through the **Tavern** and **lodging** system.

### Infrastructure Requirements

| Feature | Required | Effect if absent |
|---|---|---|
| Tavern | `base:furniture:tavern_bar` in a sealed room | Traveler turns around and leaves |
| Traveler bed | Any bed flagged `traveler_bed = true` | Traveler drinks but does not stay overnight |

> **Note (2026-10-22):** there is no tavern bar, Tavern room or traveler AI in the game. The bar was retired with the other uncraftable furniture (doc 234), and its unused `room_anchor` field was removed in doc 258. This section documents intent only. Tavern detection would build on the existing room detection (doc 34).

### Traveler Behaviour

```
APPROACHING  → pathing to tavern room entrance from world edge
DRINKING     → seated at tavern, consuming 1 ale or mead per in-game hour
               pays base trade value × 0.6 gold coins per drink (below market rate)
LODGING      → claims an available traveler bed, sleeps 6 in-game hours
               pays flat 5 gold coins lodging fee on waking
DEPARTING    → pathing back to world edge
```

**Innkeeper profession (planned).** A dwarf promoted to **Innkeeper** (from Worker)
runs the Tavern: `SERVE_DRINK`, `SEAT_GUEST`, `COLLECT_NIGHT_STAND_COINS` and
`RESTOCK_TAVERN_STORAGE`, falling back to hauling. Each level above 1 makes
drink service 5% faster and adds **+1 coin** to the lodging fee (9 coins per
guest night at level 5). Level 4 slightly raises traveler spawn chance; level 6
(with the Warm Host trait) means guests sometimes leave a tip on the night stand.

Travelers stay for **1–3 in-game days** depending on tavern stock and bed availability. A traveler who cannot find a drink within 2 in-game hours of arriving departs immediately, applying a small reputation penalty.

### Traveler Bed Designation

Any bed placed in the world can be toggled as a traveler bed via the UI. Traveler beds are never claimed by dwarves; dwarf beds are never claimed by travelers. A bed cannot be both simultaneously.

### Spawn Cadence

```
base_chance      = 0.15 per day
+0.10  if trade_reputation > 50
+0.10  if tavern room exists and ale stock > 5
+0.05  if at least 1 traveler bed is available
−0.10  if the last caravan was attacked (word spreads)
```

---

## Invaders

Invaders are hostile groups that attack the colony. They arrive without warning and must be repelled by the colony's defences.

> **Combat system is not yet implemented.** This section documents intent and data only. No combat code should be written until a dedicated combat design doc exists.

### Goblins

The most common threat. Fast, numerous, individually weak. Arrive in skirmishing groups.

| Property | Value |
|---|---|
| Group size | 3–8 |
| Health | Low |
| Speed | Fast |
| Attack damage | Low |
| Loot on defeat | Small coin, crude weapons *(future item)* |
| Trigger | `wealth_score > 30` OR `trade_reputation > 25` |
| Frequency | Every 15–30 in-game days once triggered |

### Orcs

Mid-tier threat. Tougher and fewer. Target workshops and stockpiles directly, charging the doors in their way: invaders can't open colony doors, they break them (owner, 2026-10-31; doc 52, "Invader Behaviour").

| Property | Value |
|---|---|
| Group size | 2–5 |
| Health | High |
| Speed | Medium |
| Attack damage | Medium–High |
| Loot on defeat | Iron ore, rations *(future item)* |
| Trigger | `wealth_score > 60` OR a gem stockpile exists |
| Frequency | Every 30–50 in-game days once triggered |

### Skeleton Warriors

Undead. Do not eat, drink, or sleep. Immune to morale effects. Active only at night.

| Property | Value |
|---|---|
| Group size | 2–6 |
| Health | Medium |
| Speed | Slow |
| Attack damage | Medium |
| Special | Active only between dusk and dawn; retreat when sun rises |
| Loot on defeat | Bone fragments, rusted sword *(future items)* |
| Trigger | Year ≥ 2 AND colony has at least one crypt/tomb block *(future)* |
| Frequency | 10% chance per winter night once triggered |

> **Agent note:** The [day/night cycle](../10_core_foundation/11_overview.md#daynight-cycle-with-seasonal-day-length--implemented) is implemented. Skeleton retreat-at-dawn remains future invader AI work; its dusk/dawn hook must follow `WorldClock` and seasonal daylight timing.

### Invader AI States

```
APPROACHING  → pathing from world edge toward nearest colonist or workshop
BREAKING     → bashing a shut door in the way; invaders never open doors (doc 52)
ATTACKING    → engaging target in melee (future: combat system)
LOOTING      → stealing from nearest accessible stockpile if no dwarves nearby
RETREATING   → pathing back to world edge on heavy losses, or at dawn for skeletons
```

---

## Infrastructure Summary

| Visitor type | Required | Optional |
|---|---|---|
| Merchant | Shop room with `base:furniture:trade_counter` | High `trade_reputation`, active buy orders |
| Traveler | Tavern room with `base:furniture:tavern_bar` | Traveler beds, ale stock |
| Invader | *(none — they come regardless)* | Guard posts, walls *(future)* |

---

*Prev: [43_mining_materials.md](../40_economy_colony/43_mining_materials.md)*
