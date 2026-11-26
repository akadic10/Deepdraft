# 13 — Architecture

**Controller helpers (2026-10-22, doc 258 step 8):** `MiningDesignationController`
and `FurniturePlacementController` keep their tool state, piece/zone tables, save
sections and public API, and preload helper scripts from `scripts/components/`
(no `class_name`, no autoload). Mining: `MiningZoneOverlay` (preview, zone overlays,
rulers, mesh builders, visual cuts), `MiningZoneWork` (leases, block work and
execution, drops, DEV mine) and `MiningZoneWindow` (zone window, hint callout).
Furniture: `FurniturePlacementRules` (placement reasons, footprints, wall mounts,
visual bounds), `FurnitureGhostVisuals` (cursor ghost, hint label, materials, model
instancing) and `FurnitureWindow` (click-select, the ghost/installed window and the
object-explorer provider; the controller forwards `pick_explorer_object`,
`get_explorer_bounds`, `get_explorer_data` and `perform_explorer_action`). Helpers
share the owner's tables by reference and otherwise use its public methods, never
its private members.

**No save migration (2026-10-22):** SaveManager doesn't migrate removed content.
A save that names furniture, items or blocks the game no longer defines fails
validation and won't load. This follows the no-backward-compatibility rule in
CLAUDE.md. The retirement migration from 234 and 251, and
`data/content_retirements.json`, were deleted.

**Underground inspection ownership (2026-10-17, 210):** `XrayController` is
scene-owned, wired to the renderer, slice controller, dock and placement tools.
`XrayGeometry` builds presentation geometry from `InteriorTracker`, which owns
discovered air and construction invalidation. The camera temporarily selects
inspection layer 19; terrain remains a shadow caster and simulation source.
Existing slice save state remains authoritative; X-ray/reference state is
transient. JSON tuning uses UIRegistry's existing time/slice definitions (the `xray`
section of `data/ui/time_slice.json`). The view is in doc 23 ("Underground X-ray") and
its rendering in doc 24.

**Loading presentation (2026-10-17, 206):** scene-owned `WorldLoadingScreen`
gates first startup and reloaded scenes on full terrain, water, light and scenery
readiness. Its CanvasLayer hides gameplay UI and blocks input. WorldClock holds
transient owner-keyed loading pauses separately from the saved player preference;
generation and presentation queues keep running. Reveal/teardown release the hold
(see `WorldClock` below). UIRegistry owns the loading screen JSON. No new autoload or
global class. The gate's conditions and the art's crop are in doc 23 ("Panoramic
loading").

**Food and dining (2026-10-12, 131):** per-dwarf `DwarfFoodBehavior` orchestrates
storage-first meals. `DwarfForaging` uses SurfaceDetailManager's transient crop
claims, saved harvest work and shared crop commit. `DwarfDining` uses furniture
seat/table claims and authored access/clearance; neither helper posts public jobs.
`DwarfMood` derives hunger effects and saves one dining outcome/timer.
`DwarfWorkExecution` applies labor speed and adjusts supervisor estimates.
`DwarfMealVisual` presents the item-owned serving palette without inventory;
EventLog's food warning presents actual failed food searches. TaskManager owns tuning;
ItemDropManager answers edible-item queries from `ContentRegistry` item definitions.

**Settlement flag ownership (2026-10-12, 133):** the founding controller owns
only the first-placement flow and founded/last-anchor history. Furniture owns
the installed flag, occupancy and Move plans through its JSON definition.
Furniture installation signals update the settlement anchor; physical flag
restoration happens only through furniture/item/cargo owners, never the founding
history section. `FlagPlacementController` hears `furniture_installed` for
`base:furniture:settlement_flag` and passes the cell to
`DwarfDirector.set_settlement_anchor`. Its `settlement_flag` section (priority 20)
saves `founded`, the last installed `cell`, the settlement's `name` and `founded_day`,
and restores the anchor without making a flag. An installed flag or a plan restores with furniture (40), and a packed flag
with the loose, stored or carried goods, so a load during a Move never makes a second
flag. `data/furniture/settlement_flag.json` gives the banner a 1×1×3 occupancy box.

**Furniture Move (2026-10-12):** scene-owned `FurniturePlacementController`
owns the `FurnitureMoves` settings/identity ledger and its required save fields.
`FurnitureMovePlan` extends the ordinary fetch/build component for packer
continuation. Installed furniture remains the UNINSTALL source; items/storage/
dwarves remain the sole owners of physical goods. No new autoload or global
class is introduced (doc 132).
- Confirming a destination gives the Move an id, `furniture_move:<serial>`, marks the
  source for UNINSTALL and has the destination plan reserve the packed item by that
  id. Packing drops the exact item at the source with the id as its instance id.
- The ledger is not inventory: it keeps the bed owner until the item is installed,
  even if the destination is cancelled after packing. A newer assignment of that
  dwarf to another bed wins. A blocked destination keeps the plan and the item.
- Saves need `furniture.moves` (`next_id`, `records`), and destination plans save
  `move_id`. Claims rebuild before loose items and cargo restore. Validation rejects
  missing or duplicate sources, items and destinations.

**Structural construction (2026-10-12):** `BlockRegistry` loads
`data/construction/blocks.json`, and since 2026-10-26 (doc 275) Build's materials and the
woods logs are built from in `data/construction/materials.json`. Scene-owned
`ConstructionController` owns
unfinished areas, preview meshes and the `construction` save section
(priority 15). Since 2026-10-17, preloaded `ConstructionMaterials` extends normal
storage hauling for a project-owned temporary crate, while `ConstructionWork`
uses a work-only branch of the furniture fetch contract for retained per-block
hammering. Saved orders always include their construction kind and total blocks, and
optionally the crate location and actual staged materials; a log order also names its wood
and each cell's direction (doc 275). A placed blueprint's order (doc 276) also saves its name
and, when it needs more than one good, each good's total blocks; a block of another material
than the order's names its own kind and wood. A Replace plan (doc 285) also saves `replace`;
the blocks it swaps are ordinary terrain edits. The save catalogs give each construction kind's
good, so staged goods are checked against their own blocks. Runtime claims/routes rebuild. ColonyInventory includes staged
stock as reserved, never available to other consumers. No new autoload or
global class is introduced. `WorldData` holds solidity; the existing mining,
navigation, room and terrain-lighting systems consume it. A restored crate is placed
again only after loading finishes, so furniture and storage are back first, and scene
teardown cancels orders without refunding stone into the dying scene (roadmaps 127
and 205).

## Global Autoload Singletons

**Water (2026-10-10):** `WaterManager`, after WorldGenerator, owns live finite water
and analytic soil moisture. WorldGenerator owns `water.json`; WaterFlow and
SoilMoisture are pure preloaded components. WaterRenderer, MoistureRenderer and
WaterSound are scene-owned presentation. WorldData exposes `get_terrain_block`
(raw, generated fallback) and `get_live_block` (including current water). The
`water` save owner restores at priority 11, after SaveManager restores final terrain. New
planting/navigation avoid standing water; existing plants are not flood-damaged.

**Item permissions and water stones (2026-10-10, 110):** `ItemPermission` supplies
the shared allowed predicate, a small helper rather than an inventory owner. Loose
and carried goods own the `disallowed` flag as node metadata and save it with their
owner; stored stacks keep it false, as stored goods are always available stock
(deposit and restore clear it). Selection, reservation, withdrawal and
pickup/commit boundaries enforce it.
`WaterManager.stones` owns persistent source/drain identities, placement state,
head limits and packing progress. `WaterStones` renders the placed forms and owns
`WaterStonePacking` work sources (UNINSTALL). Furniture plans reuse FETCH_BUILD
to deliver exact inactive packed items; completion activates the same identity
at its new location. Loose nodes, cargo and storage stacks own the packed form,
and each stone identity has exactly one physical owner. No new global or separate
inventory owner.


**Ladders (2026-10-09):** FurniturePlacementController owns a scene child
`LadderSystem` and reads furniture definitions from `ContentRegistry`. The child owns
section plans, installed routes, inspector actions and save section `ladders`
(restore priority 41). Two non-global work components reuse FETCH_BUILD and
UNINSTALL. NavGrid owns explicit rung connections; DwarfAgent owns climbing
presentation and evacuation. No autoload or global class was added (roadmap 86).
The log bridge's `BridgeSystem` sibling and its `bridges` save section were retired
on 2026-10-27; rivers are crossed on built logs (doc 32, "River crossings").

**First steps (2026-11-22, 319):** `FirstSteps` is a scene node beside the controllers
(`scenes/main/debug_world.tscn`; exports for the dock, the camera, the flora spawner and the
surface details), not an autoload. It reads `data/guide/first_steps.json`, asks the live
colony its facts through `GuideFacts` (flag, tasks, goods, furniture, craft orders, storage
zones: all public answers) and the pure `FirstStepRules`, draws `FirstStepsCard` and
`GuideRing` on a layer of its own, and says a step done through `EventLog`. Progress is the
colony's: it is a `save_state_owner` (section `first_steps`: the steps ticked and whether the
card's ✕ hid it), so every new world starts the card again and nothing is kept in the player's
own files (the owner's choice of 2026-11-26). The one setting it follows, Interface → First
steps, is `VideoSettings`' and only means never.
`TaskManager.open_count(type)` counts a type's tasks that still have work left.
`GuideTips` (doc 319 step 2) is its sibling scene node (`data/guide/tips.json`), asking the same facts
and showing a tip as a toast (`DockUI.show_tip`) once in each colony: what a colony has been told
is its save's `tips` section. The two share `GuideFacts`, `FirstStepRules`, `GuidePoint` (the
pictures of the buttons a point names) and `GuideRing.aim`; Interface → Tips is `VideoSettings`' too.

The following Autoloads are registered in **Project Settings → Autoload** (`project.godot` `[autoload]`) and are available globally via their node names. They are loaded in the exact order below; later autoloads may depend on earlier ones.

> **Registration:** The agent may register these autoloads directly by editing the `[autoload]` section of `project.godot` (see File Ownership Rules in `CLAUDE.md`). Preserve the load order exactly as listed.

Load order (matches `project.godot` `[autoload]` as of 2026-11-22):

```
CraftMaterials
ItemQuality
SurfaceDetailRegistry
ContentRegistry
BlockRegistry
WorldClock
WorkFeedback
WorldData
WorldGenerator
WaterManager
PlacedEntityRegistry
NavGrid
TaskManager
InteriorTracker
RoomManager
StockpileManager
UIRegistry
BlueprintLibrary
SkyController
WeatherManager
DwarfAssets
EventLog
ColonyJournal
SaveManager
AmbientAudio
VideoSettings
GameMenu
```

**`GameMenu`** (`scripts/ui/GameMenu.gd`, doc 23 "The game menu, saving and loading") is the one
presentation autoload, for three reasons:
- as an autoload it hears Esc after every scene node, so it opens only when nothing else
  used the key;
- it outlives the scene reload that Load and New game cause;
- it owns quitting: it turns auto-accept quit off and answers the window's close request
  with its Exit question.

It loads last because it reads `UIRegistry`, `WorldClock` and `SaveManager` in `_ready`,
and builds its Settings page (`SettingsPanel.gd`) from `AmbientAudio` and `VideoSettings`.
Tests give it a stand-in for SaveManager (`saves`) and for quitting (`quit_game`).

**`VideoSettings`** (`scripts/systems/VideoSettings.gd`, doc 23 "The game menu, saving and
loading" and "The UI scale") owns the player's video settings: display mode, render scale,
frame rate, VSync, shadows and anti-aliasing, and the UI scale the Interface tab shows, and
beside it the Interface tab's First steps, Show or Hide (doc 23, "First steps"), which applies
nothing itself: `FirstSteps` reads it. The Controls tab's Invert right drag and Right drag
speed (doc 21) are kept the same way: `Camera` reads them on every drag. A setting with a
`step` is a slider's, a number between its `min` and `max` (the render scale, the right drag's
speed). `setting(id)` gives one setting's definition to the page that shows it.
- It reads `data/video/video_settings.json`: the settings in the page's order, with their
  titles, lines, choices, defaults, presets and Settings section. Each Video default is
  what the game does unaided; the UI scale starts at Auto, from the screen's pixel
  density (doc 23).
- It is the one owner of the window's content scale, which is the UI scale. It applies the
  scale while the window draws at its own size, and keeps it at 1 for a tool that
  stretches the window. Scripts change it with `set_value("ui_scale", …)`.
- It keeps the player's choices in `user://video.cfg`, for every colony. Malformed values
  fall back to the defaults, and the windowed size is kept there too.
- Each change applies at once, to the window (`DisplayServer`), the root viewport, the
  shadow atlases (`RenderingServer`) or `Engine.max_fps`, and emits
  `preferences_changed`.
- At startup it applies the player's choices. The window mode and VSync change only when
  they differ from the defaults, so command-line flags such as `--windowed` still count.
- The frame cap starts when the camera rig calls `pace_frames()` (doc 21), so tools that
  never start the camera stay uncapped. Headless, the display calls and the cap are skipped
  and the values still change.

**`EventLog`** (`scripts/systems/EventLog.gd`, doc 23 "Toasts and the event log") is the
colony's event log: arrivals, caverns found, colony news and warnings, with their
pictures, times and places.
- It reads `data/events/event_log.json` and loads after WorldClock, WaterManager and
  InteriorTracker, whose signals it hears: `season_changed`, `flood_warning` and
  `cavern_found`. WorldEventDirector and DwarfAgent post arrivals and promotions to it.
- It checks for hungry dwarves once a second (TaskManager's agents) and raises or
  resolves the food warning.
- It is a `save_state_owner` like TaskManager and WaterManager: the `events` section
  (priority 90). SaveManager clears it with the other runtime state before a load or
  New game, and it takes no entries while a save loads.
- An entry is a line code and its fields, never a sentence (doc 23 "Toasts and the event
  log"). `post(kind, line, fields, options)` and `raise(key, line, fields, options)` take
  them, the words are in `event_log.json`'s `lines`, and EventLog words each copy it hands
  out (`text`, `detail`). A save naming a line, an item, a crop or a profession the game
  does not have is refused (`SaveManager._capture_catalogs()` gives the validator
  `event_lines`).
- `entry_added` feeds the toasts (`ToastStack`); `changed` refreshes the Events window
  (`EventsPanel`) and the dock bell's count. `pinned()` lists the standing warnings and
  `last_seen()` the newest entry already seen.

**`ColonyJournal`** (`scripts/systems/ColonyJournal.gd`, doc 23 "Colony's page") is the
colony's journal: what the dwarves said, a line per topic a day, shown on Colony's page.
- It reads `data/colony/journal_lines.json`: how many days it keeps, how often it looks,
  how far a memory's age must fall back to count as coming again, and a few lines for each
  thought, keyed by the thought's id in `DwarfMood.thoughts()`.
- Every `check_seconds` it reads each of TaskManager's dwarves' thoughts. A thought begins
  when it is new to that dwarf since the last look, or when its memory came again. What a
  dwarf already thinks when the journal first sees them (after a load, or on arrival) is
  not news. It rests while the clock is paused and while a save loads. Looking, rather
  than DwarfMood announcing each thought, catches every source of a thought, hunger
  included, with no hook in each.
- It is a `save_state_owner`: the `journal` section (priority 90), at most 200 lines, one
  per topic a day, each spoken by one of its dwarves. SaveManager clears it with the other
  runtime state before a load or New game.
- A line is kept as codes, never a sentence: its topic, tone, dwarves, speaker and name,
  and `fields` for the taste a room's thought names (`taste`, `feeling`). `lines()` words
  each copy: `text` from `DwarfMood.thought_text(id, fields)` or the found taste
  (`DwarfTastes.said(feeling, thing)`), and `words`, the speaker's line. A save naming a
  thought the journal has no lines for is refused (`journal_lines` in the catalogs).
- `lines()` gives the lines newest first; `changed` fires when one opens or gains a dwarf.
- `note_taste(agent, thing, kind)` adds the line for a taste found that day (doc 41
  "Tastes"), its topic `found_<kind>:<thing>`.

> **Not autoloads:** `WorldRenderer`, `Camera`, `SurfaceFloraSpawner`, `SliceController`, `ItemDropManager`, the designation/placement controllers, `RoomOverlayController` (🚪 Rooms tool, 2026-08-07), `AppealViewController` (the Appeal view, 2026-10-25), and `DwarfDirector` are **scene nodes** in `scenes/main/debug_world.tscn`, not singletons. Do not reference them as autoloads. `Chunk`, `ChunkMesher`, `Task`, `MiningZoneComponent`, and `DwarfFactory` are plain classes (`class_name`), not autoloads either. The dividing line: **simulation state = autoload, presentation = scene node.**

Scripts reach `ItemDropManager` only through its typed lookup
`ItemDropManager.find(get_tree())` (null when the scene has none, as in standalone
tests) and call its methods directly; never through the raw group name or string
`.call()`. Storage, placement and planning components hold it in typed
`drop_manager: ItemDropManager` fields injected by their owning system.

The scene also owns `CraftingManager` (2026-10-07), the save owner for Worker
orders; its recipes come from `ContentRegistry`. It depends on the scene's items/furniture owners and
registers transient work sources with TaskManager. See `44_crafting_workshops.md`.

`WildlifeManager` (updated 2026-10-10) follows the same scene-owner lifetime: sole loader
of the species files in `data/animals/` (rabbit, deer, wolf, duck and the colony's cat; it scans the folder,
leaving out `animal_words.json`, the words for the animals' activity and arrival codes, and
`cat_names.json`, the names suggested for the cat), seeded populations, the colony's cat (`spawn_pet`,
`pet`, and `pet_look`, which of its three looks the world's seed gives it; a pet is in no population and is
never hunted or removed, doc 45),
inspector provider and save section `wildlife` (priority 65). RabbitAgent and
DeerAgent receive their definitions and share GrazerAgent's gentle needs and
state machine. AnimalNavigation checks species footprints/clearance (rabbit
1×1×2, deer 2×2×4) independently of dwarf NavGrid and ladders. Deer adds local
herd steering and saved herd identity. WolfAgent reuses terrestrial movement/rest
and adds bounded pursuit, meal satisfaction and saved prey identity. The manager
owns prey claims, protected population minima and atomic capture/meal commits.
Wolf navigation is 4×4×3, with bounded local routing and supported contact checks.
DuckAgent shares common wildlife identity/needs but supplies swimming, shore
movement and flight. DuckNavigation reads live finite water, terrain and placed
obstacles; SurfaceFloraSpawner.flight_obstacles supplies nearby tree-canopy bounds
for swept flight clearance. DuckPopulation owns habitat and aerial-entry planning.
These are ordinary preloaded scripts, with no new global class or autoload.
See [Wildlife](../40_economy_colony/45_wildlife.md).

`WorldEventDirector` (2026-10-09) is another scene owner, loading only
`data/world_events/arrivals.json`. It owns calendar opportunities, seeded group
decisions, local hunting pressure and pending entry progress in `world_events`
(priority 66, immediately after wildlife). Providers join `arrival_provider`;
WildlifeManager supplies terrestrial rabbit, deer and wolf arrivals through
EdgeArrivalPlanner and the shared GrazerAgent journey hook, and duck aerial
arrivals through DuckPopulation/DuckAgent. Wide ground groups save separate connected
member routes; deer keep one herd identity and wolves recheck prey support before
each entry. Whole-map tree occupancy gates provider readiness, so startup routes
never pass through trunks that have not registered yet.
`DuckArrivalPreparation` holds transient main-thread work across frames under the
event director's soft 2 ms preparation deadline. Habitat selection keeps seeded
ordering; sampled flight queries can resume between swept segments. Pending
work does not consume an attempt or enter the save. Restore/expiry discards it,
and the saved event seed/ordinal restarts preparation. Live checks still gate
each actor's actual entry; no worker reads the scene (roadmap 193).
`DwarfDirector` is a provider too (`dwarves`, the newcomers, doc 320): `NewcomerArrivals` and
`ColonyVitals` are preloaded components with no global class. Each event draws from its own
seeded stream, so `world_events` keeps a `draws` count for each schedule and no shared `rng`.

No new autoload or global class is required. The scheduling rules and provider contract are in
[51 — Visitors](../50_world_events/51_visitors.md), and each species' entry rules,
including edge-to-water duck flights, in [Wildlife](../40_economy_colony/45_wildlife.md)
(roadmap 94, 95 and 111).

`SurfaceDetailRegistry` (2026-10-08) loads `data/terrain/surface_details.json`
(stones, seasonal flowers and reeds), every `data/flora/*_bush.json` and
`data/flora/woodland_plants.json` (woodland food, doc 42) once
(it owns the flora folder listing, `flora_files()`),
with no runtime world dependencies. Scene-owned `SurfaceDetailManager`
combines immutable seeded candidates with persistent clearing/removal deltas,
owns occupancy independently of its visuals, and registers adjacent clearing
work sources. Its `surface_details` save section restores at priority 16.
It also owns normalized seasonal shrub models, crop seasons/yields and wild
placement settings. The scene owner restores shrub action/progress/crop deltas
before WorldClock, then reconciles availability on its final season signal.
Placement and removal rules: `42_farming_brewing.md` §Surface details.

Mature shrub relocation keeps
generated identities stable while saving current origin/yaw and packed state.
Optional item `instance_id` links loose/carried/stored whole shrubs to those
records; each stored stack saves its own, in a zone or in storage furniture (doc 294).
SurfaceDetailRegistry supplies plant definitions to shared furniture placement;
`ShrubPlantingComponent` specializes its fetch/carry source with persistent work.
Successful planting returns the record to SurfaceDetailManager. Exact Move claims
are transient and reconstructed before loose items and carried cargo restore.

Flower relocation (doc 85)
uses the same identity/carry/storage pipeline, with three catalog/item keys for
exact shape variants and JSON bloom seasons. SurfaceDetailPlacement supplies
planting-area geometry; the detail owner checks planted neighbours, and furniture
ghosts supply pending reservations. These areas never register NavGrid collision.
The future forage query returns only planted blooming clumps at their current
locations, independently of rendering or streaming. No new global class/autoload.

Player-created shrubs (doc 80) save
explicit planted descriptors, a monotonic identity allocator and planting time in
the same section. Their IDs, `planted:<world_seed>:<serial>` from `next_plant_id`,
do not depend on generated candidates. Restore accepts only shrub records of the
current seed, so flowers exist only under their generated identities (why the DEV
item stamper refuses uprooted wildflowers). Growth uses
WorldClock's read-only continuous calendar and seasonal interval integration;
only young records receive hourly maturity checks. Restore defers age reconciliation
until the final clock signals, preserving observational saves and winter dormancy.

### `ContentRegistry` *(doc 258 step 6)*

Sole loader of the static content a save can name: `data/furniture/*.json` (with
SurfaceDetailRegistry's plant place entries merged in, so it loads after it),
`data/items/items.json`, `data/recipes/recipes.json`, the
tree species in `data/flora/*_tree.json` (each file's `placement.pick_order`
is the seeded species pick order) and the field crops in `data/flora/field_crops.json`.
API: `furniture_def`/`has_furniture`, `item_def`/`has_item`,
`recipe`/`has_recipe`, `tree_species`/`has_tree_species`, `crop`/`has_crop`, the read-only
dictionaries `furniture`, `items`, `recipes`, `recipe_sections`, `trees`, `crops` and
`max_craft_orders`, and `save_catalogs()`. It loads before `SaveManager`, so startup
resume rejects saves naming unknown furniture, items, recipes, tree species or stages,
planted bushes and field crops before the scene exists; restore code therefore never skips
unknown ids. `FurniturePlacementController`, `ItemDropManager`, `CraftingManager` and
`SurfaceFloraSpawner` take their own copy of these definitions when created (so a
test or one manager can adjust it without touching the registry) and keep only runtime
state.

The field crops joined it with farming (2026-11-14): `crops` is in `save_catalogs()`, so
startup resume rejects a save whose `farming` section names a crop the game lacks. A crop
without its good, a sowing season, its days, its yield, its plan's seasons or its three
stages' models (and a picked model, where it grows again) is left out with an error
(`_load_crops`). `FarmingSystem` holds the fields that grow them.

#### Naming ids and files (owner, 2026-11-15)

From the owner's review of the data files: the Copper Pull Saw sat in `resources.json` though
"it is not really a resource", and `log_table.json` held a plank table. The rules since:
- **An id names a thing by its use,** not by what it is made of or how it looks today:
  `base:furniture:dining_table`, `torch`, `bench`, `hearth`. A change of wood or look then
  never makes an id wrong, as the plank table made `log_table` wrong.
  - Where two pieces share a use, their make tells them apart: `log_stool`, `stone_stool`.
  - Sizes of one piece take a number: `door_2`, `door_3`, `door_4`.
  - Ids that still name a make and are true today were left alone (`log_bed`, `log_fence`,
    `log_gate`, `crude_ladder`); rename them by this rule the day their look changes.
- **An id carries no category:** `base:<family>:<name>`, as `base:item:pine_log`,
  `base:item:copper_saw`, `base:furniture:stone_stool`, `base:recipe:anvil_stone`. What a thing
  belongs to is said by its fields and tags (`furniture_category`, an item's `material_tags`,
  a recipe's `section`), where it can belong to several groups and move between them without
  a rename.
  - Items carried a kind until the owner's review of 2026-11-15 (`base:item:wood:pine_log`).
    It decided nothing in play, disagreed with the storage categories (planks were `wood`
    though stored on their own; Food took two kinds, `flora` and `fish`) and would have made
    every regrouping a rename.
  - A name has to stand alone: the metal ores are `copper_ore`, `iron_ore`, as their models
    and shown names are.
  - The item stamper and the Inventory window group items by tag (`data/ui/item_stamper.json`,
    `data/ui/inventory_catalog.json`), storage by the one `stockpile_*` tag each item has.
  - Blocks keep their kind, `base:terrain:<kind>:<name>` (doc 12): it is a block's geology,
    which does not change, and code reads it.
- **A recipe's id names no trade:** `base:recipe:<name>`. Its `section` says who makes it.
- **A file is named for what it holds:** `data/items/items.json` (every item),
  `data/recipes/recipes.json` (every trade's recipes).
- **Data files sit one folder deep:** `data/<folder>/<file>.json`. The folder says what its
  files are about: a kind of thing (`data/furniture/`, `data/items/`, `data/flora/`) or a part
  of the game (`data/tasks/`, `data/ui/`). No folder groups other folders, as no id carries a
  category.
  - Until the owner's review of 2026-11-15, `data/entities/` held the animals, dwarves, flora
    and items, while furniture, materials and professions sat beside it. No code read it as a
    group.
  - A folder is named for what it holds, as a file is: the recipes are in `data/recipes/`
    (`data/workshops/` before, which held no workshop; a workshop is a furniture piece).
  - A kind kept as one table still has its folder (`data/items/items.json`), so every path has
    one shape and a kind can grow a second file.
  - The surface details (reeds, flowers, boulders, scree) are in `data/terrain/`, beside the
    surface palettes.
  - The lint's `naming` rule checks the depth with every gate.
- **A piece's files carry the last part of its id:** `data/furniture/torch.json`,
  `assets/models/furniture/torch.glb`, `assets/ui/furniture/torch.png`. An item's picture
  does too: `assets/ui/items/pine_log.png`. One script turns an id into its picture's path,
  `scripts/components/Pictures.gd`: `item`, `furniture`, and `of` for goods that may be a packed
  piece (the item's own picture, or else the furniture's). Nothing else names the two picture
  folders, and the tools that draw the pictures name their files through it. Models are named
  in the art pipeline (`piece=` in
  `tools/hearthblock/art/write_data.py`, the profiles in `tools/art_data/`) and embed their
  name, so a renamed model is installed again through `build.py`, not moved.
- **Renaming an id ends older saves.** Saves store ids (Hard Rule 3), and no migration is
  written during development (CLAUDE.md, "Saves").
- **Shown names** follow doc 23, "Names are sentence case".

#### Codes and words (owner, 2026-11-16)

From the owner's review of `BlueprintLibrary.gd`: English sentences in code "will make
translations harder later". The owner took the recommendation that came of it: no table of ids
for every text now, and codes wherever the game itself depends on a message. The rules since:
- **A state or a reason is a code,** lower case with underscores, wherever logic, a save or a
  test tells two messages apart: an animal's `grazing`, a dwarf's `badly_hurt`, a blueprint
  file's `unknown_material`. Logic never compares, searches or trims the words the player
  reads. Rewording or translating a sentence then changes nothing but the sentence.
- **One place turns a code into words,** and the words live in the feature's own JSON, beside
  its other data: `"refusals"` in `data/construction/blueprints.json`, `health.words` in
  `task_config.json`, `"lines"` in `data/events/event_log.json`. There is no global text file.
- **A sentence is whole, with named fields:** `"{file}: it is too large: a blueprint is at
  most {across} × {tall} × {deep}"`. It is never glued together from parts. A sentence that
  changes with a count gives its forms, `{"one": "{count} dwarf …", "other": "{count} dwarves
  …"}`, and `Wording.fill` (`scripts/components/Wording.gd`) picks one and puts the fields in.
  `Wording.of(table, code, fields)` says a code from a table of them and reports a code that
  has no words.
- **A function that can refuse returns a code with its fields,** as `BlueprintLibrary.parse`
  does: `{"error": "unknown_material", "material": "marble"}`. Its caller, a test included,
  goes by the code; `refusal_words()` says it.
- **A status line's tone is settled where its words are settled,** in the same branch, and
  handed on with them (`{"text", "tone"}`). Nothing reads a colour back from a sentence.
- **Saves keep codes, not sentences.** A field in a save is a number, a proper name (a
  dwarf's, the settlement's) or an id; the event log and the journal build their sentences
  when they are read.
- **Messages for us stay as they are:** `push_error`, `push_warning` and `print` text is
  English, inline, and searched for in the code when reading a log.
- **Captions that are only shown** ("Rename", "Cancel clearing") stay in code. They move when
  a translation is planned, and that will use Godot's own translation system (`tr`, `tr_n`),
  joined at `Wording.fill`, not a lookup of our own.
- **Kept in order by the lint:** `wording-compare` fails on new logic that reads wording, and
  `glued-plural` on a word or an ending chosen in code by whether a count is one. The plural
  lines that existed on 2026-11-16 are recorded as known and are fixed when their files are
  next changed.

#### One job, one way (owner, 2026-11-16)

After the wording review the owner asked for "a code review to find other inconsistent or
not best practice approaches", and then said to proceed with what it recommended (doc 312).
Most of what it found had one cause: a new feature copied its nearest neighbour, because
there was no shared part to use and nothing failed when it did. The rules since:
- **Share the part; do not copy the neighbour.** When a feature needs what another already
  has (a tool's drag, a path rule, a panel's helper), that part moves into a script both
  use. `scripts/components/ZoneTool.gd` is the pattern: Storage, Fishing and Farming zones
  are drawn by it, and each system says only what is its own (doc 23, "The zone tool").
- **A fact is typed once.**
  - The world's size, a chunk's edge and the top bedrock row are in
    `scripts/systems/WorldSize.gd`; `WorldData` and `WorldGenerator` hand them on.
  - Where a thing's picture is: `scripts/components/Pictures.gd` ("Naming ids and files").
  - A panel colour is a `UITheme` constant, and a panel gives it a short name of its own
    (`const HAY := UITheme.HAY`).
  - How far a flat layer lies over a block's top: the damp ground's height is
    `MoistureRenderer.LIFT`, and a highlight's is measured from it (doc 24, "Damp-ground
    scheduling"). Two such numbers typed apart hid Replace's plan on damp ground.
  - A wording lives in one place ("Codes and words").
- **An object answers for itself.** Shared code does not ask an object what it is (`is X`,
  or its script's file name) to choose what to do. The object answers a small function,
  as a work source answers `claimed_workers()` (doc 31), and a new kind is covered without
  a line elsewhere.
- **A name in text must exist.** A method, signal or group reached by its name in text
  (`has_method("x")`, `.call("x")`, `connect("x", …)`, `get_first_node_in_group("x")`) is
  checked by the lint, since a typo or a rename fails nowhere else. Where it can be typed,
  type it: a scene system that others look up offers `static func find(tree)`, with its
  group's name in one constant, as `ItemDropManager` does. Add one when such a system is
  next changed; there is no sweep.
- **A tool registers one way** (`DockUI.register_tool`), and **Esc is decided in one
  place** (`DockUI.cancel()`): doc 23, "Scene Wiring" and "Esc's order".
- **A key is an input action.** Code asks the input map (`event.is_action(...)`,
  `Input.is_action_pressed(...)`) and never a key's constant, so the Controls page and the
  game cannot disagree (doc 23, "Keys"). Shift, Ctrl and Alt held with the mouse stay as
  they are.
- **Game time has one source.** Simulation counts `WorldClock.game_seconds(delta)` (or
  `game_hours_per_real_second()`), which is 0 while paused and follows the speed. It does
  not multiply by `WorldClock.speed` itself. Real time (`Time.get_ticks_msec`) is for work
  budgets, the interface, and the scheduler's route waits (doc 31).
- **In data,** a time in seconds ends in `_seconds`, and the name shown for a record is
  `display_name`. `label` and `title` are an interface's button and heading words.
- **Reading a save:** the save check refuses a save with a required field missing, so
  restore code reads such a field directly, with no fallback. A fallback would hide a
  field the check has stopped requiring.
- **An item's facts** (its key, its count) are read through `ItemDropManager`'s functions
  outside that script (`item_key_of`, `quantity_of`), not from the node's metadata. A fact
  that another script needs gets a function there first.
- **Freed keys** (2026-11-25, doc 325). A dictionary keyed by nodes that can be freed while
  it lives is never gone through key by key (`for key in dictionary`). In Godot 4.7 that
  loop does not end when two of its keys are freed objects that had the same address, and a
  new node readily takes the memory of one just freed. No error is printed: the game froze
  for good in `StorageComponent.plan_fruit_haul`, whose claims are filed under the stacks
  claimed, once dwarves carried in a harvest that was still being picked. Go through
  `keys()` or `values()`, or a list of the live items kept beside the dictionary; a claim
  that has to be found again by its node is better filed under `get_instance_id()`.
  `FruitHaulingTest` has the case, and `tmp/season_run_20261125/DictLoop.gd` shows it in
  the engine alone. A test that needs two freed nodes of one address cannot free one and
  make another: with many free blocks of a node's size about, the allocator hands out older
  ones first (never the same address in 2,000 tries, `AllocProbe.gd` in the same folder).
  `FruitHaulingTest` keeps each node of another address until the freed one comes round.
- **Kept in order by the lint:** `unknown-name` (a name in text that nothing defines),
  `picture-path` (a picture folder named outside `Pictures.gd`) and `hand-key` (a key read
  by its constant). All three found nothing on the day they were added. `unknown-name` knows
  only that some script defines the name: a function dropped from one script while another
  still has it passes (doc 23, "The zone tool", has the case). What is older and
  not yet brought in line is in `00_todo.md` ("Code review leftovers") and moves when its
  file is next changed, with no sweep: an item's `instance_id` and `stored` read from its
  metadata, the small helpers each panel declares again, fallbacks in restore code, the
  systems that still route task events themselves (doc 31), lines that multiply by
  `WorldClock.speed`, group names typed as text and small repeated constants. Do not take
  those as the pattern.

### `CraftMaterials` *(roadmap 118 — crafted materials and appeal)*

Sole loader of `data/materials/craft_materials.json`, registered first with no
runtime world dependencies. Owns stable material definitions, ingredient-to-material
mapping, product adjectives, material appeal bonuses and semantic wood palettes.
It computes object appeal as `design + material bonus × material factor`, plus the points of
the piece's quality (doc 44, "Quality"), and a door's
or gate's hit points as `hit_points × material toughness` (`hit_points()`, doc 62), and
caches recolored meshes without modifying the original resources.

Recipes and catalogue entries remain grouped by design. Inventory, equipment and
installed-furniture owners retain and save each item's `material_id`; placement
plans separately retain `required_material_id`. `CraftMaterials` supplies shared
validation, naming, appeal and palette helpers, not inventory or save ownership.
Recipes opt in with `material_group`; furniture definitions carry `appeal` (`design`,
`material_factor`), and furniture and item definitions `material_palette`. The gameplay
rules are in `44_crafting_workshops.md`, "Material identity and appeal".

An item's `material_id` holds its make, which is its material and, for a good that is not
Standard, its quality ("A good's make" below). Every function here that takes a material ID
takes a make and reads the material from it (`material_of`, `definition_of`), so a caller
never takes a make apart. `is_of(make, wanted)` says whether a good is what a placement or a
search asks for: a wanted wood is met by any quality of it, and a wanted make only by that
make. Compare through it, never with `==`, wherever one side is a requirement. Reach a material's definition through `definition_of(make)`, not
through `definitions[...]`, wherever the ID came from a good.

### `ItemQuality` *(doc 318, item quality)*

Sole loader of `data/items/quality.json`, registered second. It owns:
- **the tiers:** Poor, Standard, Fine, Masterwork, Legendary. A tier is a code in logic and
  saves (`fine`) and a word only when shown (`word()`, `named()`);
- **the rule:** `tier_for(level, fit)` adds a crafter's level in the trade (1 to 5) to its fit
  for it (1 to 5) and reads the tier from the sums in the file. `tier_in()`, `tier_at()` and
  `work_of(agent)` apply it to a dwarf. There is no chance in it;
- **which goods carry quality:** `carries(item_key)` reads `quality` in `items.json`;
- **the stamp:** `stamp(item_key, material_id, agent)` gives the make a finished good takes;
- **what a tier does to a tool:** `time_shift(make)`, 5% of its work's time a tier, and
  `tool_effect(tool, make)`, the worked-out words for it;
- **the tier's tile colour:** `tile(tier)`, transparent for Standard (doc 23, "Picture grid").

**A good's make.** What a good is of and how well it was made are one value, built and read
only by `scripts/components/ItemMake.gd`: the material's ID and, for a good that is not
Standard, `#` and the tier's code (`base:material:pine#fine`, `#poor` for a good of no
material). It travels in the `material_id` every good already had: the item's meta, a storage
slot, a hauler's claim, the equipped tool and the save. Three things follow.
- No path can keep a good's wood and drop its quality, because there is one value to pass.
- Goods of two tiers never share a stack or a storage slot, as two woods never do: the
  stores compare the whole value.
- A good with no tier recorded is Standard, so a stamped good, a test's good and a save from
  before quality behave as they did. Standard is never written into a make.

Code that only passes a good along needs no change for quality. Code that reads the material
asks `CraftMaterials`; code that reads the tier asks `ItemQuality.tier_of(make)` or
`of_item(node)`. A requirement (`required_material_id`) names a plain material, never a make.
`ItemMake` names no autoload, so `SaveSnapshotValidator` uses it on a worker thread: its
`make` rule takes a known material with a known tier, and a tier on a good that carries none
is rejected.

### `BlockRegistry`

Parses and holds the data-driven block definitions and seasonal surface palettes. Provides fast `StringName` ↔ runtime-int translation and per-season block colours.

```gdscript
var AIR_ID: int                                   # runtime id of base:terrain:void, resolved on _ready
func get_id(key: StringName) -> int               # "base:terrain:rock:rock06" → runtime int (-1 if absent)
func get_key(id: int) -> StringName               # runtime int → "base:terrain:rock:rock06"
func get_def(key: StringName) -> Dictionary       # full block definition dict ({} if absent)
func is_solid(id: int) -> bool                     # false for void and water (nav walkability)
func is_transparent(id: int) -> bool              # true only for void (mesher face culling)
func get_color(id: int, season := "summer") -> Color  # surface grass and dirt from surface_palettes.json; others from hex_color
func block_keys() -> Array                        # every registered block key (save catalogs)
func construction_keys() -> Array                 # every construction definition key
func build_materials() -> Array                   # Build's materials in tool bar order (doc 275)
func get_build_material(id: String) -> Dictionary # its label, kinds and menu headings
func woods() -> Array                             # the woods logs are built from, in menu order
func get_wood(id: String) -> Dictionary           # label, craft material, good, words, blocks by direction
func log_block(wood: String, direction: String) -> StringName  # "base:construction:log:pine:x"
func log_of(id: int) -> Dictionary                # a built log's {wood, direction}, {} otherwise
func construction_kind_of(id: int) -> String      # the kind that builds exactly this block (dirt, grass, cave soil), "" otherwise
func fills_cell(id: int) -> bool                  # solid and hides the faces it touches: not a log
func construction_goods(kind: String, wood := "") -> Array[String]  # the goods a kind takes
```

> Runtime integer IDs are session-local array indices (assigned in JSON file order) and must **never** be written to save files. Save files always store the namespaced `StringName` key.

### `WorldClock`
Authoritative calendar for the whole simulation, **live and ticking** (data from `data/calendar/calendar.json`). All time-sensitive systems read these fields rather than tracking their own counters.

```gdscript
var day:    int      # 1–21 within the current season
var season: String   # "spring" | "summer" | "autumn" | "winter"
var year:   int
var hour:   float    # 0.0–23.99
var speed:  float    # player time-speed multiplier
var paused: bool

signal hour_changed(new_hour: int)
signal day_changed(new_day: int)
signal season_changed(new_season: String)

func set_speed(new_speed: float) -> void
func set_paused(value: bool) -> void
func game_hours_per_real_second() -> float   # honours speed; 0 while paused
func advance_hours(amount: float) -> void    # DEV/testing
func day_of_year() -> int                    # 0–83
func daylight_hours(day_of_year: int) -> float  # solstice cosine curve (11_overview.md §5)
func solstice_cosine(day_of_year: int) -> float # that curve's cosine; rooms' seasonal temperature uses it
func season_visual_progress() -> float       # midnight-to-sunrise presentation progress on day 1
func days_per_season() -> int                # calendar.json days_per_season
func season_order() -> Array[String]         # calendar.json season_order (a copy)
func hold_for_loading(holder: Node, held: bool) -> void   # transient hold, keyed by holder
func is_loading_held() -> bool
```

**Clock holds (doc 206).** The loading screen, the title screen and the open game menu
freeze time with a hold, never with the player's pause. `paused` reads true while the
player has paused or any hold stands, but `serialize_state()` saves only the player's own
pause, so restoring a running save cannot start actors behind the loading screen and a
hold never becomes the player's choice. Taking or releasing a hold twice changes
nothing; each holder releases its own when it closes or leaves the tree.

Season rules and signals remain immediate. Since 2026-10-15 (doc 194),
flora, ground plants and existing terrain meshes use transient `SeasonalRefreshQueue`
instances to spread art changes across the first night. Queues share a soft 2 ms
admission/art budget; terrain still uses its existing worker/upload budgets.
- `season_visual_progress()` is `hour ÷ sunrise` on a season's first day, with sunrise
  from the calendar's solar noon and that day's daylight, as the sky has it. The change
  uses the night after midnight, about 3–5 real minutes at normal speed; pause holds it
  and speed follows the clock.
- A queue admits the share of its IDs that this progress allows, at most four entries
  per owner per frame. One model swap is atomic and may run over the budget.
- A DEV season jump outside a first night (+1 Season in Development → Time & weather
  tools), a load or a
  large time jump catches up over bounded frames instead of flushing at once. The
  boundary's own work (ID snapshots, cancelling harvest orders that are no longer
  valid) still runs at midnight.
- Entries are IDs, re-checked when due, so felling, clearing, uprooting or streaming an
  object out is never undone by a late refresh. A new season replaces the queue, and a
  scene reload discards it. `SeasonalRefreshTest` covers the schedule.

Tree bodies, navigation and work sources survive art swaps. The transient
`restoring_state` flag lets paused loads catch up within frame budgets instead
of waiting for dawn. Neither that flag nor presentation queues enter saves.

### `WorldData`
Owns the chunk data matrix (a dictionary of `Chunk` objects, lazily created) and exposes thread-safe block read/write APIs. A `Mutex` guards the chunk dictionary; chunk byte arrays are written by only one party at a time (generator pre-submit, game logic post-submit).

```gdscript
func get_block(wx: int, wy: int, wz: int) -> int       # runtime block ID; AIR_ID if out of bounds / ungenerated
func set_block(wx: int, wy: int, wz: int, id: int) -> void
func submit_chunk(cx: int, cy: int, cz: int, chunk: Chunk) -> void   # atomic whole-chunk insert (first edit in a chunk; test column fills)
func get_chunk(cx: int, cy: int, cz: int) -> Chunk     # lazy-creates an empty chunk
func get_chunk_if_exists(cx: int, cy: int, cz: int) -> Chunk        # null if not generated
func chunk_exists(cx: int, cy: int, cz: int) -> bool
func mark_chunk_dirty(cx: int, cy: int, cz: int) -> void

signal chunk_dirtied(cx: int, cy: int, cz: int)   # emitted on the main thread; listeners connect with CONNECT_DEFERRED
signal block_changed(position: Vector3i, old_id: int, new_id: int) # exact main-thread terrain edit
```

`WorldRenderer` splits its work across three plain helpers in `scripts/components/`
(doc 258 step 8): `TerrainTileMesher` (`tiles`, the block-face overview tiles),
`TerrainCavityShell` (`cavity_shell`) and the DEV-only `BlockInspector`
(`block_inspector`). The renderer keeps the lifecycle, exports, slice plane, cut
sets, added terrain, VisibleVolume contract and material. Camera rig lookup and
auto-creation are `Camera.find_in()` / `Camera.create_rig()`.

`WorldRenderer` owns an `UndergroundLighting` presentation child (2026-10-06).
It listens to exact block edits, incrementally derives roof/skylight exposure,
and supplies the shared world-space material to terrain and live entity visuals.
It is neither an autoload nor a save owner. Its tuning comes from SkyController's
existing sky-settings registry; see `24_world_rendering.md` for the lighting contract.
Its `SceneAtmosphereData` helper owns a stable 20×1 RGBA float texture shared by
that owner's materials. Fog/sky/sun changes update it at the existing 20 Hz
maximum cadence, without broadcasting uniforms to each material. Colour fields
are converted to linear once; numeric fields and already-linear sunlight remain
raw. Each scene/viewport owner has independent data; it is derived presentation,
with no global shader state, autoload or save field (doc 196; the packet's layout
contract is in `24_world_rendering.md`, "Shared live atmosphere").

### `WorldGenerator`
Procedural world generation. Builds the 2D terrain maps on a background thread, which ends when the maps are done; blocks are then read on demand (`get_generated_block_id`) and the renderer draws the block-face overview from the maps. Full pipeline: `43_mining_materials.md`.

Two plain helper scripts in `scripts/components/` (preloaded, no `class_name`) hold parts of it (doc 258 step 8):
- `WorldBlockFill` (`WorldGenerator.block_fill`) — per-block identity: authored strata, surface skin, resource veins, the cached block ids, resource windows, shelf bands and metal noise fields, and the `fill_chunk_column` test helper. It reads the generator's maps through public members and `cave_layout()`; its own state is written on the main thread or by the generator phase that owns it before `maps_ready`, so `generate_block_id` stays safe on worker threads.
  For speed it holds direct references to the cave columns and soil, the gem, soil and domain noise, and the lake, tarn and bank dictionaries (`bind_layers()`). The generator binds them in `_init`, and its setters for `_cave_layout` and the three noise fields rebind them; the lake, tarn and bank dictionaries have no setter and are only changed in place, so never assign them a new dictionary. The packed maps and `world_seed` stay live reads, because tests edit them in place through the generator and a cached packed array would copy-on-write away from those edits.
- `WorldGenerationMetrics` — static functions that build the generation metrics on the generator thread and print the startup report.

```gdscript
func generate(seed: int = 0) -> void              # 0 → random seed; spins the worker thread
func is_generating() -> bool                      # true until the maps are ready
func is_maps_ready() -> bool                      # every map query is valid
func get_streaming_stats() -> Dictionary          # maps_ready and map-phase timings
func get_generation_metrics() -> Dictionary
func get_surface_y(wx: int, wz: int) -> int
func get_visible_surface_y(wx: int, wz: int) -> int           # waterline for lake/tarn columns
func get_visible_surface_block_id(wx: int, wz: int) -> int
func get_overview_strata_block_id(wx: int, wy: int, wz: int) -> int  # authored strata only, no veins/caves; thread-safe (slice concealment)
func get_tile_visible_range(tx: int, tz: int) -> Vector2i     # per-32×32-tile min/max visible Y (sliced-overview invalidation)
func get_cave_column(index: int) -> Vector3i                  # cave span (floor, roof, id) of a column, or (-1, -1, -1)
func cave_layout() -> Dictionary                              # live {systems, columns, soil}; read-only for callers
func has_natural_cover(x: int, y: int, z: int, depth: int) -> bool  # burial against the original exterior
func construction_stone_id(cell: Vector3i) -> int             # natural stone for built blocks

signal world_complete()                             # main thread; the generator thread has finished
signal maps_ready()                                 # main thread; is_maps_ready() just became true
signal generation_failed(reason: String)            # the maps never become ready; reason also in generation_error
```

A failed generation (an invalid macro-layout profile, a failed layout, or finished terrain
that fails validation) sets `generation_error` and emits `generation_failed`. The loading
screen then shows the reason instead of revealing (doc 23, "Panoramic loading"; doc 258;
`WorldGenerationFailureTest`, gate).

### `PlacedEntityRegistry`
Occupancy registry for placed entities (doc 12 pattern — the terrain grid never knows about entities). Trees register trunk footprints and installed furniture one box per `collision_regions` entry (the settlement flag's 1×1×3 box among them, doc 133). Storage is per-column Y-ranges, not per-cell. Fence posts register one box per post tile through `GridFence` (doc 277), so a post shared by a fence and a gate counts once; rails sit inside post tiles and register nothing.

```gdscript
func occupies(pos: Vector3i) -> bool
func register_box(box_min: Vector3i, box_size: Vector3i) -> int   # returns handle
func unregister(id: int) -> void
func column_ranges(column: Vector2i) -> Array                     # Vector3i(min_y, max_y, handle) per occupied range

signal occupancy_changed(box_min: Vector3i, box_size: Vector3i)   # NavGrid invalidates on this
```

### `NavGrid` *(spec: 32_navigation_3d.md)*
Custom 3D A*: solid floor + 3-air clearance + entity occupancy, ±1 steps, flat diagonals without corner cutting, string-pulling for straight walks. Terrain source is `WorldData` where chunks exist, else generated blocks. Per-chunk walkability cache invalidated by `chunk_dirtied` / `occupancy_changed`; path cache TTL 5 s.

```gdscript
func find_path(start: Vector3i, goal: Vector3i, max_nodes := DEFAULT_MAX_NODES) -> Array[Vector3i]
func probe_reachable(start: Vector3i, goal: Vector3i, node_cap := PROBE_NODE_CAP) -> bool  # cap from task_config.json
func is_walkable(cell: Vector3i) -> bool
func walkable_floor_at(wx: int, wz: int, near_y: int, scan := 4) -> Vector3i
func line_walkable_flat(a: Vector3i, b: Vector3i, radius := 0.3) -> bool
func ladder_at(cell: Vector3i) -> Dictionary                         # + ladder_records() for every ladder
```

### `TaskManager` *(the no-hang scheduler; spec: 31_task_system.md)*
Owns all tasks (dwarves hold task IDs only). Event-driven, time-budgeted, probe-capped matching with per-type sorted buckets, resumable cursors, and exponential backoff for unreachable tasks. Work sources (mining zones; later workshops/stockpiles) post intent-sized leases, never per-block tasks. Tunables live in `data/tasks/task_config.json`. Ladders, flora, surface details and furniture keep their sources in a `WorkSourceTable` component (`scripts/components/WorkSourceTable.gd`, not an autoload), which owns registration, retiring and task-event routing (release never re-posts). See [31](../30_simulation_systems/31_task_system.md).

The autoload keeps the public API, task tables, signals, config and wake
machinery. Two preloaded components (no `class_name`, not autoloads; doc 258
step 8) share its tables — TaskManager hands them the same Dictionary/Array
objects:
- `scripts/components/TaskScheduler.gd` — the matching: idle pass, buckets,
  specialised haul/craft/surface/move comparisons, route probes, worker
  rejection, `types_for` and the lease handoff `assign`. It owns the matching
  state and the scheduler limits; `_budget_usec`, `_max_probes_per_wake` and
  `_probe_node_cap` on TaskManager forward to it.
- `scripts/components/TaskSupervision.gd` — progress sampling
  (`DwarfAgent.work_sample()`), `_recover_attempt`, `_reconcile_workers`, and
  the bodies of `retry_order`, `worker_availability`, `job_diagnostics` and
  `lifecycle_errors`.

The components call TaskManager's public hooks: `request_wake()`,
`remove_pending()`, `apply_backoff()`, `static_priority()`, `progress_grace()`,
`backoff_max_seconds()`, `notify_dwarf_idle()`/`notify_dwarf_unavailable()`.
`TaskManager._run_scheduler()` remains the test entry point.

```gdscript
func add_task(type: int, target_pos: Vector3i, payload := {}, ...) -> Task
func cancel_task(task_id: int) -> void
func complete_dwarf_task(dwarf_id: int) -> void
func release_dwarf_task(dwarf_id: int, reason: int, requeue_dwarf := true) -> void  # always cheap, always legal (31 Release Protocol)
func fail_dwarf_task(dwarf_id: int, reason: String) -> void
func allocate_source_id() -> int                                    # new work-source families allocate here (10M+)
func register_work_source(source_id: int, source: Object) -> void   # + unregister / get / cancel_source_tasks
func register_dwarf(agent: DwarfAgent) -> void                      # + deregister
func get_agent(dwarf_id: int) -> DwarfAgent                         # null when unknown or freed
func get_agents() -> Array[DwarfAgent]                              # every valid registered dwarf
func matches_attempt(dwarf_id: int, task_id: int, generation: int) -> bool  # the dwarf still holds this lease attempt
func notify_dwarf_idle(dwarf_id: int) -> void
func notify_dwarf_unavailable(dwarf_id: int) -> void                # sleeper leaves the idle pool
func get_scheduler_stats() -> Dictionary                            # debug overlay row

signal task_assigned / task_released / task_completed / task_failed / task_unreachable
```

Other systems never read another script's `_private` members (doc 258 step 6;
`tools/lint_project.py` reports them). UI and other systems read a dwarf through
`DwarfAgent`'s read-only views (`get_task_phase()`, `get_mood()`, `get_food()`, `get_tastes()`,
`get_equipment()`, `get_rest_behavior()`, `get_idle_behavior()`, `target_item()`,
`fetch_source()`, `work_sample()`, ...); only the agent's own behaviour components use its fields.
`DwarfAgent` is split into preloaded components (doc 258 step 8): `DwarfBodyRig`
(assembly, tinting, work/carry rigs, idle bob, the carried cargo), `DwarfMovement`
(path following, climbing, walk cycle, floor support) and `DwarfWorkExecution`,
which extends `DwarfCarryWork` (the job executors). The agent forwards the
fields older components read (`_task_phase`, `_exec_timer`, `_carried_entries`,
`_move_path`…) as properties; new code goes through the components' public members.
Furniture is read through `FurniturePlacementController.get_installed(id)`,
`get_ghost(id)`, `get_installed_pieces()`, `get_ghost_pieces()`, `get_installed_at(cell)`
and `get_ghost_at(cell)`; never mutate what they return.

### `InteriorTracker` *(fed by mining; X-ray presentation: 24_world_rendering.md)*
Data-only interior and exploration bookkeeping for X-ray. Mining (real and DEV) calls `on_blocks_mined()` after the void write; the tracker walks air upward (cap 4) and discovers adjacent caves. Known cells and cave IDs save separately from terrain; interior air indexes rebuild from that knowledge and current block values. Filling a known cell preserves its exploration without preserving a mined/built history.

Placing a solid block (construction) removes that cell's interior air, and any edit that
touches interior air marks the 3×3×3 chunk neighbourhood for X-ray, which drains it with
`take_dirty_chunks()`. Air tests read the underlying terrain (`WorldData.get_terrain_block`),
never the live water overlay: reading live water once dropped flooded rooms from the
interior, so standing water must never erase discovery (doc 210).

### `RoomManager` *(spec: 34_temperature.md)*
Sealed-room detection and temperature. Not fed by a signal subscription — `FurniturePlacementController` (a scene node, not an autoload, so the dependency has to run this direction) calls `on_furniture_changed(key, cells, def, installed)` directly on every door/heat-source furniture install and uninstall — `cells` is the piece's full footprint, so every occupied door cell, not just the origin, is registered as a sealing boundary. Also listens to `WorldData.chunk_dirtied` (any block edit — coalesced for 0.5 s, then the preloaded `RoomRebuild` re-detects every room across frames under a soft budget; doc 34 "Room scheduling") and `WorldClock.hour_changed` (cheap per-room formula recompute, no flood-fill). Public read API: `get_room_at(cell) -> Dictionary` (empty if not sealed), `is_door_cell(cell)`, `get_stats()`. Never serialised: rooms are derived state, and furniture restore re-installing every door through the normal path rebuilds rooms automatically on load.

Room lighting also reads `get_door_boundaries()` and listens to the exact
`door_boundaries_changed(cells)` signal, separate from throttled room/temperature
updates. `count_room_lights(cells)` counts installed sources independently of
heating. `SaveManager` calls `clear_runtime_state()` before world reload so old
doors, heat and light counts cannot survive or duplicate during furniture restore.

Room types come from `data/rooms/room_kinds.json`, worked out by RoomManager's preloaded
`RoomKinds` component (`RoomManager.kinds`; doc 34 "Room types"). `classify()` decides a
room's type whenever its temperature is worked out, and the room window reads `room_kind()`,
`nearest_kind()`, `missing_needs()`, `room_counts()`, `room_furniture(room)` and
`room_appeal(room)`, and the types' words from `kinds` (`listed()`, `goal_words()`,
`steps_words()`, `needs_sentence()`). `thing_anchors()` gives a scan the pieces a type counts
beyond beds, lights and doors.

Room appeal (doc 23 "Room appeal") is worked out when asked and never saved:
`room_appeal(room)` returns its parts, total, floor tiles, the share its size counts, the
floor's bonus, the score and its word, and `appeal_at(cell)` does the same for the room
around a cell ({} outside rooms). The preloaded component `RoomAppeal` adds it up from
FurniturePlacementController's installed pieces, ItemDropManager's loose goods and
StockpileManager's stocked cells, with CraftMaterials' piece values. `appeal_step(score)`
gives the word's entry in `data/rooms/appeal.json` and `appeal_word_ids()` the entries' ids
(`horrid`, `plain`, `pleasant`, `beautiful`), which a save may name and a dwarf's mood
remembers; SaveManager passes those to the save validator as `appeal_words`.
`all_room_appeals()` scores every room in one pass for the Appeal view (doc 23 "The
Appeal view"), with each room's counted nodes. `AppealViewController` registers with
DockUI (`register_appeal_view`, its button in TimeSliceHUD before X-ray's), opens rooms
through `RoomOverlayController.open_room_at(cell, "appeal")`, and is one of
ObjectExplorerController's `click_tool_paths`, taking bare-terrain clicks on room floors
through `try_select_zone_at_screen` without an `is_active()` that would stop selection.
`room_furniture()` asks `FurniturePlacementController.room_cells(piece)` for the
anchors that lights and heat are counted by.

### `StockpileManager`
Colony storage coordinator: registry of stockpile zone work sources (source ids at `1_000_000 + zone_id` — offset from mining's key space), throttled HAUL-lease wake plumbing (drop spawned / task events), the zone list (`get_zones()`) and the aggregate view (`get_total(item_key)`, `signal stockpile_changed`) that the doc 23 status-bar counters will consume. Reads its `hauling` config through `TaskManager.get_config_section()` (single-owner rule on `task_config.json`).

### `UIRegistry`
Owner of UI-layout JSON: `data/ui/dock.json`, `place_catalog.json`,
`inventory_catalog.json` and `dwarf_roster.json`. `get_dock_items()` returns the
five validated navigation groups; `get_menu(target)` returns menu titles, parent
links and command bindings; `get_place_catalog()` returns furniture categories,
short captions and order; `get_inventory_catalog()` returns inventory categories
and tag rules; `get_roster_filters()` returns workforce filter labels and order, and
`get_roster_sections()` Colony dwarves' sections in their tabs' order (doc 23).
It also owns the development tools switch (`data/ui/dev_tools.json`):
`dev_tools_enabled`, `is_shown(entry)` for `"dev": true` dock entries and menus, and
`shown_actions(actions)` for object-window actions with the `dev` variant.
`get_title_screen()` returns the title screen's art, name and line (`data/ui/title_screen.json`).
`get_item_stamper()` returns the DEV item stamper's groups, amounts and recent count
(`data/ui/item_stamper.json`).
`get_controls()` returns Settings' key list (`data/ui/controls.json`, doc 23 "Keys"); its
loader warns when an entry names an input action `project.godot` does not define.
`get_how_to_play()` returns the How to play page's topics, rows, pictures and key lines
(`data/ui/how_to_play.json`, doc 23 "How to play"); its loader warns in the same way.
These files describe presentation, not simulation state. Furniture definitions
remain with FurniturePlacementController; stock with item/storage owners;
dwarf state with DwarfDirector and its agents; trait definitions with DwarfAssets.
Behavior remains in DockUI and the existing system controllers (23_user_interface.md,
roadmaps 54, 56 and 57).

### `BlueprintLibrary`
Blueprints (doc 23 "Copy and Blueprints", doc 273): the starters in
`data/construction/blueprints.json` and the player's own, one JSON file each in
`user://blueprints/`, outside the saves. It owns that folder's JSON: `blueprints()`,
`get_blueprint(id)`, `save(name, size, blocks)`, `rename(id, name)` (the file moves with it),
`delete(id)`, `rescan()` and `refused()` (each unreadable file with why, as a refusal code and
its fields; `refusal_words()` says one, from the file's `"refusals"`), `open_folder()`, and
`picture(id)`, rendered once in a SubViewport and kept as a PNG beside the file (not in a
headless run). `parse(data, fallback_name)` checks every file, since a shared file may come
from anyone: format 1 only, a size of at most 32 × 16 × 32, construction kinds it knows,
cells inside the size and one block a cell. Another format is refused, never converted,
while the game is in development, as saves are. Blocks are named by construction kind,
never a runtime number (Hard Rule 3). It loads after `BlockRegistry`, whose construction kinds it
checks against. Tests reach it through the tree (`root.get_node("BlueprintLibrary")`) and
load the scripts that name it at run time, as a test script compiles before autoloads exist.

A blueprint file. Cells sit relative to the low corner of the blueprint's box, and R turns
them when it is placed:

```json
{
  "deepdraft_blueprint": 1,
  "name": "Stone hut",
  "size": [5, 3, 5],
  "blocks": {"stone": [[0, 0, 0], [1, 0, 0]], "log:pine:x": [[2, 2, 2]]}
}
```

### `SkyController` *(spec: 24_world_rendering.md, Fog & Sky System)*
Drives the scene `WorldEnvironment` sky/fog and Sun/Moon from keyframed curves in `data/sky/sky_settings.json`, animated against `WorldClock`; event hours, hours per day and seasonal day length all come from `data/calendar/calendar.json` through `WorldClock`. Fog colour tracks the sky horizon (24_world_rendering.md core principle). Blends weather overrides from `WeatherManager`.

A scene with neither a `WorldEnvironment` nor a sun, such as the title screen, is left
alone, without a warning. SaveManager rebinds the sky when it enters or reloads the world.
The autoload outlives the scene, so it drops its scene references when the
WorldEnvironment leaves the tree and reads no lights until that rebind (doc 24, "Sky
scene lifetime").

### `WeatherManager`
Per-season weighted weather scheduler (every `data/weather/*.json`, in file-name order, and `data/calendar/weather_schedule.json`), seeded from the world seed. Hands overrides to `SkyController`. `set_weather()` / `cycle_weather()` for testing.

On the title screen there is no world seed yet, so it waits: New game seeds it
(`reset_for_new_game()`), and Continue or Load restore the saved weather and RNG.

Saves the 64-bit RNG state as decimal text, like wildlife, to avoid JSON numeric
precision loss. Restoring it resumes the same sequence of daily weather choices.

### `DwarfAssets` *(spec: 41b_dwarf_appearance_glb.md)*
Owner of the ~41 dwarf part GLBs (preloaded PackedScenes) and the three generation JSON pools (`names` / `appearance` / `traits`). Parts are authored in neutral palettes; head/hands are runtime-tinted, body/feet baked (doc 17 §1 tint split).

Also owns `data/professions/professions.json`: runtime promotion availability,
career-map entries, Miner experience thresholds, cached work categories and the
profession ids (`profession_ids()`) every new dwarf's experience starts from.
`DwarfDirector` registers the promotion window; `DwarfProfessionPanel` presents
it. Roles, retained experience and work permissions belong to each `DwarfAgent`.
Availability is the explicit `promotion_enabled` flag (`profession_enabled()`);
`work_category()` caches each task type's permission category. The live scope and the
planned careers are in `41_dwarf_agents.md`, Profession System (doc 96).

It also owns company's words and pictures (doc 41, "Company"), `data/dwarves/social.json`
(`get_social_data()`): what a chatting dwarf's panel says, and each topic's line, picture,
mime and tone.

It also owns the dwarf stats (doc 41, "Stats"), `data/dwarves/stats.json`:
`get_stat_data()`, `stat_ids()` in the sheet's order, `stat_definition()`, `stat_steps()`
and `stat_word()`; and each profession's main and second stat, `profession_stats()` and
`profession_fit()`. Each `DwarfAgent` holds its own `stats` (stat id → step), and
SaveManager's catalogs carry the stat ids and steps for the save check. A dwarf's health
(`get_health()`, a preloaded `DwarfHealth`) keeps its points in the shared `HitPoints`
component (`scripts/components/HitPoints.gd`: a maximum, what is left and a floor), which
animals and doors will use too.

### `SaveManager` *(save/load persistence — the save spec)*

Sole owner of runtime save-file I/O, the manual quick save at
`user://saves/quicksave.json`, the independent five-minute save at
`user://saves/autosave.json`, and the player's named saves in `user://saves/named/` (Save
as…, doc 23). It records the deterministic world seed, clock/weather, and
authoritative scene deltas while leaving tasks, reservations, navigation data, renderer
meshes, and other derived caches transient. The autosave timer advances only when world
generation is complete and no save or load is running. Manual saves do not reset it;
a completed load does, so a load is never followed by an immediate autosave.

**The title screen and the world (2026-10-25, doc 23 "The title screen").** The game opens on
`scenes/main/title_screen.tscn` (`TITLE_SCENE`), which holds the clock and is in the
`title_screen` group.
- From the title, `request_continue()`, `request_new_game()` and Load enter
  `debug_world.tscn` (`WORLD_SCENE`) with `change_scene_to_file`. In a world they reload it as
  before.
- Either way Godot takes the old scene out of the tree before the request returns. Code
  that runs after it on the old scene must not need the tree, and queued layout callbacks
  return when `is_inside_tree()` is false (`DockUI`, `TitleScreen`). A callback on a detached
  dock once stopped a load with a null viewport (doc 161).
- `request_continue()` loads the newest valid save, ranked as startup resume ranks them.
- `request_quit_to_title()` clears the world's runtime state, as New game and Load clear it
  (`_clear_world_runtime()`), then shows the title. It saves nothing; the game menu saves
  first when the player asks it to.

When the world scene starts on its own (the editor's Run Current Scene, tests, tools), the
renderer asks SaveManager for its seed before generation. On this first request only,
SaveManager selects the newest valid quick save, autosave, named save or matching backup by
`saved_at_utc` (file modification time is a fallback for old metadata). Equal times rank a
primary above its backup, then the newer file, then the quick save, the named saves and
the autosave in that order (doc 240). It reads bounded headers to rank candidates, then validates in order.
Temporary transaction files are excluded. The selected world generates once and
uses the existing owner-restore pipeline behind the loading screen. Startup
fallback never repairs or overwrites files. With no valid save, generation starts
normally. Manual Load keeps its explicit slot and backup-repair behavior.

The game menu's **New game** (once its question is confirmed) uses the same scene-replacement/reset boundary,
bypasses startup resume, chooses a fresh seed and resets the configured calendar,
speed, pause and seeded weather. It discards unsaved session state and leaves
existing save files intact. Normal five-minute autosaving resumes in the new
world. Save/load/New Game cannot overlap an active save or restore.

For the game menu it also reads:
- `save_slots()`: the quick save, the autosave, then the named saves that exist, newest
  first. Each slot gives its existence, `saved_at_utc`, the settlement's name
  (`colony_name`) and clock (season, day, year, hour) from the first 8 KB of its file,
  where the clock and the names always come first (JSON sorts the keys). A named slot
  (`named`, id `named_<file>`) also gives its `save_name`, its `world_seed` from the last
  4 KB, where it sorts, and `bytes`, the size of its file and backup;
- `colony_saved_unix()`: when this colony was last saved. SaveManager keeps, by slot, the
  save the colony was loaded from and then each save of it, and gives the newest. Deleting
  a slot takes its save out, so the menu never names a save that is gone. It is 0 after New
  game, Quit to main menu, or once every save of the colony is deleted.

**Named saves** (2026-10-26, doc 274):
- `request_save_as(name)` writes the colony under a name the rules in `SaveName.gd` allow,
  through the same transaction and backup as the two slots, with `save_name` beside the
  clock. A name already in use, capitals aside, replaces that save; the game menu asks first.
- Each lives in `named/<file>.json` with its backup and temporary files. The file is named
  after the save, as a blueprint's is ("Before the flood" is `before_the_flood.json`, with a
  number added while the name is taken; a Windows device name gets `_save`). The name itself
  is kept inside, so any letters work. Any save file put in the folder is listed, its name
  falling back to the file's.
- `request_load_save(id)` loads a slot by its `save_slots()` id, the quick save and the
  autosave too. `request_delete_save(id)` deletes any slot's save, the quick save and the
  autosave too (owner, 2026-10-26), with its backup and unfinished writes, whether or not it
  would load. The player's own go to the Trash (`OS.move_to_trash`); test storage
  (`configure_storage_for_testing`, which also moves the named folder) deletes outright, so
  tests never fill the player's bin. A deleted quick save or autosave is written again by
  the next Save game or autosave. `open_saves_folder()` shows the named saves' folder.
- Notices name a named save in quotes: "Saved as "Before the flood".", "Loading "Before the
  flood"…".
- There is no limit on named saves (owner, 2026-10-26); the Load page shows how many there
  are and the room they take. A 5-dwarf colony writes about 12.5 MB, indented with tabs
  (about half that without indentation), so a save and its backup take about 25 MB and
  twenty named saves about 500 MB.
- A named save is replaced or deleted only when the player says so. After a schema change,
  or content the game removes, it stays on disk but cannot load, and Load says why; Delete
  clears it. The todo's "Saves from another build are deleted by the next save" concerns
  the quick save and the autosave.

Writes use a shared transactional path: its private `SaveFileStore` writes and validates a temporary
snapshot, rotates only the selected slot's valid primary to its own backup, then promotes
and revalidates the new primary. An invalid primary cannot displace a valid backup, and
autosave never touches manual-save files. Each step renames the staged file over its target in
one move, never deleting the target first: that is the filesystem's safe replace, so a power
cut leaves the old file or the new one, never neither (2026-11-09; deleting first could leave
both the primary and the backup empty; `SaveWorkerChecks`, "safe replace"). Loading either slot falls back to its matching
backup when necessary and repairs its primary before replacing the world.

A save captures private owner data and registry catalogs on the main thread, then one
worker formats, encodes, validates, rotates, and frees that data. Water, mining and
items use `capture_save_state()` plus `SaveSnapshotPreparation`; other owners use a
deep copy of `serialize_state()`. Captures hold only privately owned data: no live
Nodes, Resources or containers shared with gameplay. A new capture format needs a
matching `SaveSnapshotPreparation` case and equality tests against its
`serialize_state()`. `SaveManager._build_snapshot()` / `_collect_scene_state()` build the
same snapshot directly on the main thread; the game never calls them, but they are the
independent reference `SaveWorkerChecks` (gate, through `SaveManagerRoundTripTest`)
compares the worker's output against, so they are not dead code (doc 258).
Workers never access the active scene or registries.
Normal frames join only completed tasks; shutdown joins an outstanding save.
Save request booleans mean acceptance. `save_finished` / `autosave_finished` report
commit completion, so a caller that loads or quits after a save waits for them.
Additional saves and loads are rejected while a writer is busy. Most of a save's cost is
validation (reading the files back) and the backup rotation; they moved to the worker
rather than being trimmed, since they are the save contract (doc 192).

`SaveSnapshotValidator` checks metadata, clock/weather, all current owner sections,
required fields and typed collection records before load resets anything. Empty
collections are valid; missing sections, empty owner dictionaries and mistyped values
are rejected (the guide's two sections may be missing: see the table below). The same
check protects temporary commits and backup rotation.
Structural rules:

- Integer fields accept finite whole JSON numbers but never coerce strings or booleans.
- Cells are exactly three whole numbers; vectors are exactly three finite numbers.
- RNG state (weather, wildlife, world events) is canonical decimal text that fits a
  signed 64-bit integer; a JSON number cannot hold every bit of it.
- Named content (furniture, items, recipes, tree species and stages, plants, field
  crops, materials, blocks) must exist in the current registry catalogs.
- A field the game always writes is required; only genuinely optional data carries the
  schema's `?` prefix. Restorers read required fields directly, never with a fallback
  default (doc 258).
- `project` must be `Deepdraft`, the world seed nonzero, and `schema_version` exactly
  the current version (4). It went from 2 to 3 on 2026-11-22, when the cliff passes changed
  the ground a seed makes, and to 4 on 2026-11-24, when the id `base:furniture:hearth` went
  from the 2 × 2 room heater, now the fire stone, to the hearth that stands against a wall: a
  save from before would have stood a hearth where each fire stone stood. An id that changes
  its meaning ends saves this way; an id that is only dropped is refused by name. Any other version, or an outdated water `layout_version`, is
  rejected; there are no migrations.

This is structural validation plus a few cross-section identity checks (water stones,
furniture Moves, bed owners), not exhaustive gameplay validation. The stone and Move
checks count goods wherever a save holds them: loose, in stockpile zones, in storage
furniture and carried (`SaveSnapshotValidator.saved_goods`). A new place that holds
goods belongs there too, or every save fails while a Move's packed piece sits in it (the
finished goods pallet did until 2026-11-09). Errors name the failing field. A failed save or load shows
its reason in a toast and also logs it as a warning (`SaveManager._notify`). If both
generations of a slot are invalid, the load reports failure without pausing, resetting
or reloading the running colony.

Scene nodes, and the autoloads TaskManager, WaterManager, EventLog and ColonyJournal, opt in through the
`save_state_owner` group and expose:

```gdscript
func save_section_key() -> String
func save_restore_priority() -> int
func serialize_state() -> Dictionary
func restore_state(state: Dictionary) -> void
```

Section keys must be unique. Restore priorities encode dependencies (lower restores
first; equal priorities have no dependency on each other):

| Priority | Section | Owner | Authoritative content |
|---:|---|---|---|
| before owners | `terrain` | `WorldData` via SaveManager | One final block key per changed cell |
| before owners | `exploration` | `InteriorTracker` via SaveManager | Known cells and discovered cave IDs |
| 5 | `jobs` | `TaskManager` (`WorkJournal`) | Order identities and bounded diagnostic history |
| 10 | `mining` | `MiningDesignationController` | Outstanding mining-zone block sets |
| 11 | `water` | `WaterManager` | Water volumes, active/displaced queues, spring/outlet state, water stones, moisture |
| 15 | `flora` | `SurfaceFloraSpawner` | Changed trees, felling/harvest work and crop cycles |
| 15 | `construction` | `ConstructionController` | Unfinished areas, staged materials, partial work, next ID |
| 16 | `surface_details` | `SurfaceDetailManager` | Removed/changed details, planted shrubs and flowers, growth and regrowth; the woodland food that stands, with the day each came up |
| 20 | `settlement_flag` | `FlagPlacementController` | Founded state, last anchor, the settlement's name and founding day (the physical flag belongs to furniture/items) |
| 30 | `stockpiles` | `StockpileDesignationController` | Zones, filters, priorities and stored stacks |
| 35 | `fishing` | `FishingSystem` | Fishing zones (their spots and Keep) and each water's fish stock with the day it was counted (doc 289). Zones are player orders and catches change the stock, so neither comes from the seed; spots and their leases are rebuilt on restore |
| 36 | `farming` | `FarmingSystem` | Fields (doc 309): each field's tiles, its plan (a crop for each season, or rest) and its plants with the days grown, ripe or picked, and work begun on a tile. Tilled soil saves with the terrain; a Farmer's places and their leases are rebuilt on restore, and growth starts afresh at the first hour after a load |
| 40 | `furniture` | `FurniturePlacementController` | Ghosts, installed pieces (a storage piece with its stacks, filter and priority, doc 294), uninstall flags, Move records |
| 41 | `ladders` | `LadderSystem` | Routes, build/removal progress, next ID |
| 50 | `items` | `ItemDropManager` | Loose items: key, position, yaw, count, permission, identity, material |
| 60 | `dwarves` | `DwarfDirector` | Roster identity, appearance, professions, position, needs, mood, carried cargo, equipment, and the newcomers still walking in (`arriving`: id, `near`, `retried`; doc 51, "Newcomers") |
| 65 | `wildlife` | `WildlifeManager` | Populations, needs, motion, herd/flock identity and RNG state, and the colony's cat (`cats`: the animal state plus `pet`, its name, look and bonds; doc 45, "Saved") |
| 66 | `world_events` | `WorldEventDirector` | Arrival schedules, active groups, hunting pressure, history |
| 70 | `worker_crafting` | `CraftingManager` | Orders, quantities/mode, pause state, partial work, allowed ingredients, and each batch drying on a workshop (`batches`: its rack, fish and the hour it was hung) |
| 70 | `camera` | `Camera` | Target position, zoom, pitch, orbit |
| 80 | `slice` | `SliceController` | Active/seeded state, current plane, last manual plane |
| 90 | `events` | `EventLog` | The event log's entries (at most 200), each a line code and its fields with no sentence, pinned warnings, the next id and the last seen |
| 90 | `journal` | `ColonyJournal` | The journal's lines (at most 200), as codes with no sentence: day, topic, complaint or praise, the dwarves sharing it, the speaker, their name, and the taste a room's thought names |
| 90 | `first_steps` | `FirstSteps` | The First steps card (doc 23): the steps the colony has ticked (`done`) and whether the card's ✕ hid it (`closed`). A tick outlives its evidence and a ✕ is the player's, so neither can be worked out again. May be missing: see below |
| 90 | `tips` | `GuideTips` | The tips the colony has been told (`seen`; doc 23), so none is told twice in one colony. May be missing: see below |

**The guide's two sections may be missing** (the owner's choice of 2026-11-26). They came
when the guide's memory moved from the player's files into the save, and no save was to end
for it, so the validator lists them as `?first_steps` and `?tips`.
- A save without them loads with their owners untouched: the card starts from what the colony
  shows, and every tip is untold.
- A section that is there is checked as any other: its fields are required and typed.
- The ids in them are codes only. On a load the guide passes over a step or a tip the game
  no longer has, so rewording the guide's data ends no save.
- They are the only sections a save may lack. Any other new section is required, as above.

`clock` and `weather` sit beside `scene` at the top level and are owned by
`WorldClock` and `WeatherManager`. `colony_name` beside them is a copy of the flag's name
for the Load list; restoring reads the name from `settlement_flag`. Adding a new
authoritative scene system requires
adding this contract, a row here, a matching `SaveSnapshotValidator` schema, and a
note on why its data is authoritative rather than seed-derived or transient.

Saving is observational: `serialize_state()` must not pause the simulation, release a
task, clear a reservation, move an entity, drop an item, or otherwise change gameplay.
Loading is a world-replacement boundary:

1. Read and validate the slot's primary file. If it is missing or invalid, validate its
   backup; a valid backup is copied back over the primary before the load continues.
2. Store the snapshot as the pending restore and pause the clock.
3. Reset transient autoload state: `TaskManager`, `StockpileManager`, `InteriorTracker`,
   `RoomManager`, `NavGrid`, `PlacedEntityRegistry`, `EventLog`, `ColonyJournal`,
   `WorldGenerator` and `WorldData`.
4. Reload the current scene; `SkyController` rebinds to it.
5. The renderer takes the saved seed from `generation_seed_for_new_scene()` and the saved
   slice plane from `pending_slice_for_new_scene()`, so overview tiles are cut correctly
   on their first build.
6. Wait until the maps are ready and generation is idle, then two quiet frames for scene
   owners and seed-derived flora to finish their deferred hookups.
7. Inside one `WorldData` edit batch (with `WaterManager.begin_terrain_restore()` open),
   restore terrain, then exploration, then every owner in priority order. Closing the
   batch flushes one dirty notification per affected chunk.
8. Rebuild `StockpileManager` totals, then restore clock and weather last.
9. Print `LoadPerformance`, clear the pending snapshot, reset the autosave counter and
   report the result (backup recovery is reported explicitly).

Derived systems rebuild through their normal paths: installed entities repopulate
occupancy, designations and work sources post fresh leases, dwarves register with
`TaskManager`, doors rebuild rooms, and exploration plus terrain rebuild interior air.

| Persisted | Rebuilt or regenerated |
|---|---|
| World seed | Untouched terrain, water bodies, strata, resources and seeded flora |
| Calendar, speed/pause, weather and weather RNG | Render meshes, lighting and dirty queues |
| Final terrain and exploration | Interior air index, rooms and temperature |
| Every scene section in the table above | Task objects, statuses, assignments, leases and backoff |
| Job order identities and diagnostics | Item, block, seat and work reservations and claims |
| Loose, stored and carried item identity | Navigation caches and `PlacedEntityRegistry` occupancy |
| Partial work on plans, trees, shrubs and recipes | Stockpile totals, executor phases, animation timers, audio |

Assignments seen just after a load may differ from the moment of saving, because tasks
are reconstructed; the save itself never touched them. Carried cargo is the one
boundary case: the save records it in the carrier's `carried_items`, and only on load
does it become loose items around the carrier's saved feet, where rebuilt work sources
can reclaim it. Saving never drops a carried item.

Regression: `scripts/tests/SaveManagerRoundTripTest.gd` (in the gate and the `saves`
area) prints `SAVE_MANAGER_ROUND_TRIP_OK`. It uses its own `user://` directory and covers
manual/autosave round trips, a named save written, replaced and loaded through the game
menu, then deleted (after which the colony no longer counts as saved), the quick save and
autosave deleted even when broken, slot isolation, backup rotation and recovery, malformed
snapshots, carried cargo and the weather sequence. `StartupSaveTest` ranks a newer named
save first.

Terrain installation opens `WaterManager.begin_terrain_restore()` before applying
final block values. Water records affected columns without simulating intermediate
displacement; its priority-11 `restore_state()` installs saved mass, active/displaced
queues and moisture, rebuilds derived caches, and closes the boundary. This entire
phase is synchronous. Ordinary gameplay edits retain immediate water responses;
other terrain listeners still receive exact block events and coalesced chunk updates.
Why the boundary exists is in doc 33, "Saved-world restoration" (doc 247).

`SurfaceFloraSpawner` saves only changed trees in the required `flora` section:
species/stage identity, floor origin, partial felling work, designation and felled
records. Seeded visuals remain derived; felled records prevent regeneration and
never replay item drops. An empty `trees` array represents the untouched forest;
missing sections are rejected under the current development-save policy.
Fruit picking (roadmap 84, extended to apples in 252) adds an action, separate
felling/harvest work, a harvest-work cycle and a completed crop cycle to those
same changed-tree records. Worker leases remain transient. Crop visuals and
readiness reconcile with the restored clock, including a different year in the
same season; restoring or streaming a picked tree never renews its crop.

### `WorkFeedback` (doc 48 — chopping/mining sound and dust, 2026-10-04)

New and replacement audio follows the [recorded sound workflow](../../CLAUDE.md#sound-workflow):
real recordings by default, documented sources and edits, and owner listening review.

Owns `data/audio/work_feedback.json`, cached work/wildlife WAVs, the runtime
`Work` audio bus, a capped eight-voice pool, and up to twelve transient dust
bursts. This shared presentation service is a deliberate exception to the usual
scene-node presentation split: work executors and world owners can emit short
feedback without depending on a particular scene hierarchy. It has no simulation
state or save section. Scene exit/replacement stops sounds and frees all effects;
the shared asset bank and volume/mute setting remain available. When it binds to a
scene it adds one hidden dust instance (skipped headless) so the bursts' shared
mesh/material pipeline compiles while the world loads, not at the first impact; it
is freed with the other transients (doc 24, "Work effect preparation").

A dwarf's voice (2026-11-21, doc 315; doc 41, "Company") is `play_voice(kind, source, voice)`:
one clip of `chatter` while a dwarf has the turn in a chat, or of `hello` in passing, which
follows the dwarf as a snore does. `voice` is the dwarf's place from 0 to 1 in the kind's
`pitch_low` to `pitch_high` (0.86 to 1.18), so each dwarf speaks at its own pitch; this is the
one place a recording's pitch is changed on purpose, on the owner's word. It returns the
clip's playing time in real seconds, or 0.0 when nothing was played (paused, out of earshot,
inside the kind's cooldown, two voices already talking), and the caller keeps its own clock.
The two kinds share the voice group `voices`, two at once at most. The clips are recorded:
twelve runs of a man saying "blah" and three greetings ("hey", "hello", "yo"), CC0, from
public previews, built by `tools/generate_voice_audio.py` from
`tools/audio_sources/dwarf_voices/` at mono 24 kHz. In game the chatter measures about −37 and
a hello −35 on the yardstick that puts a hammer at −22 and a footstep at −43.
`DwarfVoiceAudioTest` holds the banks and the playback.

Promotion feedback (roadmap 102) adds one bounded nonspatial notification player
on the same Work bus. Only a completed profession change triggers it; it remains
audible while the world clock is paused and outside the camera/slice. Scene
cleanup stops it alongside world voices. Equipment previews remain read-only UI
data from the owning profession/item registries, not a second equipment inventory.
The chime is `assets/audio/ui/promotion.wav`, a recorded glockenspiel chord by
schreibsel (CC0), rebuilt by `tools/generate_promotion_audio.py`. The full decoded
MP3 preview, credits and edit profile live in `tools/audio_sources/promotion/`.
A continuous excerpt retains the recorded pitch and decay, with gentle filtering
and edge fades. It keeps the previous 1.25-second length and peak ceiling; the
recording's sharper strike makes its average level 3.3 dB lower. Its `promotion`
profile in `work_feedback.json` sets the level and a 0.2-second cooldown against
rapid repeats.

`Camera` provides the centre-screen, slice-aware terrain hit and actual camera-to-hit
distance through `get_work_audio_context()` and the `work_audio_view` group. The ray
is shared once per process frame by all sound owners; a terrain miss falls back to
the pivot, and detached cameras return no context (milestone 169). Horizontal
focus distance supplies attenuation, zoom reduces gain, and native positional
audio supplies subtle stereo panning. The `work_feedback_slice` group exposes
the current slice height. No world or yield RNG is consumed. `set_volume_db()`
and `set_muted()` control the work bus. The Audio tab of the game menu's Settings exposes this as Effects,
beside the independent Ambience channel (milestone 168).

Recorded dwarf footsteps use the same Work bus and voice pool. `DwarfMovement`
emits at each half-cycle foot landing, driven by distance travelled; arrival at a
waypoint includes the last travelled segment. A stalled frame emits at most one
step, and inaudible contacts are never queued. Stationary posing, climbing and
unsupported feet emit none. `WorkFeedback.play_footstep` reads the actual support
block: grass selects grass, dirt selects earth, built logs select wood and other
solid floors select stone. These mappings live in `work_feedback.json.footsteps`.
The four banks share a three-voice cap within the existing eight-voice pool, play
at −15 dB within 18 blocks and fade with zoom, becoming silent beyond zoom 48.
Hidden/sliced-away sources, loading, pause and zero speed prevent new footsteps;
pause freezes active tails, while hidden/deleted sources stop them. The usual
small random pitch variation remains independent of simulation speed.

The 22 mono one-shots in `assets/audio/dwarves/footsteps/` are prepared offline by
`tools/generate_footstep_audio.py` from Fission9's CC0 recordings. Stone and wooden
plank steps are direct boot recordings; grass combines recorded thuds and grass
foley made by the uploader, and filtered gravel supplies earth-path foley.
`tools/audio_sources/footsteps/` retains complete source masters decoded from
public HQ MP3 previews, source links and exact edit profiles. Preparation trims,
filters, fades the edges and adjusts gain without changing speed or pitch.

Chop and pick events originate at the dwarf's animation contact crossing.
Worker crafting reuses the wood-chop bank at axe contact, with its order's
clamped work progress driving timing across interruptions (see doc 64).
Construction's stone-hammer knocks (`WorkFeedback.play_hammer`, six recorded
stone-on-stone contacts prepared by `tools/generate_hammer_audio.py`) fire when the builder's clamped work
progress crosses the 0.72 contact phase of each one-second cycle
(`DwarfConstructionPose.CONTACT_PHASE`), so a stalled frame plays at most one hit and
resumed work never replays old ones. They pause with the simulation, and game speed
changes their cadence, not their pitch (doc 205).
Mining reservations route impacts through their controller, which supplies the
struck face's visible material without revealing concealed resources. Completion
effects originate only from committed felling/mining paths, with material and
position captured before removal; restoration and streaming never replay them.
Particles use simulation time; brief audio tails finish in real time. Headless
simulations still exercise event/pool logic but do not start mixer playback.

The hammer bank uses six distinct contacts from xtra1's CC0 recording of two
apple-sized stones struck together, as foley for the stone-headed tool. Each
0.28–0.33-second cue starts its impact within eight milliseconds, preserving
contact timing and a short natural tail. Average levels match the old cues or
sit up to 1.1 dB lower, with peaks capped at their former limits. Tree-felling
completion uses ecfike's CC0 recording of a real tree falling on a farm. Its full
4.52-second crack, crash and settling tail replaces the former 0.68-second wood
thump, at the same average level and with a lower peak. The existing eight-voice
pool, distance/slice attenuation, event triggers and cosmetic pitch variation
remain unchanged. Source masters, credits, hashes and crop/filter/fade profiles
are in `tools/audio_sources/hammer_tree/`; `tools/generate_recorded_work_audio.py`
rebuilds all seven mono 48 kHz PCM16 files, and both hammer and chopping generators
delegate their recorded outputs to it. Masters are decoded from public HQ MP3
previews; original uploads were not downloaded (xtra1 uploaded MP3, ecfike WAV).
Preparation preserves recording speed and pitch.

The six axe, six stone-pick and six soil-mining cues also use CC0 recordings.
xkeril's small axe striking a large dry branch supplies chopping, Sadiquecat's
garden pickaxe hitting rock supplies stone mining, and RavenWolfProds's shovel
entries into a bucket of dirt supply soil-mining foley. Each variant is a separate
contact. Axe clips last 0.27–0.31 seconds, stone 0.32–0.36 and soil 0.34–0.36;
each contact starts within 13 milliseconds. The pickaxe uses the right microphone
placed at ground level for impacts, avoiding the separate left microphone on a
cardboard box. Axe stays mono and soil averages its stereo microphones.
`tools/audio_sources/chopping_mining/` stores complete HQ MP3 preview masters,
CC0 credits, hashes and edit profiles; original lossless uploads were not downloaded.
`tools/generate_chopping_mining_audio.py` delegates processing to the shared
recorded-work helper, and the existing chopping/mining generators use those
outputs. Filtering and edge fades retain short natural tails at unchanged pitch
and speed. The former peak ceilings keep average levels equal to or below the
old cues: at most 1.7 dB lower for axes, 1.6 dB for stone and 3.9 dB for soil.
The shared axe bank also updates crafting and mining built wood. Runtime contact
rules, material selection, gains, voice limits and cosmetic pitch variation stay
unchanged. All 25 work WAVs and the promotion chime now use recordings.

Rabbit/deer/wolf feedback (roadmaps 91–93) extends this same bus/pool with per-kind profiles.
Selection allows paused playback and a real-time click cooldown. Grazing pauses
its current short phrase with simulation and requires a visible, living scene
source still in the Grazing activity (Eating for wolves). Weak source references update position
and retire tails on hide/removal/restore. WildlifeManager observes existing meal
progress crossings; these terrestrial cues add no animal RNG consumption or
save fields. Ducks also use the same bus/pool for quacks and landing splashes.
Their quack interval is a saved behavior timer driven by the duck's RNG;
playback variation uses cosmetic RNG and voices are not serialized. Work impacts
retain their existing real-time tail and attenuation defaults.

Fishing's cues share the bus and pool, each played as `DwarfFishingPose` crosses its mark
(`DwarfWorkExecution`, `WorkFeedback.play_fishing`): `fish_cast` as the rod starts forward
(`CAST_SWING`), `fish_plop` as the float lands (`CAST_END`), `fish_bite` at the bite
(`BITE_START`), `fish_land` as the fish comes out (`LANDED`; `fish_land_big` for a Ranger's big
fish) and `fish_flop` at each of the two flaps of the catch on the line (`FLAPS`). Each is its
own kind with its own level, cooldown and voice cap, so one never silences the next.

All 17 fishing one-shots are recordings (2026-11-12, doc 305), mono 48 kHz like the other work
cues, rebuilt by `tools/generate_fishing_audio.py` through the shared recorded-work helper.
`tools/audio_sources/fishing/` holds eight CC0 masters decoded from public HQ MP3 previews, the
credits, hashes and each cue's crop, filters, fades and level:
- **the cast:** three swings of a bamboo fishing rod (Mrthenoronha), a rod without a line;
- **the float landing:** three pebbles falling into a pond (HenKonen), foley for the float;
- **the bite:** a fish jumping and splashing at the surface (paulprit);
- **the landing:** a fish splashing as it is released back into the water (paulprit), which
  stands for one coming out; a big fish takes two longer stretches of a fish jumping;
- **the flaps:** three single flops of a fish on land (RatBird).

Until then the three cues a catch had all reused the ducks' lake splash at −18, −13 and −10 dB,
which sat at or under a footstep. By the same measure (the A-weighted level of a cue's loudest
eighth of a second, at its in-game level) the swish and the plop now sit just above a footstep
and the landing about level with a duck's quack; a big fish's landing is a little louder, still
under an axe. The owner's ear decides the levels (`fish_*` in `profiles`).

The basic smelter's cues share the bus and pool too (2026-11-13, doc 307; doc 44, "Charging the
basic smelter"). A copper bar's charge plays `smelt_toss` as each lump lands in the pot,
`smelt_log` as a log goes into the fire hole and `smelt_blow` as each breath's blow starts, each
when the work passes its mark (`DwarfSmeltPose.cues`, `WorkFeedback.play_smelting`); `smelt_bar`
plays when the cast bar is taken off, as the recipe's `collect_sound` (`play_collect`). All twelve
are recordings, mono 48 kHz, rebuilt by `tools/generate_smelter_audio.py`;
`tools/audio_sources/smelter/` holds nine CC0 masters decoded from public HQ MP3 previews, the
credits, hashes and each cue's crop, filters, fades and level:
- **the lumps:** three rocks thrown onto a pile of rocks (Nox_Sound);
- **the logs:** three logs thrown onto other logs (Vrymaa), foley for a log pushed into a stone
  hole;
- **the breaths:** one blown through the plastic pipe its uploader blows a charcoal fire with
  (pbimal) and two through a cardboard tube (SuzieHanna); no fire burns in any of them, and each
  is 1.2 s of a longer breath, to fit the pose's blow;
- **the bar:** three drops of an aluminium ingot on a concrete floor (wjoojoo), foley for copper
  on stone, low-passed at 8 kHz because aluminium rings brighter.

By the measure above the lump and the log sit about level with a fish being landed, under an axe;
the breath sits between a rod's swish and that landing; the bar is level with the landing. The
smelter's fire is under `FurnitureFireSound` below. None of it has been listened to: the owner's
ear decides the levels (`smelt_*` in `profiles`).

A field's cues share the bus and pool too (2026-11-14, doc 309; doc 42, "Fields"). `farm_hoe` plays
each time the copper hoe bites the ground, as the work passes the pose's contact
(`DwarfHoePose.CONTACT_PHASE`, `WorkFeedback.hoe_impact`, which also raises the dust a pick raises
from that soil); `farm_sow` plays as a tile's sowing ends and `farm_pull` as a ripe tile's pulling
ends (`DwarfWorkExecution`, `WorkFeedback.play_farming`). Each is its own kind with its own level,
cooldown and voice cap, heard as far as a catch is. All thirteen are recordings, mono 48 kHz,
rebuilt by `tools/generate_farming_audio.py`; `tools/audio_sources/farming/` holds four CC0 masters
decoded from public HQ MP3 previews, the credits, hashes and each cue's crop, filters, fades and
level:
- **the hoe:** six strokes of a mattock digging a garden (maxthrower), foley for the hoe. A mattock
  is the heavier tool, so its thud under 100 Hz is turned down. Each cue is the chop and the soil
  crumbling after it. The upload repeats one stretch of itself; each cue is a stroke of its own;
- **the pull:** one plant pulled up out of the ground with its roots snapping (Jofae), and three
  tears of a weed (14FPanskaBenesova_Barbora), which stand for a crop pulled;
- **the sowing:** three strokes of a hand brushing the ground (NeoSpica), foley for a hand sowing:
  no seed is heard.

By the measure above the hoe sits between an axe and a fish being landed, under the pick's own soil
cue; the pull about level with a breath on the smelter's coals; the sowing just under a duck's
splash, between a footstep on earth and one on stone. None of it has been listened to: the owner's
ear decides the levels (`farm_*` in `profiles`).

`WaterSound`, a child of `WaterRenderer` (doc 108), owns exactly two spatial loop
players on the Work bus: a waterfall rush and a softer river bed. `WaterAudioBank`
loads and caches recorded mono PCM loops on a background thread. Stream paths in
`data/world_gen/water.json` point to the 29-second river and 31-second waterfall
assets under `assets/audio/ambience/water/`. They use CC0 recordings by
SamsterBirdies and Brikaro, with two-second loop crossfades. The river uses soft
peak control to retain the previous average level; the waterfall's natural
dynamics put its average level 2.1 dB below the prior synthetic loop. Every
quarter-second it samples visible falling faces (drops over one block; a fall whose top
the cut hides counts while more than a block of its sheet shows, since 2026-11-20) and the
sparse measured current field near the listening focus. Nearby sources set each
voice's position, and its loudness is the loudest contribution, never a sum per
voxel; position and gain ease over 0.7 s, and the river recedes beneath a close
waterfall. Still lakes, films, and dry, undiscovered or sliced-away water supply no
voice. Pause, zero speed, loading, hidden water or a missing camera silences both,
and speed never changes pitch. Tuning is `audio` in `data/world_gen/water.json`:
the waterfall plays at −19 dB out to 65 blocks, 10 dB under its first mix because
its continuous rush masked work, fire and dwarf sounds in playtesting (2026-10-11);
the river at −17 dB out to 30 blocks. Beyond each layer's `max_zoom` it fades out.

`FurnitureFireSound`, a child of `FurniturePlacementController` (doc 117), gives
installed fires their crackle: every definition with a `fire_sound` (`campfire` for
the campfire, the fire stone and the hearth, `torch` for the log torch, `smelter` for the basic smelter). A
fed fire is silent while cold (docs 279, 34), and a workshop whose fire is its batch's (the
basic smelter) while its coals do not show (`FurnitureFires.burning`, doc 44). It loads a loop
for every kind `fire_ambience` holds. It keeps at most four spatial
loop players on the Work bus and every quarter-second picks the strongest visible
sources by camera focus, zoom and height difference. Voices share one power budget,
keep their playback phase while chosen, and fade. Pause, zero speed, loading, a
missing camera, hidden or sliced-away sources and removed pieces are silent; plans
and packed pieces never sound, and speed never changes pitch. Tuning is `fire_ambience`
in `data/audio/work_feedback.json` (campfire 20 blocks at −10 dB, torch 12 at −15 dB,
smelter 20 at −13 dB: its loop is brighter, so that level matches the campfire's by the
A-weighted measure). The smelter's 29-second loop is the fire of a wood-fired pottery kiln
(nicotep, CC0), foley for a smelting fire; its master, credits and edit profile are with the
smelter's other sounds in `tools/audio_sources/smelter/`, and `tools/generate_smelter_audio.py`
makes it as the campfire's is made (2026-11-13, doc 307).
The campfire and torch loops in `assets/audio/ambience/` use two CC0 wood-fire recordings: aerror's
campfire supplies the 29-second loop of the campfire, the fire stone and the hearth, and TheWoodlandNomad's log
fire supplies the 12-second torch loop as small-flame foley. The torch source is
a log fire, not a recording of a torch. Source masters, credits and edit profiles
live in `tools/audio_sources/fire/`; masters were decoded from public HQ MP3
previews, not original lossless uploads. `tools/generate_fire_audio.py` rebuilds
both offline with filtering and two-second loop crossfades. Campfire soft peak
control tames close-mic wood pops; torch removes more bass and upper crackle.
The peak ceiling keeps their average levels about 1.6 and 4.7 dB below the former
assets respectively, while runtime gain and range stay unchanged. The player
loops a duplicated stream; existing import settings remain in use.

`AmbientAudio` (docs 168 and 170), an autoload after SaveManager, owns the
environmental soundscape, its separate Ambience bus, `data/audio/environment.json`
and the `user://audio.cfg` preferences. It combines clock/sky anchors, weather,
nearby flora and physical sky exposure. Only a scene whose live camera is in
`work_audio_view` gets sound, so asset viewers and unrelated fixtures stay silent.
Per scene it builds ten loop players and a shared three-voice phrase pool (at most
one phrase per family), and frees them synchronously at scene exit, on loading or
when the listening view goes; a restored scene builds one fresh set. Every 0.75 s
it reads physical sky exposure at the listening focus from UndergroundLighting: a
slice that removes a roof only visually never brings outdoor sound in, and enclosed
space gets a quiet sheltered-air bed instead.

The layers follow the sky's own seasonal sunrise and sunset anchors, the weather
and the season (weights in `environment.json`). Wind stays audible at overview
zoom; foliage rustle comes from nearby live, visible trees; birds sing by day, with
shorter gaps around sunrise; crickets, owls and chirps come with the dark; autumn
adds dry leaves and winter a wind texture and tree creaks; winter and snow silence
insects and frogs. Overcast strengthens the wind and thins the calls, fog quiets
everything, rain plays outdoors and recedes to roof patter under a nearby roof,
deep underground stays quiet, and only storms thunder. `EnvironmentSoundSources`
makes bounded, read-only queries of live state for the local details: shoreline
laps (and warm-night frogs) need standing water beside a solid bank, cave drips a
discovered natural cave with real water, and howls a nearby awake wolf. Hidden,
sleeping, hunting, eating or fleeing wolves stay quiet; a howl follows its wolf and
stops when the wolf no longer qualifies. Sources are weak references. Wolf howls
use Effects; every other layer uses Ambience.

Playback runs in real time: pause softens the loops to 25% (`pause_gain`) and stops
phrases, gains move over four seconds, and game speed never changes pitch.
Cosmetic choices use AmbientAudio's own RNG, never simulation or weather RNG, and
nothing enters a save. Both environment generators now prepare recorded sources;
`tools/generate_environment_audio.py` provides their shared PCM writer.
All three tree creaks use Comradar's CC0 recordings of trees moving in wind,
prepared by `tools/generate_wood_creak_audio.py` and delegated to by
`tools/generate_environment_details.py`. They retain their complete 3.18, 2.05
and 2.85-second events at natural speed and pitch, averaged to mono 22.05 kHz
PCM16, with gentle filtering and edge fades. The former peak ceilings preserve
headroom and put average levels 1.5–5.0 dB below the synthetic versions. Live-tree,
wind, season and visibility eligibility, the −19 dB source gain and 28–65-second
intervals remain unchanged. Source masters decoded from public HQ MP3 previews,
CC0 credits, hashes and edit profiles are in `tools/audio_sources/wood_creaks/`;
the original lossless uploads were not downloaded.
Shoreline and all three cave-drip cues use CC0 recordings prepared by
`tools/generate_water_audio.py`, also called by the details generator. Shoreline
uses Filipe Chagas's rocky-beach lapping, retaining stereo 22.05 kHz PCM16 and
its 33-second loop length, with a two-second crossfade. The three two-second
drip phrases come from nomadas's recording inside the Ojo Guareña cave system,
retaining natural cave reverberation and background drips. They use the left
microphone channel to avoid cancellation in mono. Peak caps leave shoreline
3.6 dB quieter on average; drip 01 is 2 dB quieter and the other drips match
their prior average levels. Runtime eligibility rules are unchanged.
The five water source masters (including river, waterfall and duck splash foley),
CC0 credits, hashes and edit profiles are in `tools/audio_sources/water/`.
Masters are decoded from public HQ MP3 previews, not the original lossless uploads.
Outdoor rain, roof rain and the three thunder cues use CC0 recordings prepared
by `tools/generate_rain_thunder_audio.py`, also called by the details generator.
Outdoor rain uses VanEngelen's open-window recording without thunder; roof rain
uses xkeril's interior roof recording, filtered above 2.8 kHz. Both retain stereo
22.05 kHz PCM16, their 35/37-second lengths and previous average levels, with
two-second loop crossfades. Thunder uses three separate events from Emulius's
recordings after rain had passed. Each mono cue retains one microphone channel
to avoid cancellation between the author's two microphone signals. Trimmed
lead-ins and tails yield 4.40/9.20/10.35-second clips; their natural dynamics and
0.6 peak caps put average levels 0.8–6.1 dB below the synthetic versions. Storm
eligibility, roof attenuation and 35–85-second thunder intervals are unchanged.
Near lightning strikes (doc 24, "Lightning") play three close cracks instead,
`thunder_near_01`–`03` (2026-11-01). They are separate CC0 events: cognito
perceptu's "thunder sharp dry crack 2" and "thunder crack.wav", and TRP's
"200817 Thunder, pretty close crack 4pm". Each is mono, one microphone, starts
about 0.1 s before its crack and runs 7.5–8.3 s. Levels match the distant
thunder's RMS target, with the same 0.6 peak cap.
Masters decoded from public HQ MP3 previews, licenses, channel choices and edit
profiles live in `tools/audio_sources/rain_thunder/`; the original lossless
uploads were not downloaded.
General wind, foliage, autumn leaves, winter wind and sheltered air use CC0 field
recordings prepared by `tools/generate_wind_foliage_audio.py`; both environment
generators delegate those outputs to it. General wind uses YannSauvin's mountain
recording, foliage uses teadrinker's wind through trees, and autumn leaves use
Stek59's wind-blown dry leaves. Winter wind and sheltered air use separate excerpts
of klangfabrik's wind beside a partially open window. Shelter is low-pass filtered
at 450 Hz for enclosed space; it is adapted wind, not a cave recording. The five
loops retain their original 31/29/27/29/23-second lengths, stereo 22.05 kHz PCM16,
average levels and existing runtime settings. Two-second tail-to-head crossfades
join the loops without fading to silence. Masters, licenses, hashes and edit
profiles live in `tools/audio_sources/wind_foliage/`. Masters were decoded from
the public HQ MP3 previews, with anti-alias resampling and supplied stereo channels
preserved; original lossless uploads were not downloaded.
The six daytime bird phrases use separate excerpts of richwise's CC0 blackbird
recording; the three owl phrases use DreamSavvyr's CC0 outdoor owl recording.
`tools/generate_bird_audio.py` and the main environment generator prepare the same
mono 22.05 kHz assets from masters and edit regions under
`tools/audio_sources/birds_owls/`. Wolf howls use Paresh's CC0 wolf recording,
prepared through `tools/generate_wolf_audio.py` from `tools/audio_sources/wolf/`.
The three frog variations are distinct croaks from clif_creates' CC0 recording
of an isolated frog in Ojai, California. `tools/generate_frog_audio.py` and the
environmental details generator use the same master and edit regions under
`tools/audio_sources/frog/`; the clips retain mono 22.05 kHz PCM. Calls are now
individual natural croaks lasting 0.52–0.57 seconds, with the existing warm-night,
water-source and call-interval rules.
The cricket loop, daytime insect loop and three chirp cues use CC0 recordings
prepared by `tools/generate_insect_audio.py`; both environmental generators
delegate these outputs to it. The night loop uses johnnydekk's cleaned cricket
recording, daytime uses floft's forest cicadas, and the short cues use three
separate pairs from HECKFRICKER's close cricket recording. Masters, licenses and
edit profiles live in `tools/audio_sources/insects/`. Loops retain stereo and
their 37/31-second lengths, with 1.5-second tail-to-head crossfades; chirps remain
mono. All retain 22.05 kHz PCM, previous average levels and existing runtime
eligibility, intervals and volume settings.
These recorded banks preserve their natural pitch and phrasing, with light
filtering, fades and levels near the previous assets. The game menu's Settings
page (its Audio tab) calls this
owner for both Ambience and the Work/Effects controls; a change is written to
`audio.cfg` 0.4 s after the last one, and on exit. Rain and storm are registered,
scheduled weather types; rain, storm and snow fall through one scene-owned
WeatherPrecipitation node, created when first needed (doc 24, "Rain and Snow").
Roof/slice clipping and cosmetic precipitation never modify water mass or simulation state.
Each storm thunder first flashes lightning through `SkyController.flash_lightning()` (doc 24,
"Lightning"). Combat cues and music remain planned; the
older proposed `AudioManager` name does not identify a live system.

---

## Boot Sequence — JSON Parsing

On application startup, autoloads run their `_ready()` in registration order, before the main scene's nodes run `_ready()`. **The main scene is instantiated before any autoload's `_ready()`**, though, so scene-script member initializers (`var x = Registry.table`) and `_init()` see only what an autoload loaded in its own `_init()`. A registry whose tables scene scripts copy at construction must load in `_init()`; otherwise scene systems read it from `_ready()` on.

1. **`CraftMaterials._ready()`** — loads `data/materials/craft_materials.json` and builds the ingredient-to-material lookup before any consumers initialise.
   **`ItemQuality._ready()`** follows it and loads `data/items/quality.json`: the tiers, the sums that give each, and their words.
2. **`SurfaceDetailRegistry._init()`** — loads `data/terrain/surface_details.json`, every `data/flora/*_bush.json` definition and `data/flora/woodland_plants.json`.
3. **`ContentRegistry._init()`** — loads furniture (plus the plant place entries from step 2), item, worker-recipe, tree-species and field-crop definitions (`data/flora/field_crops.json`). `FurniturePlacementController`, `ItemDropManager` and `CraftingManager` copy these tables in member initializers.
4. **`BlockRegistry._ready()`** — loads `data/terrain/terrain_blocks.json` (block definitions: `kind` + `hex_color`) and `data/terrain/surface_palettes.json` (per-season grass/dirt colours), assigning runtime integer IDs in file order. It then resolves and caches `AIR_ID = get_id("base:terrain:void")`. Documentation-comment keys (any JSON key beginning with `__`) are skipped.
5. **`WorldClock._ready()`** — loads `data/calendar/calendar.json` and starts the live clock (`_process` advances `hour`/`day`/`season`, honouring `speed` and `paused`).
6. **`WorkFeedback._ready()`** — loads `data/audio/work_feedback.json`, caches its audio streams and configures the work-audio bus.
7. **`WorldData._ready()`** — allocates its `Mutex`. Chunks are **not** pre-allocated; they are created lazily on first write.
8. **`WorldGenerator._ready()`** — allocates its stats mutex and waits. Generation is **not** kicked off at boot; the renderer in the main scene calls `generate(seed)` explicitly, after which the generator builds the 2D maps on a background thread that then ends.
9. **The remaining autoloads** (`WaterManager` → `GameMenu`) follow in registration order. Each loads only its owned configuration where applicable; `NavGrid` and `TaskManager` read `data/tasks/task_config.json` tunables via TaskManager's config load. `VideoSettings` applies the player's video choices and the UI scale, so the title already
has it. The main scene is the title screen, which holds the clock until a choice enters the world. A world scene started on its own instead asks for its initial seed through its renderer, and `SaveManager` selects the newest valid save and prepares restoration before generation begins.

No static game-data JSON is read with raw `FileAccess` outside its owning registry/system — all block data access goes through `BlockRegistry`, content a save can name through `ContentRegistry`, all block storage through `WorldData` (see the Registry Pattern in `CLAUDE.md`). Runtime user-save JSON is the separate responsibility of `SaveManager` and its private `SaveFileStore` transaction helper.

Every owner reads its static JSON through the shared reader
`scripts/registries/JsonData.gd` (no `class_name`; owners preload it as
`const JsonData = preload(...)`):

```gdscript
JsonData.read(path, expected_type := TYPE_DICTIONARY, optional := false) -> Variant  # data, or null
JsonData.read_dict(path, optional := false) -> Dictionary  # {} on failure
JsonData.read_array(path, optional := false) -> Array      # [] on failure
JsonData.inspect(path, expected_type := TYPE_DICTIONARY) -> Dictionary  # {data, error, missing}; never reports
```

- A missing or unreadable file, a parse error (with its 1-based line) or a top-level
  value of the wrong JSON type is reported with `push_error` naming the file and the
  reason. The owner then keeps its built-in defaults, exactly as before.
- Valid files parse exactly as `JSON.parse_string` would.
- `optional = true` keeps the absence of a file quiet; a present but broken file is
  still reported. No static data file is optional today.
- Field-level checks (for example UIRegistry's "needs a nonempty backgrounds list")
  stay with the owner.
- User files keep their own handling: `UIWindowManager` treats a missing
  `user://ui_layout.json` as the first run and warns about a corrupt one, and
  `SaveFileStore` returns save errors to `SaveManager`.

### Measuring performance

- Figures in the docs from before 2026-11-02 were measured on Windows with Direct3D 12
  ("Platform", below). Measure again under Vulkan before comparing.
- Measure startup and load in a release export (Export With Debug unchecked, console
  wrapper included so prints show). Editor/debug runs are about 2.3× slower in the
  script-heavy generation and meshing loops; do not tune against them.
- Run twice and use the second run; the first launch pays shader and asset warmup.
- Startup prints a `StartupPerformance:` block (`TerrainTileMesher`): total to initial
  load, first visible terrain, map precompute and per-phase times, overview tile counts
  and `overview_state`. `startup_ready` marks only the tiles within
  `overview_startup_radius_tiles` of the start centre, not the whole map; for "fully
  built" read `full_complete_at` or the "built block-face overview tiles … since
  startup" line.
- Every load prints a `LoadPerformance:` block (`SaveManager`): request to restored,
  read/validate, `reload_regen_wait` (scene reload, full deterministic map regeneration
  and the quiet frames; usually most of the total), per-section `restore_owners` times
  (terrain and exploration first), and totals/clock/weather. The overview rebuild after
  restore reports through `SliceTiming`.
- Fix a stall where it happens. Offscreen simulation keeps its normal rate, and a fog of
  war (an idea in `00_todo.md`) must never hide simulation stalls (docs 189, 192).
- **Launching a benchmark.** The Windows launchers (`Run*.ps1`) were deleted in the move to
  Linux (2026-11-02); git history keeps them. Start the benchmark's `.gd` directly, in an
  isolated profile (`isolated_env()` in `tools/run_job_reliability.py`), with its options
  after `--`:

  ```
  godot --path <project> --audio-driver Dummy --disable-vsync \
    --script res://tools/performance/<Benchmark>.gd -- \
    --output=res://tmp/<folder>/<new label> --seconds=<s> [options below]
  ```

  For a save, copy it to `user://saves/quicksave.json` in that profile and pass `--saved`,
  then check that the original's hash is unchanged, as the old launchers did.
- Colony work at the 5/20/30-dwarf cases (doc 41): `ColonyScalingBenchmark.gd` with
  `--population=30 --seconds=20 --no-ablations --weather=base:weather:clear` (docs 187,
  188) runs a seed-1234 elevated yard of
  mining, construction plans, loose stone and logs and wood stockpiles, with an
  isolated profile, saving off and a new label per run. It extends
  `CameraBenchmark.gd`, so the camera-pan rules below apply too. Run the cases one
  after another, with no tests or exports alongside.
  - Report the work done (mined, built, stored) and idle workers beside frame times.
    Stalled workers make a run look faster, and a change that lets more jobs run
    changes the world being measured.
  - Temporary scheduler counters eat into the 1 ms wake budget, so frame times from
    an instrumented run never back a before/after claim.
  - The yard is artificial, not a mature colony.
- Camera pans (docs 178, 190, 191, 195): `CameraBenchmark.gd` with `--seconds=30` (and
  `--saved` for a save) runs on a copy of the save in an isolated profile; the original is
  only read. It uses real-time delta, not `--fixed-fps`, and runs uncapped unless
  `--paced` (then leave out `--disable-vsync`; doc 21). `--no-markers` gives the
  production-source control.
  - Match the save, seed, camera path, resolution, speed, weather and warmup, and
    compare at least three repeats before trusting a small change.
  - Report median, P95, P99, the maximum and the frames over 16.7/33.3/50/100 ms, with
    GPU time and render setup CPU (`RenderingServer.get_frame_setup_time_cpu()`).
    Viewport-only render timing misses setup, where first-use pipeline compiles and
    per-material uniform writes land. GPU timestamps can lag, so compare distributions.
  - Process markers include same-priority children (the renderer's bracket holds water
    and lighting), so never add nested timings. A 720p run that barely changes frame
    time means the scene is CPU-bound.
  - The freeze phases (skipped with `--no-ablations`) only locate costs: stopping water
    simulation also stops most water-mesh work, and the phases advance one world, so
    their differences are not additive savings.
  - Take no screenshots while sampling; each readback stalled 0.2–0.4 s (doc 194).
  - Time loading, saves, first shader use, season changes, slicing and edits as events
    of their own, not inside steady-pan averages.
- Saves (doc 192): `AutosaveBenchmark.gd` with `--population=<5|20|30> --seconds=24
  --no-ablations --saved` (it needs a copied save) turns saving back on (the other
  benchmarks keep it off) and requests two saves during the pan: a fresh file at 6 s, then
  a backup rotation at 14 s. It records each request's main-thread time and the worker's
  completion beside the frame rows. The source save must stay unchanged; the old launcher
  failed the run otherwise. The five-minute timer itself is covered by
  `SaveManagerRoundTripTest`.

---

## Builds and tests

### Platform

Deepdraft is developed on CachyOS Linux (KDE Plasma on Wayland) since 2026-11-02, with Claude
Code in a terminal; there is no Windows machine. CLAUDE.md has the Godot 4.7.2 path.
- **Renderer.** Vulkan. `project.godot` sets Direct3D 12 for Windows only
  (`rendering_device/driver.windows`), so Windows builds keep it.
- **Paths are case-sensitive.** Every `res://` path, and every file name built from an id,
  must match the file on disk exactly; a wrong case fails to load on Linux only.
- **The player's profile** (`user://`) is `~/.local/share/godot/app_userdata/Deepdraft/`. The
  Steam build is self-contained, so its editor settings sit in `editor_data/` beside the
  binary, but `user://` still uses that path. Tools isolate it with the `XDG_*` variables
  ("Running tests", below), never `APPDATA`, which Linux Godot ignores.
- **The cursor.** The camera only hides the OS cursor, never warps or captures it, which
  Wayland refuses (doc 21). `OS.shell_open` (the saves and blueprints folders) and
  `OS.move_to_trash` (deleting a save) work on KDE.
- **Tools** are Python or GDScript, never PowerShell. The six art capture launchers still in
  PowerShell wait in `00_todo.md` ("Tools and builds").

### Builds

Builds are made only when the owner asks (CLAUDE.md), from the editor: Project → Export.
The one preset is still Windows Desktop (doc 171); its saved path is still the Windows
`D:/Deepdraft.exe`, so pick `build/windows/manual_export/` in the export dialog. A Linux
preset needs the 4.7.2 export templates and waits until the owner asks for a build
(`00_todo.md`, "Tools and builds"). Windows builds still export from Linux, with no Windows
here to test them (Proton or Wine can run one); `tools/windows_playtest/README.txt` stays for
Windows players.
- `export_presets.cfg` adds every runtime JSON file (`data/**/*.json`) and leaves out docs,
  tools, tests, studies, scratch and build output.
- It writes `build/windows/manual_export/Deepdraft.exe`, which git ignores. Never export
  over a game that is still running: replacing a running game's PCK once lost its door
  previews (doc 173).
- `Deepdraft.pck` stays beside the EXE; `Deepdraft.console.exe` is the same game with a
  console for its log. Saves and preferences live in the player's user-data folder and are
  never packaged.
- The owner asked for a clean debugger: a GDScript warning is fixed where it arises, or
  silenced in that script with `@warning_ignore` and a reason. The project's warning
  settings stay on.

### Running tests

`python3 tools/run_job_reliability.py` runs the headless tests in `scripts/tests`; CLAUDE.md says
when to run which (doc 257). `tools/test_suite.json` holds the selection and what each test
needs:
- `gate` (run with no arguments) and `areas`, wildcard groups for `--area`. `--tests`
  takes names or wildcards, `--all` runs every `*Test.gd`, and `--list` prints the selection.
- `timeouts` (default 180 s; the longest start first), `phases` (argument sets run in turn
  in one profile, such as `StartupSaveTest`'s `--prepare` then a plain resume),
  `shared_output` (tests that write the same `tmp/` folder never overlap) and
  `profile_roots` (a test whose guard checks its profile path gets its profile there).
- `expected_errors`: error lines a test triggers on purpose, left out of the check.

Each test gets its own throwaway `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME`,
set for its process only, so its `user://` lies inside its profile; eight run at a time
(`--parallel`). Godot comes from `$GODOT`, then the Steam install, then `godot` on `PATH`.
`python3 tools/import_assets.py` runs Godot's headless import in an isolated profile the
same way: run it after adding a WAV, PNG or GLB, before tests load the new asset.
`python3 tools/run_offscreen.py res://<script>.gd` runs a script that has to draw (a menu
picture, a gallery, a rendered capture) in an isolated profile too, on a hidden screen:
`--headless` draws nothing, and a window on the owner's desktop gets in their way (doc 61,
"Running a script that draws").
- **Frozen copies.** Seven tests compile an older copy of a script, kept as
  `docs/00_dev_roadmap/concepts/<study>/*.before.txt`, and compare today's code with it
  (`DuckQueryReuseTest`, `RoomRebuildSchedulingTest` and five more). The copies stay as
  written. When a path or name one of them reads moves, the test that compiles it replaces
  that text as it loads the copy, as `DuckQueryReuseTest` does for the animals folder.
- **Pass rule.** Exit 0 within the timeout, the pass marker (`_OK`, `_PASS` or
  `<Test>: PASS`) and no `SCRIPT ERROR` on stderr. A runtime error in an awaited coroutine
  ends only that coroutine, so a test can still print its marker and exit 0 with its later
  checks skipped. Plain `ERROR` and `WARNING` lines (audio drivers, `push_warning`
  backtraces) don't fail a test.
- **Output.** One summary line, and each failure with its distinct script errors first
  (`--show-passes` lists passes too). Full success deletes the run's logs, profiles and new
  `tmp/` folders unless `--keep-output` is given; a failure keeps them and prints the log
  folder. The run warns when it changed a tracked file's `git status`.
- **Headless.** Screenshots run only with `--capture`. A few tests (sky, audio, the
  loading screen) skip their render or audio checks without a display, so the runner does
  not cover those checks.
- **The player's saves.** Tests and tools that start the world or save point
  `SaveManager.configure_storage_for_testing()` (debug builds only) at their own `user://`
  folder, so startup resume never picks up another save. A player's save is reproduced
  from a copy in an isolated profile, never in the real save folder. A world scene started
  there on its own resumes the copy, and an explicit Load sent while that restore runs is
  refused as busy.
- **A named colony in a capture.** Found it as the founding card's Found does
  (`FlagPlacementController._place_flag(cell, true, name)`). Setting `settlement_name` on an
  unfounded flag makes every save fail its checks (2026-10-26).
- **Counts that tests pin.** A new good, piece or thought changes numbers some tests hold,
  so change them with it.
  - A good: `ItemArtTest` (goods and presentations), `FoodShelfTest` and `DwarfFoodTest`
    when it is a food, and the art tools' `test_coverage.py` and `voxel_expected.json`.
  - A piece and its recipes: `FurnitureArtTest`, `WorkshopWindowTest` (the workshops, and
    the recipes made at the crude workbench), `test_coverage.py` and an entry in
    `data/ui/place_catalog.json`.
  - A thought: its lines in `data/colony/journal_lines.json`, `ColonyJournalTest`'s list
    and, for a bad one, `complaint_pictures` in `data/dwarves/social.json`.
- **The lint's file length.** The `file-length` rule counts one line more than `wc -l`
  (`text.split("\n")` in `tools/lint_project.py`), so a script that `wc -l` gives as 1,499
  lines is at the limit of 1,500 and takes no new line. `SurfaceFloraSpawner.gd` stands
  there: its next change needs a split first.

### The starter settlement

A colony already standing, for testing a feature without building a base first (owner,
2026-11-24: "so I don't have to rebuild a base every time to test a new feature"). It is a
named save, **Starter settlement**, in the Load list, and the title screen offers it under
New game as **DEV: Starter settlement** while DEV tools are on (doc 23, "The title screen").
New game does not lead to it: a new game is a new world.

- **It is rebuilt, never kept.** Saves are not migrated, so this one would end with the next
  change that ends saves. `python3 tools/build_starter_settlement.py` makes it again from
  `tools/starter_settlement.json` in the game as it is now, in about two minutes. Run it
  after any change that ends saves, and after editing the plan (CLAUDE.md, "Saves").
- **What the tool does.** It runs `tools/StarterSettlement.gd` headless in a profile of its
  own (`tmp/starter_settlement/profile`), up to three times:
  1. **Build.** A new world from the plan's seed. It finds the place, digs the rooms, stands
     every piece, lays the zones and goods, founds the settlement, gives each dwarf its trade
     and saves under the plan's name.
  2. **Check** (`--check`). It loads that save as the game does at startup and plays it for
     `check_seconds` at triple speed: every dwarf has its trade and its bed, the stores hold
     what was laid in, a dwarf can walk from the flag into every room, and every room is
     still of its type afterwards.
  3. **Pictures** (`--pictures`, on the hidden screen): the colony as the save opens, from
     above with the roof cut away, and the camp, in `tmp/starter_settlement/pictures/`.
  Only after the check does it copy the save to the player's `saves/named/`. The save it
  replaces is kept in `tmp/starter_settlement/replaced/`. `--no-install` leaves the Load list
  alone, and `--draw-last` draws the last build again. Each run's log is beside the profile.
- **The game builds it, not the tool.** Nothing is written into a save by hand:
  - rooms are dug as DEV Mine digs (`MiningDesignationController._mine_blocks_world`), so
    exploration, the slice view and navigation follow;
  - every piece passes the Place tool's own rule for its spot (`_floor_placement_reason`,
    `wall_placement_reason`) before it is installed, and a table's stools go to its guides
    (`FurnitureSeating.slots_for`);
  - zones pass the zone tools' own cell rules (`cell_reason`, `tile_reason`, `spot_reason`);
  - the crossing's logs pass the Build tool's rule for each cell (`build_reason`) and are laid
    as DEV Build lays an order (`create_order`, `dev_build_order`);
  - goods go into zones and storage pieces as a load puts saved goods back;
  - the flag founds the settlement as the founding card does, the rest of the dwarves come
    by the DEV spawn, and each takes its trade by collecting its tool, as in play.
  A refused piece, a good with no room or a room of another type than the plan says fails
  the build and names what and where.
- **The plan** (`tools/starter_settlement.json`; its own comment explains every field):
  - `map`: the rooms from above, one character a block, drawn with the entrance on the
    west. `#` is rock, `.` dug floor, `E` the mouth cut through the cliff's edge, `D` a
    door, `^ v < >` a torch on that wall, and each letter in `legend` a piece drawn as its
    whole footprint or a storage zone. The builder turns the map to face whichever way the
    cliff does. A piece set into a wall is drawn in the wall: the legend's `height` digs its
    cells to that height instead of `dig_height` (the hearth's recess is three), and `fuel`
    sets so many logs in a hearth, which lights it, so the save opens with it burning.
  - `camp`: what stands outside, each put on the nearest ground that takes it to a place on
    the map's grid: the flag, pieces, storage, a field, fishing spots, and a crossing of
    logs over the river (`crossing`), so the far bank's trees are in reach.
  - `rooms`: what each room must come out as, by a cell inside it.
  - `dwarves`, `goods`, `view`, `slice`, `weather`.
- **The place.** `site` asks for a shelf at `floor_y` with a cliff before it, rock for every
  room under `roof` blocks of cover, no cave, water or cliff pass in the way, and flat dry
  ground in front. Of the valid places, the one nearest `near` is taken; with none within
  `near_reach`, or no `near`, the one nearest the river. So the build still finds a place
  when a change makes the seed's world another one; set `near` again then if the place it
  finds is a poor one.
- **Rules it showed.**
  - A seat needs a free cell all round: a stool at a table's guide beside a wall is refused
    (`seat_clearance`), so a table stands two cells clear of a wall on a side with a guide.
  - The camp is laid only on ground a dwarf can walk to from the mouth
    (`_survey_ground`): the nearest open ground can lie across the river. `build.log` draws
    the camp as it was laid, on the map's grid, for whoever moves a piece of it.
  - A torch is drawn on the floor cell it hangs over, with the wall it hangs on as its
    arrow; a wall one block thick has a room on each side.
  - A piece in a recess needs rock behind the recess (`has_wall_behind`). The map's outer row
    is only looked at where it is drawn, so the rock behind the dining hall's hearth is drawn
    as a short row of `#` above it, and the site search then asks for rock there too.
  - A room's torches light the walls across from them, not their own: the dining hall's hang
    on the hearth's wall, and the hearth lights its own surround (doc 34, "The hearth").
  - **The crossing finds its own place** (`_camp_crossing`, 2026-11-26): straight across
    from ground the camp can walk to, where a short crossing lies near the plan's `at` (a
    block narrower is worth six blocks of walk), to a far bank of more than 300 columns, so
    never to an islet. It is two logs wide where both banks allow it and lies level with the
    banks, or a block higher with a log on each bank as the step where water stands at the
    banks' height. The build fails unless a dwarf can walk from the mouth to the far bank,
    and the check asks the same of the loaded save. At the plan's site it is ten logs over
    five blocks of water at (496 to 497, 43, 362 to 366).
  - **The drawing is checked before anything is built** (`map_problems`; the owner, 2026-11-24:
    "the starter bedrooms shifted a bit"). One dot too many in a row moved every wall after it
    by a block, and the rooms still came out sealed and of the right types, so the build
    passed. Now every row must be the same length, with spaces where nothing is drawn, and
    every dug cell but the mouth must have rock or floor drawn on all four sides. Edit the map
    in a fixed-width editor, and never retype a row: change the characters that change.
- **The test.** `StarterSettlementTest` (area `saves`, not in the gate) is the builder
  itself, run in two phases as the tool runs it, so a renamed function or a changed rule
  shows in a test run and not only at the next rebuild. The builder reads private members of
  the controllers it drives, as the other tools do; the test is what watches them.
- **The plan grows with the game.** When a feature adds a workshop, a kind of room or a
  store a colony should have from its first day, add it to the plan, so the owner finds it
  standing. A good or a piece the game drops fails the build by name.
- **Its name is the game's.** `starter_save` in `data/ui/title_screen.json` names the save:
  the builder saves under it and the title looks for it, so the name is typed once.
- **In the Load list.** The save is the newest one after a rebuild, so the title's Continue
  opens it until another save is made; the DEV entry opens it at any time. The First steps
  card shows in it, with "Dig into the rock" left, since no dwarf has mined: closing the
  card is enough.

---

*Prev: [12_world_grid.md](./12_world_grid.md) | Next: [21_camera.md](../20_player_interface/21_camera.md)*
