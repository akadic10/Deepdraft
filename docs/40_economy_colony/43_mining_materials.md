# 43 — Mining & Materials

**Stone catalogue (2026-10-19):** Rough Stone is the only ordinary stone item.
Granite, basalt, limestone and marble are removed, including their art and
planned merchant reference. Old saves that contain them are not migrated. The eleven
terrain rock IDs still share their existing appearance, hardness and Rough Stone
yields (doc 251).

**Built blocks (2026-10-12; materials 2026-10-26, docs 273 and 275):** Build spends one good per
full voxel in cleared space:
- **stone:** one rough stone, built as the natural rock layer at that height. Normal
  mining removes it again and drops by that rock's own rule in
  `data/terrain/block_resources.json` (one rough stone at 25%), with no guaranteed
  refund: nothing records who built a block (doc 212);
- **dirt and grass:** one soil, built as the world's own surface dirt and grass, which
  mine as natural ones do; grass only under open sky;
- **cave soil (2026-11-23):** one cave soil, built as the world's own cave soil
  (`base:terrain:soil:cave`), under a roof or the sky. Mining it gives the cave soil back
  whole, as a log does, so the ground of a cave farm can be dug up and laid flat somewhere
  else without loss;
- **logs (doc 275):** one log of the chosen wood (oak, pine, juniper or apple), built as
  that wood's log standing up or lying along x or z (`base:construction:log:<wood>:<up|x|z>`,
  kind `log`). Mining one gives its log back whole. A log is a whole solid block for walking,
  support and rooms; only its look is a log (doc 24, "Built logs").

The plank and stone floors were removed on 2026-10-26
(doc 12, "No separate floor blocks"). There is no
wall facing, and wall finishes such as panelling stay out (owner, 2026-10-12). A thinner
wall, if one is added, must fill cleared space, never cover kept natural terrain
(roadmap 127).

**Replacing blocks (2026-10-29, doc 285):** Build's Replace swaps a block the colony can see
(one with an open face) for one of Build's materials, at the same costs. A builder digs the old
block out for its mining time and hammers the new one in; the cell is solid throughout, and
the old block drops by its own rule in `block_resources.json`, at the builder's feet. Blocks
that already match are left: natural rock for stone, since built stone is its layer's rock.
Bedrock's layers, water and blocks marked for mining are never replaced.

## Overview

Mining is the primary expansion mechanic. Dwarves remove solid blocks, depositing raw materials into nearby stockpiles. The geological composition of the mountain is procedurally generated and affects resource yield. Structural stability and collapse risk are planned, not built (see "Collapse Safety Constraints").

**Gem drops (2026-10-10):** Jade, Amethyst, Ruby, Sapphire, Emerald and Diamond
drop as finished, gleaming valuables. No Jeweller, cutting or polishing stage is
planned. The six shared jewel models and inventory thumbnails use distinct
palettes and light-dependent highlights, including under local torches. Gems
obey normal underground darkness, slice visibility, carrying and storage rules.
Existing `_raw` item keys, drop chances and counts remain unchanged;
the displayed names omit "Raw". No gem carries a trade value yet: no item does, and prices
come with the merchants (doc 51, "Pricing").

**Loose-item art (Hearthblock, 2026-10-21):** mined stone, soils and ores are broken
square chunks: a tall block and a lower one on a wide base, with a crack and lit tops.
Ores carry two-cell stepped seams and raised nuggets, soils are stepped mounds and coal
glints. The six gems are clusters of three square crystals with stepped points. They
are built by `tools/voxel_assets/hearthblock_goods.py` with the palettes in
`tools/art_data/voxel_items.json`
(doc 256). Generation, loot,
quantities, carry size, material selection, worker contacts and saves keep their
existing rules.

**Terrain appearance (2026-10-13):** Rock keys and their generation/resource rules
remain authoritative, but all eleven natural-rock variants now share one grey
colour family. Grass and dirt are one block each (2026-10-26), with full-voxel
seasonal palettes; the eight grass and four dirt variants, and dirt's decorative
stripes, are gone. Stone, grass and earth now carry the Hearthblock
dressing, drawn in the shader only (one-cell edges, seams, flecks, occasional cracks
or worn patches; `appearance_profiles.json` → `dressing`). Coal wears the mined coal's
body colour (`#29343D`) with a lit one-cell edge (2026-11-01), so a vein, or a pit dug
into one, reads as blocks instead of a black hole. Material geography, soil
depth, caves, resource placement, hardness and yields retain their existing rules
(doc 145). The renderer side is in
[24](../20_player_interface/24_world_rendering.md), "Base terrain art".

## Geological Spectrum

Wet and dry stones are loose rock world models, without terrain block IDs or
mining yields. Surrounding rock remains editable; the stones move only through
their own Pack/Move/Place work (doc 109; rules in
[33](../30_simulation_systems/33_water_simulation.md)).

| Block Key | Category | Hardness | Yield | Notes |
|---|---|---|---|---|
| `base:terrain:rock:rock01`-`rock06` | Mountain rock | 3 | 1× Rough Stone (25%) | Authored mountain shelves |
| `base:terrain:rock:rock07`-`rock10` | Body rock | 3 | 1× Rough Stone (25%) | Valley/foothill body bands |
| `base:terrain:rock:rock11` | Foundation rock | 3 | 1× Rough Stone (25%) | Stable band above bedrock |
| `base:terrain:ore:iron`       | Ore        | 4 | 1× Iron Ore (40%)     | Common ore |
| `base:terrain:ore:copper`     | Ore        | 3 | 1× Copper Ore (40%)   | Shallow, early-game |
| `base:terrain:ore:gold`       | Ore        | 5 | 1× Gold Ore (40%)     | Deep, rare |
| `base:terrain:gem:ruby`       | Gem        | 5 | 1× Ruby               | Very rare, high trade value |
| `base:terrain:soil:cave`      | Soil       | 1 | 1× Cave soil (always) | Farmable (see `42_farming_brewing.md`); Build lays the good again as this block |
| `base:terrain:soil:tilled`    | Soil       | 1 | 1× Soil (25%)         | Ground a Farmer has hoed for a field; of the `dirt` kind, so it wets and dries as dirt does (doc 42, "Fields") |
| `base:terrain:bedrock`        | Bedrock    | ∞ | None                  | **Unmovable — Y=0..3 protocol** |

**Hardness** determines mining time: `mine_time = base_time × hardness / dwarf_mining_skill`.

`base_time = 2.0` seconds at skill 1 on hardness 1.

> **Rough Stone (added 2026-06-10, retuned 2026-08-06 twice):** all 11 rock bands drop
> `base:item:rough_stone` at 25% chance since 2026-10-26 (tunable — `data/terrain/block_resources.json`;
> was 50% at launch, cut to 25% on 2026-06-10, then 12% then 5% both on 2026-08-06 — the last cut
> was explicitly for testing convenience, less stockpile clutter while iterating, not a final
> economy number). Its purpose is **void fill**: Build (doc 273) spends it on stone blocks.
> Raised to **25%** on 2026-10-26 with Build, about four blocks dug for each block built; still a
> playtest number.
>
> **Soil (retuned 2026-08-06 twice; one good since 2026-10-26):** grass, dirt and tilled soil
> drop the Soil good, `base:item:soil`. The drop was a guaranteed 100% until
> 2026-08-06, cut to 30%, then to 5% later the same day (same testing-convenience reasoning as
> stone, now matching it), and raised to 25% with stone on 2026-10-26, since Build's dirt and
> grass cost it — tunable in the same file. Light and dark soil, blocks the world
> never placed and goods nothing used, were removed on 2026-10-26.
>
> **Cave soil (its own good since 2026-11-23):** cave soil is a block of its own, the ground
> cave farms are meant for, and the colony finds it by mining: nothing makes it. From
> 2026-10-26 it dropped plain Soil, which builds only dirt and grass, so a deposit could be
> farmed only where and in the shape the world left it. The owner, 2026-11-23: "that might not
> work for players who want to essentially create a flat underground farm". Now every cave
> soil block mined gives one Cave soil, `base:item:cave_soil` (chance 1.0, not the 25% of the
> other soils), and Build's Cave soil lays it again as the same block, by Replace too. Dug up
> and laid, the colony keeps exactly what it found; grass still drops Soil, which is fine: soil
> laid under the open sky is grass again. Both goods are stored as Soil.
>
> **Ore (retuned 2026-08-14):** all six ores (copper, tin, iron, silver, coal, gold) cut from a
> guaranteed 100% to **10%** — Alen: drop volume was flooding manual playtests (chests filling
> with silver/iron faster than they could be placed). Same testing-convenience class as the
> stone/soil cuts above, explicitly not a balance number; revisit in the economy pass. Gem
> chances remain untouched (0.65–0.90). Since 2026-10-11 (doc 122) every ore block drops
> at most one unit, at 40%, as part of the cover-gated progression (Resource Distribution).

## Mining animation and feedback — implemented and accepted 2026-10-04

Dwarves show an implicit pickaxe held by both floating hands, with recovery,
wind-up, strike and contact hold. The point reaches the target voxel face across
the existing vertical reach, including underfoot mining. No tool inventory,
crafting or durability requirement is introduced. Work honors WorldClock
pause/speed and retains the block's dig time from its hardness.

Contact triggers a procedural stone strike or softer soil impact and six small
outward chips. Grass/dirt use the soil sound family; rock, ores and gems use stone.
The struck face's chip color follows the renderer's concealment rule: authored
strata until the facing neighbour is mined open, then the exposed material.
Effects never reveal hidden neighbouring resources or sliced-out targets.

A successful block-removal commit produces one brief material-colored dust puff.
Restore, DEV edits and generic terrain writes produce no mining feedback. Drops
remain immediately available. The shared `WorkFeedback` service supplies camera
focus/zoom attenuation, stereo panning, bounded simultaneous sounds/effects,
pause/speed handling and scene cleanup. It adds no saved simulation state.

## Pickaxe upgrades — planned (2026-10-09)

Agreed with the player after the first Miner promotion. The iron and steel rows are future
equipment work, not current mining behavior; the copper pick is live since 2026-11-13 (doc 306;
doc 41, "The profession path"). See
[41 — Equipment progression](41_dwarf_agents.md#agreed-equipment-progression--planned-2026-10-09).

| Tool | Benefit |
|---|---|
| Stone pick (every Worker's, implicit) | Single-block mining at the plain pace; needs nothing |
| Copper pick (live) | The Miner's own: a Blacksmith hammers it from a copper bar and a log, a dwarf collects it to become a Miner, and digging takes 20% less time with a pick of Standard make (15 to 35% by its quality, doc 44), before the Miner's levels |
| Iron pickaxe (planned) | Modest chance to remove **2 voxels total** when completing a block; the next crafted upgrade |
| Steel or another advanced metal (planned) | More frequent double breaks, with an occasional **3-voxel total** break |

Exact probabilities, recipes and advanced-metal choice require later balancing.
The equipment effect supplements the existing Miner experience speed bonus.

- Roll once per normally completed block, never once per animation strike.
  Bonus removals cannot trigger further bonus rolls.
- Extra blocks must be adjacent, still designated in the same mining zone,
  reachable by the miner and eligible for normal mining. Never enlarge the
  player's designation or take another dwarf's reserved block. A one-block
  designation still removes exactly one block.
- Recheck eligibility after each removal, including bedrock protections, current
  reach and footing beneath dwarves or ladders. Skip extras that would remove
  that footing; use a smaller result when fewer eligible blocks remain.
- Every removed voxel uses normal world updates, resource-drop rules and Miner
  experience. This speeds excavation; it does not multiply a single voxel's loot.
- Preserve mining progress, task cleanup and save/load behavior, including when
  a bonus block completes the zone.

Implement this with the physical equipment and specialist crafting systems.
Tool durability and repairs are outside the first version.

## Mining Tools

The player designates mining regions using two tools. Both tools create a **mining zone entity** that persists in the world until the work is complete. Dwarves path to the zone's adjacent cells and mine blocks one at a time from the zone's destination region.

> **Verified against Stonehearth source:** `stonehearth_client.js` wires `mineBasic` → `designate_mining_zone('cube')` and `mineCustom` → `designate_mining_zone('custom_block')`. Constants: `XZ_CELL_SIZE = 4`, `Y_CELL_SIZE = 5`, `MAX_WORKERS = 4` per zone. The cell alignment uses floor/ceil snapping to always expand to a full cell boundary.

---

### Tool 1 — Dig (Large, Grid-Snapped) — NOT YET IMPLEMENTED

> Deferred. Only Tool 2 (Precision Dig) is built today; this section is the design spec for
> when the large snapped tool lands.

The primary mining tool. The player clicks and drags on any terrain face; the selection **snaps outward** to the nearest 4×4×4 cell boundary. The result always covers a complete cell — you can never designate a partial cell.

**Cell size for Deepdraft:**

| Axis | Cell size | Physical size | Rationale |
|---|---|---|---|
| X, Z | 4 blocks | 2 m × 2 m | Two dwarves can pass side-by-side |
| Y | 4 blocks | 2 m | Floor (1) + 3-block clearance envelope = minimum passable corridor |

**Alignment rule** (mirrors Stonehearth's `get_aligned_cube`):

```gdscript
func get_aligned_region(selection: AABB) -> AABB:
    const XZ := 4
    const Y  := 4
    var aligned_min := Vector3i(
        floori(selection.position.x / XZ) * XZ,
        floori(selection.position.y / Y)  * Y,
        floori(selection.position.z / XZ) * XZ
    )
    var aligned_max := Vector3i(
        ceili(selection.end.x / XZ) * XZ,
        ceili(selection.end.y / Y)  * Y,
        ceili(selection.end.z / XZ) * XZ
    )
    return AABB(aligned_min, aligned_max - aligned_min)
```

A single click (no drag) always produces a **4×4×4 zone**. Dragging expands the selection by full cell increments only.

**Dig direction:**
- Click on a **horizontal face** (top of terrain) → zone extends downward from the surface. This is the primary cave-entry flow.
- Click on a **vertical face** (side of a wall) → zone extends inward from the face. Used for expanding rooms horizontally.

---

### Tool 2 — Precision Dig (Variable, 1-Block Minimum) — SHIPPED (designation + real execution)

> **Real mining execution is live:** confirmed zones are
> work sources — dwarves take zone leases, walk over, and mine blocks into `WorldData` for real
> (see §Worker Assignment Flow below). The "visual cut only" model described further down
> remains true **for the designation phase**; execution then writes void through
> `WorldData.set_block` with the bedrock re-guard.

> Migrated from the original `00_dev_roadmap/03_mining_plan.md` (retired 2026-06-05). The
> follow-up Stonehearth parity-polish pass shipped 2026-06-06 (see *Shipped UX polish* below);
> its tracking doc `05_mining_tech_debt.md` was retired the same day (git history retains the
> worklog). Implemented in `scripts/systems/MiningDesignationController.gd` (the tool, the
> zone list, save/restore) with three preloaded helpers in `scripts/components/` (doc 258
> step 8): `MiningZoneOverlay.gd` (preview, per-zone overlays and clip state, rulers, mesh
> builders, visual cuts), `MiningZoneWork.gd` (leases, block work and execution, drops, DEV
> mine) and `MiningZoneWindow.gd` (the Mining Zone window and the hint callout). Tuning lives in
> `data/terrain/mining_config.json` (defaults 1×1, max 8×8, max drag 32) — the controller's
> inline values are fallbacks only; JSON wins.

**Shipped UX polish (2026-06-06 Stonehearth parity pass — all verified in-engine):**

- *Drag height locking* — mid-drag the moving end locks to the anchor block's top plane, so the
  selection footprint stays flat across slopes/terraces (`_raycast_anchor_plane`).
- *X/Z rulers + depth label* — flat dimension bars (main line + end caps + outward arrowheads) on
  the selection top, plus a corner depth number, showing the true footprint extents
  (`MiningZoneOverlay._build_ruler_mesh`); modelled on SH `services/client/selection/ruler_widget.lua`.
- *Instant modifier recolor* — Ctrl press/release flips the designate↔remove colour immediately,
  even with a stationary cursor.
- *Mining-mode hint callout* — a control-summary panel (`MiningZoneWindow._build_hint_window`) shown while the
  tool is active. Custom cursor assets remain deferred.
- *Dropped — per-cell validity tinting:* SH keeps the marquee rectangular and just designates the
  terrain-intersected subset (filtered by `_filter_mineable_blocks`); a per-cell display would
  diverge from SH (`call_handlers/mining_call_handler.lua` only swaps the whole cursor to
  `invalid_hover`). Only the existing whole-selection "empty confirms to nothing" is kept.

> **Known perf caveat — active-tool per-frame cost (migrated from retired
> `05_mining_tech_debt.md`, 2026-06-06):** while the tool is active (HOVER or DRAGGING),
> `_process` runs `_rebuild_terrain_grid()` + `_update_hover_preview()` every frame. Moving the
> camera (WASD) keeps the mouse fixed on screen but scrolls the world under it, so the hovered
> block changes every frame → `_update_hover_preview` never early-returns and each frame re-runs
> `_raycast_voxel` (a DDA march up to `camera.far` = 1024, worst when pointing past terrain at
> the sky), rebuilds the hover preview mesh, and rebuilds the floor grid → choppy camera movement
> with the tool on (confirmed pre-existing, not from the 2026-06-06 drag-lock change). Mitigations
> cheapest-first: (1) cap the voxel march distance / early-out when the ray leaves the world's
> vertical band; (2) throttle the hover raycast + grid rebuild to ~30 Hz; (3) skip the rebuild on
> camera-only frames when the hovered block is unchanged. Acceptance: WASD pan stays smooth with
> the tool active while preview/grid still track the cursor when the mouse moves. (Minor related:
> holding Ctrl over empty space force-runs the empty-clear branch each frame — negligible.)
>
> Since doc 208 (2026-10-17) there is no per-voxel floor grid, so the grid half of this
> no longer applies: `_rebuild_terrain_grid()` returns at once unless the optional
> 32 × 32 area guide is on, and an enabled guide rebuilds only when the view moves eight
> blocks, the slice or zoom radius changes, or a block changes. The hover-preview cost remains.

A single-block tool for surgical work: finishing a room corner, punching a doorway, clearing one specific block. Starts at 1×1×1 and is resized interactively before confirming. Dock `Mine` requests `mine_precision` via `DockUI.tool_requested`; the tool stays active after each confirm for repeated designations.

| Control | Effect |
|---|---|
| Left click + drag | Designate the mining region (mouse-up confirms) |
| Shift + MouseWheel up/down | Expand/shrink horizontal extent (X and Z), 1–8 blocks |
| Alt + MouseWheel up/down | Expand/shrink vertical extent (Y), 1–8 blocks |
| Ctrl held while confirming | Subtract existing mining zones under the selected region |
| Escape | Cancel / exit mining mode (ESC-only — right-mouse is reserved for camera orbit, `21_camera.md` tool input contract) |

The selection is anchored at the clicked face normal — the region grows away from the face the player pointed at. There is no grid snapping. The region is always exactly the size shown.

**Region math** (`_build_precision_region()` / `_map_precision_axis()`):

```text
if normal.y != 0:                       # clicked a top/bottom face
    min_y = anchor.y + 1 - size_vertical
    max_y = anchor.y + 1
else:                                   # clicked a side face
    min_y = anchor.y - floor(size_vertical / 2)
    max_y = anchor.y + floor(size_vertical / 2 + 0.5)
```

Invariants: the origin block is always included; horizontal extents round up to a multiple of
the current horizontal size; the region grows away from the clicked face when there is a
horizontal face normal; axes without a normal component are centered by half the horizontal
size; each horizontal axis is capped at `max_drag_length` (32) blocks, the most whole
horizontal-size steps that fit, so a longer drag stops growing at the cap.

**Selection filters:** out-of-bounds, transparent blocks, water, and `y <= 3` (Bedrock
Protocol) are never selected; a preview with no valid mineable blocks confirms to nothing.
Designation is clipped to the visible volume (WYSIWYG — confirm designates exactly what the
preview shows; see `24_world_rendering.md`).

**Zone selection:** clicking a confirmed zone opens a compact `Mining Zone` window with
`Remove`, `X`, and the DEV mine button below.

**Visual terrain cut model (interim, until worker mining):** confirmed zones visually cut
terrain through renderer state only — `WorldData` is never mutated by designation. The
controller pushes localized deltas (`add_visual_cut_blocks` / `remove_visual_cut_blocks`);
the overview recomputes visible surfaces after subtracting them. Designations render concealed everywhere (strata-only ghost — a plan reveals nothing;
see the unified exposure principle, `24_world_rendering.md`).

This tool is intentionally slower to use than the Dig tool. A 1×1×1 precision dig is for fine work; players who want to carve a room should use the Dig tool.

---

### DEV Instant Mine (testing tool, added 2026-06-05; re-based 2026-06-10)

Not gameplay: the Mining Zone window's **DEV Mine (no drops)** button (shown only with DEV
tools on; `MiningZoneWork.dev_mine_zone`) executes the selected zone immediately — no dwarves, no drops. Its semantics are **the same pipeline minus the dwarf**:

- The zone's blocks become **mined**: leases are cancelled and the work source unregistered,
  zone bookkeeping is erased, the renderer's visual cuts are KEPT (in overview mode the cut
  set is the authoritative record of removal — the generated heightmap would resurrect the
  rock otherwise), chunks are **materialised from the generator** before the void write, and
  `WorldData` gets void written everywhere (the old "only where a chunk exists" carve-out —
  and the nav blind spot it caused — is gone). WorldData records the removal
  (`is_removed_terrain`, the only mined record), the renderer's `add_mined_blocks()` turns
  the plans into holes (exact-colour reveal per the unified exposure principle), and the
  X0 `InteriorTracker` records the interior columns.
- Mined blocks are transparent to the designation raycast (the freshly exposed rock
  behind/beneath is designatable — iterative digging works), excluded from new designations,
  and stepped past by the terrain grid's effective-top walk.
- No undo; a new run regenerates the world. Differences from real mining: instant, no
  drops, no dwarf labour.

---

### Mining Zone Entity

Both tools produce the same kind of mining zone entity in the world. Key properties:

- **Region**: the designated block volume to be mined, stored as a `Region3i`.
- **Destination**: the subset of the region that dwarves can currently reach and mine (updated each time terrain changes within the zone).
- **Max workers**: **4 dwarves** may work the same zone simultaneously. Additional dwarves are rerouted to other tasks.
- **Enabled/disabled**: the player can pause a zone without deleting it. The zone persists until all blocks in it are mined or it is manually deleted.
- **Render**: the zone boundary is drawn as a coloured region outline overlay — it is not part of the terrain mesh.

When a dwarf mines the last block in a zone, the zone entity is automatically destroyed.

> **Block-state split:** the renderer keeps mined and designated blocks as separate sets; the
> zone's work split —
> **completed**, **destination**, and **reserved** blocks — now lives in
> `scripts/components/MiningZoneComponent.gd` (the zone's work source). Destination is derived
> lazily (in region, not completed, not reserved, ≥1 walkable stand cell); full reachability
> is proven by the dwarf at pull time (3 path failures release the lease with backoff).
> A stand inside a cave not yet found does not count (`MiningZoneComponent._is_stand`): no
> dwarf reaches one, and the zone window's "Faces" count would show the cave (doc 24
> §Slice concealment rule).

> **Adjacency decision (Alen, 2026-06-05): adjacent zones are NOT merged — a deliberate
> departure from Stonehearth.** Performance reasoning, against the per-zone overlay
> architecture (per-zone overlay split, shipped 2026-06-05): merging makes every confirm
> beside an existing zone rebuild the whole merged zone (unbounded growth — the exact
> whole-rebuild pathology the per-zone split removed), widens zone Y-ranges until the
> slice-step clip-state skip never applies, and pays an adjacency/union scan per confirm
> for zero rendering benefit. Gameplay side-effect, accepted: each zone keeps its own
> MAX_WORKERS=4 cap rather than a merged zone sharing one cap. Known cosmetic remainder
> (was `05_mining_tech_debt.md` #7, retired 2026-06-06): adjacent zones draw a doubled outline
> at the shared seam — if it bothers in play, the fix is presentational (suppress outline faces
> against any-zone neighbours via `_zone_by_block`), never data merging.

---

### Worker Assignment Flow — IMPLEMENTED

```
1. Player designates zone → MiningZoneComponent created (work source), region set
2. Component posts min(MAX_WORKERS (4), unreserved remaining) MINE leases to TaskManager
3. Dwarf holding a lease: pull → reserve → path to stand cell → swing timer → commit, loop
   - reach-aware pull: blocks workable from the dwarf's CURRENT cell rank first (2026-06-26)
   - vertical reach envelope: a dwarf beside a face works blocks up to reach_up_blocks (5)
     above / reach_down_blocks (1) below their stand floor (mining_config.json execution.*)
   - dig time = base × hardness; swings divide it near `execution.visible_swing_seconds` (0.9 s), which sets the
     pace, not the time; partial swings discarded on interrupt
4. On each block mined: bedrock re-guard (y > 3), chunk materialised from the generator before
   the first write, WorldData.set_block → void, renderer add_mined_blocks (exact-colour
   exposure), drops spawn via ItemDropManager per block_resources.json, InteriorTracker X0
   bookkeeping, nav cells invalidated
5. Destination recompute is lazy and local (blocks completing / chunk_dirtied in zone bounds);
   nearby placed-entity occupancy changes also invalidate cached work positions.
   A deferred batch refreshes targets and re-arms pending leases after furniture moves,
   clearing stale plans/backoff while preserving active ownership and distant orders
6. When the zone empties: leases complete, zone entity destroyed
```

Interruption at any step releases the lease cleanly (`31_task_system.md`, Release Protocol) — the reserved block returns to the destination set, zone progress is never lost.

Removing a floor block never leaves anything floating (`MiningSupportTest`). A floor piece stands on all its footprint's blocks: lose one and it falls, packed, with any goods it holds, as wall pieces fall with their wall. A storage zone's cells are its floor blocks: a lost cell leaves the zone and its goods fall as loose items, and the whole zone goes with its last cell. A floor *plan* stays planned: it rechecks its spot just before the packed item is used, refusing a lost floor, lost head room or a dwarf standing there, and builds once the spot is good again (`FurniturePlanRecheckTest`). A fence post or a gate's end rechecks for a dwarf on its tile too, since one put up there walls the dwarf in; a gate's opening stays walkable (2026-11-09).

Before step 5 listened to occupancy (doc 174), moving a bed away from a wall left
its zone at zero faces: the cached work list only refreshed on terrain changes.
Loading recomputes live work positions, so existing zones recover without
redesignation.

---

## World Design Intent (North Star)

> These are the enduring design rules the generated world must read as; the pipeline below is how they are produced.

Deepdraft borrows **Stonehearth's clarity**, not its systems or assets. The world should read
first as calm flat plates separated by strong blocky cuts, then as detailed wilderness once
edge detail, water, materials, and scatter are layered on top. Deepdraft's hard difference:
terrain is a true voxel simulation — world *data* decides block identity (mineable, pathable,
inspectable), and the renderer may simplify exposed faces but must never paint a heightmap that
disagrees with the generated blocks.

### Terrain rule (highest priority)

The Stonehearth plateau pattern comes before any visual detail:

1. Build a low-resolution macro height map.
2. Expand each macro value into large flat terrain plates.
3. Quantize the expanded heights into readable bands.

Plains vary only 0–2 blocks locally; foothills step in **8-block shelves**;
mountains step in **12-block shelves**. If a later idea fights this rule, this rule wins.

The shelves and their cliffs stay, and **cliff passes** join them (owner, 2026-11-21: keep the
shelves and add passes, not rolling or natural terrain). A dwarf climbs one block and every
cliff is 8 or 12, so a few clefts cut through each cliff are the only natural ground that
leads from one shelf to the next. The rules are in "Cliff passes" below.

Lowland is not allowed to appear as an embedded island inside foothills. Lowland macro cells
must connect to the true lowland basin or a map-edge lowland mass; disconnected lowland cells
are promoted to valley/foothill before heightmap expansion. Settlement location is
chosen by the player; generation does not raise or flatten a dedicated starting area.

### Surface strata rule

Plains use a real earth body under the grass cap, never grass directly on stone:

- 1 block grass cap,
- 4–8 blocks of dirt beneath it,
- stone only below the soil body, or where slope / mountain influence / bank / exposed-rock
  rules override it.

The mountain is rock-heavy; the plains are earth-heavy.

### Grass palette rule

Grass is **one calm seasonal palette, never speckle or edge outlining** (doc 145, approved
by the owner on 2026-10-13). Grass and dirt are one block each, `base:terrain:surface:grass`
and `surface:dirt`, coloured by season from `data/terrain/surface_palettes.json`; the
colour never depends on height, domain or distance to a terrace edge. Local variation and the Hearthblock dressing
come from the terrain appearance profiles
([24](../20_player_interface/24_world_rendering.md), "Base terrain art").

### Core world composition (seeded macro layout)

The approved seeded layout is live as of 2026-10-07. There are no fixed compass
regions or central valley. Ridges, secondary hills, foothills and water positions
vary by seed. The increased lowland share was accepted for future development.

| Region | Guarantee / shape | Elevation |
|---|---|---|
| Mountain region | At least 128 connected dry macro cells containing a summit | Shelf tops Y55/67/79/91/103/115 |
| Summit | At least one intact 32×32 plateau; larger allowed | Y115 |
| Foothills | Shelves around seeded landforms | Tops Y27/35/43 |
| Lowland | At least 205 cells' worth of connected dry columns after detail; no embedded lowland islands | Y19 |
| Lowland lake | One connected 12–32-cell body, inland or at any map edge | Floor Y11, water Y12–18 |
| Mountain tarn | Optional single-cell body, full Y55/Y67 surround | Floor Y47, water Y48–54 |

The player chooses where to place the flag and which trees to clear. Terrain and
flora have no reserved start footprint. The camera uses its configured initial
position, with the existing terrain-clearance behavior.

> **Design reference (Stonehearth).** The original plan reviewed `services/server/world_generation/`
> and `data/biome/*_generation_data.json`. The lessons Deepdraft kept: large readable landforms
> over noisy detail; broad flat terraces for legible settlement choice; elevation changes as
> strong terrace drops (~8 blocks foothill, ~12 mountain) rather than slopes; soil strata
> in 2-block bands; water biased toward flat ground; props placed as scatter entities after
> terrain. The lighter grass edges and alternating soil colours it also took were dropped
> on 2026-10-13 (doc 145).
> Deepdraft uses tuned equivalents of Stonehearth's step sizes but shares no assets or data.

---

## World Generation Pipeline

The world is generated from its seed and the active
`data/world_gen/macro_layout.json` profile. This is the only live geography
path. The developer confirmed there are no existing saves to support, so no
legacy generator or migration layer is retained.

### Stage A — Geography and column maps

1. `WorldGenerator` loads and validates the profile on the main thread, caches
   block IDs (in its `WorldBlockFill` helper, which also owns the per-block strata,
   surface and vein rules), then starts its background worker.
2. `WorldLayout` constructs seeded ridges, surrounding shelves and water
   footprints. Independent `WorldLayoutValidator` checks the
   complete candidate. Eight bounded attempts are followed by one of 32
   exhaustively checked fallback variants.
3. Expand macro heights and each water body's waterline into authoritative
   column arrays. Domains follow final heights: lowland ≤Y19, foothill Y20–43,
   mountain Y44+. These bands, and the shelf heights inside them, come from the
   profile's `shelf_tops` (rank 0 lowland, 1–3 foothill, 4–9 mountain);
   `WorldGenerator` and the validator read them from there, and the validator
   only accepts ten rising tops with even foothill and even mountain steps. `domain_n_map` is a height-derived terrain gradient, not the
   old compass-influenced domain noise. `DOMAIN_VALLEY` remains the API name for
   foothills; it no longer implies a central corridor.
4. Add seeded ledges to every natural cliff and shore, including summit edges,
   foothill rims and transitions into lowlands. Preserve summit interiors.
   Shore detail fills narrow strips with rock, creating
   irregular dry lips and submerged ledges; rebuild water membership/bank masks.
5. Validate **every finished column** before exposing maps. Confirm no erosion,
   no height above Y115, exact protected interiors, all six shelf areas,
   consistent domains/waterlines, and no excessive dry shelf steps (including
   diagonals). Check connected dry lowland area and water containment. Detail
   remains within three-column boundary strips; wide lowland/water cores retain
   the accepted macro connectivity. Macro validation budgets the lost flat area.
6. Carve the river (`RiverLayout`, "Water bodies" below), then cut the cliff passes
   (`PassLayout`, "Cliff passes" below). Both write the height map after validation
   and before the caves, so cave shells, ore cover and every later reader take a
   channel or a cleft as natural ground.
7. Build dry connected caves from `data/world_gen/caves.json`, using the final
   detailed heights and water maps for shell/containment checks. Cache immutable
   air spans and optional soil-floor patches; surface heights and shores are not
   changed. See §Cave discovery.
8. Publish the maps (`is_maps_ready()` and the `maps_ready` signal). Build visible
   tile ranges and generation metrics afterward, then emit `world_complete`. Grass
   and dirt need no separate pass: `WorldBlockFill` places them on demand.

**Planned — open question:** should a later pass add snow caps or cold stone
variants above some height? Weather snow exists (`data/weather/snow.json`);
terrain snow does not, and it would touch the seasonal surface palettes.

### Water bodies

The main lake and optional tarn each store their macro-cell footprint, floor and
waterline. Expansion produces `waterline_map` (`-1` on dry land). Visible surface
queries, overview tile ranges and generated
water blocks all use this map. Existing `lake_columns` and `tarn_columns` sets
remain available to flora, flag placement and other consumers.

Main lake floor Y11 / waterline Y18 and tarn floor Y47 / waterline Y54 remain the
current profile values. Main lakes can be inland or meet any edge; tarns require
a full 3×3 mountain-shelf surround. These maps describe initial water occupancy;
live volumes belong to `WaterManager` ([doc 33](../30_simulation_systems/33_water_simulation.md)).

**River generation — live 2026-10-10 (doc 105):** after macro validation and edge detail,
`RiverLayout` chooses a downhill connection from an upper rock-face spring to the
main lake. It preserves Y115 summit columns, cuts authoritative channels, adds
quiet pools and starts shallow river reaches with a hydraulic gradient. The cliff
passes and then the caves are placed afterwards, respecting the resulting water buffers. The dry stone on
the lakebed drains only excess above its fixed threshold. Stored water is finite;
mining/solid edits can divert it or cause flooding. `waterline_map` is immutable
seed data, not a live water-level query. Terrain meshes draw actual beds;
`WaterRenderer` supplies changing surfaces and cascades.

### Cliff passes

**Live 2026-11-22.** `PassLayout` cuts clefts through the cliffs so the shelves can be walked
between, from `data/world_gen/passes.json`. It runs after the river and before the caves, and
is seeded like the rest (Hard Rule 8). A world has 30 to 62 passes (160 seeds; the owner's
Torvik seed has 51).

**A cleft's shape.**
- **The floor** is three columns wide (`floor_width`) and level across. It starts one block
  above the lower shelf at the cliff's line and rises one block a column into the upper shelf,
  ending one block below it: seven columns long in an 8-block cliff, eleven in a 12-block one.
  A 3-wide door stands in it, with rock or earth on both sides.
- **The walls.** The column on each side of the floor is cut down to four to six blocks above
  the floor beside it (`wall_rise_min`, `wall_rise_spread`), wherever that is lower than the
  shelf, so the walls lean back a step near the mouth. Past that column the shelf is whole.
- **The mouth.** In front of the cleft the lower shelf's ledges are levelled, nine columns
  wide and four deep (`mouth_width`, `mouth_depth`), so the way in is open.
- **The landing.** At the cleft's head, the two rows of the upper shelf it comes out onto
  (`landing_depth`), as wide as the floor and its two walls. The landing is not cut. It is
  kept as part of the pass so that nothing grows across the way out: a wide trunk or a boulder
  there would close a floor three columns wide.
- **Its blocks.** A cleft is only heights in the height map; its blocks are the layers of that
  ground. In earth (the foothill shelves) the treads and the leaning walls' tops are grass:
  `WorldBlockFill` gives pass columns a grass cap of their own, where a ledge is bare earth.
  In rock they are the rock of their height. A wall shows its layers and never a seam, since
  ore and coal keep their burial depth from the cut ground.

**Where one may be.** Each 32-column plate edge where a dry shelf meets the next one up takes
one place at most, tried from the middle of the edge outwards with the mouth kept inside the
edge. A place fits when:
- the cliff is straight for nine columns to each side (`straight_run`): the upper shelf whole
  for the cleft's length and four columns more (`shelf_beyond`), and the lower shelf level for
  five columns past its ledges;
- no water or bank lies within six columns of its ground (`water_distance`; the banks are
  `water_bank_columns`, which hold the river's channel too), and its ground stays clear of the
  spring cave's reach (`SpringCaveLayout.reach`);
- its ground is ten columns or more from the world's edge (`edge_distance`);
- the upper shelf is not the summit, which stays whole and is reached by ladder;
- both its ends stand in a walking area.

**Walking areas.** The dry ground is sorted into walking areas: columns joined by a dwarf's
step, one block up or down between neighbours. An area under 400 columns
(`min_area_columns`) is a ledge patch and does not count.

**How many.** A cliff is every place between the same two walking areas. Its places are put in
the order they follow each other along it (two places are neighbours when their plate edges
share a plate corner; a cliff the river or a lake breaks is walked a stretch at a time), and
one in twelve is cut (`one_in`), evenly spread from a seeded start, rounded up and never fewer
than one.

**What it joins.** The passes join the walking areas into one web, the summit aside. A seed
that cannot do so is kept, not thrown away: in 4 of 160 seeds one pocket of lowland that water
cuts off (404 to 1,094 columns) stays apart. `pass_layout.left` names such areas, and the
generator prints the count when a world is made.

Measured in a new world of the owner's Torvik seed (2750874779): 51 passes (29 in earth, 22 in
rock) from 527 places. From the colony's site a dwarf walks to 97.5% of the dry land, where it
was 8.3%; the rest is the summit and ledges. Eight passes lead up onto the site's shelf and
seven on up from it. On foot it is 418 blocks from the map's edge to the site, about two
minutes at the walk of that day (3.4 blocks a second) and about 76 seconds at the hurry dwarves
have had since 2026-11-24 (5.5), and 179 blocks down to the shelf below.

**Who reads a pass.**
- `WorldGenerator.pass_layout` holds the result: `passes` (each with `base`, `out`, `along`,
  `low`, `up`, and the walk's two ends `foot` and `head`), `columns`, and the counts `places`,
  `areas` and `apart`. `is_pass_column(x, z)` is true for a cleft's floor, its leaning walls,
  its levelled mouth and its landing; `nearest_pass` finds one from a spot. The World build
  window shows the counts.
- **Nothing grows in a pass.** The world brings up no tree (`SurfaceFloraSpawner._footprint_ok`),
  no stone, bush, flower or reed (`SurfaceDetailPlacement.candidate`, which keeps its clear ring
  out too) and no woodland food (`WoodlandCrops.open_ground`) on a pass column. A new kind of
  wild plant must ask `is_pass_column` as these do. Trees do grow beside a pass, and from a low
  camera their crowns can hide one in woodland; the rule is about the way, not the view.
  Keeping trees off the eight columns before a mouth was tried and changed nothing in the
  pictures, since the trunks stand further out than that; a clearing that showed every pass
  would be about twenty blocks across.
- **Walking.** A cleft is ground like any other: routes, work searches and ladders are
  unchanged ([doc 32](../30_simulation_systems/32_navigation_3d.md)). Its treads are one column
  deep, so a rabbit climbs it and a deer or a wolf cannot
  ([doc 45](45_wildlife.md)).
- **Saves.** The passes changed the ground a seed makes, and the caves with it, so the save
  schema went to 3 on the day they came ([doc 12](../10_core_foundation/12_world_grid.md)).
- **DEV.** Development → Locate pass takes the camera to the nearest pass, then the next.
- **Seen in play.** A slice just above a shelf's grass cuts a cleft that climbs from that
  shelf: its first treads show and the rest is cut away with the ground above. From a low
  camera a cleft's walls hide whoever is inside it.

**Its cost.** About 50 ms of the 4.6 s the maps take on the owner's machine: sorting the
ground into walking areas reads every column once, on worker threads, and finding the places
is the rest.

`PassLayoutTest` holds all of this: the same seed cuts the same clefts, each has this shape and
stands clear of water, the edge and the summit, a dwarf's route climbs every one both ways,
nothing grows in one, and it counts the seeds that leave an area apart (it fails above one
seed in ten). `-- --count=160` looks at more seeds than its usual 40.

**Not built, each waiting for its feature:** visitors and invaders that walk in from the map's
edge ([doc 51](../50_world_events/51_visitors.md)), the trade road, wider and deeper treads
for larger walkers, and a pass onto the summit. Only the width is data today (`floor_width`
in `passes.json`); a tread's depth of one column is in `PassLayout`'s code and has no key.

### Seed and noise

`generate(0)` chooses a seed once; a supplied nonzero seed is deterministic.
Geography uses independent seeded RNG streams for landforms and each
water choice. Save/load regenerates the base maps from the stored seed, then
reapplies edits. Five independent `FastNoiseLite` instances provide the existing
resource/surface/ecology fields; old mountain/valley shaping noise and the unused
cave-noise fallback were removed. `CaveLayout` owns separate deterministic RNG
and roughness streams for the new chamber geometry.

| Noise | Seed offset | Frequency | Octaves |
|---|---:|---:|---:|
| Ore | +1 | 0.02 | 2 |
| Soil | +3 | 0.03 | 2 |
| Surface regions (`noise_domain`) | +4 | 0.0015 | 2 |
| Gems | +7 | 0.06 | 3 |
| Moisture | +8 | 0.004 | 2 |

### Stage B — On-demand blocks

The worker thread ends once the maps are ready; no chunk columns are streamed.
`get_generated_block_id()` provides the deterministic terrain without
materializing a chunk. Before mining first writes to an unmaterialized chunk,
the mining controller fills its original blocks from that getter.

Block evaluation keeps the existing bedrock Y0–3, foundation Y4–11, earth and
rock shelf bands, and resource replacement rules. Above the floor, a column's
own waterline decides water versus air. The six mountain shelves expose the
authored `rock06` through `rock01` materials. Cave air is checked before authored
strata in the real block getter. Concealed slice/overview queries omit both cave
air and floor-soil patches and return authored strata. Revealed cave faces use
the actual remaining material, including existing ore/gem veins. Optional cave
soil replaces floor rock only after gem/metal checks, so it does not erase veins.

Surface diagnostics count actual generated blocks. Integration tests check real
blocks, all six mountain materials, cave connectivity and mining discovery.

### Cave discovery

**Generation.** `CaveLayout` builds the generated systems from
`data/world_gen/caves.json`, which holds every count, size, depth and margin. The
layout is seeded from `world_seed`, so it is identical for every load of a seed.

- Systems sit beneath high terrain and have no surface entrances; they are found
  only by mining.
- Each system has one floor level, made of rooms joined by passages, so it works
  with the normal three-block dwarf clearance.
- A rock shell (roof and side thickness) surrounds each cave. A system is
  rejected if water lies within its water margin, if it comes within the spacing
  of another system, or if it leaves the world-edge margin.
- Each footprint is reduced to the connected component of its first room, so
  rough edges never leave isolated pockets.
- Placement stops after the configured attempts; it is never forced to reach the
  target count, so a seed may have fewer systems.
- Some systems get a soil-floor patch. Gem and metal veins take precedence over it
  (`WorldBlockFill`), and no extra ore is painted onto caves: they cross the same
  veins as ordinary tunnelling.
- Generated caves have no vertical shafts, water or creatures.

The river's spring cave is separate: it is built from the water profile, open to
the surface, and added to the same layout so discovery treats it alike (see
[33](../30_simulation_systems/33_water_simulation.md)).

**Discovery.** Mining a block adjacent to generated cave air reveals that whole
connected cave system. `InteriorTracker` publishes its air to rendering and lighting; this
does not write terrain edits for pre-existing air. Discovery is saved apart from terrain
and survives filling a known cave (doc 12, Save File Serialization; doc 212). The normal
mining picker treats hidden cave air as concealed strata, then removes now-empty
designations after discovery. A worker who reaches a still-hidden planned cell works it as that
strata; the commit breaks into the cave and reveals it, and yields no goods. A
planned cell that is already open is skipped for the rest of the lease
(`DwarfWorkExecution._skip_zone_block`), and the skip is not a path failure: the
previous commit revealed it. Without the skip, a worker re-pulled the open cell from
its own stand until the stack overflowed (doc 254; `MiningHiddenAirTest`, gate).
A discovered cave provides walkable space and exposed mining leads;
it remains dark away from real entrances and installed lights. A generated cave
does not yet contain water, crops, creatures or loot. Moving the slice never
discovers a cave, and the DEV Cave explorer preview is never saved as discovery
([24 §Slice concealment rule](../20_player_interface/24_world_rendering.md#slice-concealment-rule-hard--alen-2026-06-04)).

### Resource Distribution (Ore, Gem, Cave Soil)

> The selection code lives in `WorldBlockFill` (doc 258 step 8).

**Source of truth for all bands, thresholds, and channels is
`data/terrain/block_resources.json`** (`depth_bias.min_y` / `max_y`, `noise_threshold`,
`noise_channel`, and ore `noise_field.seed_offset` / `frequency` / `octaves`).
Retuning existing resources requires only data changes; adding a resource also
requires registering its priority key. `WorldBlockFill.cache_block_ids()` copies the
settings on the main thread before `WorldGenerator` builds seeded noise on the generation
thread; the rarest-first evaluation order is fixed in `WorldBlockFill`'s
`METAL_RESOURCE_KEYS` / `GEM_RESOURCE_KEYS` / `SOIL_RESOURCE_KEYS`.

**Design goals (enduring guardrails for tuning):**

- **Depth identity / progression** — digging deeper yields better rewards.
- **Both dig routes pay off** — mining into the mountain face yields common industrial
  metals; tunneling down from valley/lowland floors is the express route to precious metals
  and gems.
- **Deterministic and seed-stable** — noise + position only, never unseeded random calls
  (Hard Rule 8).
- **Cheap** — resources layer onto rock blocks only; noise is sampled lazily.
- **Bedrock is inviolate** — nothing overwrites `Y0–3`.
- **Surface stays intact** — the override never replaces the visible surface skin; the
  replaceable set is `rock01`–`rock11` only, so grass, dirt caps, and soil bands are
  structurally protected.
- **Natural cliff faces stay readable** — resource overlays do not paint untouched exposed
  terrain walls.
- **World-edge perimeter stays concealed** — an 8-column suppression band keeps metals and
  gems off the outside slab.

> **Slice concealment (HARD rule, 2026-06-04):** the slice view never reveals undiscovered
> resources either — cut floors render authored strata only (the renderer uses the strata
> lookup, not the full generated block, for plane-cut tops). Veins, gems, and caves become
> visible exclusively through mining. See `24_world_rendering.md` §Slice concealment rule.

**Selection method** — `WorldBlockFill._apply_resource_veins(x, y, z, surf_y, rock_id)`, for each
sub-surface rock block:

1. Reject bedrock (`y <= 3`) and any block at or above the visible surface (`y >= surf_y`).
2. Reject non-replaceable blocks (only `rock01`–`rock11` are replaceable).
3. Reject world-edge perimeter columns (8-wide band).
4. Reject natural exposed wall blocks (any cardinal neighbour column with a lower surface),
   so untouched cliffs keep their authored strata.
5. Evaluate **gems** first, rarest to most common, on `noise_gem`.
6. Evaluate **metals** next, rarest to most common, each on its own seeded field.
   Skip fields outside their depth window; stop at the first qualifying metal.
7. Evaluate an added cave-floor soil patch, then **cave soil** on `noise_soil`.
8. Otherwise keep the authored rock.

**Independent metals (2026-10-08):** gold, silver, iron, copper and tin now use
separate fields at frequencies 0.075–0.10 (raised in doc 122, so the deeper fields keep
smaller deposits), producing smaller, distinct patches. Coal keeps a broader 0.045
field. Each field uses simplex-smooth noise, two octaves and a distinct fixed offset
added to the world seed. Settings and cutoffs live in
the ore entries in `block_resources.json`; generation never fits them per seed.
First-match priority resolves spatial overlaps. Cutoffs need not descend between
independent fields, so copper no longer takes an entire interval from tin.
Depth windows, gems, priority, terrain and temporary drops remain unchanged.
Connected bodies
can still contain thousands of blocks; there is no hard deposit-size cap.

**Natural cover (doc 122):** each ore and gem also needs `min_burial` blocks of original
rock above and around it (`block_resources.json`), measured against the untouched
exterior in every direction, cliff faces and roofs included
(`WorldBlockFill.has_natural_cover`). The original heightmap decides it, so mining never
changes a block's geology, and cave interiors do not count as exterior. Cover in blocks:
coal and copper 2, tin 10, iron 14, jade and amethyst 20, silver 24, gold 28, ruby and
sapphire 32, emerald and diamond 40; every resource stays above bedrock. `NaturalRockCover`
precomputes a minimum-surface map per radius, published before generation reads it, so
no block scans its neighbourhood. In the outer ten-block shell coal and copper use their
stricter `shallow_noise_threshold`, for sparse entrance seams. The shared gem field runs
at frequency 0.11 (`WorldGenerator`). This is a progression curve, not evenly spaced
deposits: a starter tunnel can still cross a large copper body.

**Shared gem/soil semantics:** each of these categories still uses a shared field
and the first window matching `(y in band, noise > threshold)` wins. Overlapping
entries on the same field therefore need strictly descending cutoffs to avoid
shadowing. Metals no longer share a field, so this does not apply to their cutoffs.

**Gem correction (2026-10-08):** diamond and emerald both used 0.90, so diamond
captured every emerald candidate in their shared Y5–12 range. Diamond now uses
**0.91**, giving emerald `(0.90, 0.91]` there and reserving `>0.91` for diamond.
The gem thresholds now strictly descend: diamond .91, emerald .90, sapphire .89,
ruby .88, amethyst .845, jade .83 (the two common gems raised in doc 122). This
intentionally reduces diamond abundance; emerald's own threshold, all depth bands,
priority order and drop rates are unchanged. At Y4, removed diamond candidates become
ordinary foundation rock.

### Authored Rock Selection

Rock identity is chosen entirely by authored height shelves — there is no stone-type noise. Body rock comes from `WorldBlockFill._altitude_rock_body_id(y)`, mountain shelves from `_mountain_shelf_block_id(y)`, and Y4–11 is the hardcoded `rock11` foundation:

```gdscript
func _altitude_rock_body_id(y: int) -> StringName:
    if y >= 12 and y <= 19:
        return &"base:terrain:rock:rock10"
    if y >= 20 and y <= 27:
        return &"base:terrain:rock:rock09"
    if y >= 28 and y <= 35:
        return &"base:terrain:rock:rock08"
    if y >= 36 and y <= 43:
        return &"base:terrain:rock:rock07"
    return &"base:terrain:rock:rock10"

func _mountain_shelf_block_id(y: int) -> StringName:
    if y >= 44 and y <= 55:
        return &"base:terrain:rock:rock06"
    if y >= 56 and y <= 67:
        return &"base:terrain:rock:rock05"
    if y >= 68 and y <= 79:
        return &"base:terrain:rock:rock04"
    if y >= 80 and y <= 91:
        return &"base:terrain:rock:rock03"
    if y >= 92 and y <= 103:
        return &"base:terrain:rock:rock02"
    return &"base:terrain:rock:rock01"
```

### Phase 5b — Surface Skin

Authored strata decide the actual blocks before the legacy surface fallback.
Lowland and foothill shelf caps use grass; their lower earth bands and irregular
cut ledges expose dirt. Mountain shelves expose their authored rock. Dry banks
follow these same bands; they are not forced to dirt merely by water adjacency.
In wet columns the top visible block is water above the solid bed.

Grass and dirt are one block each (`surface:grass`, `surface:dirt`; see §Grass palette
rule): a shelf is dirt under its grass cap. `_pick_surface_block()` remains a fallback and must not be used
to describe or measure current authored surface coverage.

`WorldGenerationMetrics.compute_surface_metrics()` evaluates `WorldBlockFill.generate_block_id()` at
`max(heightmap, waterline_map)` for every column, then counts material categories
globally and within each domain. The diagnostic is **top surface coverage**:
one visible block per column, including water, not cliff-face area or underground
material volume. It describes the generated world before player edits.

> **Agent note:** Do not use `randi()` or `randf()` for variant selection. Random calls are non-deterministic across chunk reloads and will cause visible seams when a chunk unloads and reloads with different variants. Deterministic hashing / region maps always return the same value for the same column.

---

### Generation Order Summary

Seed/profile → validated macro layout → height/domain/water column maps →
protected edge detail → final column validation → river → cliff passes → dry caves → maps ready →
visible tile ranges → generation metrics; blocks are then read on demand. See Stage A/B above for the
actual ordering; the former noise-shaped compass layout has been removed.

## Collapse Safety Constraints

**Planned, not built.** No code computes a support score, flags a block unstable or drops
one: mining never brings another block down, there is no Rubble item, and no `MINE` task
runs the check below. Only the bedrock protocol is live (`WorldData.set_block` and the mining
work refuse Y 0 to 3). The three subsections are the design, kept for when collapse is built.

### Support Model

Each solid block has a **support score** derived from its load-bearing neighbours. A block becomes at risk of collapse when it is undermined beyond safe limits.

```
support_score = (solid_neighbours_below + solid_neighbours_lateral × 0.5)
collapse_threshold = 1.5
```

If `support_score < collapse_threshold` after a mining action, the block is flagged as **unstable**.

### Collapse Resolution

1. Unstable blocks wait `COLLAPSE_DELAY = 3.0` seconds (simulates crack propagation).
2. If not shored up (future: support pillar mechanic), the block falls:
   - Block is destroyed, dropping a `Rubble` item.
   - Cascade check: all neighbours above the fallen block are re-evaluated.
   - Falling blocks deal damage to any dwarf agent in the target cell.
3. Large cascades (> 20 blocks) emit `WorldData.collapse_event(epicenter: Vector3i, block_count: int)`, triggering a CRITICAL toast.

### Mining Safety Checks

Before issuing any `MINE` task, `TaskManager` must run a pre-flight safety check:

```gdscript
func is_safe_to_mine(pos: Vector3i) -> bool:
    if pos.y <= 3: return false                      # bedrock protocol
    var score := compute_support_score(pos)
    return score >= collapse_threshold               # or warn if borderline
```

If the check returns `false`, the task is not queued and the player receives a WARN toast: *"Mining here risks a collapse."*

---

*Prev: [42_farming_brewing.md](./42_farming_brewing.md) | Next: [51_visitors.md](../50_world_events/51_visitors.md)*
