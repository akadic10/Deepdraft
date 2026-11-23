# 314 — Painted water

**Status (2026-11-20):** step one of two is built, on the owner's pick, and not yet seen in
play. All 246 tests and the lint pass. The rules now live in doc 33 ("Voxel presentation" and the note at its top). This doc
stays until the owner has looked: "accepted" retires it, and "What is left" moves to
`00_todo.md` then. Step two (see-through water) is not built; it waits for the owner's look
at step one.

## What the owner asked

> Can you review the water in our game, I think it could be improved visually to show flow
> of the river, waterfalls and the lakes better. Should we consider making it transparent.
> Review my ask first then suggest some options

Three looks were shown as working prototypes in a copy of the owner's colony, each beside
today's water: A, today's design repaired; B, painted (opaque); C, clear (the same marks on
see-through water). The owner's pick: **"B then C"**. The review page is
`tmp/water_review_20261119/review.html` (scratch, not in git).

## What the review found

- **The water was not the colour its file named.** `#58AFC4` was never converted the way
  terrain colours are. The sunlit river drew `#BEDAE4`, near white, and in shade `#0070B8`.
- **The marks that show flow were pale on pale.** The strongest differed from the water by 8
  steps of 255. Over two seconds none of the colony river's pixels changed visibly.
- **Everything on the water moved ten times a second,** because it ran on the solver's clock,
  which moves a tick at a time.
- **A fall from above the cut was not drawn at all.** Under the owner's cut at 47 the
  twelve-block fall north of the colony showed only its pool.
- **A lake was one flat sheet,** with no shore, no depth and no motion.

## What was built

One opaque look for rivers, lakes, pools and floods, drawn on the models' 1:16 cell grid:

- **Depth.** Four tones, one lighter along every bank, and a second shore band on deep water.
  A film of water over a bank takes some of the ground's colour.
- **Banks.** Foam a cell or three wide along every edge, in dashes. It piles up and slides
  along where a current runs, and comes and goes on quiet water.
- **Current.** Thin runs of cells and small flecks ride the current, faster and denser in
  faster water, white where it quickens toward a lip. Still water has a few twinkles and a
  slow breeze instead.
- **Falls.** A paler sheet with white running down it, a white lip, churn at the foot, rings
  that walk out over the pool and fade, and small white cubes of mist. A fall whose top the
  cut hides is drawn from the cut down.
- **One surface.** A river now slopes from column to column instead of stepping.

Under the look:

- **The colours are the ones the file names.** `rendering.colors` in `water.json` holds seven
  (shallow, mid, deep, abyss, foam, streak, fall), with `tone_depths`, `shore_bands`,
  `streak_density` and `shade_keep` beside them.
- **Water is drawn by a clock that moves every frame** (`WaterManager.smooth_elapsed`).
- **The drawn current is a steady one.** See "The river moves in bursts" below.
- **X-ray's still water** takes its tone from the same colours. It had the same unconverted
  colour.
- **The water shader is its own file** (`water_surface.gdshader`, the shared lighting with
  water's paint added), so no other material carries water code any more.

## The river moves in bursts

Found while building, and not known before: the solver moves a river's water in bursts. In the
owner's colony the reach from the big fall to the crossing records a strong current for
three or four seconds, then none at all until the next, every eleven seconds, all along the
reach at once.
The likely cause is the solver's bounded queue (384 cells a tick), which comes round to a
reach once a cycle; this was not traced further, and the solver was not touched.

The pictures the owner picked from happened to be taken during a burst. Drawn straight from
the measure, the built river ran for a few seconds in eleven and stood still for the rest. So
what is drawn is now the measure averaged over 24 water seconds (`WaterSurfaceMotion.steady`):
in the same reach the drawn current holds between 0.17 and 0.19 where the measure swings
between 0 and 0.7.

Two things follow, and both are open:
- **The river's sound still follows the bursts,** as it did before. Its gain eases over 0.7
  seconds, so the river voice may swell every eleven seconds. Not changed here.
- **A current that stops takes about a minute to stop being drawn** (water that drains away
  stops at once). A burst cycle much longer than eleven seconds would show as the streaks
  slowing and quickening.

## Cost

Measured in a copy of the owner's colony, at their camera, the river running, 15 seconds each
(`tmp/water_painted_20261120/Cost.gd`). Main thread, milliseconds a frame:

| | Before | After |
|---|---|---|
| Water view in all, cut at 47 | 0.32 | 0.34 |
| Water view in all, cut off | 0.38 | 0.46 |
| of which the current | 0.16 to 0.17 | 0.15 to 0.17 |
| of which meshes | 0.11 to 0.13 | 0.13 to 0.21 |
| of which mist (was splashes) | 0.04 to 0.07 | 0.05 to 0.08 |
| The view's share of a solver tick | 0.87 to 0.91 | 0.73 to 0.76 |

- **Vertices** fell from about 150,000 to 62,000 with the cut on (168,000 to 71,000 with it
  off), because nothing is drawn against solid ground any more.
- **A tile's build** on a worker takes up to 22 ms where it took 10.
- **Hidden tiles are no longer captured again and again.** Under a cut, 48 captures in 15
  seconds found nothing changed; now 2.
- **Drawing on the graphics card** was measured for the prototype in the review: about 0.06 ms
  more than the old water for the colony view at 3840×2160. The built shader does the same
  work; it was not measured against the old water again, which no longer exists to draw.

## Decisions of mine

The owner picked the look from pictures; these are mine and wait for a look in play.

1. **The first tuning** (the seven colours, how many streaks, how white the falls) is the
   prototype's. The streaks' thresholds were set again for the steady current, so a slow pool
   shows a few runs as it did in the picked pictures.
2. **The drawn current is a 24-second average,** with the two consequences above.
3. **Mist replaces the three small splash cubes** at a fall's foot, and follows the drawn
   current, so it does not come and go with the bursts.
4. **A fall under a cut sounds,** while more than a block of its sheet shows. A fall the cut
   hid was silent before, because it was not drawn.
5. **Water keeps 45% of its sunlight in a cast shadow** (`shade_keep`), so a river in a gorge
   still shows its foam. Nothing else in the world does this.
6. **Water has no gloss.** Measured in the review: the old gloss changed nothing by day and
   little at night.
7. **Columns within 0.6 block of each other are one sloping surface.** A river over a stepped
   bed reads as a slope with white water only at real steps.
8. **A step of an eighth of a block or more is drawn as white water;** a smaller one as surface.
9. **A film under 0.35 block shows the ground through it.**
10. **The rings at a fall's foot wander a little.** They were ruled lines across a wide fall.
11. **The shader's clock wraps every hour of running water:** for one frame the marks jump.
    This keeps the arithmetic exact however long a colony runs.
12. **The old `surface_color`, `depth_shading` and `foam_color` are gone** from `water.json`.

## Checks

- `WaterSurfaceMeshTest` (rewritten): the shared edge of two tiles, the skirt under it, nothing
  against solid ground, a fall's lip, foot and height, the foot and lip the pool and the water
  above know about, and a fall drawn from a cut down with its listing.
- `WaterSurfaceMotionTest`: a river that bursts every ten seconds is drawn steadily, stands
  still when time does, and stops when it drains.
- `WaterLookTest` (new): the water shader parses with the shared lighting, takes every value
  it is handed, other materials carry none of it, and still water's colour is converted.
- `WaterTickSpreadTest`: the drawn clock moves evenly through every tick.
- `WaterMeshSchedulingTest`, `WaterMotionSchedulingTest`, `WaterAudioTest`: brought in line.
- Pictures of the built water beside the picked prototype, at the review's cameras, are in
  `tmp/water_painted_20261120/compare/` (scratch): `colony_own.png`, `falls_south_own.png`,
  `reach_own.png`, `big_fall_low.png`, `lake_shore_low.png`, `contact.png` (twelve more
  views) and `extra.png` (rain on the water, winter, the pool in the spring's cave, none of
  which the review covered).

## What is left

- **Step two: see-through water** (the owner's "then C"). From the review:
  - it gives real depth, which suits channels and dams, and it does not by itself show flow,
    falls or a living lake, which is why painted came first;
  - a lake filling the owner's whole screen cost about 4.5 ms more than the old water to draw
    in the prototype, against about 1 ms for painted;
  - fourteen other see-through effects (rain, plans, zones, X-ray, the views) need checking
    for which draws over which;
  - the lake's dry stone is hidden today by a rule, not by the water: whether it shows under
    clear water is the owner's call.
- **The look's tuning with the owner:** how busy the river is, how white the falls, the colours.
- **The river's sound and the bursts** (above).
- **Not looked at:** ducks on the new water, and the water at the widest zoom.

## From the owner's first look (2026-11-22)

The owner played a new game (seed 2637052590) and reported, with two screenshots and one more fault
described in words: "the lake edge which looks weird", "water from the lake is flowing upstream" and
"when the water is changing direction at 90 degrees that transition from flowing let's say south to
east looks bad". All three were reproduced in a new world of that seed (`tmp/water_flow_20261122/`,
`Shots.gd` photographs the owner's places at their screen size, `Probe.gd`, `Field.gd` and `Long.gd`
measure the current). Fixed the same day; the rules are in doc 33.

- **Upstream.** The sign of the measured current along the river's last 150 columns was negative from
  the lake's mouth up to column 1,210 at 91 s of water time and the front kept climbing: the lake
  (level 18.95) was flooding a reach whose bed is at 18.0, seeded 0.35 to 0.45 deep. The reach is one
  885-column run across the lowland shelf, cut two blocks deep into a shelf that is one block over the
  lake, so every seed's lowland river is below the lake. Fix: `RiverLayout` seeds any channel column
  whose water bottom is under `LAKE_LEVEL` (19.0) at that level; `RiverLayout.VERSION` is 6, so saves
  from before do not load. Measured after: levels fall from 19.05 upstream to 19.00 at the mouth and
  every sampled current reads downstream or still. A 0.3-block slope seeded along the reach to give it
  a current was tried and dropped: the solver left it where it was for twenty minutes (doc 33, "A long
  flat reach carries almost no current"), and it cost 0.3 block of headroom at the reach's head.
  `WaterRiverSeedTest` checks the seeding on three seeds and simulates 30 seconds on the owner's.
- **The lake edge.** At the world's edge the water had no side face, so the sheet ended over the ground's
  grey wall (drawn from the waterline down), with a shore band and foam as if it were a beach. Now
  `WaterMeshBuilder` counts beyond the edge as more water and draws a `CUT` wall from the surface to the
  floor, in the depth tones. `WaterEdgeCutTest`.
- **The bend.** The streaks' axis was chosen per pixel from the interpolated current: at a corner that
  cut cells into slivers and flickered. It is now chosen from the current at the middle of each 1/16 cell
  (`water_current_at_cell`), so the seam is a staircase of whole cells. Two designs were tried and
  dropped: eight ways with diagonal runs (the diagonal stipple reads as another texture) and one way
  per column (the corner squares off).
- **Not done, and the owner should know.** The lowland river is now still water near its lake, because
  the solver does not conduct along a long flat channel (above); before, it showed streaks only because
  the lake was climbing it. To-do: "The lowland river stands still".
- Pictures: `tmp/water_flow_20261122/before_after.png`.

## Files

- New: `scripts/shaders/water_surface.gdshader`, `scripts/shaders/water_surface.gdshaderinc`,
  `scripts/components/WaterPalette.gd`, `scripts/tests/WaterLookTest.gd`.
- Added 2026-11-22: `scripts/tests/WaterEdgeCutTest.gd`, `WaterRiverSeedTest.gd`; changed
  `scripts/components/RiverLayout.gd` (`LAKE_LEVEL`, version 6), `WaterMeshBuilder.gd` (`CUT`),
  `scripts/shaders/water_surface.gdshaderinc`.
- Changed: `scripts/components/WaterMeshBuilder.gd`, `WaterRenderer.gd`,
  `WaterSurfaceMotion.gd`, `WaterSound.gd`, `XrayGeometry.gd`, `UndergroundLighting.gd`;
  `scripts/systems/WaterManager.gd`, `WorldRenderer.gd`;
  `scripts/shaders/underground_lighting_common.gdshaderinc`; `data/world_gen/water.json`;
  six water tests; `tools/lint_baseline.json` (one known violation fixed); docs 13, 24, 33.
