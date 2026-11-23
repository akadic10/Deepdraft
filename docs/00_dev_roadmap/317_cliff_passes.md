# 317 — Cliff passes

**Status (2026-11-22):** built, unplayed. The rules now live in
[43, "Cliff passes"](../40_economy_colony/43_mining_materials.md#cliff-passes); this doc keeps
how it came about, what was measured and the decisions that are mine. **Saves from before no
longer load.**

## How it came about

From the owner (2026-11-21): "Currently the game world generates as 32x32 blocks at varying
heights such as 8 high for the lower areas and 12 high for the mountains. I was wondering if I
should consider a more natural approach. With the current approach I think visitors and even
invaders can't actually come to the dwarves without complicated ladders."

The owner's picks, the same day:
- On four ways to answer it: "A", which keeps the shelves and gives the cliffs walkable passes.
- On the sheets of looks and amounts: "Cleft and Sparse make sense". I read "Cleft" as the
  kind for both earth and rock cliffs.

The plan was written that day and waited for a go-ahead, since building it ends the colonies
made before it. On 2026-11-22 the owner, pointing at the rock sheet: "I do not see that we
implemented this option 2 - Cleft with a fresh game". It had not been built. I took that as the
go-ahead and built it the same day.

## What the player gets

| What | What the player gets |
|---|---|
| Clefts | A cut through a cliff, three blocks wide, its floor one block up a column and its walls leaning back a step. Seven columns long in an 8-block cliff, eleven in a 12-block one |
| On foot | Every shelf but the summit can be walked to from the edge of the map |
| How many | At least one on every cliff between two walking areas, and one in twelve of the places a cleft fits along it, evenly spread. A world has 30 to 62 |
| Gates | A cleft's floor is level across and three wide, so a 3-wide door stands in it, with rock or earth on both sides |
| Reach | Jobs, goods and plants on other shelves come into a dwarf's reach without a ladder |
| DEV | Development → Locate pass takes the camera to the nearest pass, then the next |

## What was measured

In a new world of Torvik's seed (2750874779), on the cut ground itself:

| | Before | Built |
|---|---|---|
| Passes | none | 51 (29 in earth, 22 in rock), from 527 places |
| Dry land a dwarf walks to from Torvik's site | 8.3% | 97.5% (the rest is the summit and ledges) |
| Ways up onto the site's shelf from the one below | none | 8 |
| Ways on up from the site's shelf | none | 7 |
| From the map's edge to the site, on foot | no way | 418 blocks, about two minutes |
| From the site down to the shelf below | no way | 179 blocks |

Across seeds (`PassLayoutTest`, 160 seeds):
- 30 to 62 passes a world.
- In 4 of the 160, one pocket of lowland stays apart: 404, 476, 513 and 1,094 columns, each cut
  off by the lake or the river. A cleft cannot reach ground that water surrounds.
- The cut takes about 50 ms of the 4.6 s the maps take on the owner's machine (the caves take
  3.1 s of that).

## What was built

- `data/world_gen/passes.json`: every size, distance and count.
- `scripts/components/PassLayout.gd`: sorts the dry ground into walking areas, finds the places,
  picks one in twelve along each cliff and cuts them. `WorldGenerator` runs it between the river
  and the caves and keeps `pass_layout` and `pass_columns`.
- `SpringCaveLayout.reach`: the ground a spring cave may take, which passes keep clear of.
- `WorldBlockFill`: the grass cap on a pass column in earth.
- `SurfaceFloraSpawner`, `SurfaceDetailPlacement`, `WoodlandCrops`: nothing grows on a pass
  column.
- `SaveManager`: schema 3.
- Development → Locate pass (`DockUI`, `Camera.focus_from`, `WorldGenerator.nearest_pass`), with
  its picture; the World build window shows the counts.
- `PassLayoutTest`, in the `world` area.
- Docs: 43 (the rules), 12 and 13 (the schema), 23 (the menu), 32, 45, 51, and the to-do list
  ("Cliff passes left for later").

## Decisions of mine

They hold unless the owner says otherwise. The first ten were in the plan.

1. **Evenly spread, not rolled.** The sheet placed passes by a separate roll for each plate of
   cliff. The build takes every twelfth place along each cliff from a seeded start.
2. **No pass onto the summit.** It stays whole, as the river leaves it, and is reached by ladder.
3. **Grass treads in earth,** as on the sheet, by a cap of their own.
4. **Three wide, treads one deep.** So dwarves and rabbits climb them, and deer and wolves do
   not. Wider and deeper treads are a later dial, with the invaders' size.
5. **Saves from before end,** by the standing rule, with no way to keep an old world without
   passes.
6. **Nothing grows in a cleft,** wild plants included.
7. **Areas under 400 columns are ledges.** The passes do not answer for them.
8. **A seed that leaves an area apart is kept.** The plan left the answer to the count. It is 4
   seeds in 160, each a small pocket behind water, so nothing is thrown away and nothing more
   is cut for them. `PassLayoutTest` fails if it ever passes one seed in ten.
9. **A DEV Locate pass,** for the owner's look and for pictures. Players get no new control.
10. **No change to animals, to how dwarves search for work, or to ladders.**

Made while building:

11. **One place on a plate edge, slid from its middle.** Where the middle does not fit (the
    river crosses there, say), the place moves along the edge until it does, with its mouth
    kept inside the edge.
12. **"Along the cliff" follows the plates.** Places whose plate edges share a corner follow
    each other. The planning map ordered them by angle round the cliff's middle, which mixes up
    the two arms of a bent cliff.
13. **A landing at the head, kept clear.** Two rows of the upper shelf, as wide as the floor
    and its walls, count as part of the pass, so no trunk or boulder of the world's own can
    stand across a three-wide way out. It is not cut.
14. **Stones and bushes keep their clear ring out of a pass too,** so nothing stands against
    the mouth.
15. **The spring cave's whole possible reach is kept clear,** not the cave as built: the cave
    is made after the passes and reads the ground they leave.
16. **Trees still grow beside a pass.** From a low camera their crowns can hide one in woodland
    (the sheet's earth cleft from the side). I tried keeping trees off the eight columns before
    a mouth; it changed nothing in the pictures, because the trunks stand further out than
    that. A clearing that showed every pass would be about twenty blocks across. Left as it is.
17. **Locate pass turns the camera to face the mouth and switches the slice off,** and goes
    nearest first, each pass once, then again from the start.
18. **Locate pass is a tenth Development entry with a picture of its own,** which makes the
    menu four rows. Doc 23 records that the old cycling locators were removed; this is one
    again, for a thing too small to find by eye.
19. **The World build window gains one line** with the counts.

## What to watch in play

- **Far work.** With the shelves joined, a dwarf can take a job a long walk away. The search
  limits are unchanged; the weekly colony check is where it would show.
- **A low camera.** A cleft's walls hide whoever is inside it from the side, and trees can hide
  the cleft (decision 16).
- **Under the slice.** A slice just above the grass cuts a cleft that climbs from that shelf:
  its first treads show and the rest is under the cut.
- **Tests on fixed ground.** None moved: the whole suite passed without a fixture changed.

## Not built

Each waits for its own feature, and is in the to-do list:
- Visitors and invaders that walk in from the map's edge, and the trade road.
- Wider and deeper treads, and a pass onto the summit.
- A mark for passes on a map.

Not chosen by the owner, and not built: ledge stairs and fallen slopes, and natural terrain in
the low country or everywhere (options B and C).

## The sheets

Scratch, in `tmp/proposals_20261111/`:
- `passes_built/cliff_passes_built.png`: the built clefts in a new world of Torvik's seed, the
  Locate pass screen, the Development menu and the map of all 51. `World.gd`, `map.py` and
  `sheet.py` there made it.
- `passes/`: the planning sheets of 2026-11-21 that the picks were made from.
