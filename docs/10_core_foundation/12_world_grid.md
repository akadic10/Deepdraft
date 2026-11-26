# 12 — World Grid

**World scale versus art scale:** One world-block edge is one Godot unit.
Non-terrain solid assets are built on a **1:16 cell grid**: sixteen cells per block
edge, so each cell is 0.0625 Godot unit. This is a visual authoring grid; terrain
simulation, navigation and occupancy keep world-block resolution. The physical metre
mapping below is separate from engine units. See the
[technical art standard](../60_asset_creation/63_shared_art_standard.md) and the
[Hearthblock art direction](../60_asset_creation/64_hearthblock_art_direction.md).

**Bulk restore notifications (2026-10-17):** WorldData can batch main-thread
terrain invalidations across a synchronous restore. `set_block` still writes
every voxel, records persistence deltas, marks chunk dirtiness and emits exact
`block_changed` events immediately. Only repeated `chunk_dirtied` notifications
coalesce, flushing once per affected chunk at the outermost `end_edit_batch`.
Begin/end must not span a frame; normal edits keep their existing
notification paths. World reset clears pending batch state. Without the batch,
restoring a large save emitted a chunk signal per voxel and crashed the engine
natively (doc 211).

**Construction (2026-10-12):** full 1×1×1 blocks are real terrain writes.
Construction materializes the original chunk before editing. Since 212 it
retains no completed-block provenance: WorldData stores only the current value
at each changed cell. Returning to the generated value removes the override.
Exploration is saved separately and never writes terrain. Built stone takes its layer's
natural rock key, and built dirt, grass and cave soil the world's own, so they add no block type;
built logs (since 2026-10-26, doc 275) have their own keys,
`base:construction:log:<wood>:<up|x|z>`, so mining gives the log back and saves keep the way it
lies. `data/construction/materials.json` names each wood's block for each direction.
Completed terrain blocks/supports movement and seals rooms. Plans do not. A plan
cell must be dry air above bedrock (Y > 3) in discovered space, clear of dwarves,
loose goods, placed occupancy, furniture and its plans, ladders and storage
zones; existing terrain is mined first, never overwritten. A block waits until
one of its six faces touches solid terrain, and every check runs again when the block
is committed (`ConstructionController.build_reason`; roadmap 127).

**No separate floor blocks (owner, 2026-10-26):** the plank and stone floors and their
Floors menu are gone. Every block is a whole cell, so a floor is simply a block a dwarf
stands on, and a floor block could always be stacked into a wall. A finer look for floors
and walls is planned as a texture choice on Build's materials instead (`00_todo.md`,
"Build textures by progression").

**Removed terrain and the visible surface (doc 258 step 6):** WorldData's overrides are
the only record of removed terrain. `WorldData.is_removed_terrain(cell)` is true where a
generated block is now air (mined, cleared or deconstructed), and
`removed_terrain_count()` counts those cells. The mining controller and the renderer keep
no copy. `WorldData.visible_top_y(x, z, surface_y, slice_y, cut, count_removed)` is the one
visible-surface rule: a column's surface clamped to the slice plane, then stepped down
past cut cells (and removed terrain, when asked). The mining grid and the overview,
cavity shell and neighbour walls all use it.

## Map Dimensions


| Axis  | Size        | Notes                                             |
| :---- | :---------- | :------------------------------------------------ |
| **X** | 1024 blocks | East–West wilderness profile                      |
| **Z** | 1024 blocks | North–South wilderness profile                    |
| **Y** | 128 blocks  | Vertical (0..3 = bedrock floor, 127 = mountain peak) |

*   **Voxel Physical Dimension**: 1 engine block = $0.5\text{m} \times 0.5\text{m} \times 0.5\text{m}$.
*   **Total Playable Boundary**: $512\text{m} \times 512\text{m} \times 64\text{m}$ (Quarter Square Kilometer).
*   **Total Master Block Count**: $1024 \times 1024 \times 128 = 134,217,728$ blocks.
*   **In code:** use `WorldData.WORLD_SIZE_X` / `WORLD_SIZE_Y` / `WORLD_SIZE_Z` and
    `WorldData.MAX_Y` (127, the top row and the slice "off" value, also
    `SliceController.MAX_SLICE_Y`); never type the numbers (`tools/lint_project.py`
    rule `world-literal`). The values live in `scripts/systems/WorldSize.gd`, which only
    autoload-free code (world-generation layouts, the save validator) preloads directly.

---

## Chunk System

The world is subdivided into uniform **16 × 16 × 16 block chunks** for memory management and dirty flags. A chunk is materialised only when terrain inside it is first edited; untouched terrain is read from the generator (`get_generated_block_id`, whose per-block strata and veins live in its `WorldBlockFill` helper), and the renderer draws the block-face overview from the generator maps (`24_world_rendering.md`).
*   **Chunk Count Grid**: $64 \times 64 \times 8 = 32,768$ total chunks.
*   **Total Voxels Per Chunk**: $16 \times 16 \times 16 = 4,096$ voxels.

---

## Flat 1D Data Array Mapping

Each individual chunk stores its 4,096 blocks inside a single flat `PackedByteArray`. To avoid index leaks, the local mapping formula inside a chunk must strictly limit dimensions to the chunk size ($16$):

```gdscript
# Local Chunk Indexing (x, y, z are local values from 0 to 15)
var local_index = x + (z * 16) + (y * 16 * 16)
```

To translate global coordinate positions across the master world matrix into specific chunk data arrays, use this dual-step formula:

```gdscript
# 1. Find target chunk coordinates
var chunk_coord = Vector3i(global_pos.x / 16, global_pos.y / 16, global_pos.z / 16)

# 2. Find local voxel coordinates inside that chunk
var local_x = global_pos.x % 16
var local_y = global_pos.y % 16
var local_z = global_pos.z % 16
```

> **Agent Note**: Never store block configurations or entity coordinates in a nested 3D array (`[[[]]]`). Always utilize flat 1D data arrays coupled with integer indexing for instant $O(1)$ lookups.

---

## Block Registry — Namespaced JSON String System

Blocks are declared inside a structured data file using a nested **Namespaced String Key** architecture (`"mod/game:category:subcategory:item"`). At runtime, these strings are parsed once and mapped to dynamic integers inside a cache.

### Why Namespaced Strings?
*   **No Data Holes**: Reordering, adding, or deleting blocks from the JSON file does not shift hardcoded indices. It prevents corrupting or destroying old save files.
*   **Session-Local IDs**: Integer IDs (`0`, `1`, `2`) are strictly temporary and runtime-only.

### Registry JSON Format (`res://data/terrain/terrain_blocks.json`)

Keys use the `base:terrain:` namespace. Each definition carries `kind`, `hex_color`, and `hardness`. The file has a single top-level `block_types` object (42 blocks: `void`, `bedrock`, `rock:rock01`–`rock11`, `surface:grass`, `surface:dirt`, `soil:cave`, `soil:tilled` (ground a Farmer has hoed for a field, of the `dirt` kind; doc 42, "Fields"), `ore:*`, `gem:*`, `water:source`, and the twelve built logs `base:construction:log:<wood>:<up|x|z>` for oak, pine, juniper and apple).

```json
{
  "block_types": {
    "base:terrain:void": {
      "kind": "void",
      "hex_color": "#00000000",
      "hardness": 0
    },
    "base:terrain:bedrock": {
      "kind": "bedrock",
      "hex_color": "#111116",
      "hardness": -1
    },
    "base:terrain:rock:rock06": {
      "kind": "rock",
      "hex_color": "#727C82",
      "hardness": 3
    },
    "base:terrain:ore:iron": {
      "kind": "iron_ore",
      "hex_color": "#7A5C45",
      "hardness": 4
    },
    "base:terrain:surface:grass": {
      "kind": "grass",
      "hex_color": "#657F4E",
      "hardness": 1
    }
  }
}
```

> **Surface colours are seasonal.** For `surface:grass` and `surface:dirt`, `BlockRegistry.get_color()` reads `data/terrain/surface_palettes.json` (per-season tint, keyed by the last segment of the key) and only falls back to `hex_color` if no palette entry exists. All other kinds use `hex_color` directly.
>
> **Item drops** are no longer declared inline on the block (there is no `drops_item_entity` / `selectable_kinds` field). What a mined block yields is defined separately in `data/terrain/block_resources.json` and `data/items/items.json`.

### Save File Serialization

The save does **not** dump materialised chunks or their session-local integer block IDs.
The deterministic `world_seed` regenerates the untouched world, and `scene.terrain.edits`
holds the final state of every changed cell: one `{cell, block}` record per cell, with the
block's permanent namespaced key (air is `base:terrain:void`). Mined, cleared and built
cells are stored alike, with no edit history and no record of who changed them; a cell set
back to its generated block drops its record. A record is a solid block or air, never
water (the `water` section owns water) and never a bedrock row. Restoring a save
regenerates the same base terrain and writes those blocks back. Any solid terrain key can
be recorded, so building dirt or grass later needs no new format (doc 212).

Natural caves are part of that deterministic base. Exploration is saved separately in
`scene.exploration` (known cells and discovered cave IDs). On load the discovered caves
rebuild their renderer, interior and lighting state from those IDs. Exploration never
writes terrain, and filling a known cell does not forget it. Pre-existing cave air is
never written to the terrain edits; developer highlights/previews are transient. See
`43_mining_materials.md` §Cave discovery.

Each record's key resolves through `BlockRegistry` on load.
Runtime integer IDs must never cross the save boundary. Saves are not migrated during
development: a save whose `schema_version` differs from the game's is rejected, and so
is one whose shape doesn't match the current validator. A save that names content the
game no longer defines (an unknown block, material, furniture piece, item, worker recipe,
tree species or stage, planted bush, field crop, a dwarf's profession, trait or tool, a crafting order's
ingredient or a batch's material) is rejected too, before the scene exists: the validator
checks those keys against `BlockRegistry`, `CraftMaterials`, `SurfaceDetailRegistry`,
`ContentRegistry` and `DwarfAssets`, and restore code never skips unknown ids. The dwarf and
crafting checks came 2026-11-09: an unknown hammer had loaded a Blacksmith with no tool.
See `13_architecture.md` §SaveManager for the persistence contract.

---

## Terrain Blocks vs Object Models

To keep a 134-million-voxel grid fast, the game decouples world terrain geometry from interactive objects:

### 1. Solid Flat Terrain Walls
*   Untouched terrain blocks are rendered as flat, single-colour cubes. The chunk renderer reads the `hex_color` code from the JSON registry and writes it to the cube vertices as vertex colour. No textures or voxel model files are processed inside solid terrain.
*   The Hearthblock dressing (a one-cell edge ring, a fine seam, quiet flecks and occasional cracks or worn patches on stone, grass and earth; a lighter edge ring and seam on coal) is drawn by `terrain_appearance.gdshaderinc` from `appearance_profiles.json`. It adds no geometry.

### 2. Object Models
*   The moment a dwarf mines an ore or stone block, that grid position is overwritten to `base:terrain:void`.
*   The engine looks up the block's drop entry (in `block_resources.json`) and spawns an item entity at those coordinates.
*   Items, furniture, flora, animals and dwarves use 1:16 cell `.glb` models built by `tools/voxel_assets/`: one greedy-meshed visual plus a coarse shadow proxy. They show detail without adding terrain cost.

### 3. Entity Space Clearance Rules
*   **Clearance Bounds**: A standard dwarf agent stands **3.3 blocks tall visual profile**, but occupies a strict $1 \times 1 \times 3$ grid space on the pathfinding matrix. Tunnels require at least 3 empty air layers above a floor tile for passage.

---

## Placed World Entities

Not everything in the world is a terrain block. **Placed entities** are objects that occupy physical grid space but live entirely outside the terrain grid. Examples:

| Category | Examples |
|---|---|
| World-generated flora | Trees, giant mushrooms, cave plants, crystal formations, boulders |
| Player-constructed | Workshops, beehives, furniture, stockpile zones |
| Dropped items | Harvested resources waiting for pickup |

> **Furniture three-form model (doc 19, 2026-07-11 — SH-verified):** player furniture is
> ONE logical thing in three representations: a carryable ITEM (a normal items.json
> drop), the PLACED form (occupancy-registered via this pattern), and a non-solid GHOST
> (a standing build request). Only the placed form ever touches `PlacedEntityRegistry`.

**The terrain grid never knows about placed entities.** There are no sentinel block IDs (like `"entity_reserved"`) written into the grid to mark where a tree or workshop stands. The grid stores only block IDs. Pathfinding and interaction systems query the `PlacedEntityRegistry` separately when they need to know about entity presence.

> **Verified against Stonehearth source:** Trees inherit `placed_object.json` which declares `"navgrid": { "has_physics": true }`. When a tree dies, `kill_entity()` is called — nothing in the terrain grid is touched. The mining selection filter queries `region_collision_shape` on entities directly, not the terrain grid.

### Entity Data Definition

Each placed entity type is defined in its kind's folder under `data/` (`data/furniture/`, `data/flora/`). Definitions must include a `footprint` field — a list of grid offsets the entity occupies relative to its origin. Other systems use this for collision and interaction queries without needing a full physics raycast.

```json
{
  "id": "deepdraft:tree:oak",
  "stages": ["small", "medium", "large"],
  "health": 6,
  "footprint": [[0,0,0], [0,1,0], [0,2,0], [0,3,0]],
  "loot_table": "deepdraft:loot:oak_log",
  "mesh": {
    "small":  "res://assets/entities/trees/oak_small.glb",
    "medium": "res://assets/entities/trees/oak_medium.glb",
    "large":  "res://assets/entities/trees/oak_large.glb"
  }
}
```

### Mesh Scale

Entity meshes use world units, **1 unit = 1 block**, with root scale 1. A tree 4 blocks tall is 4 units tall in the `.glb`. Their geometry is built from 1:16 cells, so it is finer than terrain blocks; occupancy and navigation still use whole blocks.

### Lifecycle

- **Spawn**: `PlacedEntityRegistry.spawn(type_id, grid_pos)` — instantiates a `MeshInstance3D` node, positions it at grid-aligned world coordinates, registers its footprint.
- **Damage**: `entity.take_damage(amount)` — reduces the entity's health value.
- **Death**: When health reaches 0: (1) loot items spawn at the entity's grid position, (2) the node is freed, (3) PlacedEntityRegistry removes the entry. **Nothing in the terrain grid is modified.**

### Save Format (schema version 4)

`SaveManager` owns the manual JSON at `user://saves/quicksave.json`, the independent
five-minute JSON at `user://saves/autosave.json`, and the player's named saves in
`user://saves/named/` (Save as…, doc 23). They use the same versioned schema, but
separate primary/backup/temp files so autosave never replaces the player's manual save.
A named save adds `save_name` beside the clock (the schema's one optional top-level field),
so the Load page reads it from the top of the file.
Each top level separates deterministic world identity, autoload state, and scene-owned
state. An abridged example: a real save carries every owner's section, and the validator
(`SaveSnapshotValidator`) requires each one.

```json
{
  "schema_version": 4,
  "project": "Deepdraft",
  "saved_at_utc": "2026-07-18T12:00:00Z",
  "world_seed": 123456789,
  "colony_name": "Brunhald",
  "clock": { "year": 1, "season": "summer", "day": 1, "hour": 8.0 },
  "weather": { "current_id": "base:weather:clear", "rng_state": "1234" },
  "scene": {
    "terrain": { "edits": [{ "cell": [512, 27, 520], "block": "base:terrain:void" }] },
    "exploration": { "cells": [[512, 27, 520]], "caves": [] },
    "mining": { "zones": [] },
    "settlement_flag": { "founded": true, "cell": [512, 28, 512], "name": "Brunhald", "founded_day": 28 },
    "stockpiles": { "zones": [] },
    "furniture": { "ghosts": [], "installed": [] },
    "items": { "loose": [] },
    "dwarves": { "birth_index": 5, "roster": [] },
    "camera": { "target_position": [512.5, 30.0, 512.5], "zoom": 30.0, "pitch": -45.0, "orbit_y": 0.0 },
    "slice": { "active": true, "seeded": true, "slice_y": 47, "last_slice_y": 47 }
  }
}
```

Player-created scene entities are serialised by the scene node that owns their gameplay
state, not by `PlacedEntityRegistry`. The registry is a derived occupancy index and is
rebuilt as the settlement flag and installed furniture are restored. Seed-derived flora
is regenerated and is not duplicated in the save. Grid-aligned entities use integer
coordinates; continuously positioned entities such as dwarves, loose items, and the
camera use three-number world-position arrays.

Every slot, the named saves too, uses validated transactional replacement and retains one
previous valid generation. Full slot paths, ownership rules, and recovery behavior are
specified in `13_architecture.md` §SaveManager.

### Walkability Interaction

The custom A* nav grid (see `32_navigation_3d.md`) checks walkability against both the terrain grid and the `PlacedEntityRegistry`. A cell is treated as impassable if it is either a solid block **or** occupied by a placed entity's footprint. The terrain grid itself is never written to mark entity presence.

---

## Surface Elevation Ranges

Seeded macro heights determine domain labels, with 32×32 columns per macro cell.
The shelf tops below are `shelf_tops` in `data/world_gen/macro_layout.json`; the
generator derives the bands from them.

| Domain | Elevation | Notes |
|---|---|---|
| Mountain | Y44–115; shelf tops 55/67/79/91/103/115 | Substantial connected region and ≥32×32 Y115 summit on every seed |
| Foothills (`DOMAIN_VALLEY`) | Y20–43; shelf tops 27/35/43 | Seeded natural shelves; no central valley or reserved starting terrace |
| Lowland | Dry cap Y19 | Connected map-edge lowland regions; no embedded lowland holes |
| Main lake | Floor Y11, water Y12–18 | One connected macro-cell body, inland or coastal |
| Optional tarn | Floor Y47, water Y48–54 | Single cell with a full mountain-shelf surround |

Water bodies own their footprint, floor and waterline. Column waterlines drive
rendered surfaces, chunk bounds and actual water blocks consistently. Edge detail
roughens every natural cliff and shoreline while preserving summit interiors
and connected lowland/water cores, followed by a full
column validation before maps become available. Resource depth rules still use
absolute Y. See `43_mining_materials.md` §Core world composition.

---

## Inviolate Bedrock Protocol

> **HARD ENGINE RULE — never bypass in any script or task processing thread.**

*   The baseline matrix layers **`Y = 0..3`** are occupied entirely by un-minable bedrock (`"base:terrain:bedrock"`).
*   Any player click or raycast selector seeking to remove a block must execute a safety validator (`target_global_y > 3`) before resolving.
*   The `TaskServer` manager must automatically throw out and reject any queued mining assignments pointing at `Y = 0..3`.
*   The procedural `WorldGen` algorithm must write bedrock down across the entire $1024 \times 1024$ floor slab at `Y = 0..3` unconditionally.

---

*Prev: [11_overview.md](./11_overview.md) | Next: [13_architecture.md](./13_architecture.md)*
