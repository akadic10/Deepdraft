# 327 — See-through water

**Status (2026-11-26): a plan, not built.** From the owner, on the decisions page: "R4 A and let's
plan to build the see through water". It is the second half of their pick of 2026-11-20, "B then
C": first painted water (built, doc 33, "Voxel presentation"), then the painted marks on clear
water. The facts this plan stands on, with file names and line numbers, are in
`tmp/play_hour_20261126/see_through_water_facts.md`.

## What it is

Water you can see into. A river shows its bed, a shore shows its shelves going down, a channel or
a flooded pit shows how deep it is. Everything that makes the water read today stays painted on
top: foam along the banks, streaks that ride the current, white falls, churn and mist.

## What it stands on

- **Only the water's material changes.** The ground under water is already drawn: the bed and the
  banks' walls are in the terrain's mesh, hidden by the opaque water over them. No terrain, no
  water volume and no save changes, and the starter settlement needs no rebuild.
- **It cannot show hidden ore or a hidden cave** (Hard Rule 11). The generator puts no ore or gem
  in a surface block or a natural wall, and water in a cave not yet found is not drawn at all.
  What becomes visible and is allowed: the bed of a pool the colony has found, and of a channel
  it dug and flooded.
- **The prototype you picked from was a few lines of shader:** it reads how much water the eye
  looks through and makes the water more solid the more there is, from 42% for a film to 95% for
  the deepest. It was never fitted to today's water or tried beside the other see-through things.
- **The order of drawing is the real work.** Rain, zones, build plans, ghosts, room outlines and
  the Appeal and Temperature views are see-through too. Clear water must be drawn first among
  them and must hide what is behind it. The two dimming views cannot dim clear water, so the
  water is drawn painted while one of them is on.
- **The cost is drawing every water pixel twice,** once for the bed and once for the water. In the
  prototype the colony's view cost about a tenth more. A lake filling the screen cost 0.76 ms
  more than painted at 2560 × 1440, which is about 3.4 ms at your 7680 × 2160 by pixel count: an
  estimate, never measured at that size.

## Three calls that are yours

Each needs a picture, so step 1 is a sheet. My lean is given with each.

1. **How clear, and what a deep lake is.**
   - a. Clear all the way down, as the prototype: the bed faint under seven blocks, a smooth blue
     by depth, no shore bands. The dearest to draw.
   - b. Clear to about four blocks, painted below (my lean). Rivers, shores, channels and floods
     are clear; a deep lake keeps the bands and the rounded shores of 2026-11-23. The water turns
     solid by degrees, so there is no line where clear ends. Deep water can then be drawn as it
     is today, which keeps a lake filling the screen near painted's cost.
   - c. Either, with the four tones kept as steps in place of a smooth blue.
2. **A stone under water.** Today a stone under a full block of water is hidden, because opaque
   water covered it.
   - a. Show it (my lean): with the bed in view, a stone that is there and unseen would be odd.
     The lake's dry stone is then faintly there at seven blocks, and plain in shallow water.
   - b. Keep it hidden.
3. **Falls.**
   - a. Solid white, as now (my lean). From your steep camera a fall is a narrow band, and white
     is what makes it a fall.
   - b. The cliff seen through the sheet, as the prototype.

## What I settle

- **No bending of what is seen through the water.** It needs a copy of the screen, misdraws things
  standing in front of the water, and is not the voxel look.
- **The world's edge stays painted and solid:** its section shows the depth in tones.
- **X-ray's pools stay as they are:** another view with its own drawing.
- **The numbers** (how solid a film is, how fast it deepens) start from the prototype's and go
  into `data/world_gen/water.json`, to tune with you after a look.
- **Painted water as a Video setting** only if the measure in step 4 asks for it.

## The steps

Each can be handed over by itself.

1. **A sheet for the three calls** (small; nothing in the game changes). The options side by side
   at your camera and cut: the starter settlement's river and crossing, a lake shore, a river's
   mouth, a fall, and a stone in shallow water.
2. **Clear water, drawn in the right order** (medium). The clear look on today's water, its numbers
   in data, its place among the see-through things, and painted water while a dimming view is on.
   Checked by the water tests and by pictures: the cut at 47 and off, noon and night, and one
   each with rain, a zone, a build plan over the river, a furniture ghost, each dimming view and
   X-ray. The order cannot be tested without drawing, so pictures are the check.
3. **What lies in the water** (small). Your call on the stone, and a look at the fishing float on a
   bite, a duck, a flooded plant, a good on the bed and a dam's wet face.
4. **Measure, and cut cost only if it shows** (small, or medium if it does). GPU time of painted
   and of clear water at your views and at a lake filling your screen. Proactive performance work
   is paused, so deep water drawn solid, or a Video setting, is built only on a clear regression.
5. **Tidy and record** (small): the docs' and the comments' "opaque" wording, the to-do entry, the
   changelog.

## What it does not do

- **The lowland river still stands still** near its lake (`00_todo.md`, "The lowland river stands
  still"). Clear water shows its bed; it does not make it run. Your R4 a left that until this is
  built, so it is the next question after it.
- **The river still runs in bursts** under the 24-second average (`00_todo.md`, "The river runs in
  bursts"); your R17 a keeps the average.
- **Nothing lives in the water yet.** Fish are a number, not models.

## Risks

- **Edges.** Your two looks at painted water were both about edges that did not belong. Clear
  water shows the bed's real steps as blocks. Whether they read as ground or as sharp edges again
  is the look's main risk, and the sheet is there to show it before anything is built.
- **Shadows fall twice,** on the surface and on the bed. One hour of the day hides it; the sheet
  is drawn at two.
- **Water behind water.** The hidden skirt under a tile's border and a fall's foot under its pool
  could show as a faint line. Found by pictures in step 2.

## To start

Say "go" for step 1 and I draw the sheet. It costs nothing in the game, and the three calls are
made from it.
