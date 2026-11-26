# Deepdraft — Agent Guide

Rules and standing decisions for agents working on Deepdraft. This file is not a
changelog: record finished work as described under "Recording Changes".

---

## Project Identity

| Field | Value |
|---|---|
| Engine | Godot 4.7.2 (Forward+, Vulkan) |
| Platform | CachyOS Linux (KDE Plasma on Wayland). Write tooling in Python or GDScript, never PowerShell. |
| Language | GDScript |
| Genre | Subterranean colony-builder RTS |
| Core loop | Dig → Brew → Trade |
| Perspective | Top-down RTS only (no WASD direct control) |
| Godot install path | `/home/akadic/Storage/STEAM/SteamLibrary/steamapps/common/Godot Engine/` (Steam, 4.7.2) |
| Godot binary | `godot.x11.opt.tools.64` in that folder (not on `PATH`) |

---

## Document Map

### 📁 Core Foundation — `docs/10_core_foundation/`

| File | Read before you… |
|---|---|
| [`11_overview.md`](docs/10_core_foundation/11_overview.md) | Start any work at all. Contains the invariant design boundaries. |
| [`12_world_grid.md`](docs/10_core_foundation/12_world_grid.md) | Touch block storage, chunk loading, JSON static data registries, registry lookups, or save files. |
| [`13_architecture.md`](docs/10_core_foundation/13_architecture.md) | Add or modify Autoloads, Autoload registration, boot sequence, JSON file-loading systems, or serialisation logic. |

### 📁 Player Interface — `docs/20_player_interface/`

| File | Read before you… |
|---|---|
| [`21_camera.md`](docs/20_player_interface/21_camera.md) | Work on the camera rig, orbital controls, or layer slicing. |
| [`22_mouse_input.md`](docs/20_player_interface/22_mouse_input.md) | Implement raycasting, voxel selection, or drag-to-select. |
| [`23_user_interface.md`](docs/20_player_interface/23_user_interface.md) | Build or modify any UI panel, counter, toast, or labor window. |
| [`24_world_rendering.md`](docs/20_player_interface/24_world_rendering.md) | Work on fog, sky, atmosphere, world-edge treatment, or the slice view's visual behaviour. |

### 📁 Simulation & Systems — `docs/30_simulation_systems/`

| File | Read before you… |
|---|---|
| [`31_task_system.md`](docs/30_simulation_systems/31_task_system.md) | Add task types, change priorities, or modify the worker polling loop. |
| [`32_navigation_3d.md`](docs/30_simulation_systems/32_navigation_3d.md) | Modify pathfinding, walkability rules, or step-assist logic. |
| [`33_water_simulation.md`](docs/30_simulation_systems/33_water_simulation.md) | Touch springs, rivers, water volume/levels, flooding, irrigation or water rendering. |
| [`34_temperature.md`](docs/30_simulation_systems/34_temperature.md) | Work on room sealing, heat sources, fires and their fuel (the campfire, the fire stone, the hearth), the aging cellar temperature check, or food preservation. |

### 📁 Economy & Colony Content — `docs/40_economy_colony/`

| File | Read before you… |
|---|---|
| [`41_dwarf_agents.md`](docs/40_economy_colony/41_dwarf_agents.md) | Work on dwarf stats, needs, state machine, or skill system, or on company: hellos, chats and what dwarves talk about. |
| [`41b_dwarf_appearance_glb.md`](docs/40_economy_colony/41b_dwarf_appearance_glb.md) | Change how dwarves look: their appearance parts and GLBs, colours, portraits, the appearance registry, the trade hats and the Miner's candle, or the felling axe and mining pick models. |
| [`42_farming_brewing.md`](docs/40_economy_colony/42_farming_brewing.md) | Add crops, recipes, farm logic or plant visual meshes, or work on fishing or food spoilage. |
| [`43_mining_materials.md`](docs/40_economy_colony/43_mining_materials.md) | Add block types, change noise generation or the cliff passes, or touch collapse logic. |
| [`44_crafting_workshops.md`](docs/40_economy_colony/44_crafting_workshops.md) | Work on the Smelter or Forge workshops, the Blacksmith profession, metalworking recipes, or ingot stockpile logic, or on item quality: its tiers, what carries it and who makes it. |
| [`45_wildlife.md`](docs/40_economy_colony/45_wildlife.md) | Work on rabbits/deer/wolves/ducks, wildlife needs, ground/swim/flight navigation, flocks, hunting, spawning, inspection or future food connections. |

### 📁 World Events — `docs/50_world_events/`

| File | Read before you… |
|---|---|
| [`51_visitors.md`](docs/50_world_events/51_visitors.md) | Work on live wildlife arrival events and `WorldEventDirector`, or planned merchants, travelers, invaders, taverns and combat triggers. |
| [`52_combat_military.md`](docs/50_world_events/52_combat_military.md) | Work on military professions, the Armory room, enlistment/arming flow, patrol routes, invader waves, or combat resolution. |

### 📁 Asset Creation — `docs/60_asset_creation/`

| File | Read before you… |
|---|---|
| [`61_voxel_art_guide.md`](docs/60_asset_creation/61_voxel_art_guide.md) | Build or change a model: where the Hearthblock sources live, the cell vocabulary, the build/gallery/install workflow, file naming and the checklist. |
| [`62_furniture_catalog.md`](docs/60_asset_creation/62_furniture_catalog.md) | Plan a furniture milestone: every piece in the game with its Tier 1 design, the retired and planned pieces, and the Stonehearth catalogue comparison. |
| [`63_shared_art_standard.md`](docs/60_asset_creation/63_shared_art_standard.md) | Touch the voxel pipeline: grid, family contracts, production inventory, baked occlusion, materials, shadow proxies and the acceptance workflow. |
| [`64_hearthblock_art_direction.md`](docs/60_asset_creation/64_hearthblock_art_direction.md) | Make or review any art. The Hearthblock direction, furniture tiers, the art-over-rigs rule and the gameplay contracts every model keeps. |


---

## Session Start Protocol

1. Read this file.
2. Read the docs in the Document Map that cover the area you are about to change; the
   "Read before you…" column says which. Do not read every doc up front.
3. For recent context, skim the top of the changelog
   (`docs/00_dev_roadmap/00_changelog.md`) and any milestone doc it links for your area.
4. If the colony check's "Last asked" date (Standing Decisions) is a week old or more, ask
   the owner about a check as that rule says.

---

## Hard Rules (Never Violate)

These constraints appear in individual documents but are listed here for quick reference:

1. **Bedrock Protocol**: Never allow any action to modify or mine `Y = 0`. (`12_world_grid.md`)
2. **RTS-only camera**: No first-person, no WASD direct control. (`11_overview.md`)
3. **Block ID format**: Save files store namespaced strings, never runtime integers. (`12_world_grid.md`, `13_architecture.md`)
4. **3-block dwarf nav clearance**: Dwarf pathfinding requires 3 empty air blocks above every floor node. (`32_navigation_3d.md`) Wildlife uses separate species clearance; never relax dwarf NavGrid for animals. (`45_wildlife.md`)
5. **Single-tile plant footprint**: Plant visual overhangs must never have collision shapes. (`42_farming_brewing.md`)
6. **Visual vs logical dwarf height**: Use 3-block logical height for nav/collision, not the 3.3-block visual mesh. (`41_dwarf_agents.md`)
7. **No 3D UI elements**: All UI lives on a `CanvasLayer`. (`23_user_interface.md`)
8. **Deterministic world generation**: Generation must be fully deterministic from `world_seed`; use position-derived hashes or seeded noise, never `randi()` / `randf()` for streamed terrain identity. (`43_mining_materials.md`)
9. **Terrain identity lives in data**: Block identity must come from generated block data and JSON registries, not renderer tricks, fog, camera distance, or painted heightmaps. (`24_world_rendering.md`, `43_mining_materials.md`)
10. **Scene Decoupling Contract (recommended default)**: Prefer `@export` variables for scene references and signals for cross-node communication over explicit node paths (`$Node` / `get_node()`). The agent MAY now create and edit `.tscn` files and register autoloads / set the main scene / register `[input]` actions in `project.godot` — but keep logic scene-agnostic by default and only hardcode node paths when there is a clear reason. Never edit `.tres` or `.import` files. (`13_architecture.md`, File Ownership Rules)
11. **Slice concealment**: The normal slice view must never reveal undiscovered resources. Plane-cut floors render authored strata only; mining into a cave reveals its connected air and facing resources. The explicitly requested DEV Cave explorer is a temporary inspection exception, never saved discovery. (`24_world_rendering.md` §Slice concealment rule, `43_mining_materials.md` §Cave discovery)
12. **Releasing a task is always cheap and always legal**: No task type may be designed such that abandoning it mid-way corrupts state. Release returns the task to PENDING, frees reservations, and never loses source-level progress; a carried item is dropped at the dwarf's feet. (`31_task_system.md` §Release Protocol)

---

## Standing Decisions (owner)

These come from the owner and override older guidance in milestone docs.

- **Art: Hearthblock only.**
  - The direction and its rules live in three docs:
    - [64](docs/60_asset_creation/64_hearthblock_art_direction.md) defines the look and
      the gameplay contracts every model keeps;
    - [61](docs/60_asset_creation/61_voxel_art_guide.md) is the authoring workflow;
    - [63](docs/60_asset_creation/63_shared_art_standard.md) holds the technical rules.
  - Author in `tools/hearthblock/art/*.mjs` and regenerate
    `tools/art_data/voxel_hearthblock.json` with `write_data.py`, or edit the family builders in
    `tools/voxel_assets/`. Install through `build.py`.
  - After model changes, re-render the menu pictures with:
    - `FurnitureCatalogThumbnails.gd`
    - `InventoryCatalogThumbnails.gd`
    - `GenerateUiIcons.gd` (UI icons, including those that replay a real model)
  - Old joints, pivots, envelopes and shape pins must not constrain the art. Change the rig
    data and the tests instead, but keep real gameplay contracts.
  - Content the game cannot produce yet keeps its placeholder model until its feature
    arrives.
  - Never delete the Tier 2 · Carpenter designs:
    - `tools/art_data/studies/hearthblock_furniture_tiers.json`;
    - `diningTable()` and `bed()` in `tools/hearthblock/art/proposal.mjs`.
- **Sound: real recordings by default.** Follow the
  [sound workflow below](#sound-workflow) for sourcing, licenses,
  lossless originals and preview fallbacks, reproducible preparation and listening
  review. Disclose substitute foley and preserve playback behavior during asset swaps.
- **Git: the owner commits.** Do not commit, push, stash or branch, and do not ask or offer
  to commit. Leave changes in the working tree and list the changed files when handing over.
- **Builds only when asked.** Do not create, rebuild or package a playtest build unless
  the owner explicitly asks. Normal work uses the source project. When a build is wanted,
  export from the editor (Project → Export).
- **Focus: gameplay and usability.** Proactive performance work has been paused since
  2026-10-15. Profile again only for a repeatable hitch or a clear regression.
- **Colony size: 30 dwarves.** That is the intended maximum. Use 5, 20 and 30 dwarves for
  performance checks; larger counts are optional stress tests, not targets.
- **Saves: no backward compatibility during development.** Do not add legacy definitions,
  migrations or compatibility branches just to keep old development saves loading, unless
  the owner asks. Keep current-version save and load working.
  - **The starter settlement is rebuilt, not kept.** The owner tests in a colony already
    built, the named save "Starter settlement". After a change that ends saves, or one that
    changes what its plan uses, run `python3 tools/build_starter_settlement.py` and say at
    handover that it was rebuilt. See [13](docs/10_core_foundation/13_architecture.md),
    "The starter settlement".
- **Names.** Follow these when adding or renaming content:
  - An id names a thing by its use, not its make or today's look: `base:furniture:dining_table`,
    `torch`. Two pieces of one use differ by make (`log_stool`, `stone_stool`), sizes by a
    number (`door_2`).
  - An id carries no category: `base:item:<name>`, `base:furniture:<name>`,
    `base:recipe:<name>`. What a thing belongs to goes in its fields and tags. Blocks alone keep
    a kind (`base:terrain:rock:rock01`).
  - A file is named for what it holds, and a piece's file, model and pictures carry the last
    part of its id.
  - Data files sit one folder deep, `data/<folder>/<file>.json`. The folder says what its
    files are about (`data/items/`, `data/recipes/`, `data/tasks/`); no folder groups other
    folders.
  - Shown names are sentence case ("Tool rack", "Storage zone 3"), in data and in code, and
    one thing has one name wherever it is shown.
  - The rules are in [13](docs/10_core_foundation/13_architecture.md), "Naming ids and files",
    and [23](docs/20_player_interface/23_user_interface.md), "Names are sentence case".
- **Text: codes and words.** Follow these when adding text the player reads:
  - A state or a reason is a code (`grazing`, `badly_hurt`, `unknown_material`) wherever logic,
    a save or a test tells two messages apart. Logic never compares, searches or trims wording.
  - One place turns a code into words, kept in the feature's own JSON. A sentence is whole,
    with named fields, and a plural gives its forms: fill it with `Wording.fill`
    (`scripts/components/Wording.gd`), never with `"s" if n != 1`.
  - A status line's tone is settled with its words, and saves keep codes, not sentences.
  - `push_error`, `push_warning` and `print` text stays English and inline. Captions that are
    only shown stay in code until a translation is planned; that will use Godot's own system.
  - The rules are in [13](docs/10_core_foundation/13_architecture.md), "Codes and words".
- **Code: one job, one way.** Follow these when adding a feature like one that exists:
  - Share the part instead of copying the neighbour. A new zone-type tool uses
    `scripts/components/ZoneTool.gd`.
  - A fact is typed once: world numbers in `WorldSize.gd`, a picture's path through
    `Pictures.gd`, a panel colour in `UITheme`.
  - A tool registers with `DockUI.register_tool`, and only `DockUI.cancel()` decides what Esc
    finishes. A key is an input-map action, never a key constant.
  - An object answers for itself; shared code does not ask it what it is.
  - The rules are in [13](docs/10_core_foundation/13_architecture.md), "One job, one way".
- **Gems: no Jeweller.** There is no Jeweller profession or workshop and no
  cutting/polishing stage. Gem ids keep their `_raw` suffix; display names leave out "Raw".
- **Metalwork: Blacksmith only.** There is no Weaponsmith or Armorsmith. The Blacksmith
  smelts ore and forges tools, hardware, weapons and armor.
- **Honey (future requirement).** Wildflowers must support honey production through nearby
  seasonal forage, and beekeeping must account for bloom state and clearing.
  - This isn't implemented yet; see
    [42](docs/40_economy_colony/42_farming_brewing.md#required-future-connection-wildflower-forage).
  - Resource placement stays depth-based.
- **Tests.** The job gate (the 56 tests under `gate` in `tools/test_suite.json`) is the
  regression bar for gameplay changes, so keep it green.
  - Run tests through `python3 tools/run_job_reliability.py`, not by launching Godot yourself.
    It isolates the player profile (per-test `XDG_*` folders), runs tests in parallel and
    cleans `tmp/`. Use `--area` or `--tests` while working, and the gate (no arguments) before
    handing over. After adding a WAV, PNG or GLB, run `python3 tools/import_assets.py` first.
  - Run a script that has to draw (menu pictures, galleries, rendered captures) through
    `python3 tools/run_offscreen.py`, not by launching Godot yourself. `--headless` draws
    nothing; the tool draws on a hidden screen in an isolated profile, so no window opens on
    the owner's desktop.
  - The gate and `--all` runs also run `tools/lint_project.py`, which fails on new
    violations of the mechanical code rules (private access, JSON outside its owner, DEV
    tools without the switch, garbled text, unused data, legacy code, world-size literals,
    growing an over-long file, text sizes typed as numbers, names that break the naming rules,
    logic that reads the words the player reads, a plural chosen in code by a count of one,
    a method, signal or group named in text that nothing defines, a picture folder named
    outside `Pictures.gd`, a key read by its constant).
    Fix the code rather than the baseline. After fixing known
    violations, record that with `python3 tools/lint_project.py --update-baseline`, which only
    lowers counts. `--reset-baseline` is for the owner to approve.
  - Add a focused regression test with each real bug fix.
  - Delete stale or broken tests rather than repairing them, unless other tests are built
    on them.
- **Verification stays proportionate.** For art and lighting, run one focused check and
  hand over for the owner's look. Stop when the owner says a change works.
- **Decisions: Claude's stand by default.** What Claude chooses while building stands once
  the owner has played the feature without objecting.
  - A piece of work names at most three calls for the owner, in its changelog entry. Pick the
    ones that change how the game plays or are costly to change later.
  - Every other choice is written straight into the design doc as the rule. Do not keep lists
    of decisions waiting on the owner.
- **Scratch and evidence.** Test output, review screenshots and reports go to `tmp/`,
  which git and Godot both ignore. Do not copy them into `docs/` unless the owner asks.
- **Colony checks: weekly.** A check in a copy of the owner's colony runs once a week, not
  after each change. Between times, run one only when the owner asks. Log every check in
  [`00_colony_checks.md`](docs/00_dev_roadmap/00_colony_checks.md), which also says how to run one.
  - **Asking.** At the start of a session, if the date below is 7 or more days old and the
    changelog has entries since the log's last check, ask the owner once whether to run one.
    Then set the date to today, whatever the answer.
  - **Last asked:** 2026-11-25

---

## Sound workflow

- **Use real recordings by default.** Choose recordings of the intended animal,
  action, material or environment, including recorded instruments for suitable UI
  cues. Preserve natural character and suit Deepdraft's quiet, cozy atmosphere.
  Use synthesis when the owner asks for it or agrees to a specific exception.
- **Match the actual source to the intended sound.** Check the uploader's
  description and audition when listening tools are available; a filename alone
  is not evidence. Prefer the actual species, action and material. If using
  substitute foley, name it clearly in the source notes and review (for example,
  dog chewing for wolf eating or shovel digging for soil mining). Do not present
  a substitute as a direct recording of the named subject.
- **Prefer CC0 sources with clear provenance.** Freesound is an established
  source for this project, not the only permitted source. Verify the license on
  each original source page; do not assume every upload on a site has the same
  license. For another license, establish that game distribution and editing are
  allowed and retain any required attribution before including the recording.
- **Prefer original lossless downloads.** Use original WAV/FLAC recordings when
  accessible. A public HQ MP3 preview is an acceptable fallback when the original
  is unavailable; identify that fallback explicitly. Converting MP3 to WAV does
  not restore lost quality. Do not describe decoded previews as original WAVs.
- **Keep preparation reproducible.** Store reusable source masters under
  `tools/audio_sources/<family>/`, with `.gdignore`, `LICENSE.txt` and `source.json`.
  Record the title, creator, source page, download URL/type, license URL, retrieval
  date, source/master hashes and any upstream processing disclosed by the author.
  Document master conversion, source excerpts, channel choices, resampling,
  filters, fades, gain and any other edits. Keep a generator under `tools/` that
  rebuilds the installed WAVs from those masters and settings without a download.
  Update older generator entry points so they cannot restore synthetic assets.
- **Edit lightly and mix in context.** Preserve source pitch, speed and phrasing
  by default. Use distinct recorded events for variations. Trim excess silence,
  remove DC, filter only as needed and fade one-shot edges. Crossfade loops and
  check their repeat boundaries. Preserve natural transients and tails, avoid
  clipping and balance at the configured bus/profile levels. Peak and RMS
  measurements support listening; matching numbers alone does not prove a good mix.
- **Preserve playback behavior during asset replacements.** Keep event timing,
  buses, cooldowns, voice limits, spatial/slice rules and pause behavior unless
  the requested work includes changing them. Let Godot import assets; never
  hand-edit `.import` files. Verify formats, duration, endpoints or loop seams,
  source hashes, reproducible output and that unrelated WAVs are unchanged.
  Run a focused existing audio/behavior check through the project test runner
  for an asset-only change; use the gameplay gate when playback logic changes.
- **Install and provide a listening comparison.** When replacement is requested,
  install the prepared assets and put before/after players, configured-level
  previews, source credits and verification evidence in `tmp/`. Keep backups of
  the former cues there. Include repeat-boundary previews for loops. State what
  was actually checked: waveform analysis and headless tests are not listening
  approval. If direct listening is unavailable, say so. Leave final listening
  acceptance to the owner and include the appropriate restart-Play handoff.

---

## Recording Changes

- Substantial work gets a milestone doc: `docs/00_dev_roadmap/NNN_snake_case.md`, using
  the next free number.
- Add a short dated entry at the top of
  [`00_changelog.md`](docs/00_dev_roadmap/00_changelog.md). Give what changed for the
  player, the milestone doc link, and whether the owner should restart Play or reload the
  project (see the Playtest Handoff Note below).
- When a rule or behaviour changes, update the design doc for that area.
- Milestone docs are temporary. Once a milestone is built and the owner has accepted it,
  move any rule, gotcha or decision that is still true into the design doc for that area,
  put unfinished work in `00_todo.md`, and delete the milestone doc. The changelog entry
  stays as the record. Design docs must not depend on milestone docs for current rules.
- Do not add dated entries to this file. The one date is the colony check's "Last asked",
  which is overwritten, never added to.

---

## Godot Project Structure

```
Deepdraft/
├── CLAUDE.md             ← you are here (rules only; Claude Code loads it automatically)
├── project.godot         ← agents may edit [autoload], the main scene and [input] only
├── docs/                 ← design docs (10–60) and milestone docs; Godot ignores this folder
│   └── 00_dev_roadmap/   ← 00_changelog.md, 00_open_issues.md, 00_todo.md (deferred work),
│                            00_colony_checks.md (weekly checks), one NNN_*.md per milestone
├── data/                 ← JSON definitions, one folder deep (animals, audio, calendar,
│                            camera, colony, construction, dwarves, events, flora, furniture,
│                            items, materials, professions, recipes, rooms, sky, tasks, terrain,
│                            ui, video, weather, world_events, world_gen)
├── scripts/
│   ├── registries/       ← registry autoloads (BlockRegistry, ContentRegistry, CraftMaterials,
│   │                        DwarfAssets, ItemQuality, PlacedEntityRegistry, SurfaceDetailRegistry,
│   │                        UIRegistry)
│   ├── systems/          ← simulation autoloads and scene-node systems; the authoritative
│   │                        autoload list and load order is in
│   │                        docs/10_core_foundation/13_architecture.md
│   ├── components/       ← reusable logic components, no autoload
│   ├── entities/         ← dwarf and animal agents
│   ├── ui/               ← UI scripts
│   ├── shaders/
│   └── tests/            ← headless tests: godot --headless --script res://scripts/tests/<Name>.gd
├── scenes/main/title_screen.tscn  ← the main scene (the game opens on the title)
├── scenes/main/debug_world.tscn   ← the world scene; run on its own it resumes the newest save
├── assets/               ← models, audio and UI art
├── tools/                ← art pipeline (hearthblock/, voxel_assets/, art_data/), test runners, previews,
│                            the starter settlement's builder and plan
└── tmp/                  ← scratch output; ignored by git and Godot
```

---

## File Naming Conventions

When creating any new file, follow the convention for its type:

| File type | Convention | Examples |
|---|---|---|
| `.gd` scripts | `PascalCase` | `MiningSystem.gd`, `BlockRegistry.gd` |
| `.json` data | `snake_case` | `terrain_blocks.json`, `recipes.json` |
| `.md` docs | `NN_snake_case` (numbered prefix) | `43_mining_materials.md` |
| `.glb` assets | `snake_case` | `apple_mature_autumn.glb` |

GDScript filenames must match their `class_name` declaration exactly — this is a Godot requirement, not a style choice.

Paths are case-sensitive on Linux: every `res://` path, and every file name built from an id,
must match the file on disk exactly.

---

## File Ownership Rules

### Agent MAY read and write:
- `data/**/*.json` — all static definitions and content tables
- `scripts/**/*.gd` — all GDScript logic and autoloads
- `docs/**/*.md` — design documents
- `scenes/**/*.tscn` — create and edit scenes freely (see Scene Editing Protocol below)

### Agent MAY edit, but only for specific purposes:
- `project.godot` — the `[autoload]` section (register/reorder autoloads), the main scene setting (`run/main_scene`), and the `[input]` section (register input actions for tools/hotkeys — approved 2026-06-05). Do not change rendering, physics, display, or other config unless explicitly asked.

### Agent MUST NEVER touch:
- Any `.tres` file
- Any `.import` file (editor-generated on asset import; hand-editing desyncs the asset)

---

## JSON vs GDScript: The Decision Rule

> **JSON = what things are. GDScript = what things do.**

| Use JSON for… | Use GDScript for… |
|---|---|
| Block definitions and stats | Block registry loader |
| Item and material definitions | Task scheduler |
| Recipe tables | Pathfinding logic |
| Dwarf trait and skill definitions | State machines |
| Biome and noise parameters | Combat resolver |
| Visitor and invader spawn tables | Water CA simulation |
| Temperature thresholds | Signal handlers and events |
| Crafting costs and unlock conditions | Runtime behavior and AI |

If a designer could edit it in a spreadsheet → **JSON**.
If it contains logic, conditionals, or runtime state → **GDScript**.

**No custom Resource instances as data stores.** All static definitions live in JSON, loaded by a registry Autoload. Never use `.tres` files to store game data.

---

## Registry Pattern (Mandatory)

All JSON loading goes through a dedicated registry Autoload. Raw JSON file I/O is never scattered across scripts.

```
scripts/registries/
└── BlockRegistry.gd     ← loads data/terrain/terrain_blocks.json
                            and data/terrain/block_resources.json
```

**Content a save can name lives in a registry Autoload**, so startup resume can reject
saves that name content the game no longer defines before any scene exists.
`ContentRegistry` owns furniture, item, worker-recipe, tree-species and field-crop definitions;
`SurfaceDetailRegistry` owns surface details and bushes; `BlockRegistry` and
`CraftMaterials` own blocks and materials; `ItemQuality` owns the quality tiers. Scene systems read definitions from these and
keep only runtime state. Other data (for example a system's own tuning) may be loaded by
the Autoload or system that owns it.

**Rule:** No script may call `FileAccess.open()` on a JSON file directly. All data access goes through the owning registry or system Autoload:

```gdscript
# Correct
var block = BlockRegistry.get_def("base:terrain:rock:rock01")

# Never do this in a non-registry script
var f = FileAccess.open("res://data/terrain/terrain_blocks.json", FileAccess.READ)
```

---

## Script-to-Scene Contract

The agent may now author scenes, but the decoupling discipline below is still the **recommended default** — it keeps logic testable and resilient to scene reorganisation. Deviate only with a clear reason.

1. **Prefer `@export` over hardcoded node paths.** Avoid `get_node("UI/HealthBar")` / `$NavigationAgent3D` in logic scripts where an `@export` reference would do.
2. **Declare node dependencies as `@export` variables** at the top of each script. The wiring can now be done by the agent directly in the scene — it is no longer a human-only step.
3. **Signals are the preferred interface** between scene structure and script logic.
4. **Keep scripts scene-agnostic** where practical — logic should not break if a script is moved in the tree.

### Scene Editing Protocol

`.tscn` is a structured text format with fragile internal references. When creating or editing a scene:

- **Read before edit.** Always read the existing `.tscn` before modifying it.
- **Preserve UIDs.** Keep existing `uid://…` ext_resource IDs and the scene's own UID intact. Scripts are referenced by the UID stored in their `.gd.uid` file.
- **Check git first.** Before a large scene edit, check `git status`; if the scene has uncommitted changes, tell the owner so they can commit before you edit (don't commit yourself).
- **Verify it loads.** After editing, sanity-check that every referenced resource path/UID exists and that node and `[connection]` blocks are well-formed.

```gdscript
# Correct — human wires this in the editor
@export var health_bar: ProgressBar
@export var nav_agent: NavigationAgent3D

# Never do this
func _ready():
    var health_bar = get_node("UI/HealthBar")
```

### Playtest Handoff Note

Godot caches global script classes. After any work session that **adds a new `class_name`
script or registers an autoload**, tell the human to run **Project → Reload Current
Project** before playtesting — a stale cache half-loads the changes and produces ghost
bugs (first hit: doc 16 autoloads; second: doc 19 Phase 3, where pending tasks were
silently never assigned until the reload). Sessions that only edit existing scripts don't
need it.
