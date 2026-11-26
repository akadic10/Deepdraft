# 41 — Dwarf Agents

**2026-11-22 — A balanced diet (doc 316, step 3):** every food is one of four kinds, and a
dwarf remembers a kind for three days after eating it. One kind alone for three days wears on
it, three kinds or more lift it, in happiness and in working speed. The owner's pick
(2026-11-21): "Diet A, but plan on more cooked food later such as bread".
- **Kinds.** Fruit (the five fruits), vegetables (the seven field crops and wild garlic), fish
  (the four fresh fish and dried fish) and mushrooms (morels, penny buns and dried
  mushrooms). A food names its kind in `items.json` (`food.kind`). The kinds themselves,
  with their names and tiles, are `food.diet.kinds` in `task_config.json`.
- **Memory.** `DwarfDiet`, owned by the dwarf's `DwarfFoodBehavior`, keeps the game hours
  since each kind was eaten and forgets a kind after `memory_days` (3).
- **Steps** (`food.diet.steps`), by how many kinds are remembered:

  | Kinds in three days | Thought | Happiness | Work |
  |---|---|---|---|
  | One | "The same food every day" (`same_food`) | −5 | 5% slower |
  | Two | none | | |
  | Three | "Well fed" (`well_fed`) | +5 | 5% faster |
  | Four | "A rich table" (`rich_table`) | +8 | 5% faster |

  - The step that costs happiness waits until the dwarf has been eating for the three days,
    so one kind is no hardship in a colony's first days. Later it counts at once: fish alone
    since the fruit was forgotten is already three days of fish.
  - A step lasts while the kinds remembered stay as they are; it has no hours of its own.
- **What it does.** The step's points join happiness as a thought. Its `work` multiplies
  working speed beside hunger's: `DwarfFoodBehavior.work_multiplier()` is hunger's share
  times the diet's, wherever hunger already slowed work (timed work and foraging).
- **Dwarves choose for it,** so stocking the kinds is enough. The food search counts a food
  nearer the longer the dwarf has gone without its kind: `lean_blocks` (16) for a kind not
  had in three days or never, a third of that after a day, nothing just after eating it. A
  dwarf therefore takes its kinds in turn and walks up to 16 blocks further for one it has
  gone without; of kinds side by side it takes the nearer a little more often and never the
  same twice running. The lean joins the spoil margin below, and stored food still comes
  before loose food.
- **Grilling keeps its turn.** A fish to grill comes first (below), but not straight after a
  meal of fish: then all the food is looked at, and a fresh fish the dwarf ends up with still
  goes to the fire. With fish alone in the stores it grills fish after fish.
- **Seen.** Under Food on the character sheet's Overview: a tile for each kind, lit once
  eaten, with when on hover; and the diet's line, its step in moss or rust or else the count
  of kinds. The thought is on the Mood tab with its points and what it does to work. The
  journal has its lines, and an unhappy dwarf grumbles about the same food in a chat.
- **Saved** with the dwarf's food as `diet`: `eating_hours` and `kinds`, the hours by kind.
- **Room for cooked food.** A new kind (bread) is a word on its foods and an entry in
  `food.diet.kinds`. A dish of several kinds names them all in `food.kinds` and counts for
  each. The steps read by count and are data, so a fifth kind can raise them without code.
- `DwarfDietTest` holds the rules; `CampfireGrillTest` has grilling's turn at a real fire.

**2026-11-21 — Company (doc 315):** dwarves say hello in passing, idle dwarves walk over and
chat, and dwarves sitting near each other talk from their seats. A hello leaves +1 for 4 game
hours and a chat +3 for 8, more from a charming talker, and only the stronger counts. What
they say shows as a picture in a bubble, a mime of the hands and a mumbling voice. Charisma
and the Social and Loner traits are live through it. The rules are under "Company".

**2026-11-10 — Dining reach, as the player sees it:** the reach (`food.dining_distance`, 32) is
how far away a seat or table may be from where the food was taken, as the crow flies. The walk
there has its own bound (`food.dining_walk_distance`, 64). The reach used to be counted along
the walk, which follows the grid and goes round furniture: in the owner's colony a table 23
blocks from the food shelves was a walk of 34 to 42, so every dwarf ate where it stood. Two
more causes showed at ×3 in the same colony and went with it: a diner whose place at the table
was claimed while it looked now takes another place at that table, where it gave the table up;
and the two-second search is counted in real time, where game seconds left it a third of its
frames at ×3.

**2026-10-30 — Dining reach:** a dwarf holding food now looks for a seat or table up to
32 walking blocks from where it took the food (`food.dining_distance`; it was 16). In the
owner's lobby the food pile and a free table with four stools were 17–20 blocks apart,
so every dwarf ate standing ("Ate without a proper place"). Seats are checked nearest
first, and the first seat at a table found is used, so a busy room fits the two-second
search even at ×3 (see "Dining" under Food and dining).

**2026-10-19 — Dining while famished (doc 250):** once a dwarf holds food, dining
keeps the normal routed range (`food.dining_distance`), famished or not.
The two-second bounded search and existing route/seat claims remain. The former
six-block famished exception skipped Birna's nearby free dining stool in the player
save. Stored food, emergency foraging and need thresholds retain their existing
priorities.

**2026-10-19 — Solo and shared recreation (docs 198, 200, 203, 249):** a dwarf can
play immediately at one game stool for +4 happiness after a full game. A partner can
join; both must play a fresh full game for +8 each. The thoughts last 12 game hours
and contribute only the stronger bonus. An occupied table searches up to 48 routed
blocks for a companion under the existing bounded probe budget. The six-hour cooldown
and needs/work/privacy rules still apply. Separate optional solo memory persists
without changing old social memories.
- **The board.** The Board-game Table (Crafters → Carpenter → Recreation, Place → Recreation)
  keeps a 3 × 3 game area with two opposite stool guides just outside it, for log or
  stone stools (3 × 5 with both stools). Stools on those guides are game seats: dining and idle sitting skip them,
  and they become ordinary seats when the table goes.
- **Who plays.** Idle dwarves, and a working dwarf whose happiness is below the 50
  baseline, if they carry nothing, are neither tired nor hungry, and are not collecting a
  profession tool or leaving a ladder. Explicit movement, food and sleep come
  first: when one of them claims a player, the game ends for both.
- **Matchmaking** (`BoardGameRecreation`, owned by FurniturePlacementController; no
  autoload): one candidate and one bounded route slice per frame, at most three seconds
  per candidate. A free table recruits within 24 routed blocks, an occupied one within 48,
  counting the route around the table and room. Players leave the idle pool until the
  game ends.
- **Play.** A seated dwarf starts playing alone. When a partner sits down, a fresh
  20-second shared game starts; solo and travel time never count toward it. While a
  recruited partner is on the way the solo game lasts up to 30 seconds (`wait_seconds`);
  if the partner never arrives, the seated dwarf earns the solo reward and the traveller
  nothing. A game nobody has started within 30 seconds is called off.
- **After.** A completed game sets the six-game-hour cooldown; the happiness memory never
  blocks another game (doc 203: it once kept recent players out for 12 hours). An
  interrupted or unfinished game earns nothing and retries after half a game hour; work
  returns through the normal cheap release.
- **Look.** The board and counters belong to the table. Players take turns reaching
  toward its `game_surface_height` with a detached hand (a solo player takes both turns);
  logical feet stay on the floor beside the stool while the visual parts sit.
- **Saves.** `recreation_memory_hours` (shared play), `solo_recreation_memory_hours`
  (written only while positive) and `recreation_retry_hours` (the cooldown or retry) save
  with the mood. Games, routes and seat claims are transient and start afresh after a
  load. Tuning is `recreation` and `mood.recreation` in `task_config.json`.

**2026-10-17 — Moving between slices (doc 217):** Dwarves refresh slice visibility on
global transform changes, before rendering. Ordinary stairs/ladder travel now
shows a worker entering the selected level and conceals one leaving it, without
another slice-button click. Paused restoration also refreshes. This corrects
invisible downstairs torch work in the player's save; navigation and wall reach
are unchanged. The rule is in doc 21, "Known limitations".

**2026-10-17 — Visible needs (doc 214):** overhead food, exhaustion and unhappy-face
badges show serious or unresolved needs. `DwarfConcern` supplies one read-only
reason/action to the projected 2D display, the compact panel and the character sheet;
it never plans routes, claims food or saves anything. Normal food/rest/mood simulation
and save fields are unchanged; an Unhappy or Miserable dwarf's face names the strongest
active negative thought. The conditions and their order are in doc 23 ("Dwarf concern
badges").

**2026-10-17 — Construction:** Workers deliver normal-capacity bundles to a
temporary project crate before building. `DwarfConstructionPose` uses the existing
stone-hammer model and a target-face contact point.
The striking end aligns squarely with the surface: low blocks are hit from above,
raised blocks on their near face. Since 2026-11-03 (the animation pass, doc 298) the hammer
is one-handed, on the dwarf's right: the strike point sits 0.3 block to the right along the
face (`STRIKE_RIGHT`), the hammer is raised beside the head, pauses, strikes, rests on the
block and bounces off, and the free hand steadies the block beside the strike. Contact stays
at 0.72 of the 1 s cycle. The builder stands back from the face by `stand_reach()`, feet
staggered and planted at every block height (`ConstructionContinuityTest`); on a high block
the head looks up about the neck. Until then it was held in two floating hands, close to the
target. Hammer knocks follow actual contact crossings through
the existing Effects audio, including pause, speed, distance and slice rules;
project completion and interruption restore the ordinary pose and stow the hammer.
Finishing an individual block keeps the same assignment and stance when more
supported blocks are reachable from the current cell. The builder finishes the
current column before turning to other reachable work; only exhausted or blocked
access returns to planning. The stance is anchored once on arrival from the near
face's horizontal clearance, never from each target's height, so both feet stay put
while the hands reach up the column; ending the assignment per block made builders
step between stones (`ConstructionWork.continue_staged_build`). Supervision tracks each block as a separate work unit.
`DwarfWorkExecution` applies the existing labor-speed factor (and, since 2026-10-31, the
builder's Wits, Stats below) to three seconds per
voxel. Carry capacity and item carry costs are unchanged (doc 205).

**2026-10-14 — Colony size:** The intended maximum is **30 dwarves**.
Use 5/20/30 as the routine performance cases and test mature-colony work and
needs at 30. Larger development populations are stress tests. Since 2026-11-22 the
newcomers' provider enforces it: no visit comes at 30 dwarves (doc 51, "Newcomers");
the DEV spawn is not held to it. See
[11 — Overview](../10_core_foundation/11_overview.md); the scaling benchmark for
these cases is in [13 — Measuring performance](../10_core_foundation/13_architecture.md#measuring-performance).

**Proportions:** `DwarfAssets` owns `data/dwarves/proportions.json`. Body and
head widths are 1 because the Hearthblock parts carry their own shape; the file sets
the relaxed hand and foot stance. Standing height and the logical 1×1×3 body stay
fixed. Assembly, work/rest resets and static portraits use those values. Tool/carry
grips and appearance IDs remain current; existing saves receive the new shape.

**2026-10-12 — Food and dining (doc 131):** game-hour Food, physical fruit
portions from reachable storage before allowed loose food, bounded retries,
safe work interruption and current saves (doc 31). Famished dwarves can pick a nearby
ripe bush only after harvested food fails (doc 42). Diners prefer seat/table, seat alone,
table alone, then neither; penalties are 0/−3/−3/−8 for up to eight game hours.
Hungry/famished dwarves lose 5/15 happiness and work 10%/25% slower. No damage or
death. Serving art, last-meal details and the Events food warning are live; the
character sheet (doc 23) replaced the planned stage 3 screen.
Fresh fruit is the first edible content; future meals/meats use the same metadata
(the item's `food` block in `items.json`: `edible`, `nutrition`, `kind`, `keeps_days`,
`serving`). A storage or cooking tag alone never makes an item edible, and one unit is one
portion, so a meal never empties a crate. Tuning is `food` in `task_config.json`.

**2026-10-29 — Eating older food first (doc 282 phase 2):** food spoils (doc 42
"Spoilage"), so the food search ranks each stack by its distance less
`food.spoilage.route_margin_blocks` (12) times its spoil. A rotting stack counts 12
blocks nearer than a fresh one, so dwarves eat it first unless it is much farther; with
equal spoil the nearest wins, as before. Stored food still comes before loose food.
Rotten food a dwarf has claimed or holds is eaten as usual; there is no sickness yet.
Since 2026-11-22 the diet's lean is taken off the distance as well ("A balanced diet", above).
- **Search and claims** (`DwarfFoodBehavior`): storage first, then allowed loose food, at
  each source's real withdrawal stands, moving on when a closer source is unreachable. A
  dwarf on a job searches while it keeps working, and leaves the job, dropping any cargo, only
  once the search has found food with a route to it, or ripe berries or woodland food that is
  up (doc 42) if it is famished. A
  failed search gives its reason and retries after `retry_hours` while the dwarf works.
- **How far a meal search looks** (2026-11-25, doc 325). The search works
  `food.search_budget_usec` (250) of each frame and runs until it has an answer. Its bound is
  ground, not time: `food.search_cells` (30,000) of cells opened over its routes, counted
  again where the changing ground made a route search begin again. That is more than a
  job's own search may open (24,000, doc 31), so a dwarf can find a meal from wherever a job
  took it. Stored food that uses the bound up gives way to loose food, a fish to grill to any
  food, and after those the search has failed like any other (`_look_elsewhere`): it sets
  `shortage`, which the hungry-dwarves warning in Events and the sheet's concern count.
  Since 2026-11-26 a route to a meal rides a known way where one passes near both ends (doc
  32, "Known ways"), so far from the hall the search mostly ends in a moment.
  - *Why not a clock.* Until then the search was stopped after `search_seconds` (12) of game
    time and began again from nothing a quarter of an hour later. Game seconds halve the
    frames at double speed. From the foot of a cliff 189 steps from the hall the way to the
    larder takes about 10,000 cells; the search was stopped at 7,100 to 8,300 at normal
    speed and at 4,200 to 4,600 at double, every time, and a stopped search never set
    `shortage`. Six of seven dwarves starved there beside a full larder, and Events said
    nothing (the season run of 2026-11-25).
  - *What it costs.* A far search stands the dwarf "Looking for food" for some seconds: about
    1,000 frames for those 10,000 cells. A dwarf at the hall still finds its meal in a frame
    or two.
  - *A failed search far from home* sends the dwarf home at once ("Going home", below), and
    hunger waits while it looks for that way and walks it (`DwarfAgent.heading_home`): the
    food is that way, and the search from there is short.
  - `forage_search_seconds` (12) still bounds the famished dwarf's look for ripe berries
    within `forage_distance`. `DwarfLongWayTest` covers a meal a long way round at double
    speed, the bound and the walk home.
  Several dwarves can claim different portions of one crate. Hunger, the last meal and
  its arrangement save; a portion in hand uses the carried-item save, and claims are
  rebuilt, never saved.
- **The colony's cat** (doc 321, step 2) takes a stored fish by this same search and claim, not a copy:
  `StockpileManager.advance_material_quote` (with a `max_distance`, its radius), `reserve_portion` and
  `take_portion`. Its claim id is one no dwarf has (`CatFromStore.CLAIM`, -321): storage only keys the portion
  by it, `puller_ids` and `claimed_workers` never list it (they name haulers) and `TaskManager.get_agent`
  resolves it to none. It may always take one, however little food the colony holds (the owner's choice,
  2026-11-26); the claim is given back when its trip ends however it ends (doc 45, "What it eats").
- **Priority.** A meal in progress finishes before sleep. A famished search comes before
  sleep, while ordinary hunger waits until the dwarf wakes. A failed search never keeps a
  tired dwarf awake, and hunger never wakes a sleeper.
- **Grilling** (2026-10-31, doc 290): while a campfire marked `grilling` burns within
  `food.dining_distance` of a hungry dwarf, the meal looks for a fresh fish (`food.grill`)
  first, then any food; straight after a meal of fish it looks at all the food at once ("A
  balanced diet", above). With a fish, `DwarfDining` looks only at that fire: a stool that faces
  it, else a place at its side, claimed as a table's place is. There the dwarf grills the fish
  on a stick (`food.grilling.grill_seconds`, `DwarfGrillPose`) and eats it off the stick; the
  meal fills as the raw fish would and adds Rest and a memory (below). No fish, no room at the
  fire or a fire beyond reach make an ordinary meal; a release drops the raw fish.
  It is a meal, not a craft: no order, no profession and no stored grilled fish. No one lights
  a fire to cook, so by day or at a cold fire the meal is ordinary, and dawn doesn't stop a
  grill already under way. Only the campfire grills so far (`00_todo.md`, Food).
- **Dining** (`DwarfDining`): the diner considers seats and tables within
  `food.dining_distance` (32) blocks of where it took the food, as the crow flies, and takes
  one only if the walk to it is no longer than `food.dining_walk_distance` (64). It checks
  seats one per frame, nearest first, and routes the first seat at a table it finds; a seat
  alone, then a table alone, only after every piece is checked. If another diner claims its
  place while it looks, it tries the table's other places. After
  `food.dining_search_seconds` (2 seconds of real time, whatever the game's speed) it eats
  where it stands. Backed seats
  must face the tabletop; round stools (`face_nearby_fire`) may turn to it. A seat used without a table faces as idle sitting
  does (see Idle activity), so a stool by a campfire turns to the fire, lit or cold;
  until 2026-10-29 diners kept the stool's placed facing, often away from the fire. Headroom,
  access, privacy and removal are checked;
  a two-block bench is one broad seat, and board-game stools are never dining seats.
  Seats share leisure's exclusive claim; table access spots are claimed separately.
  Losing the table keeps a usable seat; losing the seat falls back without losing the
  meal. A seated meal ends in idle rest on the same seat, keeping its facing and any
  fire it faces (see Idle activity).
- **Effects.** One dining outcome per meal: the next meal replaces it, and a proper meal
  clears it. Hunger effects end the moment the dwarf eats. The slowdown applies to
  productive work and pickup/deposit, not to walking, pathfinding or eating.
- **DEV.** Development → Dwarf tools → DEV: make a dwarf hungry sets one awake dwarf to the
  search threshold; it gives no food.

**2026-10-11 — Privacy and thermal sleep comfort (doc 122):** Idle visitors leave
bedrooms; owners may relax in their own, and unassigned bedrooms are for sleep. Work
access remains open. Cold/chilly/hot sleep creates a −20/−5/−15 happiness thought after
one actual game hour asleep; strongest thermal penalty only, lasting 24 hours (doc 34).
- **The rule** (`DwarfPrivacy`, from RoomManager's room kinds): a personal bedroom admits
  only its owner, an unassigned bedroom only sleepers, and barracks and every other room
  are shared. A room that is unsealed, or has lost its bed or light, follows ordinary
  rules.
- **What it covers.** Wandering, chair choice, dining and game seats, ground sleep and bed
  routes, including their string-pulled shortcuts; a bed search may take a public detour. A
  walk to a meal's seat or a game keeps out when it replans or takes a shortcut too
  (`DwarfMovement.leisure`, set by `start_route(path, true)`; 2026-11-09, `BedroomPrivacyTest`).
  Ordinary work routes and doors stay unrestricted (doc 32).
- **Leaving.** A dwarf idling or about to sleep in a room it may not use walks out first;
  it is never teleported or put to sleep there. Rest and work can interrupt the walk, and
  a bed reassignment displaces idle visitors the same way.

> **IMPLEMENTATION STATUS (First Dwarf Milestone, doc 16 — banked 2026-06-10 → 2026-07-02).**
> Shipped: `DwarfAgent` (`scripts/entities/DwarfAgent.gd`) with the four-part mesh hierarchy,
> runtime tint split (head/hands tinted, body/feet baked — doc 17 §1), procedural
> **distance-driven walk gait** (plant/lift foot phases, counter-swinging hands, body lean;
> its two gaits are in "Pace", below), zone-lease mining execution
> with the vertical reach envelope, and **sleep-lite** — the single `sleep` stat below, draining
> per the table, with reachable bed use, sheltered ground sleeping and the release protocol
> (`31_task_system.md` §Release Protocol). Procedural generation (names/appearance/traits,
> seed-deterministic per `world_seed + birth_index`) runs through `DwarfFactory` +
> `DwarfAssets`; dwarves spawn at the player-placed Settlement Flag: three Workers, the number in
> `data/colony/founding.json` (doc 320; the DEV spawn's squad is `DwarfDirector.squad_size`, five). NOT yet implemented:
> thirst, alcohol, tantrums and death, the broader thought system, the full profession roster and the
> full needs-interrupt priority ladder — the tables below remain their design source.
> (Health has been live as whole hit points since 2026-10-31, though nothing hurts a dwarf yet:
> "Health", below.)
>
> **Components (doc 258 step 8, 2026-10-22).** `DwarfAgent` keeps identity, needs,
> task dispatch (`receive_task`), interruption (`abort_task`, `force_interrupt`) and
> the read-only views. Preloaded components (no `class_name`) hold the rest:
> `DwarfBodyRig` builds and tints the parts, owns the work/carry rigs, the idle bob
> and the carried cargo (`carried_entries`); `DwarfMovement` follows paths, climbs
> ladders, drives the walk gait and keeps physical floor support (`snap_to_floor`,
> `lift_from_raised_floor`); `DwarfWorkExecution` (extending `DwarfCarryWork`) runs
> the job executors. `walk_to`/`walk_nearby` stay on the agent: they cancel
> leisure, meals and promotions, then hand the path to `DwarfMovement`.

## Overview

Walking dwarves have recorded footsteps (doc 280). Each landing in the
distance-driven gait can play one short step, including the last segment into a
waypoint. Stone, grass, dirt and built logs select their own banks from the actual
support block; dirt uses recorded gravel foley. Carry speed changes the cadence
through distance travelled, while game speed never changes recording pitch.
Climbing and stationary posing remain silent. The existing Effects volume
controls footsteps, with a quiet nearby range and a shared three-voice limit.
See [audio architecture](../10_core_foundation/13_architecture.md#workfeedback-doc-48--choppingmining-sound-and-dust-2026-10-04)
for mixing, visibility and source provenance.

2026-10-09 Professions and Miner (doc 96)
implements Worker/Miner changes through the shared inspector's Profession action,
planned career previews and saved per-dwarf work permissions. Miner progression came
first: completed blocks grant experience at cumulative 10/100/500/2500 thresholds,
with up to 20% less digging time. Since then six trades earn experience (the Miner, the
Ranger, the Carpenter, the Stonemason, the Blacksmith and the Farmer), and four of them have
a level bonus on their work's time (the Miner, the Carpenter, the Stonemason and the
Blacksmith); see "Experience by career" under Profession System. Workers keep normal mining
and basic crafting and earn none. Level 6 and the planned careers' bonuses below remain
future design.

2026-10-09 follow-ups: Carpenter promotion now requires collecting and equipping
a crude carpentry kit (since 2026-11-13 a copper saw a Blacksmith makes; see "The profession
path" under Profession System). The shared Equipment tab shows the real kit, materials,
benefit and planned upgrades; completed specialist promotions play a chime.
Upgraded-tool bonuses remain planned; the Carpenter's own bench came with doc 293. The rules
are under Profession System below (docs 101, 102 and 293).

2026-10-07 Worker crafting: current Workers can make the first crude workbench
beside collected timber, then craft torches at the installed stump from any open
side. They reuse physical pickup/carry/set-down, the two-handed axe pose and
contact-synchronized wood sounds. Partial recipe work belongs to the order;
interruptions return the unconsumed log. Inspection reports the actual crafting
destination. Miner progression followed in milestone 96 and Carpenter tool
promotion in milestone 101; the Carpenter's own bench followed in doc 293.

2026-10-23 compact dwarf panel ([23](../20_player_interface/23_user_interface.md#object-selection-implemented-2026-10-04)):
clicking a dwarf in the world opens the compact panel beside the dock. It shows the
portrait, the name, a mood badge (happiness beside its mood step's face, with the mood
and thoughts on hover), the profession on its tile, and the activity, with a concern icon
when one needs the player.
Its buttons are Follow (lit while following), Locate and Character sheet. Character
sheet opens the character sheet (Overview, Mood, Traits, Equipment, Profession; see
`23_user_interface.md`); closing it keeps the dwarf selected. Colony → Dwarves shows the dwarf on
its Details card instead, with the character sheet a click away, and each row shows the
dwarf's mood. The same window lists the colony's pets on its Pets tab (doc 23, "Colony
Dwarves").

2026-10-05 inspection and roster: visible dwarves have a portrait, live work/rest
and cargo readouts in the shared inspector. **Colony → Dwarves** adds a stable
overview with name search, work/rest filters and Locate; selecting a row opens
that same inspector. Static portraits use existing visual parts and never create
simulation agents. Developer controls moved to Development.

2026-10-04 work tools: tree felling and mining have distinct two-handed procedural
swings and visible implicit axe/pick models. Both use shared grip and mirrored-part
reset handling; mining aims across its full existing vertical reach and underfoot.
Work poses stow on task transitions. Mining honors WorldClock pause/speed while
preserving authored hardness work totals. Axe/pick contact crossings
trigger procedural positional sounds through `WorkFeedback`; mining also emits
small contact chips. Successful tree/block removal triggers completion dust from
the owning world system. Sounds follow camera focus/zoom; particles follow
simulation pause/speed. Dwarves implicitly carry both tools with no equipment
inventory or durability requirement.

Each dwarf is an autonomous agent (`DwarfAgent`, extends `CharacterBody3D`) driven by the Task System. Dwarves have physiological stats that degrade over time and must be replenished through colony resources.

## Movement and sleep

### Pace

A dwarf has two gaits (owner, 2026-11-24: friends found the dwarves slow beside other colony
sims, and "the current walking speed could be reserved for leisure stuff"). Both are data:
`movement` in `data/tasks/task_config.json`, read by `DwarfMovement`.

| Gait | Blocks a second | Blocks to a step | Steps a second | Used for |
|---|---|---|---|---|
| `hurry`, the standard pace | 5.5 | 1.5 | 3.67 | Every walk that is not leisure: a job and its hauling, a meal, a bed, a tool to fetch, a walk order, a newcomer's road, the walk home ("Going home") |
| `walk` | 3.4 | 1.05 | 3.24 | A dwarf passing the time: a stroll, a visit to talk, a seat, the cat, a game, stepping out of a room that is not its own |

- **Which gait.** The dwarf answers for the walk in hand (`DwarfAgent.strolling`): a game, or a
  walk the idle behaviour owns with no job, meal, bed or tool in hand, the walk home excepted
  (`DwarfIdleBehavior.routed_walk`). Every other walk hurries,
  so a walk nobody has classed is at the standard pace. Leisure broken off by a job hurries from
  its next step.
- **A load and a ladder multiply the pace in hand** (`DwarfMovement.travel_speed`): a heavy load
  by `hauling.carry_speed_mult_heavy` (0.7, so 3.85 blocks a second at a hurry), a ladder by its
  `climb_speed_multiplier` (0.45, so 2.5 blocks a second up the rough ladder). The ladder's
  share is what a route's cost assumes (doc 32), which is why it follows the pace and is not a
  speed of its own.
- **The stride follows the ground covered.** At the walk's speed or slower the drawn gait is the
  walk's, at the hurry's speed the hurry's, and between them a blend of every measure. A heavy
  load that slows a hurrying dwarf therefore shortens its steps (1.15 blocks) instead of
  stretching slow ones.
- **What the hurry changes** besides its speed: a longer stride, so the feet take only a few more
  steps a second and the footsteps do not crowd; a foot on the ground for 0.42 of the stride, so
  both feet are in the air for a moment between steps; a body that leans further forward (7
  degrees against 2.5) and rises in the air instead of over the planted foot; hands held higher
  and swung further. The walk is as it was.
- **No foot slides.** The gait is driven by distance: a planted foot moves back under the body by
  exactly the ground covered while it is down, whatever the stance (`DwarfPaceTest`). Pause and
  clock speed act on the distance, never on the stride.
- **Deer flee at about 5.9 blocks a second** (doc 45). A hurry above that would let a dwarf run
  one down, which matters once the Ranger hunts.

Eased foot lifts, the planted stance, the hands' counter-swing and the gentle torso and head
counter-motion are shared by both gaits. The floating-part silhouette and the logical 1×1×3
navigation clearance do not depend on the gait.

The body climbs behind the rails, because the head is wider than the ladder, and the hands reach over
the head onto the rails, never above the ladder's top.

On a ladder a dwarf faces the wall and alternates hands and feet at the ladder's
`climb_speed_multiplier` (0.45 for the rough ladder), with the heavy-carry slowdown on
top; carried goods ride against its back so both hands hold the rungs
(`DwarfCarryPose.climb`). A dwarf interrupted on the rungs, falling asleep there or
loaded from a save there climbs down to a floor before it takes work or rests; the
inspector reads **Climbing down to safe ground** (roadmap 86).

`DwarfBedRest` first tries the dwarf's assigned bed, then free, unassigned beds
within 48 blocks, preferring a classified sleeping room. It claims one sleeper per bed and follows normal navigation
to a mattress-side access cell. Visual parts recline on the mattress while the
actor remains on that supported floor. Claims release on wake, removal, an
Uninstall or Move order, unusable support or actor teardown, and reconstruct from
the saved access floor on load without resetting the remaining sleep. Access cells
lie beside the mattress, never at its ends; each must be walkable floor off
ladders, with no other sleeper on it. The 48 blocks are `rest.bed_search_radius`
in `task_config.json`; the search tries one bed approach per tick to bound
pathfinding. Any installed piece with a `sleep_surface` is a bed; the log bed is the only one
today, as the Dwarven bed was retired (doc 234).

Before lying down, a tired dwarf whose first-choice bed stands in a sealed room with a cold,
needed fire lights it first, by day too (owner, 2026-10-30). It takes the fire's light job
and fetches the log itself, at most once per bedtime; the rules are in doc 34, "Bedtime
fires".

Without a usable bed, `DwarfRestBehavior` searches within eight blocks for reachable, level ground
beside a wall or unmarked tree. It checks the full resting footprint, excludes
stockpiles, furniture plans and ladder approaches, and keeps sleepers'
claims separate. Searches use short proven flat routes and a fixed candidate
budget per tick. Dwarves prefer either reclining or lazy sitting, try the other
pose when needed, then fall back to clear ground (compact sitting if boxed in).
Task cleanup and cargo release happen before searching; the six-hour sleep
clock begins after settling. Walking to shelter does not restore sleep; sleeping fills
the meter as it goes (see Biological Limits).

Sleep uses eased settle/wake transitions, closed voxel eyelids, breathing and
slow head motion. The old emoji is removed. Three recorded snores use Work audio,
camera distance/zoom, slice/visibility, pause and wake guards, at most two at once
(`max_voices` in the snore profile of `data/audio/work_feedback.json`).
`tools/generate_snore_audio.py` prepares separate breaths from two CC0 recordings
of sleeping people by mffm and mlsulli. Full source masters, credits and edit
profiles are in `tools/audio_sources/snoring/`; the masters were decoded from
public HQ MP3 previews. The mono 24 kHz cues last 2.15, 2.32 and 2.84 seconds,
retain natural speed and pitch, match the former average levels and have lower
peaks. Filtering, edge fades and small silence margins prepare them for the
existing seven-second base interval and per-dwarf stagger.
The ground search and poses use
`rest` in `task_config.json` (doc 119).
Spatial choices and claims are transient: saved sleepers rebuild a suitable
pose while retaining position and remaining rest. Lost floor support still
settles the real actor first, then reselects a spot without resetting the need.

**Bed ownership (doc 121).** Assign owner on a bed's compact panel (doc 23) gives it to
one colonist. Each colonist owns at most one bed, so choosing one who owns another moves
the assignment; unassigned beds are open to anyone, and no one else sleeps in an
assigned bed. Ownership is separate from the sleeper's claim: it survives waking, saves
on the bed, follows a Move and ends when the bed is uninstalled. Reassigning a bed
during sleep sends the affected sleepers to choose again without resetting their rest
(`BedAssignment`). A save naming a missing or duplicate owner is rejected. A completed
rest with at least three game hours asleep in one's personal bedroom gives +10
happiness for 24 game hours, refreshing without stacking; walking, settling, unassigned
beds and barracks earn nothing. Happiness starts at 50%. Qualifying sleep progress and
the thought's duration save and honor pause/speed (`mood.personal_bedroom` in
`task_config.json`).
Bed use came with doc 120; bedroom classification is in doc 34, and the
nearby-cover silhouette in doc 24.

## Idle activity — implemented 2026-10-09

After a short staggered pause, available dwarves look for company (since 2026-11-21;
"Company", below), stroll on nearby clear ground,
look around, or use an unoccupied installed seat (a log or stone stool, or a bench; the
wooden chair was retired, doc 234). Their local anchor
stays at the last job/spawn position so successive walks do not become an
expedition. Leisure remains in the task scheduler's idle pool and yields to
work immediately. It does not restore sleep or create a mood/food requirement.
A dwarf with no flat stroll may take an adjacent one-block step up onto clear ground
(2026-10-12), so it can leave a shallow excavation. The inspector calls this
**Stepping up**.

Strolls stay on the anchor's level within `home_radius` and follow straight flat routes
with full dwarf clearance, rechecked while walking. But for the walk home ("Going home",
below), leisure never climbs a ladder or roams to find a spot: a dwarf that finds no clear stop in `candidate_attempts` tries
steps up or waits. A stop avoids storage tiles, door cells, furniture plans, cells
beside installed furniture, ladders and their approach cells, and other dwarves and
their chosen stops (`spacing`; the dwarf it is walking over to talk to excepted). Each dwarf's timing comes from its own RNG, seeded from
the world seed and its id, so leisure takes nothing from generation or simulation RNG.
Leisure state, routes, timers and seat claims are never saved; a loaded dwarf starts
available where it stood.

`DwarfIdleBehavior` owns transient activity and uses TaskManager's `idle` tuning.
Chair claims are exclusive and transient; entry uses authored access cells and
the seated pose uses existing body parts, preserving 1×1×3 walking clearance.
Inspection labels the actual activity while the roster retains idle availability.
Completed seated meals also continue into this rest without standing and sitting
again. Dining transfers its exclusive seat claim; its table claim is released.
The empty hands relax smoothly, and work or needs can interrupt normally. The
hand-over (`DwarfDining.continue_seated()`) runs before the meal's cleanup: finishing
through the cancel path once freed the chair and stood the dwarf up for a frame (doc 203).
Read-only job planning preserves stationary idle timers and chair poses; actual
assignment still interrupts them. This prevents repeated unsuccessful checks
from restarting the wait before wandering indefinitely (doc 216). How long a
planning hold lasts, what renews it and why the chair is checked first are in
[31 — Task System](../30_simulation_systems/31_task_system.md#overview).

Seats are installed pieces whose `seating_chair` has a `rest_pose` (the log and stone
stools and the bench; never a board-game seat), checked one per frame within `seat_radius`.
`InstalledFurnitureComponent.idle_seat_owner` is the exclusive claim from the approach
until standing up, and `idle_seat_yaw_steps` the facing the sitter takes;
FurnitureSeating's clearance checks use that facing, so later furniture respects the
real head room. Both clear on every release and are never saved. The logical dwarf
stays on its proven access cell and `rest_pose` moves only its visual parts onto the
seat, so an interruption or a save never leaves a dwarf inside furniture. A seat with
`seating_chair.face_nearby_fire` (the stool) faces a table on its level that its front
meets (square on, within 1.6 blocks of the top), else the nearest `seating_focus: "fire"`
piece on its level within `seat_focus_radius` that terrain does not hide, each only when
that seated pose fits: the body keeps a quarter turn, and the head turns toward an
off-axis fire. A cold campfire by day draws its stools as a lit one does (owner,
2026-10-29; doc 279 had a cold fire draw no one).
Otherwise the placed facing is used, if it fits. `FurnitureSeating.facing()` makes this
choice for idle sitting and for a meal without a table, so a dwarf who rests on after a
meal keeps the meal's facing. Work, walk commands,
sleep, abort, restore and teardown end the rest; so do the seat's removal, lost support
or access, and seated clearance newly blocked (rechecked with FurnitureSeating's
placement rules after navigation changes). Removing the fire only stops the head turn.
The activity reads Looking around, Strolling nearby, Stepping up, Leaving bedroom, Going
to sit, Sitting or Getting up (doc 99), Looking for the way home or Heading home ("Going
home", below), and in company Going to chat with …, Waiting for …,
Saying hello to … or Chatting with …, Going to pet … or Petting … (the cat).

### Going home (2026-11-25, doc 325)

A dwarf with nothing to do beyond the settlement walks back to the flag. Before, nothing
called it home: its anchor stayed where its last job ended, a bed farther than
`rest.bed_search_radius` (48) was out of reach, and in the season run of 2026-11-25 more than
half of all sleep was on the ground at the foot of a cliff, with a bedroom each at the hall.

- **The settlement is what the colony has made of it** (owner, 2026-11-25: "48 blocks feels
  very small especially as the colony grows, RimWorld has a 'home' area that is inclusive of
  things the pawns built"). Ground is home when something built or laid out lies near it: the
  flag, any installed piece of furniture, any storage zone, any field
  (`DwarfIdleBehavior._built_near`). So the settlement grows with every bed, torch, bench,
  store and field, and a second hall a long way from the flag is home too.
  - **Near is by the walk,** not by the line or the level: something built can be walked to in
    `idle.settlement_walk` (64) blocks or less, as a meal's seat is near by its walk
    (`food.dining_walk_distance`). The owner, on a first rule of 48 blocks in a line and 4 of
    level: "Players who want to build some kind of tower let's say cannot do that. I think we
    need to measure distance a better way". A tower's top is home by its stair, and the foot of
    a cliff is not, by the way round.
  - **At the starter settlement:** the plateau by the field is an 11-block walk from it and is
    home. The cliff foot, 33 blocks from the field in a line, has no way to anything built in a
    walk's search and is not. Nor is the ground outside the bedrooms' rock wall, 40 blocks
    from a torch in a line and a 140-block walk from the nearest piece.
  - **The look** (`_look_near`) is one walk search (`NavGrid.advance_reachability`, a walk's
    own 6,000 cells) from the dwarf to the cells beside the 24 nearest things built within 64
    blocks in a line; a store or a field is one thing, as near as its nearest tile. It is
    sliced like the look for the way home, and the dwarf stands about meanwhile as before. A
    way found and short enough: home, and it asks again after `home_retry_seconds`. No way
    in that search, or a longer one: it looks for the way to the flag. At home the look opens a
    few cells; beyond the settlement it may open all 6,000 first, some seconds of standing.
  - **Not counted:** built walls and floors on their own, dug rock, and ground only marked
    for digging or fishing. An empty tower is home once something stands in it or near it: a
    door, a torch, a bed.
- **When.** Standing about ("waiting"), `home_delay_seconds` (20) after its leisure began, so
  that work nearby may still come, then every `home_check_seconds` (10). A meal search that
  found nothing from where the dwarf stands asks at once (`ask_home`).
- **The way** is searched to a cell beside the flag (`DwarfDirector.camp_goal`, where a
  newcomer's walk ends) a little each frame, `home_budget_usec` (250) and `home_nodes` (64),
  under the ceiling a job's search has (`WorkRouteProbe`). The dwarf stands and looks about
  meanwhile: Looking for the way home. No way found, or twice that ceiling opened by
  searches the changing ground began again: it stays, and asks again after
  `home_retry_seconds` (240).
- **The walk** is the one leisure walk along a searched route (`routed_walk`). It hurries
  (doc 41, "Pace"), a blocked step is walked round (doc 32, "A walk keeps its way"), and a
  walk that loses its way leaves the dwarf where it stopped, to ask again later. Arrived, the
  dwarf's anchor is where it stands and it idles there as anywhere.
- **Still leisure.** The dwarf stays in the idle pool throughout and work takes it at once.
  Nothing is saved: a loaded dwarf beyond the settlement asks again after the delay.
- **A dwarf held for planning does not set off.** While the scheduler looks for a way to work
  for a free dwarf it holds the dwarf still (doc 31), leisure does not move, and a hold stops a
  walk home under way. In the starter settlement's spring of 2026-11-25 far hauls and six
  bushes marked across the river were never done being planned: no hourly look found a dwarf
  looking for the way home or walking it, and dwarves stood beyond the settlement on a day-11
  save were held at 130 to 150 of 151 looks. Since 2026-11-26 (doc 326; doc 31, "Far
  hauls") a job already given up for want of a way holds nobody when it is looked at again,
  and a search past a walk's allowance does not keep its dwarf standing. On the same save
  the holds fell to 23 to 36 of 151 looks, and the dwarves there were given the far hauls
  within half a minute, so that work brought them home.
- **The way home rides a known way** where one passes near the dwarf and near the flag (doc
  32, "Known ways"): the hauls' own way to the low ground serves, and Looking for the way
  home then takes a moment, not the search of 10,000 cells it took from the cliff foot.
- **No flag, no walk.** Before the founding there is nowhere to go.

### The long way to bed (2026-11-25, doc 325)

A sleepy dwarf whose bed is a long way round walks there before it lies down. A dwarf's own
bed has always been tried from anywhere (`DwarfBedRest.ranked_beds`), but by a walk search
begun afresh, 6,000 cells at most (`seek`): from far off it found no way and the dwarf lay
down where it stood. In the second season run of 2026-11-25, with trees being felled 200
steps from the hall, most sleep was on the ground though every dwarf had a bedroom.

- **When.** Once `seek` has found no bed, and before the look for a spot on the ground
  (`DwarfRestBehavior`, still in its state `finding_bed`: Finding a bed).
- **Which bed.** The first the dwarf may use, its own if it has one, with a free cell
  beside it (`begin_far`).
- **The search** runs a little each frame, `rest.bed_way_budget_usec` (250) and
  `rest.bed_way_nodes` (64), under the ceiling a job's search has, and ends as failed when
  it has opened twice that ceiling over searches the changing ground began again
  (`seek_far`). The dwarf stands meanwhile. Found, the bed is claimed and the way walked as
  any walk to bed is (`travelling_bed`); a blocked step is walked round (doc 32). Where a
  known way passes near the dwarf and near the bed the search rides it and ends in a moment
  (doc 32, "Known ways"; since 2026-11-26).
- **No way:** the ground, as before.
- **Not covered:** a dwarf with no bed of its own far from every free bed still sleeps where
  it stands; walking it to the flag first would put it no nearer a bed.
`DwarfLongWayTest` has a sleepy dwarf a long way round from its bed.

## Company — implemented 2026-11-21

From the owner (2026-11-21): "I want to implement Dwarves socializing with each other", with a
hello in passing, idle dwarves who talk about what they did, table talk, "some cartoony bla bla
noise" and gestures (doc 315). Dwarves meet in three ways, and each leaves a small good
thought; the colony's cat is a second kind of company, below (doc 321, step 3). It is all
leisure: nothing is claimed, the dwarves stay in the idle pool, and only the thought saves.

- **A hello.** Two awake dwarves within `hello.distance` (3 blocks) on one level (a step up or
  down counts), with no ground between their heads, greet. Each turns its head to the other for
  1.2 seconds; a dwarf with free hands raises the one on that side and waves, and a dwarf
  carrying, working, eating or playing nods. Nobody stops. Never a sleeper or a dwarf on a
  ladder. The same two greet once in 6 game hours and a dwarf at most once in 20 seconds. It
  leaves "A friendly hello", +1 for 4 game hours, renewed by the next.
- **A chat.** When an idle dwarf's wait ends it looks for company before it strolls or sits
  (`DwarfSocial.start_chat`): the nearest idle dwarf standing within 9 blocks on its level,
  with a place to stop three blocks off it that a stroll could reach (a straight, level, clear
  line; no storage tile, doorway, ladder or other's bedroom). Heads are two blocks wide, so
  three leaves a block between them for the hands. Half the time it goes. It walks over, the
  other waits and turns, both wave, and they talk for 9 to 15 seconds in turns of 2.5 to 4,
  facing each other.
  - Who may: a dwarf with no job and nothing carried, awake, neither hungry nor tired, and not
    eating, playing or collecting a tool. An Unhappy dwarf may.
  - A dwarf chats at most once in 2 game hours, and the same two once in 6.
- **Table talk.** Two dwarves sitting (the idle rest, which a seated meal ends in) on seats
  that face one fire, or on seats within 4 blocks, each within a head's turn of the other,
  talk from where they sit. The seats and their claims are untouched, and both sit until the
  talk ends. There is no roll: sitters talk whenever both are due.
- **What it gives.** A talk of 6 seconds or more leaves both "Had a chat with Birna" for 8
  game hours. The points follow the other dwarf's Charisma, one a step from +3 at Average (+1
  to +5). Only the stronger of the hello and the chat counts. A chat opens with a hello: as
  the two wave, `DwarfSocial.greeted` gives each the hello's thought (a Loner none) and starts
  the hello's waits for that pair. So a chat cut short after the wave and before its 6 seconds
  leaves no chat thought but has left "A friendly hello"; one cut short on the walk over
  leaves nothing. Either may be tried again after 20 seconds.
- **What ends it.** `DwarfIdleBehavior.cancel()` is the one way out, as for every leisure: a
  job, hunger, sleep, a walk order, a promotion, a board game's invitation, lost footing, a
  seat removed. The other dwarf idles on where it is. A planning hold stops the walk over as
  it stops a stroll; a chat under way talks on through it.
  - A chatting dwarf may be invited to a board game as any dwarf at leisure may be:
    `BoardGameRecreation.eligible` takes a dwarf who stands, or whose walk is its leisure's own.
- **Traits.** Social (`social.keen_trait`) looks for a chat twice as often and takes one point
  more from each. Loner (`social.shy_trait`) never starts one, takes nothing from a hello and
  +1 from any chat. These took the place of the crowd counts once planned for the two.
- **What they talk about.** Each turn has a topic (`DwarfSocial.pick_topic`). None comes twice
  in one chat, and a deed is told to the same listener once:
  1. an Unhappy dwarf's worst thought, as a grumble;
  2. the newest thing it did in the last 12 game hours (`DwarfAgent.deeds`): something made, a
     tree felled, ore or a gem struck, plain digging, building, a piece set up, a catch (a big
     one apart) or a harvest;
  3. itself: its own bed, in the tone of the room as it feels it; its last meal; a taste it
     has found;
  4. the weather, and after that nothing much.

  The topic gives the bubble its picture and tone, the hands their mime and the panel its line
  ("Telling Birna about the copper pick they made."; the listener reads "Listening to
  Durlok."). Topics, lines, pictures and mimes are `data/dwarves/social.json`.
- **Deeds** are noted where a unit of work commits (`note_deed`, `note_mined`): mining and
  felling in `DwarfWorkExecution`, crafting in `WorkerCraftOrder` (a batch when it is taken
  down, in `CraftingManager`), building in `ConstructionWork`, a piece in
  `FurnitureGhostComponent`, a catch in `FishingSystem`, a crop in `FarmingSystem` and a bush
  in `SurfaceDetailManager`. They are kept for talk alone and are not saved: after a load
  dwarves talk of themselves and the weather until they have done something. Fruit picked from
  a tree is not noted yet (`00_todo.md`).
- **Motion** (`DwarfTalkPose`): plain functions of the time and the dwarf, as the idle
  gestures are. The speaker's hands come up at arm's length and beat with the words, or mime
  the topic: a swing, a hammer's knock, "this big", a point at the sky, a cheek on folded
  hands, a hand on the belly, folded arms, a pull. The listener nods, tilts its head and now
  and then shakes with a laugh. `DwarfBodyRig.talk_overlay` lays the pose over whatever clip
  wrote the frame, standing or seated, and `begin_frame` takes it off again, so a clip that
  leaves a part alone never gathers the turn frame after frame.
- **The bubble.** While a dwarf has the turn, `DwarfAgent.speech()` gives the layer over the
  heads its picture and tone (doc 23, "Dwarf concern badges"). A hello has none.
- **The voice.** `WorkFeedback.play_voice`: "chatter" clips one after another while a dwarf
  has the turn, and a "hello" clip for each greeting, at the dwarf's own pitch
  (`DwarfSocial.voice_of`: men in the lower half of the range, women in the upper). See doc
  13, WorkFeedback.
- **Owner and shape.** One `DwarfSocial` for the colony, owned by `DwarfDirector`, which hands
  it to every dwarf it spawns or restores (`DwarfAgent.social`) and ticks it. Each frame one
  dwarf looks round at the others (more at ×2 and ×3), and a sight line is tested only for
  two that are near and due. A dwarf without one, as in a test's bare fixture, meets nobody.
  `DwarfSocial.Chat` holds a chat's two dwarves, its phase (gathering, greeting, talking) and
  its turns; `DwarfIdleBehavior` holds each dwarf's part (`to_chat`, `chatting`, or `sitting`
  with a chat); `DwarfGreeting` is the hello's overlay.
  - **Its rolls** (whether to go, how long a talk and each turn last, which of its own topics
    a dwarf picks) come from `DwarfSocial.rng`, one stream for the colony seeded from the
    world seed and "company". It is apart from each dwarf's leisure stream, so company takes
    nothing from the idle timing and the idle tests keep their rolls. `DwarfPetPlay` draws
    from the same stream.
- **The cat (doc 321, step 3).** Company's second kind, through the same door. After its chat
  attempt, and before a stroll or a seat, an idle dwarf that may keep company (the chat's own
  rules, `DwarfSocial.free_for_company`) looks for the colony's cat (`WildlifeManager.find(tree).pet()`):
  within `social.pet.radius` (12 blocks) on its level, in the mood for company
  (`CatAgent.wants_company()`: a hungry cat is not, doc 45, "What it eats"), and with a place to stand beside
  it that a stroll could reach (`DwarfIdleBehavior.stop_beside`, the chat's stop rule with the cat's
  floor cell and `stand_apart` 1). Half the time it goes (`chance`). A dwarf with no `social`, or in a
  scene with no cat, meets nobody; traits do not matter, so a Loner may pet the cat.
  - **The play.** `DwarfPetPlay` (held beside the chat by `DwarfIdleBehavior`, `pet_play`) walks over
    (state `to_pet`, the idle behaviour's own walk) and then pets the cat (`petting`) for 6 to 10
    seconds, turned to it. The cat is told as the dwarf sets out: it sits, faces the dwarf and waits
    (at most `company.wait_seconds` in cat.json), then holds still, `being_petted`, and purrs in
    motion (doc 45). Nothing is reserved and nobody is stopped: the cat keeps a guest for each dwarf that
    comes, and what keeps two dwarves from standing beside it is the idle spacing (2.4 blocks, so in
    practice one at a time), not the cat. The panel says "Going to pet Biscuit" and "Petting Biscuit"
    (`social.json`).
  - **What it gives.** A play of `earn_seconds` (6) or more, however it ends, leaves "Played with
    Biscuit" (`mood.pet`: +3 for 8 game hours, renewed by the next play and never stacked; it counts
    beside a chat's or a hello's thought, which are other company), keeps the dwarf from playing
    again for 3 game hours (`pet_retry_hours`) and notes a deed, `played_with_cat`, for talk
    ("Telling Birna about Biscuit.", with the cat's own picture, in the look it has, and a stroking mime: the
    topic's `"picture": "pet"`, which the deed carries as `pet_picture`). A play cut short
    earlier leaves nothing and may be tried again after 20 seconds (`retry_seconds`). The bonus is
    `DwarfMood.pet_points(tier)`: +3 for an Acquaintance and a point more for each step of the bond
    (Friend +4, Best friend +5). `CatCompany.finish_play`, the one place a play completes, adds the
    play's points to the dwarf's bond and gives back the tier AFTER them, so a play that makes a
    Friend is thanked as a Friend. The journal has four lines for it; the first play also brings the
    tip `pet_cat` (doc 23).
  - **What ends it.** `DwarfIdleBehavior.cancel()`, as for every leisure; or the cat: it has gone off,
    or its `wants_company()` turned false. A planning hold stops the walk over and a play under way
    plays on through it, as a chat does.
  - **Motion** (`DwarfPetPose`): `DwarfBodyRig.pet_overlay` lays it over the clip and `begin_frame`
    takes it off again, as for a talk. The dwarf squats beside the cat, not over it: the body sinks
    0.6 and sits a touch back, the head tips down, the right hand reaches the cat's head and strokes
    (as far as the cat is: `gap`) and the left rests on a knee, and the whole drawn dwarf, feet too,
    stands 1 block off to its left and half a block back (`SIDE`, `BACK`), so a 2-block head and a
    broad back do not cover a cat half a block high. Every dwarf is drawn the same way round: the pose
    turns with the dwarf and favours no side of the world. The offset is not eased by the pose, the rig's
    crossfade steps the dwarf there and back. A wall at its side or behind keeps the body (not the
    stroking hand) from that. It is drawn only: the dwarf's cell, its three blocks of height and its
    navigation are as they were (Hard Rules 4 and 6). From the owner's camera (pitch 45, due south of
    the pair, and 18 degrees round) the cat shows 85 to 98% of itself with the dwarf north, east or west
    of it, and 36 to 65% with the dwarf south, between the camera and the cat, whose 2-block head still
    hides most of it from there (the camera does not drive the simulation, so nothing moves the dwarf to
    the camera's side).
  - **The bond (step 4).** Each dwarf has 0 to 100 points with the cat, kept on the cat
    (`CatAgent.bonds`, `CatBonds`; doc 45) and never falling: +5 for a play that lasted (a cut-short
    one gives nothing), +2 for a night with the cat beside the bed. Acquaintance below 20, Friend
    from 20, Best friend from 60 (`bond` in `cat.json`). A rise to Friend or Best friend is an
    Events entry, once for each rise ("Biscuit and Hema are friends now."), with Locate to the dwarf.
    The dwarf's sheet says how they stand ("Biscuit: Friend", a row on the Overview once they have a
    bond), and the cat's card who it likes best and who it knows (doc 23).
  - **A night with the cat (step 4).** While the cat's person, the Friend or better with the most
    points, is lying in bed or on the ground, the cat comes and curls up beside them (doc 45,
    `CatSleepBeside`). When the dwarf's night ends (`DwarfAgent._process_sleeping`, beside
    `finish_sleep`) and the cat lies within `mood.cat_sleep.near_blocks` (2.5) of where the dwarf
    wakes, `DwarfCatSleep.wake` leaves "Slept near Biscuit" (+3 for 12 game hours, renewed by the
    next such night and never stacked; `DwarfMood.record_cat_sleep`), two points of the bond
    (which can make a rise) and something to talk of (the deed `slept_near_cat`: "Telling Birna how
    Biscuit slept by their bed."). A wake with no cat near leaves nothing and costs nothing, and a
    dwarf woken early (no night finished) gets none of it. The journal has four lines for it.
- **Saves.** The mood keeps `hello_hours`, and for a chat `chat_hours`, `chat_bonus` and
  `chat_with` (the other dwarf's name), each written only while it lasts; for a play with the cat
  `pet_hours`, `pet_bonus` and `pet_with` (the cat's name) the same way, and `pet_retry_hours` while
  the wait lasts; for a night with the cat `cat_sleep_hours` and `cat_sleep_with` while it lasts. The
  bonds are the cat's (`pet.bonds` in the `wildlife` section, doc 45). Who may greet or chat again, the
  chats and plays under way, the twenty-second wait after a play cut short and the deeds start afresh
  after a load.
- **Tuning** is `social` (`social.pet` for the cat) and `mood.company`, `mood.pet` and `mood.cat_sleep` in
  `task_config.json`.
- **DEV.** Development → Dwarf tools → DEV: start a chat sends the selected dwarf, or the
  first idle one, to the nearest idle dwarf on its level, whatever the waits.
- **For agents:** a behaviour that needs two live dwarves is checked once in the real scene as
  well as in `DwarfSocialTest` (`--area dwarves`). The fixture ticks its dwarves by hand and
  begins their leisure first, which hid a chat that never arrived when started from a dwarf
  whose leisure had not begun.

## Lost footing — fixed 2026-10-11

Every unpaused dwarf tick checks physical support before jobs, leisure and sleep.
When another miner removes the floor, the dwarf settles vertically onto the first
solid block below. This also repairs unsupported positions restored
from a current save and handles drops deeper than four blocks. It preserves XZ,
facing and sleep state, and refreshes slice visibility at the new height.
Since 2026-10-12, feet embedded in a raised floor also recover onto that block
when the full three-block standing space above is clear. This works for current
saved positions as well as live terrain edits and never searches through a roof.

Interrupted work follows the ordinary release protocol: clear the obsolete route,
release source, seating and tool reservations, drop carried goods at the landing,
and return awake dwarves to the available pool. The miner completing its own
underfoot block still settles immediately before pulling the next mining target.
Ladder rungs and supported step interpolation retain control of vertical movement.
This is immediate settling, not a gravity or fall-injury simulation. Settling never
makes an exit: an idle dwarf in a one-block hole climbs out by Stepping up (Idle
activity), but a deeper pit or a walled-in landing needs the player to dig a way out
(doc 115).

## Physiological Stats

All stats are floats in the range `0.0 – 1.0` unless otherwise noted.

| Stat | Drain Rate | Critical Threshold | Consequence |
|---|---|---|---|
| `food` (live, 131) | −0.075 / game hour | Hungry ≤ 0.40; Famished ≤ 0.15 | Seek a portion; +0.60 from fruit. Mood −5/−15; work speed −10%/−25%; no damage/death. |
| `thirst` (planned, not built) | −0.008 / s | < 0.15 | Mood penalty; < 0.0 → death |
| `sleep` (live) | −0.042 / game hour awake; fills evenly to 1.0 over the six-hour sleep | ≤ 0.25 (`DwarfAgent.SLEEP_THRESHOLD`) | The dwarf goes to sleep by itself (Movement and sleep). Being tired slows no work and changes no pathfinding: the ×0.6 work speed and pathfinding errors once planned here were never built |
| `alcohol` (planned, not built) | +varies on drink | > 0.80 | Mood bonus but pathfinding accuracy −30% |
| `mood` (live as happiness, 0 to 100: Mood Events below) | thought-driven | Unhappy up to 40, Miserable up to 25 | The unhappy face over the head, and the newcomers' welcome reads the colony's average (doc 51). Planned, not built: a tantrum below 0.10 of the old 0–1 scale and berserk below 0 |
| `health` (live, Health below) | injury-driven; whole hit points, 70–130 by Toughness; heals mostly in sleep | below half | Injured thought; forced bed rest and death come with combat |

**Awake fatigue counts game hours (2026-10-29, doc 281):** the sleep drain is per
game hour, like food and the six-game-hour sleep itself, so a dwarf stays up about
18 game hours whatever the speed or the calendar's seconds per game hour. It used to
be −0.0007 per simulation second, which only matched while a game hour was 60
seconds. Pause and speed zero freeze the drain. The per-dwarf variation, sleep
threshold and saved fields are unchanged. DwarfRestTest covers the per-game-hour
rate, equal drain at every speed, pause/zero speed and the accelerated sleep interrupt.

> **Sleep drain retuned 2026-08-07** (was −0.003/s; first extended sleep-lite playtest).
> The old rate emptied full→threshold in ~4 in-game hours — a 4-hour waking day against a
> 6-hour nap, so dwarves slept 60% of the time and, with spawn-staggered schedules only
> ~2 minutes apart, the whole squad slept *simultaneously* for minutes in every session
> ("the dwarves are just stuck doing nothing"). −0.0007/s (now −0.042 per game hour) yields ~18 waking hours per
> 6-hour nap — the 24-hour cycle §Biological Limits specifies. `DwarfAgent` additionally
> jitters each dwarf's drain ±10% (deterministic per id) so schedules decohere over days
> rather than staying phase-locked. The original sleep billboard was replaced by
> ground poses, closed eyes, breathing and snoring on 2026-10-11 (see above).
> The former hunger rate of −0.005/s is superseded by the game-hour Food tuning
> (`food` in `task_config.json`; Biological Limits below; doc 131). Thirst and the other unimplemented needs in the table
> above (alcohol, tantrums) remain future design, including their provisional rates and consequences.

### Biological Limits

- **Sustenance**: Initial tuning targets one portion every **8 game hours**.
  Food ≤ 0.40 starts a search; Famished is ≤ 0.15, not an automatic eight-hour
  death/critical deadline. Sleep also drains Food. Pause freezes both needs.
- **Rest profiles**: Dwarves require a minimum of **6 in-game hours** of sleep per 24-hour cycle. Sleep is taken autonomously at `sleep ≤ 0.25`, in a reachable bed when there is one and on sheltered ground otherwise (see Movement and sleep).
- **Sleeping fills the meter (owner, 2026-10-30).** Once settled, each game hour asleep
  fills the `sleep` meter by its share of what is missing (`DwarfAgent._process_sleeping`),
  so it rises evenly from where the dwarf lay down to full as the six hours end: from 0.25,
  half the rest brings it to 0.625. Waking keeps the meter as it is (`_wake_up`), so a
  dwarf woken early (emergencies are planned) keeps the sleep it had and tires again sooner.
  Until then the meter stayed low all night and filled only on waking. A save keeps the
  meter and the hours left, and the fill goes on from them.
- **Rest by the fire (2026-10-31, doc 290):** a meal grilled at a burning campfire adds 0.05
  to the meter (`food.grilling.rest`), the only rest a dwarf gets awake. The sheet's Rest row
  says "Rested by the fire" for two game hours after.
  From the owner (2026-10-31): "dwarves may take a fresh fish and grill it on the campfire,
  which should replenish their hunger, give them some rest and make them happy". The Rest stays
  small, about 1.2 waking hours a meal, so grilled meals never stand in for sleep.
- **Alcohol levels (planned, not built)**: Drinking one unit of ale raises `alcohol` by `+0.15`. Alcohol drains at `−0.02 / s`. Dwarves **will not** voluntarily drink above `0.80`.

### Need Resolution Priority

**Planned, not built as a ladder:** there is no medic and no thirst. What is live is between
food and sleep alone: a meal in progress finishes before sleep, a famished search comes before
sleep, and ordinary hunger waits until the dwarf wakes (Food and dining, "Priority").

When multiple needs are critical simultaneously, dwarves resolve in this order:
1. Health (seek medic)
2. Thirst (find drink)
3. Hunger (find food)
4. Sleep (find bed)
5. Return to assigned tasks

## Visual Mesh Profile

| Measurement | Value | Notes |
|---|---|---|
| Visual mesh height | 3.3 blocks (1.65 m) | Head and hair. A trade hat's feather or candle rises to about 4 blocks (doc 41b, "Trade hats") |
| Logical grid footprint | 3 blocks tall (1.5 m) | Used for collision and pathfinding clearance |
| XZ footprint | 1 × 1 block | Single tile |

The **0.3 block visual overhang** above the logical footprint is purely cosmetic (head ornament, hat spike). It does not interact with collision or the navigation clearance envelope.

> **Agent note:** The navigation system (see `32_navigation_3d.md`) uses the **3-block logical height**, not the 3.3-block visual height. Never use the visual mesh AABB for pathfinding clearance calculations.

### Mesh Anatomy — Hearthblock Chibi Silhouette

Dwarf character meshes use the **Hearthblock chibi silhouette** ([64](../60_asset_creation/64_hearthblock_art_direction.md)): a big square head, a compact flared tunic, chunky mittens and square boots. The anatomy is deliberately simple, which keeps authoring fast and consistent across the whole roster.

A dwarf mesh is composed of exactly **four parts**:

| Part | Description | Notes |
|---|---|---|
| **Head** | Oversized relative to the body — the dominant visual element | Carries the face, hair, beard, and all headwear (helmets, hats) |
| **Body** | Compact torso block below the head | Carries chest armour, clothing, and profession colour/markings |
| **Hands** | Two small floating blocks at body-side height | Float at the sides of the body with no connecting arm geometry |
| **Feet** | Two small floating blocks below the body | Float below the body with no connecting leg geometry |

**Dwarves have no arms and no legs.** The hands and feet are detached, floating parts — connected to the body only by animation transforms, not by any mesh geometry. This is intentional and must be preserved:

- It keeps authoring simple. Each dwarf is a few small cell-built parts (`tools/hearthblock/art/dwarves.mjs`) rather than a complex articulated rig.
- The charm comes from the contrast between the big expressive head and the small, bobbing mittens and boots.
- Hands and feet bob and swing via simple procedural animation offsets. No skeletal rig or IK solver is needed — transform offsets on the four part nodes are sufficient.

```
Visual layout (front view, approximate):

     ┌──────────┐
     │          │   ← Head (large)
     │          │
     └──────────┘
        ┌────┐
   □    │    │   □  ← Hands (floating, no arms)
        │Body│
        └────┘
        □    □      ← Feet (floating, no legs)
```

### Part Hierarchy in Godot

Each dwarf scene is structured as four sibling `MeshInstance3D` nodes under the root `DwarfAgent`. Animation is driven by setting `position` and `rotation` offsets on these nodes each frame — no `AnimationPlayer` or skeleton is required.

```
DwarfAgent (CharacterBody3D)
  ├─ MeshHead   (MeshInstance3D)  ← .glb built by tools/voxel_assets
  ├─ MeshBody   (MeshInstance3D)
  ├─ MeshHandL  (MeshInstance3D)
  ├─ MeshHandR  (MeshInstance3D)
  ├─ MeshFootL  (MeshInstance3D)
  └─ MeshFootR  (MeshInstance3D)
```

Equipment meshes (helmets, chest armour, boots, weapons) are **child nodes** of the relevant part — a helmet is a child of `MeshHead`, chest armour a child of `MeshBody`, and so on. Equipping or unequipping gear is simply adding or removing those child nodes.

**Clip changes crossfade (doc 298).** `DwarfBodyRig` eases from what was last on screen over 0.18 s
of game time whenever a clip changes: `reset_part_offsets` starts it, and `blend_pose` starts it
for a change without a reset. Clips still write their true pose each frame; `begin_frame` puts it
back before the next clip runs, so tests that read a pose straight after `_process` call
`begin_frame` first. Hands work outside the head and body: the head is about ±1 wide, the body
about ±0.875, and targets for hand work belong at arm's length (`DwarfWorkExecution.HAND_WORK`).
An idle dwarf with a block at head height ahead and room behind is drawn 0.3 back
(`DwarfBodyRig.STAND_BACK`), so its head stays out of the wall; the actor keeps its cell centre.
After tool work (mining, felling, boulders, building, bench work) a dwarf stays drawn where it worked
until it next walks. The walk starts from that spot: `leave_work_spot` moves the actor there unseen,
into the cell behind only if it is walkable. The crossfade grows with the body's distance, up to 0.6 s,
and a move of 0.2 block or more with no walk steps there, one foot at a time (`_stepped`).
A walk to felling, boulder, mining, building or bench work ends on that drawn spot too (`stop_short_of`,
`arrive_at`), and the actor then moves unseen to the cell centre, where the job's stand checks expect
it. Only a level last stretch does this: a spot behind a step hangs over the lower floor, and the
support check would drop the dwarf. The spot belongs to that walk alone:
- abandoning the walk drops it (`clear_path`);
- a route a component searched itself (a meal, foraging, a game, a promotion's tool) starts with
  `DwarfAgent.start_route`, which leaves the work spot and drops any old stop-short spot, as
  `walk_to` does;
- a replanned walk keeps the spot only if its new last stretch is level too.

Otherwise a hungry dwarf pulled off a walk to its stand heads for the old spot at the end of the
meal's walk, and is then moved unseen to the route's end with its body drawn blocks away.
`leave_work_spot` moves the actor only if a clear line leads back to its cell centre, as an actor
pressed against a block cannot start a walk.

A dwarf standing idle beside a build or a tree for no reason is the sign of an actor left off its
cell centre: navigation's 0.3 side margin and the support check both fail a job without a word. It
happened twice while arrival was built.

`DwarfPoseBlendTest`, `DwarfWorkArrivalTest`, `DwarfBuildArrivalTest`, `DwarfBenchArrivalTest` and
`DwarfStepFeetTest` hold the measurements (the largest one-frame step of any part, the slide back on
arrival at a tree, a build and a bench, and a step's feet kept near the dwarf). None is in the gate:
run `--area dwarves` beside the gate after any change to the rig, a pose or a stand.
`tools/DwarfPillarBuildPreview.gd` records a real builder on a 1 × 1 pillar through to walking off
(`--leave`, `--mine`, `--approach`); run it through `tools/run_offscreen.py`.

> **Agent note:** Never merge dwarf part meshes into a single combined mesh. The four-part separation is required for equipment attachment and procedural animation. Keep each part as an independently addressable `MeshInstance3D`.

## Agent State Machine

**2026-10-05 hauling animation:** stockpile hauling and furniture fetches now
stand beside an item, turn toward it, acquire it at fist contact, lift it, carry it with both
floating fists, and lower/release it in front of their planted feet at delivery. Item bounds drive the grip;
loads form a compact two-column bundle at native scale. The JSON carry budget is
4 points: rock, ore and raw timber cost 1, and produce/packed furniture crates 4.
Mixed loads share that budget; crate cost is independent of fill, while
`weight_class` separately controls walking speed. Pickup and
deposit take 0.75 s and 0.65 s at normal clock speed (task JSON tunables).
Reservations, carried-item saves and interruption drops remain authoritative;
animation state is transient.

The handling stand is a walkable cardinal cell beside the goods. The reserved
item cell, and every reserved destination cell of a bundle, is never used as the
stand. Stands are tried nearest first; if the nearest side cannot be reached, the
dwarf tries another side (`DwarfCarryWork._walk_to_handling_stand`). The item is
taken from its source exactly once, at hand contact (`DwarfCarryPose.CONTACT_PHASE`,
36% of the pickup); storage or construction consumes it only after it has been
lowered. An item without `carry_cost` costs 1, and costs and the configured capacity
are clamped to at least 1 (`StorageComponent`, `StockpileManager`), so an item
costing more than the budget is never offered and never posts an impossible lease.

Placing finished furniture is the 0.65 s set-down itself (doc 123). The worker
starts lowering the packed piece as soon as it reaches its stand outside the
footprint, turned toward the nearest footprint cell (a wall light: the front of its
mount, at its height; a fence post: its tile; a gate: its open tile), and the piece is
installed as the set-down ends, with no separate build timer
(`FurnitureGhostComponent.placement_contact`).
Only that final commit, after the site is checked again, consumes the carried item.
Pause and speed act on the pose and the commit together, and cancellation,
interruption or lost support returns the item intact. Sources with work of their own
(`remaining_work()`: ladders, crafting, planting, construction) run their
own timed work instead (`DwarfCarryWork._begin_fetch_work`).

The states below are the first design's sketch. `DRINKING`, `TANTRUM` and `DEAD` are planned,
not built: no script has them, and thirst is not a need yet.

```
IDLE
MOVING_TO_TASK   ← following A* path
EXECUTING_TASK   ← performing work animation at target block
NEEDS_INTERRUPT  ← hunger/sleep exceeded critical (thirst: planned) → drops task, resolves need
SLEEPING
EATING
DRINKING         ← planned, not built
TANTRUM          ← planned, not built: mood < 0.10, random destructive behaviour
DEAD             ← planned, not built (comes with combat, doc 52)
```

## Mood Events (Thought System)

The broader table below remains design material. The live thoughts
(`DwarfMood.thoughts()`), in happiness points:

| Thought | Points | Lasts |
|---|---|---|
| A friendly hello / Had a chat with … (Company) | +1 / +3, or +1 to +5 by the talker's Charisma | 4 / 8 game hours |
| Played with the cat (Company; doc 321) | +3, +4 for a Friend, +5 for a Best friend | 8 game hours |
| Slept near the cat (Company; doc 321) | +3 | 12 game hours |
| A board game with a friend / on one's own | +8 / +4 | 12 game hours |
| Grilled fish with company / by the fire (doc 290) | +8 / +6 | 12 game hours |
| Hungry / Famished | −5 / −15 | until fed |
| The same food every day / Well fed / A rich table (A balanced diet) | −5 / +5 / +8 | while the kinds eaten stay as they are |
| Ate without a table, or standing up / without a proper place | −3 / −8 | 8 game hours |
| Slept in one's own bedroom | +10 | 24 game hours |
| Slept in the cold / chilly / in the heat | −20 / −5 / −15 | 24 game hours |
| Slept, ate or played in a horrid / pleasant / beautiful room | −6 / +4 / +8 | 24 / 8 / 12 game hours |

- Only the stronger board-game thought, the stronger grilled-fish thought, the stronger of the
  hello and the chat, and the strongest sleeping-temperature thought, count.
- **Grilled fish (2026-10-31, doc 290):** a fresh fish grilled and eaten at a burning campfire
  leaves "Grilled fish by the fire", or "Grilled fish with company" when another dwarf grills or
  sits at the same fire (`DwarfMood.record_grill`). The meal's dining outcome is "fire", which
  leaves no dining memory. The hours are `grilled` in the mood section of `task_config.json`;
  the memories save as `grill_memory_hours` and `grill_together_memory_hours`, written only
  while they last.
- **Room thoughts (2026-10-25):**
  - A full sleep, a meal or a board game in a sealed room leaves the room's appeal word
    (doc 23 "Room appeal").
  - A plain room, or no room, leaves none and ends the last memory of that activity. The
    next sleep, meal or game replaces it, so a dwarf holds at most one of each.
  - The points belong to the words in `data/rooms/appeal.json`; the hours are `room_appeal`
    in the mood section of `task_config.json`.
  - DwarfAgent passes the bed's room to `finish_sleep()`. DwarfFoodBehavior and
    BoardGameRecreation call `record_room()` at the end of a meal or an earned game.
  - The memories save with the mood as `slept_room`, `ate_room` and `played_room` (the
    word in lower case, or "") and their hours, with the taste each names. A save naming a
    word appeal.json lacks is rejected.
  - The word is the room as the dwarf feels it: their found tastes move it, and the
    thought names the strongest ("Tastes", below).
- Each thought carries a stable id: `hello`, `chat`, `recreation_together`, `recreation_alone`, `hungry`,
  `famished`, `same_food`, `well_fed`, `rich_table`, `dining_seat_only`, `dining_table_only`, `dining_neither`, `bedroom`, `cold`,
  `chilly` and `hot`, and for rooms the activity and the word (`slept_beautiful`,
  `ate_horrid`, `played_pleasant`…). The colony's journal (`ColonyJournal`, doc 23) keys its
  lines by it and notes a thought when it begins, or when its memory comes again.
- Happiness is the 50 baseline plus the thoughts, from 0 to 100.
- **Five words name it.** These are the `steps` in the `mood` section of
  `task_config.json`:

  | Step | Happiness |
  |---|---|
  | Miserable | up to 25 |
  | Unhappy | up to 40 |
  | Content | up to 54 |
  | Happy | up to 64 |
  | Joyful | above 64 |

- **When Unhappy or Miserable,** the face shows over the dwarf's head
  (`DwarfMood.unhappy()`), naming the strongest bad thought.
- The character sheet's Mood tab shows each thought with its hours left.
- Mood has no tantrum or work-speed side effects. Hunger and the diet move working speed
  themselves, whatever the mood.

**Planned, not built, from here to "Dwarf Generation":** the 0–1 `mood` value, the `Thought`
class, the thought table and its tantrum. The live mood is the happiness above.

`mood` does not drain over time — it is the running sum of all active thought effects. Each thought has a **magnitude** (positive or negative delta applied instantly) and a **duration** after which the effect expires and mood recalculates.

```gdscript
class_name Thought extends RefCounted
var id:         String   # namespaced thought key, e.g. "base:thought:ate_fine_meal"
var magnitude:  float    # mood delta; positive = happy, negative = unhappy
var expires_at: float    # Time.get_ticks_msec() + duration_ms; 0 = permanent until cleared
```

`DwarfAgent.mood` is recomputed each time a thought is added or expires:
```gdscript
mood = clamp(thoughts.reduce(func(acc, t): return acc + t.magnitude, 0.0), 0.0, 1.0)
```

### Thought Table

| Thought ID                       | Trigger                                                          | Magnitude | Duration     |
| -------------------------------- | ---------------------------------------------------------------- | --------- | ------------ |
| `base:thought:ate_fine_meal`     | Ate a meal (food stockpile ≥ 2 types)                            | +0.08     | 8 h          |
| `base:thought:ate_plain_meal`    | Ate a meal (only 1 food type available)                          | +0.03     | 6 h          |
| `base:thought:drank_ale`         | Consumed one unit of ale                                         | +0.06     | 4 h          |
| `base:thought:drank_stout`       | Consumed one unit of dark stout                                  | +0.08     | 5 h          |
| `base:thought:drank_mead`        | Consumed one unit of mead                                        | +0.10     | 6 h          |
| `base:thought:drank_cider`       | Consumed one unit of mountain cider                              | +0.07     | 4 h          |
| `base:thought:drank_wine`        | Consumed one unit of grape wine                                  | +0.09     | 5 h          |
| `base:thought:drank_gin`         | Consumed one unit of juniper gin                                 | +0.08     | 4 h          |
| `base:thought:drank_aged_stout`  | Consumed one unit of aged dark stout                             | +0.13     | 8 h          |
| `base:thought:drank_vintage_wine`| Consumed one unit of vintage wine                                | +0.16     | 10 h         |
| `base:thought:drank_reserve_gin` | Consumed one unit of reserve gin                                 | +0.14     | 8 h          |
| `base:thought:slept_in_bed`      | Completed sleep cycle in a claimed bed                           | +0.06     | 12 h         |
| `base:thought:slept_on_floor`    | Completed sleep cycle without a bed                              | −0.05     | 16 h         |
| `base:thought:no_drink`          | Thirst hit critical (< 0.15)                                     | −0.08     | 4 h          |
| `base:thought:no_food`           | Hunger hit critical (< 0.15)                                     | −0.10     | 4 h          |
| `base:thought:saw_corpse`        | Walked within 3 tiles of a dead dwarf                            | −0.12     | 24 h         |
| `base:thought:injured`           | Health dropped below 0.50                                        | −0.08     | Until healed |
| `base:thought:tantrum_recovered` | Mood recovered above 0.30 after tantrum                          | +0.05     | 8 h          |
| `base:thought:completed_project` | Finished a BUILD task on a structure                             | +0.07     | 12 h         |
| `base:thought:warm_tavern`       | Idle within 5 tiles of a lit brewery                             | +0.04     | 2 h          |
| `base:thought:cave_in_nearby`    | A collapse event within 10 tiles                                 | −0.15     | 6 h          |
| `base:thought:legendary_gem`     | Walked within 5 tiles of a ruby/sapphire stockpile with ≥ 5 gems | +0.06     | 8 h          |

### Stacking Rules

- Multiple instances of the same thought **do not stack** — the most recent replaces the previous and resets the timer.
- Positive and negative thoughts coexist and sum freely.
- If `mood` would exceed `1.0`, it is clamped at `1.0`. If it would drop below `0.0`, the TANTRUM state is triggered.

## Dwarf Generation

Every dwarf is procedurally generated at creation time from three component pool files. The same world seed always produces the same sequence of dwarves in the same order, so saves are deterministic.

**Arrivals (doc 320).** The founding brings the Workers `data/colony/founding.json` names (three). Every later dwarf is a newcomer: the same factory at the next birth index, a Worker, who walks in through the arrival scheduler once the camp has a spare bed, food in store and a good mood (doc 51, "Newcomers"). A newcomer is on the roster and registered with the task manager from the first step but is not offered work until it is near the flag.

### Component Files

| File | Contents |
|---|---|
| `data/dwarves/names.json` | Male and female prefix/suffix pools — 500 distinct names per gender |
| `data/dwarves/appearance.json` | Shared and gender-specific visual component pools (skin, hair, eyes, etc.) |
| `data/dwarves/traits.json` | Trait definitions, rarity weights, generation_config distribution, exclusion groups |

### Name Generation

A dwarf's name is a single word assembled as `prefix + suffix`. Each gender has 25 prefixes and 20 suffixes, giving 500 distinct names per gender. The generator tracks assigned names for the current world and re-rolls up to 10 times on collision before appending a Roman numeral birth-order index (e.g. `Bromin II`). This fallback requires generating ~500 same-gender dwarves and is not expected in normal play.

### Appearance Generation

Appearance components are selected by weighted random roll. All dwarves receive: `skin_tone`, `eye_color`, `hair_color`, `age_tier`, and an optional `scar` overlay. Males additionally receive `hair_style`, `beard` (85% probability; style selected from 7 options if present), and `eyebrow_style`. Females receive `hair_style` (10 options) and `eyebrow_style`. No beards on female dwarves.

All dwarves share the same logical height (**3 blocks / 1.5 m**) for collision and pathfinding. The visual mesh stands **3.3 blocks tall** (cosmetic overhang for headwear — does not affect clearance; see Visual Mesh Profile below).

Two visual representations are maintained per dwarf:

- **Map mesh** — the in-world character model. Only broad features render at game scale: skin tone, hair colour, and hair/beard silhouette.
- **Portrait** — a static copy of the actual head/body visual parts in the Colony
  roster and dwarf inspector. Portraits do not register or animate another agent.

### Trait Assignment

**Runtime status (2026-10-05):** generation, storage and inspection of trait IDs
are implemented; applying their `effects` is not. Since 2026-10-31 Iron Constitution and
Frail shape a new dwarf's Toughness (Stats, below), and since 2026-11-21 Social and Loner
act on company (Company, above). The inspector's Details tab
shows names/descriptions from DwarfAssets with an explicit inactive-effects note.
Light Sleeper is authored as +1 sleep hour (seven instead of six), and Deep
Sleeper as −1 (five instead of six), but all dwarves currently use the same
six-hour sleep-lite duration. The descriptions below and in JSON must not be
treated as evidence of active modifiers.

#### Planned trait effects (not implemented)

`traits.json` holds only what generation and the inspector use (name, description,
polarity, rarity weight, exclusion group). The effects below are design only.

| Trait | Planned effect |
|---|---|
| Born Miner, Brewmaster's Intuition, Green Thumb, Architect's Eye, Merchant's Tongue, Warm Host, Born Hauler | ×1.5 experience gain in Miner, Brewer, Farmer, Builder, Merchant, Innkeeper or Worker respectively, and unlock level 6 in that profession |
| Loves to cook | Reserves a future Cook profession for this dwarf |
| Cheerful / Grumpy | Mood baseline +0.06 / −0.05 |
| Hardworking / Lazy | All task durations ×0.90 / ×1.12 |
| Iron Constitution / Frail | Live: Toughness Good or better / Fair or worse at birth (Stats, below) |
| Deep Sleeper / Light Sleeper | −1 / +1 hour of sleep per cycle |
| Iron stomach | Ignores food-variety thoughts |
| Brave | Ignores the invader flee trigger |
| Fearful | Flees invaders within 15 tiles |
| Hates the outdoors | −0.05 mood during outdoor tasks (planting, tending, harvesting, beehives, honey, hauling, clearing rubble) |
| Cave sick | −0.05 mood inside a sealed room with no sky |
| Glutton | Hunger drains ×1.5 |
| Alcohol dependent | Must drink every 16 h; each missed window adds −0.06 mood, up to 4 stacks (−0.24). Alcohol thoughts are ×1.5 stronger |
| Loner | Live (Company): never starts a chat, takes nothing from a hello and +1 from any chat. The crowd count once planned (−0.04 mood with 4+ dwarves within 5 tiles) is dropped |
| Social | Live (Company): looks for a chat twice as often and takes one point more from each. The crowd count once planned (+0.03 mood with 3+ dwarves within 5 tiles) is dropped |
| Homesick | −0.08 mood on arrival, fading linearly over 42 days (two seasons) |

The generator rolls a **trait slot distribution** from `generation_config` in `traits.json`, then fills each slot from the positive or negative pool independently:

| Slot distribution | Weight | Notes |
|---|---|---|
| No traits | 35 | Most common — plain dwarves |
| One negative | 30 | Slight majority carry a flaw |
| One positive | 20 | — |
| One positive, one negative | 10 | — |
| Two positive | 4 | Valuable and uncommon |
| Two positive, one negative | 1 | Rarest; sought-after workers |

Traits in the same **exclusion group** (e.g. `mood_baseline`, `work_pace`) cannot be assigned to the same dwarf. The generator checks exclusions before finalising each slot. If a rolled trait conflicts, it re-rolls from the remaining eligible pool rather than skipping the slot.

### Tastes

Personal tastes (2026-10-25; `DwarfTastes`, `data/dwarves/tastes.json`, read by
DwarfAssets). The owner chose furniture and woods the dwarves use over adding foods and
plants, or two broad leanings known from the start (2026-10-25).
- **What they name:** furniture designs a dwarf uses (log bed, log stool, stone stool,
  bench, log table, board-game table) and woods (pine, oak, juniper, applewood), each with the picture
  its tile shows.
- **Given at birth, kept for life:** one love, two likes and one dislike (`counts`). They
  are dealt by DwarfFactory from the dwarf's own seed, after every other roll, so the
  same world gives each dwarf the same tastes.
  Adding a thing to `tastes.json` changes the hand a seed deals new dwarves (the stone stool
  did, 2026-11-01); dwarves in saves keep theirs.
- **Found by using:** a taste is "?" until the dwarf meets the thing:
  - the bed, after a full night in it (DwarfAgent, before the room's thought);
  - the seat and table of a meal (`DwarfDining.used_pieces()`);
  - the board and seat of an earned board game (BoardGameRecreation);
  - and the wood of any of those.

  `DwarfAgent.meet_pieces()` marks them found. The journal tells each found taste that day
  (`ColonyJournal.note_taste`): "Found a taste: loves the log bed", a praise for a love or a
  like and a complaint for a dislike, in lines from `found_love`, `found_like` and
  `found_dislike` (`{thing}` is its name).
- **What a found taste does:** in a room holding the thing (a design, or any piece of the
  wood) it moves the appeal that dwarf feels: a love +4, a like +2, a dislike −4 (`felt`),
  once a thing. The room's thought takes the word as the dwarf feels it and names the
  strongest taste ("Slept in a pleasant room · loves the log bed"). A taste not yet found
  does nothing, so the sheet never tells one early.
- **Saved** with the dwarf as `tastes` (thing id → love, like or dislike) and
  `found_tastes`. Each room memory saves the taste it names (`slept_room_taste`…). A save
  whose tastes name a thing the game lacks, use another word, mark one found that is not
  held, or name a room taste not found, is rejected.
  - A dwarf's tastes, like its mood and food, are made in `setup()`. A test that saves a
    dwarf builds it with `DwarfFactory.spawn`, as the game does; a bare `DwarfAgent.new()`
    has nothing to save them from (`ProduceCrateTest`, 2026-10-26).

### Stats (2026-10-31)

From the owner: dwarves need a few basic RPG stats, so that some jobs suit some dwarves
better ("perhaps a strength dwarf is a better miner or warrior"). Stats are what a dwarf is
born good at. They sit beside the three kinds of progression approved on 2026-10-09:
promotion picks the job, experience is practice, and equipment is tools.

Six stats, given at birth and kept for life (`data/dwarves/stats.json`, read by
DwarfAssets): Strength, Agility and Toughness (Body); Wits, Wisdom and Charisma (Mind).
The owner's picks (2026-10-31): six stats in two groups; five steps shown as pips and a
word; fixed at birth; the ledger on the Traits tab, chosen from three concepts (doc 23).
- **Five steps:** Poor, Fair, Average, Good and Excellent, shown as pips and the word,
  never as a number. This keeps the 2026-10-23 decision to leave out Stonehearth's
  attribute numbers (doc 23).
- **Rolled by DwarfFactory** from the dwarf's own seed, after its tastes (`_roll_stats`),
  so the same world still gives each dwarf the same name, looks, traits and tastes.
  - Every stat starts Average (`average`), then `shifts` (4) moves of one point from one
    stat to another, never below Poor or above Excellent.
  - So every dwarf has the same total, 18, in a shape of its own: each is best at
    something and none is best at everything. About a third of dwarves are Good or better
    at any one stat, one in eleven Excellent and one in eleven Poor; almost every dwarf
    (99%) has a stat at Good or better. In a colony of 30, about ten dwarves are Good or
    better at each stat.
- **Traits shape the roll** (`stat_shape` in traits.json): Iron Constitution keeps Toughness
  Good or better and Frail keeps it Fair or worse, moving points to or from the other stats.
  The two share the `constitution` exclusion group, so no dwarf holds both.
- **Fit.** Each profession names a main and a second stat (`stats` in professions.json).
  Its fit is the main stat twice and the second once, rounded to a step
  (`DwarfAssets.profession_fit`); the career map shows it (doc 23). In a trade whose goods
  carry quality (the Blacksmith's tools, the Carpenter's and the Stonemason's furniture:
  `quality_goods` in professions.json), fit also says how good a dwarf's work can become: its
  level and its fit add up to the tier of each piece (doc 44, "Quality"). A trade that names no stats counts as an
  Average fit there. The pairs, the planned careers' included:

  | Profession | Main | Second |
  |---|---|---|
  | Worker | Strength | Agility |
  | Miner | Strength | Toughness |
  | Carpenter, Builder | Wits | Strength |
  | Stonemason, Blacksmith | Strength | Wits |
  | Farmer | Wisdom | Toughness |
  | Ranger | Wisdom | Agility |
  | Brewer | Wisdom | Wits |
  | Merchant | Charisma | Wits |
  | Innkeeper | Charisma | Wisdom |
  | Warrior | Strength | Toughness |
  | Berserker | Agility | Strength |
  | Stoneclad | Toughness | Strength |
  | Marksman | Agility | Wisdom |

  `professions.json` holds only the careers on the career map; the others take their pair
  when they are added.
  - **How rare a fit is.** Fit for a trade is spread narrower than one stat: of 100 dwarves
    about 2 are a Poor fit, 25 Fair, 47 Average, 25 Good and 2 Excellent (every outcome of the
    roll counted, 2026-11-22). In a colony of 30 about seven are a Good fit for any one trade,
    and 38 colonies in 100 hold one of Excellent fit. So levels move a crafter's tier four
    steps and fit usually one: Fine is what a practised crafter makes, Masterwork takes a
    well-chosen dwarf and a long career, and Legendary a dwarf most colonies never get.
- **Work speed:** each step from Average is 6% of work speed (`per_step`), faster above and
  slower below, so Excellent works at ×1.12 and Poor at ×0.88. A stat names the kinds of
  work it speeds (`work` in stats.json; `DwarfAssets.work_rate`, `DwarfAgent.work_rate`):
  - **Strength:** mining blocks (each swing is shorter, for Miners and Workers alike),
    felling trees, clearing stones, and a Stonemason's or a Blacksmith's crafting
    (`stonework`, the career's `craft_work`, docs 293 and 297);
  - **Wits:** every other career's crafting at a bench, and building blocks and ladders;
  - **Wisdom:** fishing (doc 289): each catch comes that much sooner; and a field's work
    (doc 309): hoeing, sowing and pulling.
  It multiplies with hunger's slowdown and the levels (the Miner's digging, the Carpenter's,
  the Stonemason's and the Blacksmith's crafting); a level-5 Miner with
  Excellent Strength swings in 0.8 ÷ 1.12 of the time, so practice still counts for more
  than birth. Gathering, planting, hauling, walking and furniture work keep their speed.
  The sheet says how much: "Crafts and builds 6% faster", "Fishes and farms 6% faster".
- **Toughness** gives the hit points (Health, below). **Charisma** sets what a chat with the
  dwarf gives the other (Company, above; `mood.company`): the sheet says "Others get +4
  happiness from a chat with this dwarf". Agility does nothing yet, and the sheet says "Not
  active yet: …". What each stat is meant to do later:

  | Stat | Later |
  |---|---|
  | Strength | Heavy loads, forging, melee damage |
  | Agility | Hunting, aim and dodging; perhaps walking and climbing |
  | Toughness | Healing speed, blows taken |
  | Wits | Smithing |
  | Wisdom | Fishing (doc 289) and farming (doc 309) now; later brewing, tracking, healing others |
  | Charisma | A chat's lift now (Company); later prices, hosting, squad morale |

- **Never a gate, never a job picker.** Any dwarf can take any profession, and nothing a
  dwarf may do depends on a stat. The scheduler still picks by distance and profession;
  the player uses stats when choosing professions.
- **Saves** keep `stats` (stat id → step) with each dwarf. A save missing a stat, naming one
  the game lacks, or holding a step outside 1–5 is rejected. A dwarf set up from data
  without stats, as some tests build them, is Average in each.
- **For agents:**
  - the stat's factor joins hunger's `work_multiplier()` in `DwarfWorkExecution.tick()` and
    in the work estimate, chosen by the kind of work (`_timed_kind`); mining's swing time
    is divided by it instead. Navigation, meal timing and search budgets stay untouched;
  - a spawned dwarf has random stats, so tests that time mining, felling, crafting or
    building pin their dwarves at Average (the timing fixtures build theirs without stats)
    or read the factor;
  - a test's crafter built without stats is an Average fit, so at level 1 its tools and
    furniture come out Poor: "Poor" leads their names and each piece gives a point less
    appeal. A test that reads names, appeal or counts of a good that carries quality calls
    `WorkerCraftingTest._standard_work(profession)` first, which gives the fixture's crafter a
    Good fit (the second stat raised first, so the trade's own work takes as long as before).

### Health (2026-10-31)

Whole hit points (`DwarfHealth`, on the shared `HitPoints`; tuning `health` in
`task_config.json`). One health model serves everything that can be hurt or broken:
dwarves, animals (doc 45), doors (doc 62) and, later, invaders. It replaced the 0–1
`health` value once planned here and in doc 52, since a rabbit, a dwarf and an iron door
need pools of very different sizes and weapons will deal whole damage. The owner asked for
health to show from the start, full until something can hurt a dwarf.
- **The most** comes from Toughness: 100 at Average and 15 a step, so 70 to 130. It is
  worked out from Toughness, never saved.
- **Healing** counts game hours: 4% of the most each hour asleep (a night's six hours heals
  about a quarter) and 1% awake, never past full. Pause and speed apply.
- **Words:** Healthy at three quarters or more, Hurt down to half, Badly hurt below half.
  Badly hurt brings the Injured thought (−8 happiness until health is back above half) and
  the health concern over the head (doc 23). `DwarfHealth.level()` gives the code (`healthy`,
  `hurt`, `badly_hurt`); the words are `health.words` in `task_config.json`, and the panels
  colour by the code, never by the word.
- **Nothing hurts a dwarf yet.** Development → Dwarf tools → DEV: hurt a dwarf takes 30 hit
  points from the selected dwarf, or the first awake one, and health never drops below 1.
  Death, forced bed rest and a Medic come with the first danger (doc 52, "Death & Injury").
- **Saves** keep `health` only while the dwarf is hurt. A value under one is rejected, and a
  saved value is held to the dwarf's own maximum.
- **For agents:** tests load, never preload, scripts that name autoloads (DwarfHealth names
  TaskManager and DwarfAssets). A preload in a test's main script compiles before the
  autoloads exist and breaks the script for the whole run.

---

## Profession System

Every dwarf has exactly **one active profession** at a time. All dwarves start as `base:profession:worker`. Change profession (on the character sheet's Profession tab or Colony Dwarves' Details card) opens the career map. Only Worker is assignable at once; every trade takes the physical collection of its tool (see "The profession path" below): the Ranger's kit and the Blacksmith's stone hammer, which Workers make, and the Miner's copper pick, the Carpenter's copper saw, the Stonemason's copper chisel and the Farmer's copper hoe, which only a Blacksmith makes. Other careers are planned. Switching professions never resets accumulated experience. Miner experience counts successfully removed blocks, not zone leases; Ranger experience counts catches; Farmer experience counts tiles harvested; Carpenter, Stonemason and Blacksmith experience counts batches made on their own page. The Blacksmith practises on copper: iron will need Blacksmith level 2 (owner, 2026-11-02). Per-dwarf work permissions are independent of the active profession.

### The profession path (owner, 2026-11-13)

From the owner: "I am not sure it feels great that all of them can start right away … it doesn't
feel rewarding at all", and the idea that became the rule: "the Miner, Carpenter and Stonemason have
to be gated behind the blacksmith and instead of getting rudimentary tools they get a copper saw,
copper chisel and copper mining pick". Until then every trade's tool cost a Worker one log and one
Rough Stone, the Miner's nothing, and no trade opened another.

| Stage | Trade | Its tool | Made by |
|---|---|---|---|
| Camp | Ranger | Ranger's kit | a Worker at the crude workbench, a log and a Rough Stone |
| Camp | Blacksmith | Stone hammer | a Worker at the crude workbench, a log and a Rough Stone |
| Copper | Miner | Copper pick | a Blacksmith on the anvil stone (doc 310), a copper bar and a log |
| Copper | Carpenter | Copper saw (a pull saw) | a Blacksmith on the anvil stone (doc 310), a copper bar and a log |
| Copper | Stonemason | Copper chisel, with its maul | a Blacksmith on the anvil stone (doc 310), a copper bar and a log |
| Copper | Farmer | Copper hoe | a Blacksmith on the anvil stone (doc 310), a copper bar and a log |
| Iron, planned | the copper trades | Iron pick, saw and chisels | the Blacksmith's Smelter and Forge (doc 44) |

- **The Blacksmith opens the copper trades.** A trade's tool is its `required_tool`
  (`professions.json`); who makes it is read from the tool's recipe (`DwarfAssets.tool_maker`,
  `ContentRegistry.recipe_for`), never written twice. The crude carpentry and masonry kits and the
  stone hoe are gone.
- **No trade waits on itself, and the camp trades wait on nobody.** Workers make the Ranger's kit
  and the stone hammer, and the Blacksmith makes its own basic smelter from raw goods. Copper comes
  from under the ground, and Workers mine, so the colony can always reach it.
- **Workers keep the stone pick.** Mining is common work. The Miner is the dwarf who holds a copper
  pick: it takes a fifth off the digging time (the tool's `equipment.dig_time`, 0.8), and the
  Miner's levels take theirs off that (`DwarfAssets.mining_duration_multiplier`). A Miner loaded
  from a save without a pick digs at a Worker's pace. How well the pick was made moves its
  share by 5% of the time a tier, and the saw, the chisel and the hoe move their holders'
  crafting and field work the same way (doc 44, "Quality"; `DwarfAssets.tool_time_share`).
- **The trades arrive one at a time.** A bar takes four game hours to melt (doc 44), so the first
  pick, saw and chisel come in the order the player chooses.
- **What the camp can make without a trade** is in doc 44 ("Rudimentary is the first camp"): light,
  a way down, a seat, a bed and every log door.
- **No dwarf has to hold one trade before another.** Every trade is promoted from the Worker; the
  Blacksmith opens the copper trades for the colony by making their tools, not for itself. The
  career map (`DwarfProfessionPanel`, doc 23) shows it that way: every trade in one row under the
  Worker, and under the tiles who makes their `starter_tool`, "A Worker makes their tools" for the
  Ranger and the Blacksmith and "A Blacksmith makes their tools" for the copper trades. The copper
  trades were first drawn hanging under the Blacksmith, and the owner read that as "the Dwarf has
  to be a blacksmith first before becoming a farmer" (2026-11-13). A trade whose tool the colony
  has none of reads "Needs tool" on its tile, and its card names the tool, how many are free and
  who makes it ("A Blacksmith makes it at the anvil stone."). A Worker's map opens on the
  Blacksmith.
- **Finding copper** is the player's first reason to dig. Measured over 61 starts in 8 worlds
  (2026-11-13): a stair dug down meets copper within 32 steps in 3 starts of 4, and coal within 64
  in 7 of 10. A basic smelter therefore burns logs when it has no coal (doc 44), so only copper has
  to be found; coal stays the fuel iron will need.
  - A level tunnel into a cliff's foot finds far less than a stair: copper within 32 steps in 18%
    of starts and coal within 64 in 36% (the stair: 75% and 72%; both within 64 steps: 66% against
    26%). Ore is 0.6% of rock in the outer ten blocks and about 5% deeper, and stays hidden until
    a tunnel touches it (Hard Rule 11), so copper is found by digging down. Tunnels were 2 wide
    and 3 high; an ore counted once it showed in a wall, floor or roof
    (`tmp/profession_path_20261113/copper_reach.json`).
- **Still to come** (`00_todo.md`, "The profession path left for later"): the copper pick, saw and
  chisel in the dwarves' hands, with the careers' icons in copper, and dressed stone for the
  Stonemason. The Carpenter's planks and plank pieces came on 2026-11-13 (doc 44, "Specialist
  workbenches", Planks).
- `ProfessionPathTest` (`--area crafting`, not in the gate) holds the path: who needs which tool
  and who makes it, which crafting pages are lit, a Worker's bed and doors, the fuel and haft
  choices, and the career map with every trade under the Worker and its brackets clear of each
  other at 1280 × 720 and 960 × 540.

The live rules (doc 96):
- **Who can be assigned.** Only professions with `promotion_enabled`, from the career map
  or through `DwarfAgent.change_profession`; a starter tool in stock never enables a
  planned career.
- **Changing** releases the current job through the normal release (goods set down,
  claims freed, source progress kept). A sleeping dwarf takes the new role without
  rejoining the idle pool early.
- **Each career's work** (`TaskScheduler.types_for`, `DwarfAssets.profession_task_types`).
  A career that names its own `work` in professions.json does only that, in that order
  (`TaskScheduler.takes`): the Ranger takes dry fish down from the rack (COLLECT), then hangs
  fresh ones (CRAFT), then fishes, then hauls (doc 292), and only Rangers fish. An idle Ranger whom a drying order waits for is not given fishing or
  hauling meanwhile; a drying search that fails backs its order off and frees them (owner,
  2026-11-01: "our ranger keeps fishing and not making the dried fish"). The others take the common
  work (`Task.COMMON_WORK`: mining, hauling, building, felling and gathering). A career
  with a `craft_section` also crafts, but only that section's orders: Workers make
  Rudimentary, Rangers the Ranger's page, Carpenters and Stonemasons their own pages. A
  craft order that no idle dwarf of its career can take is skipped, so it never holds up the
  orders below it.
- **Crafting first** (doc 293). A career that takes the common work may name what comes
  first (`work_first`): the Carpenter and the Stonemason take an order from their own page
  before anything else, then the common work keeps its usual priorities
  (`TaskScheduler.takes`). Only orders the dwarf could make hold them: a Worker's order never
  keeps a Carpenter from hauling.
  They keep the common work, unlike the Ranger: nothing ties them to one place, and a small
  colony can't spare idle hands, so a Carpenter with nothing to make fells the trees that feed
  the bench.
- **The Farmer's fields first** (doc 309; doc 42, "Fields"). The Farmer's `work_first` is FARM,
  work no other career takes: it pulls, sows and hoes its fields before anything else, and with
  nothing due there takes the common work, so it carries its own harvest to the store. Only
  work the dwarf may do holds it: a field whose one job is sowing a crop above its level never
  keeps a Farmer from hauling (`FarmFieldWork.allows_worker`).
- **Work permissions** (`work_permissions` in professions.json: Haul, Gather, Mine, Build,
  Craft, Fish and Farm, each listing its task types) are saved per dwarf and kept across careers;
  a category with no entry is allowed. Unticking one releases a current job of that kind.
  Carrying supplies for an allowed job is not Haul, and rest is automatic. Labor greys out
  a box whose work the career can't do (`DwarfAssets.profession_allows`) and keeps its
  setting for a career that can, so a Miner's Craft setting returns with the Worker role.
  A career map card warns when the career's own work (Mine, Fish, Farm) is unticked.
- **Who may do a thing is shown in four places:** the career map, the dock's Craft menu, the
  crafting window's Crafters row and Labor. A career that goes live, or work that changes
  hands, changes all four; the owner's first game after the profession path found two of them
  out of step. It also needs its `hat` (doc 41b, "Trade hats").
- **Miner experience** is one per block the Miner removes, awarded before that commit can
  end the zone lease, so a zone's last block counts. Partial swings, cancelled blocks,
  walking, hauling and Worker mining earn none.
- **Experience by career.** A career with an `experience` entry earns it: `earned_by` names
  the task (MINE, FISH, CRAFT, FARM), `noun` what the bar counts, and `rewards` what each level
  gives. Levels use the career's own `thresholds` or the shared ones (10, 100, 500, 2,500);
  the time a level saves comes from `work_speed_bonus_per_level`, its reward worded by
  `speed_text` ("5% less digging time", "5% less work time crafting"). Level 1's reward is
  the roster's focus note ("Mining focus", "Fishing focus", "Carpentry focus", "Masonry
  focus"), and `disabled` its note with that work unticked.
- **Crafting experience** (doc 293): the Carpenter and the Stonemason, and the Blacksmith
  since doc 297, earn one when a batch from their own page finishes
  (`WorkerCraftOrder.complete_build`). Levels at 10, 50, 150 and
  400 batches each take 5% off their crafting time (`DwarfAssets.craft_duration_multiplier`),
  so a level-5 crafter needs 80% of it. A Worker's crafting earns nothing. The bar reads "5% to
  level 3 · 12 batches made".
- **The tool in hand** (doc 293): a career's `craft_tool` replaces the axe in the crafting
  swing (the Carpenter's stone adze, the Stonemason's maul), striking where the axe's edge
  does; `craft_sound` "hammer" makes the maul knock as the builder's hammer does.
- **Charging the smelter** (doc 300; `DwarfSmeltPose`): the Blacksmith works the basic smelter's
  charge from a long step back, before the boulder's fire hole. It throws each lump into the pot,
  then crouches, a hand on its knee, and blows on the fire through a hollow stick
  (`DwarfAssets.blow_stick`) held from its mouth to the fire hole. The rules are in doc 44,
  "Charging the basic smelter".
- **The trade's hat** (doc 304; doc 41b, "Trade hats"). A dwarf wears its career's hat from the
  moment the career is theirs, and a Worker goes bare-headed, so the trades can be told apart on
  the ground (owner, 2026-11-12). It is costume: nothing is crafted, carried or saved, and a
  change of career swaps it at once. A tool career's hat comes with the promotion, when the kit
  is in hand.
- **The Miner's candle** (`hat_light` in professions.json; `DwarfHatLight`). It burns while the
  Miner is awake and it is dark where they stand, whatever they are doing: mining, hauling,
  eating or idle (owner, 2026-11-12, agreeing to it over "only while mining").
  - **Dark** means little daylight reaches the dwarf, read a few times a second: the sky that
    reaches the spot (the light solver's own figure) times how far the day has come
    (`SkyController.night_amount`). So it is dark underground away from an entrance, and
    outdoors at night. The spot turns dark below `dark_below` and light again above
    `bright_above`, so a candle does not gutter at a tunnel's mouth.
  - **A lit torch, campfire, fire stone or hearth in sight** within `fire_reach` of its own range lights the
    spot, and the candle is out; a fire behind rock does not count. Another Miner's candle never
    counts, or two Miners would put each other's out.
  - **Sleep.** It burns on the walk to a bed and goes out as the dwarf settles down.
  - It gives light and nothing else: no job, mood or room reads it.
- **Ranger experience** (doc 292) is one per catch, awarded before the lease can end, so a
  catch that fills the zone's Keep counts. Levels at 10, 50, 150 and 400 catches make
  catches bigger, not faster, because each water's stock limits fishing:
  - big fish one catch in six at levels 2 and 3, one in three at 4 and 45% at 5. A big
    catch lands two fish for one off the water's stock and hangs its own heavier model on
    the line (`DwarfAssets.big_fish`). Each catch's roll is seeded as its time is and kept
    on the spot, so the cast shows what lands;
  - patience from level 3: winter's half speed becomes three quarters, as a work rate the
    spot gives (`FishingSystem.patience`), so the pose and the catch keep step.
- **Farmer experience** (doc 309) is one for each tile harvested, and one for each bush or
  fruit tree picked in a field. Levels at 25, 100, 250 and 800 tiles each teach one more crop:
  a new Farmer knows radish, carrot and turnip, level 2 learns cabbage, level 3 onion, level 4
  pumpkin and level 5 kale (`farmer_level` in `field_crops.json`; the rewards' words name the
  same crops, and `FarmingTest` holds the two together). A crop is sown only by a Farmer of its
  level; any Farmer pulls it. A level gives its crop and nothing else: the land, the seasons and
  the water limit a field, as its water limits a Ranger. This replaces the earlier plan of
  better yields at levels 2 and 4.
- **The Farmer's hoe in hand** (`field_tool` in professions.json; `DwarfHoePose`): hoeing
  ground and hoeing a plant under are done with the copper hoe, raised, chopped into the tile
  a step ahead and drawn back through the soil, heard as a pick in soil is. Sowing and pulling
  are hand work, in the gather motion.
- **The catch log** (`CatchLog.gd`): each Ranger's catches by fish, big fish, the best day
  and the fish dried. The character sheet's Profession tab shows it in place of the list
  of rewards, with the next reward and the catches to go (concept C). It saves with the
  dwarf as `catch_log` while it holds anything.

`data/professions/professions.json` holds what the game uses: the career-map
entries, work permissions, the shared experience thresholds, display names, promotion
parents, required tools, equipment previews, each career's work, craft section,
experience (its thresholds and level rewards), its hat and the hat's candle. Each profession also names its one
Hearthblock icon (`icon`, doc 259). The career map, the equipment view and the
Crafters menu all show it. The planned design for every
profession is recorded below.

#### Planned profession design (not implemented)

Every profession promotes from Worker unless noted. Specialists fall back to
Worker tasks (`HAUL`, `CLEAR_RUBBLE`) when they have no primary work; fallback
speed is unaffected by experience. Work-speed bonus is per level above 1 on the
profession's primary tasks (5% unless noted), so level 5 is 20% faster and level 6
25% faster.

| Profession | Primary tasks | Room | Notes |
|---|---|---|---|
| Worker | `HAUL`, `CLEAR_RUBBLE`, `COLLECT_FLOOR_ITEMS`, `CRAFT` | — | Base profession; cannot be removed. Planned: haul speed improves with level |
| Miner (live) | `MINE`, `CLEAR_RUBBLE`, `HAUL_ORE` | — | Live: promotes with a copper pick a Blacksmith makes (doc 306); the pick takes a fifth off the digging time and each level 5% more. Planned: level 3 spots ore before it is fully exposed; level 6 small chance of bonus ore or gem fragments |
| Farmer (live) | `FARM` first, then the common work; `TEND_BEEHIVE`, `COLLECT_HONEY` later | — | Live (doc 309): promotes with a copper hoe a Blacksmith makes (owner, 2026-11-13; the stone hoe is gone) and works the colony's fields: hoes, sows each season's crop and pulls it (doc 42, "Fields"). Picks the bushes and fruit trees inside a field without an order (owner, 2026-11-06). Each level teaches one more crop. Planned: underground crops, the brewing crops and beehives |
| Brewer | `BREW`, `LOAD_AGING_CELLAR`, `COLLECT_AGING_CELLAR`, `WEAVE_CLOTH` | — | Not on the career map. Level gates recipes (see Recipe Gates); level 6 gives a 10% chance of a bonus output unit |
| Builder | `BUILD_BLOCK`, `DEMOLISH_BLOCK`, `PLACE_FURNITURE`, `REMOVE_FURNITURE` | — | Not on the career map. Level 6 gives buildings a small structural-integrity bonus |
| Merchant | `STAFF_TRADE_COUNTER`, `COLLECT_SHOP_COINS`, `RESTOCK_SHOP_STORAGE` | Shop | Not on the career map. +2% sale price per level instead of speed; see `51_visitors.md` |
| Innkeeper | `SERVE_DRINK`, `SEAT_GUEST`, `COLLECT_NIGHT_STAND_COINS`, `RESTOCK_TAVERN_STORAGE` | Tavern | Not on the career map. +1 coin lodging fee per level; see `51_visitors.md` |
| Carpenter (live) | `CRAFT` (the Carpenter's page) first, then the common work | — | Live (doc 293): promotes with a copper saw a Blacksmith makes (doc 306) and makes its own carpenter's bench, a peeled log workbench, at the crude workbench; at the bench it still swings a stone adze until the saw is drawn in its hands. Levels: 5% less crafting time. At the bench it saws logs into planks and makes the seven plank pieces since 2026-11-13 (the tool rack, the raw materials crate, the finished goods pallet, the food shelf, the plank dining table, the plank bench and the board-game table; doc 44, "Specialist workbenches", Planks), and the log fence post and gate; the bed and the doors are a Worker's (doc 44). Planned: the saw in its hands, a plank bed, door and stool, and with the iron saw a joiner's bench (doc 44, "Specialist workbenches") |
| Blacksmith (live) | `COLLECT`, then `CRAFT` (the Blacksmith's page), then the common work | — | The one metalworking profession: no Weaponsmith or Armorsmith (owner, 2026-10-31). Live (doc 297): promotes with a stone hammer and makes its own basic smelter and anvil stone at the crude workbench, melts copper ore over coal or logs into copper bars, and on the anvil stone hammers a bar, with a log, into one of the other trades' tools (doc 306): the copper pick, saw, chisel and hoe, or a bar alone into twelve copper nails (doc 44, "Copper nails"); its crafting is stonework, by Strength. Levels: 5% less crafting time. Planned: the Smelter and the Forge, iron, then iron tools, weapons and armour (doc 44) |
| Ranger (live) | `COLLECT` (dried fish and dried mushrooms off their racks), `CRAFT` (the Ranger's page: its two racks, hanging fish and setting out mushrooms), then `FISH`, then `HAUL`; hunting later | — | Live (doc 292): promotes with the Ranger's kit, a spear bound to the rod it fishes with, and its levels make catches bigger instead of faster. The owner renamed the Hunter on 2026-11-01 when it took fishing; Hunter had been their pick over Trapper (2026-10-09). Planned: fish that differ and rare fish (`00_todo.md`, Food), then hunting (doc 45) |
| Stonemason (live) | `CRAFT` (the Stonemason's page) first, then the common work | — | The owner's name, not Stonesmith (2026-10-09). Live (doc 293): promotes with a copper chisel a Blacksmith makes (doc 306) and makes its own mason's bench, a split slab on two stumps, at the crude workbench, a maul in hand; its crafting is stonework, by Strength. Levels: 5% less crafting time. Makes the stone stool, the fire stone and the hearth at the mason's bench (the fire stone was called the hearth until 2026-11-24; doc 34, "The hearth"). Planned: dressed stone, held by the owner, and a carver's bench (doc 44, "Specialist workbenches") |

Level 6 needs both 10,000 tasks and the profession's calling trait (see Planned
trait effects).

### Agreed equipment progression — planned (2026-10-09)

**Live follow-up (doc 101):** Carpenter's kit requirement (`required_tool`), physical
collection, cancellation, equipped-item ownership, inspector/inventory presentation and
current saves are implemented. Since 2026-11-13 the Miner collects a copper pick the same way
(doc 306, "The profession path" above), and the pick is the first tool with a benefit of its own.
The Carpenter's and the Stonemason's own benches are live (doc 293); the iron upgrades remain
planned. The live
rules:
- **A personal appointment.** `DwarfEquipment` holds one pending appointment and one
  equipped item per dwarf; no other dwarf can take it as a job. Choosing a tool career
  releases the current job and takes the dwarf out of the idle pool (TaskManager ignores
  its idle notices, `TaskScheduler.types_for` offers it nothing, `receive_task` bounces a
  late lease). The old profession stays until the pickup ends. A sleeping dwarf, or one
  still leaving a ladder, cannot begin.
- **Finding the kit.** Read-only loose and storage quotes and a bounded reachability check
  pick the best reachable kit, and the nearest of that tier: a tier of quality counts for
  more than any distance (the quotes' `quality_margin`; doc 44, "Quality"). An unreachable
  one is excluded and the next best tried. Only that exact item is reserved or withdrawn,
  so another appointment or a hauler cannot take it.
- **Pickup** uses the ordinary carry pose. At hand contact the kit leaves ItemDropManager
  as cargo; when the motion ends the same node becomes a hidden equipped child of the
  dwarf and is no longer cargo.
- **Cancelling.** Cancel promotion, a walk command, sleep, a lost reservation, a
  disallowed kit or a changed route ends the appointment: an unlifted kit is unreserved,
  a lifted one drops intact at the dwarf's feet. Sleep never removes an equipped tool.
- **Leaving the profession** drops the kit at the dwarf's feet as available goods;
  experience is kept.
- **Swapping up (2026-11-22, doc 318).** A dwarf holding a tool that carries quality
  fetches a better-made one of its kind when one lies free. It is the same appointment for
  the role the dwarf already has (`swapping()`: `pending_role` is its own profession), so
  finding, pickup, cancelling and saves work as above.
  - **When.** Between jobs: with nothing to do and nothing in hand (`_tick`), or as the next
    job arrives (`receive_task`), since a dwarf with work queued is never idle. It gives that
    job back (released as a need) and takes work again once the tool is in hand. Never from
    the middle of a job, and an idle dwarf does not break off a walk, a seat or a chat for it:
    only while it stands about between them (its leisure `state` is "waiting").
  - **How often.** `begin_swap_if_due()` looks at most every `check_seconds` and waits
    `retry_seconds` after a fetch that failed or was cancelled (`swap` in
    `data/items/quality.json`; game seconds, counted by `pass_time`).
  - **What is free.** A tool lying loose and unclaimed, or stored and not on its way out
    (`better_free()`). A forbidden tool is not free: forbid a tool to keep it for someone.
  - **The old tool** is set down where the better one was taken up, as available goods.
    The next dwarf of the trade with a worse tool may take it in turn.
  - **Silent.** A swap is no promotion: no chime, no news, and a swap given up leaves no
    message. The sheet says "Fetching a better tool" while it lasts.
- **Inventory** counts an equipped tool in the total and as reserved, never available, so
  a Keep in stock order still makes a spare; Locate goes to its dwarf.
- **Saves.** The dwarf's `equipment` holds `tool`, its `material_id` and any
  `pending_role`. Loose and reserved kits stay ItemDropManager's, and a lifted kit is
  ordinary carried cargo that a load sets down; a pending appointment searches again
  after the load.
- **Feedback.** Only a completed change to a profession other than Worker plays the
  promotion chime (doc 13, WorkFeedback) and posts colony news. Requests, cancellation,
  returning to Worker and loading are silent.

The Equipment view (doc 102; the character sheet's Equipment tab, doc 23) shows the
owned tool's picture, tier, materials and actual benefit, from the tool's `equipment` block in
`items.json`. Each tool a career equips needs one: without it the stone hammer read
"A stone hammer is required" while equipped (fixed 2026-11-09). Iron saw/pickaxe are explicit
planned previews; no upgrade goods exist yet. The copper pick's block also carries its effect,
`dig_time`.

The player approved three connected forms of progression:

- **Promotion** selects a profession. Every trade requires an available tool, collected by
  hand. Milestone 97 added Worker-made stone hoes, hunting spears, carpentry kits and stone
  hammers, and doc 293 the crude masonry kit. On 2026-11-13 the owner replaced the kits and the
  hoe with copper tools only a Blacksmith makes ("The profession path" above, doc 306); the
  Ranger's kit and the stone hammer stay Worker-made. The earlier review of why the Carpenter
  did not start with a saw is kept in
  [44 — Carpenter entry tools](44_crafting_workshops.md#carpenter-entry-tools--dependency-review-2026-10-09).
- **Experience** improves the dwarf through practice. Existing Miner levels and
  digging-time bonuses remain independent of equipment.
- **Equipment** provides crafted upgrades with visible tools and meaningful
  benefits. Leveling up does not create a free upgraded tool or weapon.

Until 2026-11-13 Miner promotion was free. It now takes a copper pick (doc 306); the
implicit stone pick stays every Worker's, so mining never waits for a Miner.
The **iron pickaxe is the next planned equipment upgrade**, followed by steel or another
advanced metal.
Mining benefits and limits are specified in
[43 — Pickaxe upgrades](43_mining_materials.md#pickaxe-upgrades--planned-2026-10-09).

The promotion screen shows the required starter tool, its availability and maker.
The dwarf inspector shows equipped tool, materials and actual benefit. A dwarf swaps up
to a better-made tool of its own kind by itself ("Swapping up", above); the upgrade to a
tool of another metal and manual allocation of scarce upgraded tools remain planned.
Equipment must represent owned goods, with one item assigned to one dwarf;
switching professions must preserve experience and account for the physical item.

Workers must have a route to craft the crude tools needed to establish the first
specialists (the Ranger and the Blacksmith), and no profession may require its own product to
start; a trade may wait on another's product, as the copper trades wait on the Blacksmith
(owner, 2026-11-13).
Tool durability and repairs are deferred beyond the first equipment version.
Upgrades to a tool of another metal are not implemented. The tools are ordinary goods (doc 44).
The copper pick takes a fifth off the digging time, and since item quality (2026-11-22) each
copper tool's make moves its holder's work time by 5% a tier: the pick's digging, the saw's and
the chisel's crafting and the hoe's field work, so those three change nothing only at Standard
(doc 44, "Quality"; `DwarfAssets.tool_time_share`). The career map shows each tool's stock and
maker.

### Agent Fields

```gdscript
var profession: String = "base:profession:worker"   # current active profession key

var profession_experience: Dictionary = {           # raw task counts per profession key
    "base:profession:worker":      randi_range(0, 9),
    "base:profession:miner":       0,
    # ...one entry, starting at 0, for every profession in professions.json
}
```

Workers are initialised with a small random task count (0–9) so new arrivals aren't all identical level-1 dwarves. All specialist professions start at 0 until the dwarf actually practices them.

### Experience Level Derivation

Experience level is derived at runtime from the raw task count. Do not store the level — store only the count.

```gdscript
func get_experience_level(profession_key: String) -> int:
    var tasks := profession_experience.get(profession_key, 0)
    if tasks >= 10000: return 6   # also requires trait — check separately
    if tasks >= 2500:  return 5
    if tasks >= 500:   return 4
    if tasks >= 100:   return 3
    if tasks >= 10:    return 2
    return 1
```

### Experience Thresholds

| Level | Tasks Required (this level) | Cumulative Tasks |
|---|---|---|
| 1 | — (starting level) | 0 |
| 2 | 10 | 10 |
| 3 | 90 | 100 |
| 4 | 400 | 500 |
| 5 | 2,000 | 2,500 |
| 6 (planned) | 7,500 | 10,000 |

Level 6 remains planned and cannot be reached in the current Miner implementation.

### Work Speed Bonus

Four careers name a `work_speed_bonus_per_level` in professions.json, 0.05 each: the Miner on its digging (`DwarfAssets.mining_duration_multiplier`), and the Carpenter, the Stonemason and the Blacksmith on crafts from their own page (`DwarfAssets.craft_duration_multiplier`). The Ranger's and the Farmer's levels give other rewards: bigger catches, a new crop. The careers still planned use the planned 5% (see the planned profession table). The formula for primary task duration:

```
task_duration × (1.0 - (experience_level - 1) × work_speed_bonus_per_level)
```

At `work_speed_bonus_per_level: 0.05`, level 5 takes 20% less work time than level 1. The bonus applies only to the career's own work while the dwarf holds that career: a Miner's digging, a crafter's own page. A Miner's copper pick multiplies the result by its `dig_time` (0.8 at Standard make; doc 306), so a level-1 Miner needs 80% of a Worker's digging time and a level-5 Miner 64%; a tool's make moves its share by 5% of the time a tier (doc 44, "Quality"). Fallback work and Workers keep normal speed; Worker progression and level 6 remain planned.

### Recipe Gates (Brewer)

The planned recipes' Min Skill (`42_farming_brewing.md`) is a Brewer experience level. A Brewer at level N can perform any recipe with Min Skill ≤ N: level 1 brews Longbeard Ale, Mountain Cider and Pig Tail Cloth; level 2 adds Dark Stout and Sweet Mead; level 3 Grape Wine and Aged Dark Stout; level 4 Juniper Gin and Reserve Gin; level 5 Vintage Wine.

---

*Prev: [33_water_simulation.md](../30_simulation_systems/33_water_simulation.md) | Next: [42_farming_brewing.md](./42_farming_brewing.md)*

## Idle and step motion

An idle dwarf breathes, blinks and, from time to time, shifts its weight, looks around, scratches its head
or beard, or stretches (`DwarfIdleGesture`). The choice comes from the time and the dwarf, so nothing is
saved. A step up or down draws the feet planted on the real floors while the actor keeps its straight
line between waypoints (`DwarfStepPose`). Both are presentation only.

A carried load rocks against the stride, heavier loads lean the dwarf back, and a laden dwarf turns more
slowly so its goods do not swing (`DwarfMovement.LADEN_TURN`). Sitting and lying down are staged: feet
first and then the body when sitting, lowering before tipping over when lying down.

Sitting down and getting up take `seat_transition_seconds` (0.9, `idle` in `task_config.json`). Picking
from a bush, foraging and harvesting reach with one hand at a time, 1.7 s a reach, while the other waits
at the belt (`DwarfCarryPose.gather_loop`). A block's first mining swing opens from the ready pose, not
the strike, and still lands at contact (`DwarfWorkExecution._mine_phase`). All of it is drawn only:
nothing is saved and no job's time changes.
