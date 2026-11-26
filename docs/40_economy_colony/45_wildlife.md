# 45 — Wildlife

**The colony cat — 2026-11-22 (doc 321, step 1).** The colony has one pet, a cat that comes with the
flag. It is a species like the others, but it is not wild.
- **The species.** `data/animals/cat.json`: `"pet": true`, its three `looks` (below), the squash every look
  shares (`visual_pose`), a one-block footprint with two
  cells of clearance, `behavior` (it fears nothing; its hunger rises 0.03 an hour and its fatigue stands still),
  `settle.spot_radius` (where it first stands) and `wander` (its lowest behaviour's tuning). Its
  `feedback` is empty: it makes no sounds yet. The manager's scan of `data/animals/` leaves
  `cat_names.json` and `animal_words.json` out of the species.
- **Its looks (the owner, 2026-11-23: "implement all three cats, a new game start picks a random one").** A
  cat is a tabby, a ginger or a black cat: `looks` in `cat.json`, by code (`tabby`, `ginger`, `black`). Each
  look gives the name shown under the cat's own (`display_name`: "Ginger cat"), its three model parts (a body
  with its four legs, a head with its ears and eyes, a tail:
  `assets/models/animals/cat/<look>_<part>.glb`), its own joints (`visual_pose`: the head at the neck, the tail
  at its base) and its picture (`icon`, its head: `assets/ui/icons/cat_<look>.png`). Body and head keep the
  one-block footprint; only the tail hangs past the back, half a block at most.
  - **The seed picks.** `WildlifeManager.pet_look(world_seed, index)` gives a world the looks in an order of
    its own, and the cat that comes with the flag has the first. A new game's seed is new, so a new game
    brings one of the three: of 600 worlds, 208 a tabby, 213 a ginger and 179 a black cat (`CatTest`). `index`
    is for a later cat: no look comes twice before all have.
  - **A cat keeps its look.** `add_cat(id, cell, seed, name, look)` makes it in that look (`CatAgent.look`, set
    before it is built, never changed, saved); with none given, or one the game has not, it takes the world's
    first. The cat answers for itself: `kind_name()` (its look's name), `icon()` (its picture) and
    `look_definition()`.
  - **Its picture is its own.** Events (the hunger hint, a rise of the bond), the founding card, a chat's
    bubble (`"picture": "pet"` in `social.json`, which a deed carries as `pet_picture`) and the row on a
    dwarf's sheet show the colony's own cat. How to play, which a title screen can open, shows the ginger.
  - **Names.** `cat_names.json` has `names`, which any cat may have, and `look_names`, for one look alone (a
    ginger is not suggested Soot, nor a black cat Nutmeg; a name two looks may have is in both lists).
    `suggest_pet_name(world_seed, index, look)` draws from both in an order the seed picks, and none repeats
    before all have been drawn.
  - **A new look** is its three parts in `wildlife.mjs` (`cat/<look>_<part>`, in colours of its own,
    `cat:<look>_<role>` in `voxel_wildlife.json`), its head's icon in `icons.mjs` and its entry in `looks`.
    No script names a look.
- **Protected.** `GrazerAgent.is_pet()` reads the species' `pet`. The manager never names a pet prey
  (`prey_allowed`), refuses `remove_animal` for it whatever the cause (so a hunt records no pressure), and
  counts it in no population: those counts are by species id, and its record is in its own `cats` array of the
  `wildlife` save section, never `rabbits`. `spawn_pet(near, pet_name, seed_value)` makes the one cat, where
  `pet_spot(near)` finds standing room within `settle.spot_radius` of the flag, and a second call returns the
  cat it has; `pet()` is the cat, or null before the founding; `pets()` is every pet the colony has, in the
  order they came (one today; what Colony dwarves' Pets section lists); `WildlifeManager.find(tree)` finds the
  owner (its group is `WILDLIFE_GROUP`).
- **By design** (the plan the owner agreed, 2026-11-22): the cat gives happiness only, through the play thought
  and the night thought (doc 41, "Company"), and never changes work, so it cannot become a chore or an exploit.
  It never dies, leaves or breeds and its bond never falls, so there is nothing to neglect. Pet furniture and
  livestock are not opened by it (doc 62, "Pet beds").
- **It arrives with the flag.** `FlagPlacementController._place_flag` brings it after the Workers, in the
  look the world's seed gives (`pet_look()`; the founding card shows that cat, `pet_picture()`) and under the
  name the founding card's second field holds (doc 23); Events: "3 dwarves and Biscuit the cat have arrived
  with the flag." (`founded_with_cat`; the cat's name is a field). A flag that moves takes its home with it
  (`set_pet_home`). With no standing room near the flag there is no cat, and Events names only the dwarves.
- **What it does.** `CatAgent` runs `behaviors`, an ordered list of small components in
  `scripts/components/Cat*.gd` (no `class_name`; `CatBehavior` is the contract): each frame each answers
  `tick(cat, seconds, hours)` and the first to answer true has the cat, and the shared grazer's hops, support
  and falls carry on under them. `_make_behaviors` assembles the list, so a new behaviour is one line, tuned
  under a key of its own in `cat.json`. The order is eating (`CatFeeding`), company (`CatCompany`), lying
  beside its person's bed (`CatSleepBeside`) and the wander (`CatWander`). A behaviour moves the cat only through `is_free`, `hold`, `hop_to`,
  `hop_cells`, `step_toward`, `heading`, `is_rest_time`, `is_at_ease`, `appetite`, `feed` and `is_near`. `CatWander` is last: it strolls
  about home (`stay_within`, `home_pull`), sits and turns its head, and naps for 30 to 80 seconds, mostly in
  the rest hours (10 to 16 and 23 to 4). The cat never flees: `CatAgent.advance` passes the shared grazer no
  threats, and its `threat_radius` is 0. Its activities are the codes `wandering`, `sitting` and `napping`, with
  words in `animal_words.json`.
- **What it eats (doc 321, step 2).** Hunger is the shared grazer's number, 0 full to 1 starving, rising
  0.03 an hour (a day's food is about one fish, which takes off 0.6); it is hungry from 0.5 and famished from
  0.8 (`CatAgent.appetite()`, the card's Appetite row), it never kills, hurts or removes the cat, and it is
  capped at 1. `CatFeeding`, the first behaviour, tries three ways in the owner's order (`feeding.order`, each
  a `CatMeal` in its own file, tuned under its own key of `feeding`); a way that fails waits its own
  `retry_hours` and the next is tried. A way begins when the cat is at ease (`is_at_ease`: free, or only napping), so a hungry
  cat does not sleep through its dinner; a sit ends in seconds, and the company's hold ends when the cat wants none.
  - **A fish from storage, from hungry** (`CatFromStore`). A fish is a good whose `food.kind` is `food_kind`
    ("fish": the four fresh fish and dried fish). The cat looks for one within 40 blocks with the dwarves' own
    search and claim, not a copy: `StockpileManager.advance_material_quote` (a few microseconds a frame; its
    `max_distance` is the cat's radius, along the axes as the quote counts distance, and an older stack counts
    `route_margin_blocks` nearer, so it finishes a fish before it rots), `StorageComponent.reserve_portion`
    under a claim id no dwarf has (`CatFromStore.CLAIM`, -321: nothing resolves it to a dwarf or lists it as a
    hauler), a withdrawal stand beside the stack, and `take_portion`, which leaves the store for good.
    **It may always take one** (the owner's choice, 2026-11-26): however little food the colony holds, down to
    its last fish. The Colony page's Short line plays no part in it. It walks there on its own hops by
    `CatRoute`, an incremental A* over AnimalNavigation (the cat's two cells of clearance, never the dwarves'
    NavGrid), within twice the radius (`route.detour`) round walls and through doorways, leaning toward its
    goal (`route.greed`), a trip of 60 hops in `CatFeedingTest`. A stack with no stand it can reach is passed
    over, six at most. It eats four seconds, head down.
  - **Fishing, from famished, when the store has no fish it can reach** (`CatFishing`). The nearest bank
    within 24 blocks that it can stand on beside a generated water with fish left
    (`FishingSystem.water_of_spot`, never in a cave the colony has not found: Hard Rule 11); it sits about a
    minute (50 to 70 seconds), then
    `FishingSystem.draw_fish(water)` takes one fish's worth from that water's stock, saved as a catch is; a
    Fished-out water refuses and the way fails (doc 42 "Fishing"). A catch is eaten on the spot.
  - **Hunting, from famished** (`CatHunting`). A rabbit within 24 blocks or a duck on the bank, chased at a
    quick stride for at most 10 seconds and caught inside 1.2 blocks. The prey rules are the wolf's and the
    manager's own: `nearest_prey`, `prey_allowed` and `capture_prey` (which `_update_wolf_target` and
    `_try_capture` call too), over the cat's own prey table in `cat.json` (a rabbit with 40 left alive, a duck
    with 8; a meal takes off 0.6 and satisfies the cat 24 hours, in which it hunts no more, as a wolf is). A
    duck answers for itself with `can_be_caught_afoot()`: only `mode` "land". A catch is removed as
    "predation", which is never hunting pressure. The catch is eaten on the spot.
  - **Nothing works:** a hungry cat waits and sits. Famished for `hint_after_hours` (2) with no way working,
    Events says once for the spell: "Biscuit is hungry. A fish in storage would be welcome." (`cat_hungry`,
    the cat's icon, its place; `CatFeeding` posts the code, the words are in `event_log.json`). It is the one
    line, whatever food the colony holds, for a stored fish the cat can reach always feeds it. It does not play
    while it is hungry or a way holds it (`CatAgent.wants_company()`; `is_busy` on each behaviour); nothing
    hurts it.
  - **After a meal far from home** (beyond the species' `home_radius`) the cat walks back by a route, round
    walls and through doorways, until it is within `wander.stay_within`: its wander only drifts home, and a
    wall stops it (a cat that ate in a hall behind a wall would live there). It is held meanwhile (`is_busy`).
  - Its activities are the codes `seeking_fish`, `going_fishing`, `fishing`, `eating` and `stalking_rabbit` or
    `stalking_duck` (the code is the prey's own in `cat.json`), each with a pose in `CatAgent._meal_pose`. Its
    card shows the appetite under the activity: Fed, Hungry or Famished.
  - The searches are bounded: the store quote takes `store.search_usec` (300) a frame, and a route or a bank
    search looks at `route.per_tick` cells or `route.usec` microseconds a frame, whichever comes first, over
    at most `route.nodes` cells. A cell costs about forty microseconds.
- **Rooms.** A door piece has no collision (`collision_regions` is empty) and animal navigation knows nothing
  of rooms or privacy, so a cat walks through any doorway its two cells of clearance fit.
  `step_toward(goal, code, reach, budget)` routes round walls and through a doorway with the bounded search the
  wolf uses; `CatTest` walks the cat through a real door into a closed room.
- **Company (doc 321, step 3).** `CatCompany` (cat.json's `company`) sits above the wander in the list and
  is what dwarves play through (`CatAgent.company`; the dwarf's side is `DwarfPetPlay`, doc 41 "Company").
  A dwarf that sets out to play tells the cat (`welcome`); the cat sits where it is and faces the dwarf
  (`turn_toward`, at most `turn_rate` radians a second) for at most `wait_seconds`, then, as the dwarf comes
  (`begin_play`), holds still under the activity `being_petted` ("Being petted"), faces the dwarf and purrs in
  motion through `_pose`: a body bob, its head lifted to the dwarf above it and its tail up and curling (the
  numbers are `company.purr`; there are no sounds yet, see "Not yet" below). It lets go when the play ends
  (`finish_play`, the one place a play completes, which adds the play's bond points and gives back the dwarf's
  tier after them; `release` for a play that did not complete), when the dwarf is freed, when a dwarf has kept it waiting too long, or when its own
  `wants_company()` turns false, and then `hold("sitting", 0)` leaves the wander to choose. The cat is the
  dwarf's partner and is never claimed: it keeps a guest for each dwarf that comes, nothing is reserved, and
  nothing is saved (a loaded cat has none).
- **The bond (doc 321, step 4).** `CatAgent.bonds` (`CatBonds`, `cat.json`'s `bond`): each dwarf has 0 to 100
  points with the cat, by the dwarf's id, and they never fall. `add_bond(dwarf_id, reason)` is the one way to
  earn them: `play` is 5 (`CatCompany.finish_play`, a play that lasted) and `night` is 2
  (`DwarfCatSleep.wake`, a night with the cat beside the bed), and it gives back the dwarf's tier after them. The
  tiers are Acquaintance, Friend from 20 and Best friend from 60 (codes `acquaintance`, `friend`, `best_friend`,
  whose words are `bond` in `animal_words.json`). A rise to Friend or Best friend is an Events entry, once for
  each rise (`cat_friend`, `cat_best_friend`: "Biscuit and Hema are friends now."), in the colony kind with the
  cat's icon and Locate to the dwarf. The cat's **person** is the Friend or better with the most points; on a tie
  the one who reached those points first (`CatBonds` keeps the dwarves in the order each last gained points),
  and none while every bond is an Acquaintance's. A dwarf the colony no longer has stays in the bond and is left
  out of the card and Events.
- **Sleeping beside its person (doc 321, step 4).** `CatSleepBeside` (`cat.json`'s `sleep`) sits between the
  company and the wander. While the person is settling down to sleep, asleep or waking (the dwarf's
  `DwarfRestBehavior.lying_place()`, in a bed or on the ground) the cat sets off as soon as it is free or only
  napping (a hop or a sit finishes first) to a cell within `within` (2) blocks of the cells they lie over and
  within `near` (2) of the cell they wake on (so that it is near them when they wake; with no such cell, any
  within `within`), never a doorway or the dwarf's own cell: the nearest by the way it walks (`CatRoute`, within
  `radius` 40 blocks of where it begins), so it goes round walls and through a bedroom's doorway. It curls up there (`napping`, held a second at a time) and stays until they wake, when the wander has
  it again (there is no route home as after a meal: the wander's pull toward home takes it out of a bedroom
  by itself, slowly: in `CatBondTest` it was out of the room within two minutes). The trip is the activity `going_to_bed` ("Going to bed"). Eating and company come first in the list:
  a cat at its meal, or one a dwarf is playing with, is not drawn away, and goes when it is free. A hungry cat
  with no way to eat goes all the same, having nothing else to do. A bed it cannot reach (a shut room, another
  level) is looked for again after `retry_hours` (1). It is the dwarf that wakes with it near that gets the
  morning (doc 41, "Company"); only the person draws it, so another Friend's bed and an Acquaintance's do not.
  Nothing of it is saved: a loaded cat finds its person's bed afresh.
- **The card (doc 23).** The cat's card gives the title (its name), what kind of cat it is (its look's name) and
  who it likes best on the line under it ("Ginger cat", then "Ginger cat · likes Hema best", or "Ginger cat ·
  getting to know Hema" while the dwarf it knows best is only an Acquaintance), what it is doing, Follow, Locate and **Rename**. Its rows are Activity, Appetite, Its person
  ("None yet" until it has one) and Knows ("Hema · Best friend, Orgrim · Friend", the Friends before the
  Acquaintances, "Nobody yet"); the compact panel shows the line and the status, and the line's hover the list
  (`Knows: …`). Rename (`perform_explorer_action`, then `ObjectExplorerController.ask_name`) asks for a name in a
  small window with the settlement's rules (doc 23) and `rename_pet` applies it: the cat's `pet_name`, nothing else.
- **In Colony dwarves (doc 23, "The Pets section").** The window's Pets tab lists every pet, a row each, with a
  Details card for the selected one. What it shows is the pet's own: `pet_summary(cat)` gives its name, its
  kind, its picture, what it is doing, its appetite with the tag tone it is shown in, its person ("None yet"
  before it has one) with a note under the name (how well they know each other, or who it is getting to know),
  a line for who it likes best ("Likes Hema best", "Getting to know Hema", "Knows nobody yet") and each dwarf it
  knows as a name, a tier, a tone and a line ("Hema · Best friend"). The cat's explorer data carries the same
  summary as `pet`, which is how the section's card knows a pet is its to show. The tones (`appetite_tone`,
  `bond_tone`: fine, waiting or blocked) are tables in `animal_words.json` beside the words. `can_inspect(cat)`
  says whether the slice shows it, so the list can keep a hidden pet's row and switch its Locate off.
- **Saved** in `cats` as the shared animal state plus `pet` (its `name`, its `look`, its `bonds` and the optional
  keys behaviours add; SaveSnapshotValidator's `CAT`). A cat's name keeps the settlement's rules (3 to 24 letters).
  Its look is a code, and a cat saved in a look the game no longer has comes back in the world's own. The
  bonds are a list of `{dwarf, points}` in the order each dwarf last gained points, which is how a tie is settled
  the same way after a load (a save from before keeps none). Eating adds `satisfied_hours`, `famished_hours` and
  `hinted` (its hunger is the shared state's `hunger`); a trip, a claim, a route and a wait after a failure are
  never saved, so a cat restored mid-trip is an ordinary cat with its hunger, and a cat a load replaces gives its
  claim back (`let_go`). Lying beside a bed is its position and `napping`, which are saved.
- **Not yet:** sounds. The cat is silent, and its `feedback` is empty. The plan's fifth step, not built: a purr,
  and a short meow when the cat is selected or greets a dwarf, from real recordings (CLAUDE.md, "Sound
  workflow"); it is in `00_todo.md` ("A cat for the colony"), where more cats, by trade or events, wait too.
  Nothing else waits for the sounds.

**2026-10-15 — Duck body clearance (doc 197):** duck bodies reuse inclusive
raw-solid/placed-obstacle bounds across updates through AnimalNavigation's existing
bounded main-thread cache (`solid_bounds_clear`). Terrain edits, placed
occupancy changes, streamed chunks and world/registry resets invalidate affected
results, including footprints crossing tile seams. These entries share the
existing 128-tile/1,024-entry-per-tile limit with terrestrial navigation. They
remain separate from terrestrial air/support checks: swimming water is passable
and flight above terrain height still checks placed obstacles. Duck water levels,
hydraulic safety, surface results and canopy intersections keep their existing
live observation rules. Every duck continues to update and animate each active
frame, including offscreen. No behavior, population, save-schema or art changes.

**2026-10-15 — Arrival preparation (doc 193):** `DuckArrivalPreparation` spreads
duck habitat and flight preparation across main-thread frames. The event
director shares a soft 2 ms preparation budget; pending work does not consume a
candidate attempt. Transient work is discarded on load/expiry; saved seeds and
ordinals restart it. The final member entry still checks the live landing and
complete flight. Population caps, chance rolls, member spacing, clearances,
ordinary animal updates and the save format remain unchanged. Duck query reuse
is enabled only inside a synchronous preparation slice and cleared afterward.
Terrestrial searches and final entry checks remain synchronous.

**2026-10-14 — Duck water/clearance query reuse (doc 186):** DuckNavigation reuses
water samples, safe and unsafe surfaces, receiving levels and body clearance only
within one synchronous WildlifeManager update (`begin_update`/`end_update`). Keys
are whole columns and integer voxel bounds; fractional water levels are never
rounded to get a hit. The five maps share 4,096 entries (`MAX_QUERY_ENTRIES`);
reaching the limit empties them and reading carries on live. They are discarded
at the end, so fractional water levels remain live next update; initial
population queries stay live, and arrival preparation reuses queries only within
one slice (193 above). Raw solid bounds now also use the edit-invalidated cache
described in 197 above. The scope is safe only because nothing inside the update
loop changes terrain, water or placed obstacles, or yields: code that does must
close the scope (`end_update`) first. Callers treat returned sample dictionaries
as read-only. Saved-game duck CPU fell 19–20% and total wildlife CPU 13% in 186.
All 1,200 differential updates, 882 query comparisons, 11 fixtures and packaged
checks pass. Decisions, flight, animation, offscreen activity and saves are unchanged.
`DuckQueryReuseTest`, `DuckSolidBoundsTest` and `ArrivalPreparationTest` compare
the production scripts with frozen earlier copies in `docs/00_dev_roadmap/concepts/`,
so a deliberate change to duck movement, flights or arrival planning fails them.

**2026-10-14 — Navigation query reuse (doc 180):** AnimalNavigation caches raw
terrain identity and clearance/support results, rejected queries included, in
16×16-column tiles; keys include the species' footprint and height. Fractional
water is laid over the cached terrain live (`WaterManager.live_block`) and never
cached. Block edits, placed-occupancy changes and water level changes drop every
tile a changed box could touch, widened by the largest footprint queried so
bodies crossing a seam or corner go too; streamed chunks drop theirs through a
deferred notification. Water and occupancy-reset revisions, the world seed and
map readiness clear everything. At most 128 tiles (least recently used evicted)
of 1,024 entries each; a full tile empties on its next insertion. The cache is
main-thread only. Wildlife still advances every frame everywhere; needs,
travel, hunting, animation and saves keep their existing behavior. Later fresh-world
wildlife P95 falls from 29.4 to 5.9 ms. Ten fixtures, 392 navigation comparisons
and native packaged-save checks pass.

**Wolf size:** the chibi Hearthblock wolf is about 2.4 blocks to the ear tips
(doc 256). Its definition owns the visual
scale and the four-wide, three-high navigation clearance. Flat strides remain two
cells; terrace transitions span four cells with twice the duration. Capture reach,
needs and population rules are unchanged.

**Current scope — 2026-10-10:** rabbits, deer, wolves and ducks are live, including
scheduled terrestrial/aerial arrivals. Current saves require all four species'
arrays and initialization flags, and the colony cat's `cats` array (above). Older development saves are not migrated; the
historical milestone notes describe earlier formats, not compatibility promises.

**Art — Hearthblock (2026-10-21):** all four species are chibi Hearthblock animals
(doc 256), authored in
`tools/hearthblock/art/wildlife.mjs` and built by `tools/voxel_assets/wildlife.py`:
23 parts (rabbit 3, deer 6, wolf 5 and duck 9), and the colony cat's three looks of three parts each make 32. The duck has two folded-wing meshes
that show whenever it isn't flying. Each animal's joints are in its definition's
`visual_pose`, and its visual root squashes and stretches (`GrazerAgent._squash_stretch`,
amount in `visual_pose.squash`). Needs, predation, navigation, arrivals and saves keep
the contracts below.

## Rabbit pilot — live 2026-10-09

The player approved rabbits first, with gentle animal hunger and sleep, then
deer and wolves. Needs create visible behavior without starvation damage. Wolf
captures now remove prey, with protected minimum populations. Scheduled rabbit
arrivals shipped subsequently in milestone 94; the reserve floors remain intact.

- Up to 48 rabbits start on seeded, dry grassy lowlands (ground below Y44),
  at least 24 blocks apart, with at least two legal exits. Small scheduled edge
  arrivals can later settle up to that cap. No breeding, domestication, player
  hunting or loot yet. Wolves can hunt prey above
  the protected population minimum described below.
- Rabbits explore near their starting area, hop over one-block terraces and
  graze ground vegetation. Surface grass and surface dirt provide forage in all
  seasons. Grazing neither edits blocks nor harvests shrubs, flowers or crops.
- Appetite increases by 0.055 per game hour. At 0.48 a rabbit seeks food;
  six seconds of uninterrupted grazing relieves 0.55. Interrupted meals give
  no benefit. Feeding is occasional, not a constant food emergency.
- Fatigue also increases by 0.055 per game hour. Rabbits prefer naps during
  10:00–16:00 and 23:00–04:00, offset by up to an hour per animal. A tired rabbit
  prefers adjacent cover before settling; exhaustion can trigger sleep outside
  those windows. Sleep restores 0.36 per game hour until fatigue reaches 0.08.
- A dwarf within seven blocks interrupts feeding or sleep. Rabbits hop away at
  twice their ordinary speed, with an eleven-block safe distance and four calm
  seconds before normal behavior resumes. Dwarves do not chase them.
- WorldClock pause and speed apply to movement, needs and animation. All animals
  continue to simulate off screen; slicing only changes visibility.

## Ownership and navigation

`WildlifeManager` is a scene owner alongside DwarfDirector and CraftingManager.
It alone loads the species files in `data/animals/` (rabbit, deer, wolf, duck and the cat), loads their
shared model parts, and owns generation, inspection and the `wildlife` save
section. `GrazerAgent` owns common needs, decisions, terrain support and saved
state; `RabbitAgent` supplies the original rabbit model/poses, while `DeerAgent`
supplies articulated deer poses and herd steering. WolfAgent reuses common
movement/rest but replaces grazing decisions with bounded pursuit. The manager
owns prey claims and commits capture and meal together. DuckAgent supplies
water/land/air motion through DuckNavigation; DuckPopulation plans safe flocks
and aerial arrivals. Flight checks query nearby tree canopies from
SurfaceFloraSpawner as well as terrain and placed obstacles. No additional
global classes or autoloads are registered.

**What an animal is doing is a code.** An animal's `activity` (`grazing`,
`seeking_shelter`) and its arrival's `status` (`settled`) are codes, not the words shown.
The agents, the sound profiles (`required_activity` in `work_feedback.json`), saves and
tests all read the code.
- `WildlifeManager.words_of()` is the one place that turns a code into words, for the
  inspector's Activity and Arrival rows and the compact panel's line.
- The words are in `data/animals/animal_words.json`, one table for activities and one for
  arrivals. The manager reads it by name and leaves it out of the species files.
- A new activity needs its line there. A code with no words is reported as an error and
  shown as the code, and `DeerWildlifeTest` fails on any code the animal scripts name
  without words.

`AnimalNavigation` reads live WorldData chunks with generated-data fallback and
PlacedEntityRegistry occupancy. Rabbits require a 1×1 footprint with two empty
cells, use cardinal local hops and cannot use ladders, water or cliffs. Step-up
movement rises before crossing the edge; descent crosses before dropping.
Every active hop is revalidated. Removed support causes a visible vertical fall;
new construction can displace a rabbit into an immediately open adjacent cell.
Dwarf NavGrid retains its three-cell clearance and existing route behavior.

Cliff passes ([doc 43](43_mining_materials.md), "Cliff passes") are ground like any other
and changed no animal rule. A pass's treads are one column deep, so a rabbit can climb one,
while a deer, which needs level footing two columns square, and a wolf, which needs four,
cannot. Arrivals still settle on the shelf they enter.

Deer require a complete 2×2 supported footprint and four empty cells above it.
Cardinal strides move two cells; both endpoint footprints cover the full sweep,
including overhead space when stepping up. This conservative rule keeps deer
away from narrow ledges, gaps and low ceilings. Deer check other deer positions
and reserved stride destinations before moving. They do not reserve dwarf work
cells or use dwarf navigation.
Grazing also checks the extra row reached by the lowered muzzle and stops if
that space becomes obstructed or loses support.

Ordinary movement uses local wandering and escape steering. Arrivals follow a
prevalidated edge-to-inland route before beginning ordinary wandering.
A boxed-in rabbit may wait; it receives no starvation damage. Wolf pursuit uses
bounded best-first searches of at most 64 nodes per stride. Dens and long-range
food searches remain future work.

## Presentation and persistence

Three Hearthblock voxel GLBs (body, head, ears), authored in
`tools/hearthblock/art/wildlife.mjs`, use world units and root scale 1. The chibi
rabbit fits one block front to back and side to side and stands 1.5 blocks tall,
with a cream muzzle, paws and tail, a brown coat and pink inner ears. Head bobbing,
ear movement, a crouched sleeping pose and hopping animate without a skeleton.
Existing world lighting shades the models.

Click a rabbit to open the compact panel beside the dock
([23](../20_player_interface/23_user_interface.md#object-selection-implemented-2026-10-04)): a live portrait, what it is doing and its
description, with Follow and Locate. Concealed caves and hidden slice levels never expose rabbit
selection. Wildlife does not discover caves.

Quiet rabbit audio shipped in doc 91. Explicit selection (the
`on_explorer_selected` provider callback, never an inspector refresh) plays a short
recorded nibble/tooth cue even while paused, with three variations, one voice, a
twenty-four-block range and a shared 0.75-second real-time click cooldown. Grazing
emits two recorded chewing phrases, at 8% and 52% of the existing meal animation. It
has three variations, a fourteen-block audible radius, zoom attenuation (silent past
zoom 56) and a two-voice cap. WildlifeManager derives these cues from crossings of the
existing meal progress: a stalled frame plays one cue, and panning, pausing or
restoring never replays missed ones. Game speed changes cue timing, never sample
pitch. Sleeping has no ambient sound. Grazing playback pauses with simulation and
stops if the rabbit flees, becomes hidden, is removed or the scene changes.
These rabbit cues consume only cosmetic RNG, never animal RNG, and create no
save fields. Ducks instead save their behavior's quack timer; playback variation
still uses cosmetic RNG.

Wildlife sounds are prepared by `tools/generate_<species>_audio.py`. Duck splashes
use three separate excerpts of vero.marengere's CC0 lake-water splash recording
as foley; the source does not claim recorded ducks. The duck generator delegates
these 0.58/0.64/0.70-second mono 48 kHz cues to `generate_water_audio.py`.
Their 0.32 peak cap retains headroom; average levels are 6.4–12.3 dB below the old
synthetic splashes because the recordings have stronger transients and quieter
tails. Existing quacks and playback rules are unchanged. Rabbit selection and grazing use six different
excerpts of davi-sh's CC0 recording of a European rabbit eating cucumber: short
nibble fragments for selection and longer chewing phrases as grazing foley.
Duck quacks use three distinct
excerpts of gibarroule's CC0 field recording. Wolf howls use Paresh's CC0 recording
of wolves at Wolf Haven International; wolf selection and eating use recorded dog
sniffing and chewing as canine foley, not recordings of wolves. Deer selection
uses three actual deer calls from msantoro11's CC0 nature-park recording; deer
grazing uses gibarroule's CC0 horse grass-chewing recording as herbivore foley.
Source masters, licenses and edit provenance live in
`tools/audio_sources/duck_quack/`, `tools/audio_sources/wolf/`,
`tools/audio_sources/deer/`, `tools/audio_sources/rabbit/` and
`tools/audio_sources/water/`. Each recorded bank rebuilds offline from its masters.
WorkFeedback plays them through per-kind profiles in
`data/audio/work_feedback.json` (doc 13, `WorkFeedback`). Each species' `feedback`
section names its sounds and meal cue fractions.

Save priority 65 restores the entire population after dwarves and before the
camera/slice. Identity, current/home/target cells, position, yaw, appetite,
fatigue, activity, timers, hop progress and pose phase survive. The activity and an
arrival's status are saved as their codes; SaveSnapshotValidator refuses a save that
holds the shown words instead (`state_code`). Each rabbit's
64-bit RNG state is stored as text to avoid JSON numeric precision loss. Saving
is observational. An initialized empty population is not reseeded on load;
it can receive future scheduled arrivals. The `wildlife` owner and all current
species fields are required by SaveSnapshotValidator before restoration.

## Deer — live 2026-10-09

- Up to eighteen deer spawn as six groups of three on connected dry grass below
  Y44. Group origins are at least 96 blocks apart; members start four blocks
  apart within an eight-block patch. Seeded identity and membership are stable.
- Gentle local steering brings wandering members toward their group beyond a
  six-block cohesion radius. Escape takes priority over cohesion. This is loose
  grouping, not coordinated migration or long-distance herd pathfinding.
- Appetite rises by 0.045 per hour; threshold 0.48 triggers eight seconds of
  ground grazing, relieving 0.55. Fatigue rises by 0.05 per hour, with the same
  preferred rest windows as rabbits and recovery of 0.34 per hour. Ground
  vegetation remains unlimited; berries and farms are untouched.
- Dwarves within ten blocks interrupt meals/rest. Deer flee at roughly 5.9
  blocks/second versus ordinary strides at 1.9, seeking sixteen blocks of
  separation and five calm seconds. Wolves also trigger escape and can capture
  deer; deer do not attack.
- Six voxel parts form an antlered deer, with four animated instances of the
  leg mesh. Neck and head joints lower the muzzle for grazing; rest lowers the
  body and folds legs. The first model has no sex, age or seasonal coat variants.
- Three recorded deer selection calls and three recorded grass-chewing cues
  (horse foley) share WorkFeedback's existing
  bus/pool. Selection has a 0.85-second cooldown; two graze cues occur at 10% and
  55% of the meal, with an eighteen-block radius and two-voice cap. Pause, zoom,
  visibility and source cleanup follow the rabbit rules. Sleeping is silent.
- The compact panel's status line includes the herd size, with Follow and Locate.
  Ducks show their flock size and wolves their hunting state the same way.
- The required `deer` array and `deer_initialized` flag share the `wildlife` save
  section with the rabbit records; restore reads every flag directly, with no
  fallback for saves made before a species existed. Each deer saves its herd ID in addition
  to the common state. Explicitly saved empty deer populations are not reseeded but can
  receive future scheduled arrivals.

## Wolves — live 2026-10-09

- Four wolves start on dry supported lowland grass, at least 128 blocks apart
  and 18–36 blocks from original seed-derived prey habitats. Their initial
  appetite ranges from 0.45 to 0.72, allowing some early hunts.
- Appetite rises by 0.012 per game hour. A wolf can acquire prey only at 0.6 or
  above, outside its satisfaction/retry period and while awake and calm. It
  chooses nearby unclaimed rabbits/deer within forty blocks and line of sight.
- Pursuit uses a 4×4 footprint with three-cell clearance, cardinal strides and
  bounded local routing. Two-cell flat hunting strides take 0.28 seconds;
  four-cell terrace strides take 0.56 seconds. After twelve seconds,
  a lost/distant target, fatigue, or a blocked route, the wolf gives up and waits
  a game hour before another attempt. A dwarf within eight blocks interrupts
  hunting/eating; wolves retreat and never attack colonists.
- All rabbits/deer treat nearby wolves as threats, including during feeding and
  sleep. A capture requires close contact (1.6 blocks), nearly equal elevation,
  clear intervening voxels and continuous floor support. Every intersected
  contact voxel is checked, including narrow corner intersections.
- Captures are non-graphic: the prey disappears and the wolf pauses to eat for
  nine seconds. The owner removes the prey and credits that one meal atomically.
  Rabbit meals relieve 0.75 appetite and prevent another hunt for 36 game hours;
  deer relieve 1.0 and prevent hunting for 72 hours. Interrupting the eating pose
  keeps this credit, avoiding replacement kills. No corpse items or loot spawn.
- Predation stops at 32 rabbits or 12 deer. These configurable reserve floors
  are deliberate pilot balance, not a breeding or replenishment simulation.
  Scarce prey causes a search delay; wolves never take starvation damage.
- Fatigue rises by 0.04 per hour, sleep restores 0.3 per hour, and wolves prefer
  rest between 08:00 and 17:00 with the common per-animal time offset. Exhaustion
  can end a hunt and trigger rest outside that window.
- Original grey voxel art animates walking/running, head/ears/tail, eating and
  folded rest. Three recorded canine selection cues and three eating phrases reuse the
  Work bus. Eating cues occur at 12% and 58%, audible nearby with an eighteen-
  block range. Sleep has no ambient audio; selection can play while paused.
- Selection uses distinct dog sniff/snort excerpts (jedg); eating uses distinct
  dog chewing excerpts (16FVolejnikovaA). All are CC0. The three howls are separate
  excerpts of Paresh's real wolf pack recording, so more than one wolf may be
  audible. Sources retain natural pitch and timing, with light filtering and edge
  fades. Source RMS levels target the previous bank, allowing peaks up to 0.60 to
  retain recorded transients. Selection/eating remain mono 48 kHz; howls remain
  mono 22.05 kHz. Runtime cooldowns, distance/zoom attenuation and howl eligibility
  are unchanged. Both `generate_wolf_audio.py` and the wolf branch in
  `generate_environment_details.py` use the same recorded howl preparation.
- The inspector shows activity, needs, diet and hunting/satisfaction status.
- `wolves` and `wolf_initialized` are required in the `wildlife` save section.
  Target ID, pursuit time, retry/satisfaction hours and common state persist.
  Target nodes are rebound by ID; stale targets are abandoned without a meal.
  Consumed prey remains absent on load. Explicitly empty wolf populations are not
  reseeded but can receive future eligible arrivals.

## Planned food connections

Berry nibbling and crop theft remain separate work. Existing shrubs represent a
whole seasonal crop; a future nibble needs partial-yield accounting, a small
per-plant loss cap, reservation handling and saved seasonal consumption. The
plant should survive and ordinary vegetation should remain reliable food.

## Scheduled rabbit arrivals — live 2026-10-09

WorldEventDirector schedules 1–4-member opportunities every 1.5–3 game days,
independent of kills and population. Seasonal chance, the 48-rabbit cap, local
recent hunting pressure, nearby dwarves and suitable connected habitat can
prevent entry. Opportunities expire rather than accumulate. Rabbits enter one
at a time through a live validated boundary route and travel at least 32 blocks
inland, retaining fleeing, feeding and sleep. Inspector and Follow expose the
journey; its progress and pending group members survive saves without duplicates.
Tuning is in `data/world_events/arrivals.json`.

- **Route.** `EdgeArrivalPlanner` starts at a seeded cell on a real map edge, which
  must be dry, supported lowland grass. A bounded best-first search (`route_nodes`)
  must reach a connected grass patch (`habitat_cells` within `habitat_radius`) at
  least `inland_depth` blocks from every edge. Every cell stays clear of hunting
  pressure and `dwarf_distance` from dwarves, and the home keeps `settlement_spacing`
  (16 blocks for rabbits) from the species' existing homes. The cap counts animals
  still travelling and shrinks a group to the room left.
- **Entry.** Members enter `member_seconds` apart (1.5 s for rabbits), waiting while
  another animal stands within two blocks of the entry or its body or reserved stride
  overlaps it. Before each member the whole corridor, the home's habitat and the cap
  are checked again; a new wall, mine, building, water or danger cancels the members
  still waiting. Nothing is teleported inland.
- **Journey.** The animal walks its saved route with fleeing, feeding and sleep taking
  priority, and rejoins it through legal local hops after being pushed off. After
  `blocked_seconds` (30) blocked in total the journey is interrupted and ordinary
  wandering resumes toward its home; a failed journey never teleports or removes the
  animal. The compact panel's status reads Travelling inland, Settled or Journey
  interrupted (the codes `travelling_inland`, `settled` and `journey_interrupted`; a duck
  flying in is `flying_inland`).

Player hunting will be the Ranger's work (doc 292, which renamed the Hunter when it took
fishing); there are no trapping
grounds (owner, 2026-10-23). The existing wolf prey floors remain unchanged. The
scheduler, provider contract, hunting pressure and saves are in
[51 — Visitors](../50_world_events/51_visitors.md#implementation-status--2026-10-10).

**Hit points (2026-10-31).** From the owner: animals get hit points only, which will decide
when a hunt kills them. `hit_points` in each species file, read by WildlifeManager: rabbit
10, duck 8, deer 40, wolf 60, in the one health model dwarves and doors share (doc 41,
"Health"). The compact panel shows them on its badge beside a red heart, with "Healthy · 40
hit points" on hover and in a Health row. Nothing hurts an animal yet, so nothing is saved.
The colony's cat has no `hit_points` and shows no heart and no Health row (`WildlifeManager`
adds them only for a species that has the number). It is never hunted, hurt or removed (the
cat's section, "Protected"); when blows arrive with the Ranger's hunting, keep the cat out of
them.
Planned with the Ranger's hunting:
- a spear blow might do about 15: one for a rabbit, three for a deer;
- blows wear hit points down, and a struck animal flees as it does today;
- at 0 the animal dies (corpse resources are a separate decision);
- a wounded animal heals to full over about a game day and saves its hit points while hurt;
- wolf captures stay as they are: instant and atomic, with the prey floors kept.
- each animal brought down gives the Ranger experience, worth more than a catch since animals
  are fewer;
- Agility, the Ranger's second stat, counts in the aim.

## Deer and wolf arrivals — live 2026-10-09

Deer opportunities bring 2–4 members every 3–5.25 days, capped at 18. Each group
has one saved herd identity and separate connected homes at least four blocks
apart, at least 40 blocks inland. Wolf opportunities bring 1–2 every 5.25–9 days,
capped at four, with destinations at least 48 blocks inland. Both retain seasonal
chance, local hunting-pressure avoidance, expiry and the no-compensation rule.

All wide routes and entry spacing use full species footprints and clearance: the
entry check covers live bodies and reserved stride destinations, corner overlaps
included, and every footprint column of a home stands on grass. Each member gets
its own saved route to a home found from the accepted one, within `habitat_radius`
(8), `member_spacing` (4) apart and off the incoming route. Routes are sent
furthest home first, so no later member walks through a settled one. A deer group
shares the herd ID `herd:<group id>`. Deer homes keep 48 blocks from other deer
homes and wolf homes 96 (`settlement_spacing`); members enter 2.5 s (deer) and 3 s
(wolves) apart.

Wolves require five surplus prey per total living wolf above the existing
32-rabbit/12-deer reserve floors, plus two eligible prey within 64 blocks of
each destination. Food is rechecked before each entry: if prey has died or moved
away the waiting members are cancelled, while wolves already on the map stay
ordinary animals. The counts do not promise a successful hunt. New wolves enter
content (appetite `initial_hunger`, 0.35) and cannot choose prey until their journey
ends, settled or interrupted; they still flee dwarves and sleep. A pair travels
together but does not hunt as a pack. Pending routes, members, herd identity and
movement survive current saves. Newly configured event definitions receive delayed
opportunities; this does not bypass validation of the current wildlife format.

Pack coordination, breeding, corpse resources,
player hunting, domestication and wolf/colonist combat remain separate decisions.

## Ducks — live 2026-10-10

Three seeded flocks of 2–4 ducks occupy calm water near grass/dirt shores.
They swim at the live water level, walk onto reachable banks, forage, preen,
rest and flee dwarves/wolves. Short flights allow escape and relocation, including
to dry shores when tired. Waterfall approaches and cave water are excluded.
Air routes check real terrain, occupied cells and tree canopy bounds both when
planned and while moving. This does not change dwarf or terrestrial-animal paths.
Streamed trees retain their scatter-origin column ownership even when jitter
places them across a chunk boundary. Felling removes them from that owning list;
flight queries skip freed or queued-for-deletion nodes before typed access.
`DuckWildlifeTest` covers both boundary-crossing felling and a stale freed entry.

Calm water is judged from hydraulic levels and outlets (`DuckNavigation.calm_water`:
no level step above `max_water_step` and no drop to a lower outlet within
`waterfall_margin` columns), never from the water renderer's current telemetry. The
first flock is sought on the river, with lakes and tarns as the fallback. A flight
sweeps the body radius through its launch and landing sections, where the wings stay
folded, and the full wingspan (`flight_radius`) in cruise. A path blocked mid-air
stops short of contact and the duck replans. Water drained or made unsafe under a
duck sends it flying or, with no flight found, down to the exposed floor; it never
floats or teleports.

Male/female voxel art has articulated wings, heads and feet; wakes, splashes and
quiet recorded quacks use existing water/world presentation and Work audio.
The three quacks are separate natural performances, trimmed to 0.37–0.41 seconds,
lightly filtered and faded, with RMS near -26.4 dBFS and a 0.32 peak ceiling.
Selection and ambient calls share this bank; cooldowns and runtime pitch variation
remain owned by WorkFeedback. The grazing mapping names the same bank, but the duck
has no grazing cue fractions, so it does not add separate meal calls.
The inspector and Follow work while walking, swimming or flying. Airborne state,
needs, group identity and RNG survive current saves, including pending arrivals.
Each duck also saves its flock, sex, mode (water, land, air), step origin, flight
waypoints and cursor, and its takeoff, next-flight, shore and quack timers.
SaveSnapshotValidator rejects malformed duck states and duck arrival routes before
restoring; wakes and splashes are cosmetic and rebuilt.
New 2–5-member aerial opportunities every 3–5.25 days share the event director's
seasonal/habitat/pressure gates and a population cap of 16. A group picks a habitat
by the seeded-flock rules, at least `settlement_spacing` (24) from existing ducks and
clear of dwarves and hunting pressure, and enters at the nearest map edge, 16 blocks
above the higher of that edge's ground and the landing. Each member's saved route is
only its entry and landing cell: entry
rechecks the cap, the landing water and spacing, then plans the complete flight again
live. A flock shares `flock:<group id>`; the panel shows Flying inland until it lands.

No eggs, breeding, domestication or duck predation is added. Wildlife water
interaction is observational: ducks never create/remove water or vegetation.
