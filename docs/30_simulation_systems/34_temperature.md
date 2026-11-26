# 34 — Temperature and room comfort

**Room types (owner, 2026-11-12):** a sealed room is now also a dining room (a dining table, a
seat, a fire and a light), a pantry (a food shelf, above 0°C and below 16°C) or a freezer (a
food shelf, at 0°C or below), beside the bedrooms and barracks. A type can need a temperature,
so rooms are typed again whenever temperatures are worked out. See "Room types".

**The hearth and the fire stone (owner, 2026-11-24):** the piece that was the hearth is now the
**fire stone**, the small room's fire, lit at dusk as before. The **hearth** is a new piece for
halls: 4 wide and 3 tall, set against a wall or into a recess dug for it, keeping four pieces of
fuel that workers bring and burning by day too, a log half a day and a coal a whole one. See
"The hearth". Below, "fire stone" names the room heater that older notes call the hearth.

**Stronger, tended fires (owner, 2026-10-30):** a lit fire stone left Furin's 605-cell bedroom
Chilly (10.8°C to 13.4°C), and the owner chose stronger ones. A fire stone now has 9600 heat
units (was 1600), enough for a bedroom of about 600 cells through the winter, and a sealed
room's fires are tended: together they warm it to 18°C (`tended_fire_c`) before its doors
leak, and no further, so a small room is never overheated. Doors still leak as before, so an
entry room still matters. In the open air a fire adds at most 11°C. See "Heat and cold
spreading", from "Tended fires".

**The climate (2026-10-29, doc 282 phase 1):** every spot has a temperature now, not only
sealed rooms. Higher is colder (1°C per 12 blocks, for air and rock), the year runs from
about −8 to 26°C in the valley, rock damps the seasons, and outside air reaches about 12
blocks into open tunnels until a door stops it. See "The climate".

**The Temperature view (2026-10-29, doc 282):** T colours every floor in view by its
temperature word over the dimmed world, and its hover card tells what sets a spot's
temperature. See doc 23 "The Temperature view".

**Food spoilage (2026-10-29, doc 282 phase 2):** stored, loose and carried food spoils by
the temperature where it is and the open sky over it (doc 42 "Spoilage").

**Heat and cold spreading (2026-10-29, doc 282 phase 3):** a burning fire outside a sealed
room warms the open air within a few walking steps, and each door pulls its sealed room a
tenth of the way toward the other side, so a hearth room warms the room next door and a
door to the open air lets a little of the day and weather in. See "Heat and cold
spreading".

**Room scheduling (2026-10-14, doc 185):** RoomManager keeps the 0.5-second coalescing
delay, then advances `RoomRebuild` across frames under a soft 1.5 ms budget, checked
every 16 operations (`data/rooms/detection.json`). Every stage resumes on the main
thread; no worker thread reads world data. RoomManager installs the complete room and
cell maps together, with temperatures from the clock at that moment, before any
`room_updated`/`room_removed` signal; readers keep the previous complete result while
work is pending. A rebuild keeps each room's id (2026-11-09): a room takes the id its first
cell had (`RoomRebuild._begin_room`). Of a room split in two, the part found first keeps
the id, and a new room or the other part takes the next free one. Ids are not saved, so a
load numbers rooms from 1. Before this, every rebuild gave fresh ids, so a room's title
counted up while dwarves mined and the room window lost its room. A change to a chunk the scan has already read, or a door, light, heat,
bed or bed-owner change, cancels the scan, which restarts on the next frame without
another coalescing delay; chunks not read yet are sampled live, so distant streaming
cannot keep restarting it. World reload discards pending results. Door lighting
boundaries still update immediately. Formulas, sealing and saved data are unchanged.
The synchronous drain (`_rebuild_all_rooms`) is for fixtures and development tools
only. The budget is soft: one operation, the final publication and signal callbacks
cannot be split, and continuous edits in examined chunks postpone publication. The
trade is shorter stalls for more total CPU and a short delay before room data updates.

Updated 2026-10-11 (doc 122): sheltered rock temperature replaced the original
absolute-Y cold gradient, with an early room heater to craft and actual sleep discomfort. The
climate replaced the sheltered rock on 2026-10-29 (doc 282).

## Ownership and room detection

RoomManager is the authoritative autoload for sealed rooms, temperature, beds,
owner and installed light/heat counts. Rooms are derived state, rebuilt from
terrain and furniture on load. No separate room records are saved.

**Room appeal data:** RoomManager also owns `data/rooms/appeal.json` (doc 23 "Room
appeal"); the appeal's word reaches happiness through the room thoughts (doc 41). A room's
walking tiles (solid blocks under its air, even below furniture; door seal columns
excluded) set the share a large room counts. The +5 finished-floor bonus left with the
permanent floors on 2026-10-26.

Each door footprint seals four air cells above its floor, independently of its
hinge animation. Flood fills begin on both sides of each door. A finite air
volume bounded by terrain and doors is sealed; a fill beyond 4096 cells is
treated as open. Furniture does not seal air: only door pieces seal, never log gates
or fences (doc 198). Edits, doors, beds and lights dirty the room cache, with rebuilds
throttled to 0.5 seconds. Hour and weather changes recalculate temperatures without flooding
again. Heat registers once per source; floor furniture samples the air above its floor
anchor. Wall lights sample their
actual mounted air cell, so changing placement height or excavating below does
not associate them with another level's room (doc 129).

### Room types

Room types are data: RoomManager owns `data/rooms/room_kinds.json`, and its `RoomKinds`
component (`scripts/components/RoomKinds.gd`) works a room's type out. A sealed room takes
the first type whose needs it meets, in the file's order; with none it is a plain room.

| Type | Needs | Since |
|---|---|---|
| Personal bedroom | one whole bed with an owner, a light and a door | |
| Bedroom | the same with no owner | |
| Barracks | two or more beds, a light and a door | |
| Dining room | a dining table, a seat, a fire, a light and a door | 2026-11-12 |
| Pantry | a food shelf and a door, above 0°C and below 16°C | 2026-11-12 |
| Freezer | a food shelf and a door, at 0°C or below | 2026-11-12 |

- **The owner's rules (2026-11-12).** The owner reported a cool room holding two food shelves
  that the room window measured against a bedroom, and asked for a dining room (a heat source,
  lighting, tables and chairs), a pantry (food storage, by its temperature) and a freezer (food
  storage only, freezing or below).
- **What counts.** Beds, lights and doors as before. `RoomKinds.piece_things` reads the rest
  off each piece's definition, so a new piece counts without being listed anywhere:
  - a dining table has a `dining_surface_height` (the plank dining table; not the board-game
    table);
  - a seat has `seating_chair` (the log stool, the stone stool, the plank bench);
  - a fire is a fed fire (`FedFire.applies`: the campfire, the fire stone and the hearth), lit
    or cold, as a cold fire is still its room's light. A torch is a light only, and the smelter
    is no fire;
  - a food store is storage furniture whose `storage.accepts` takes `stockpile_food` (the food
    shelf).
  RoomManager keeps each at its floor anchor, as it keeps lights, and a scan counts those whose
  air is in the room (`room.things`). Placing or removing one starts a scan, as a light does.
- **Ground storage is no food store.** A storage zone takes every good until the player
  narrows it, so it says nothing of what its room is for, and room appeal already prefers
  goods on furniture. A zone set to food only could count later (`00_todo.md`, "Room types
  left for later").
- **Order.** The bed types come first, then the dining room, the pantry and the freezer. A
  bedroom holding a food shelf stays a bedroom, and a dining room holding one a dining room.
  Nothing else keeps a pantry "food only": a cool room with a food shelf that fits no earlier
  type is a pantry whatever else stands in it.
- **Temperature needs.** A need named `temperature` is a range: `above`, `below`, `at_most` or
  `at_least`, each a number or the name of a value in `temperature.json`. The pantry is above
  `frozen_at_c` and below `comfortable_min_c`, so Cold or Chilly; the freezer is at most
  `frozen_at_c`, so Frozen. Types are worked out again whenever temperatures are
  (`_recompute_temps`: each game hour, on a change of weather, when a fire is lit or goes out,
  and after a scan), and `room_updated` tells listeners when an hour changes a type. So a
  pantry in a hut is a plain room while summer holds it at 16°C or more, and a cellar just
  under the summit is a freezer for the two weeks it freezes. A scan no longer types rooms
  itself; RoomManager does when it publishes the scan, once the temperatures are known.
- **No new effects.** The three new types name what the game already does: food spoils by the
  temperature where it is (doc 42 "Spoilage"), and a meal at a table and seat in a sealed room
  leaves the room's appeal as a thought (doc 41). The bedroom types keep their effects
  (privacy and the owner's bonus, doc 41).
- **A plain room** is on its way to a type whose `key` piece it holds (a bed, a dining table,
  a food store): the one it is fewest needs away from, the first such in the file's order
  (`nearest_kind`). One holding no type's key is on its way to none (`{}`), and the room window
  shows what it could be. Until 2026-11-12 every plain room was measured against the type it
  was fewest needs away from, which was the bedroom whatever the room held.
- **Words.** `RoomKinds` says needs in the data's words (`things` in `room_kinds.json`):
  `goal_words` ("Needs 1", "0 to 16 °C"), `steps_words` ("add a bed and a light", "get it
  below 16 °C") and `needs_sentence` ("One bed, a light and a door."). Each type's `gives`
  says what it is for, `climate` how the window reads its warmth (comfort or keeping), and
  `variant_of` lists the personal bedroom under the bedroom. Each type also has a `noun` ("a
  bedroom", "barracks") for the room window's sentences ("One step from a bedroom: add a
  light."), so the window never cuts the word out of `shows`.

Bed ownership and bedroom privacy are in doc 41. An owner change types rooms again at once,
without a flood fill (`on_bed_assignment_changed`), and restarts a scan in progress. Losing a
required component revokes the type. Light count is not inferred from heat. Only installed
pieces count: a bed only when its whole footprint lies inside the room, and a light or a
counted piece by the same anchor cell as heat, so one outside never counts (doc 120).
`missing_needs()` and `nearest_kind()` give the room window what a room lacks, and
`room_furniture(room)` lists its furniture by the same anchors as lights and heat; a door
belongs to each room it seals. The room window is described in `23_user_interface.md` (The
Rooms Tool). `RoomTypesTest` covers the types, the clock and the window.

## The climate

RoomManager alone reads `data/world_gen/temperature.json`. Its `Climate` component
(`scripts/components/Climate.gd`) holds the rule, and a sealed room adds its heat:

```
T       = mean + season × season_share + (day + weather) × air_share + heat
mean    = 9°C − (height − 19) / 12        a degree colder for every 12 blocks up, warmer below
season  = 12°C × WorldClock.solstice_cosine(day_of_year)     warmest on summer's first day
day     = 5°C × sin((hour − 8) / 24 × TAU) × the weather's daily_swing_scale
weather = the weather's offset_c
rock    = exp(−cover / 8)                 cover: the solid blocks over the spot in its column
heat    = burning sources' heat units / max(volume, 128)     sealed rooms only, tended:
          the room's fires take it to tended_fire_c (18°C) at most before its doors leak
```

| Spot | air_share | season_share | Height |
|---|---|---|---|
| Open sky: nothing solid above, built roofs included | 1 | 1 | its own |
| Under a roof, not sealed | a | max(a, rock) | its own |
| Sealed room, on its own | 0 | mean of rock over its columns, cover over each column's lowest air | its mean floor (lowest air) |
| Solid rock: what a sealed room dug there would feel | 0 | rock | its own |

A sealed room's doors then pull it toward their other sides, and a fire outside a sealed
room adds its warmth to the air round it (see "Heat and cold spreading").

- **a**, the outside air: 1 under open sky, falling evenly to 0 at `outside_air_reach_blocks`
  (12) walking steps through air from the nearest open sky. A door's sealing cells stop it,
  and a search past 4,096 cells gives up (a = 0). Day and night travel only this way; rock
  passes only the season.
- **Cover** counts every solid block over the spot in its column as it is now: rock, built
  blocks, and caves the colony has not found, so temperature never gives a hidden cave away
  (Hard Rule 11). Mining above a room, or stacking stone on a hut, changes it. Until
  2026-10-29 cover came from the natural heightmap.
- **Weather:** each `data/weather/*.json` has a `temperature` block. Clear keeps the whole
  day's swing; overcast keeps half and foggy 0.4; rain (−1°C), storm and snow (−2°C) keep 0.4.
  `wet` marks rain, storm and snow for spoilage (doc 42). Weather reaches a sealed room only
  through a door to the open air.
- **The season** reads the calendar's day of year and solstice (`data/calendar/calendar.json`),
  so it turns smoothly across season boundaries. Until 2026-10-29 (doc 281) it hard-coded a
  28-day season and a 112-day year.
- **Cost:** temperatures are worked out when asked and never saved. Rooms recompute on each
  game hour, on a change of weather and when rebuilt. The component caches each column's solid blocks and each
  spot's reach to open sky; a block change clears its column and the reach within 12 blocks,
  and door changes and cave discoveries clear what they touch. Nothing runs per frame.
  A column is read a chunk at a time (the generator's surface and cave span where no chunk
  is loaded), about 0.012 ms a column in the owner's colony; the cache starts again past
  65,536 columns (about 13 MB), as the Temperature view reads some 20,000.
- **Highest solid:** `highest_solid(x, z, top)` finds a column's highest solid block at or
  under a height from its cached profile; the Temperature view finds each column's floor
  under the slice with it.

What it gives, each checked at the year's extremes by `ClimateTest` to 1°C:

| Place | Over a year |
|---|---|
| Valley, open sky | −8 to 26°C |
| Summit (Y115), open sky | −16 to 18°C |
| Tunnel into a Y35 shelf, 6 blocks from open air | 0 to 17°C |
| The same tunnel 12 or more blocks in | 7 to 11°C |
| Sealed valley cellar under 12 solid blocks, its door onto the valley | 5 to 13°C (6 to 12°C before doors leaked) |
| Sealed cellar just under the summit (floor Y100), its door into rock | −0.4 to 5°C, frozen for about two weeks around winter's first day |
| Deep under the mountain at the valley's height | 9°C, steady |
| Near bedrock under the valley (Y6) | 7 to 13°C |

Dwarves sleeping outside a sealed room feel their spot: under open sky the whole swing, in a
tunnel what reaches them, and beside a lit campfire up to 6°C more. Nothing freezes all
year; only cellars just under the summit freeze, in the depth of winter.

**Higher is colder, deeper is steadier (owner, 2026-10-29).** Real air cools about 6.5°C a
kilometre, and a few metres down rock sits at the year's mean temperature: a cellar is cool in
summer because it is shielded, not because depth is cold. The game exaggerates the height rule
on purpose, as it fits a year into 84 days. The old "lower is colder" model fought the world:
the valley floor is at Y19, the best ores lie deepest, and it read wrong beside snowy peaks.

## Heat and cold spreading

Built 2026-10-29 (doc 282 phase 3; owner's rules). RoomManager's `HeatSpread` component
(`scripts/components/HeatSpread.gd`) holds it; the numbers are in `temperature.json` and
each fire's `heat_source`.

- **Fires warm open air.** A burning fire whose air is not in a sealed room warms the air
  round it by walking steps through air: heat units ÷ `open_air_heat_per_degree` (150) at
  the fire, at most `open_air_fire_max_c` (11°C), fading evenly to nothing at its
  `heat_source.radius`. Solid blocks, doors and sealed rooms stop it; fires that reach the
  same air add up. In a sealed room a fire heats the room as before, and warms no open air.
  The cap keeps a fire sized for a big room (2026-10-30) no warmer outdoors than before.

  | Fire | At the fire | Reaches |
  |---|---:|---:|
  | Campfire (900 units) | 6°C | 5 steps (4.8°C one step out, 1.2°C at four) |
  | Fire stone (9600) | 11°C, the cap | 4 steps |
  | Hearth (19,200) | 11°C, the cap | 5 steps |
  | Log torch (75) | 0.5°C | 2 steps |

- **Doors leak.** Each door piece pulls a sealed room `door_leak` (0.1) of the way toward
  the temperature on its other side, times 128 ÷ its volume for rooms bigger than 128 cells.
  The other side is the room or rooms beside its doorway, else the open air there, with any
  fire's warmth in it. `door_leak_passes` (2) passes each take the neighbours' last values,
  so a chain of rooms settles at once. With 6.25°C of heat (an 800-unit fire) in a
  4 × 4 × 4 room, the fire's room keeps 5.69°C, the room next door gains 0.56°C and the one
  beyond 0.06°C (`ClimateTest`). A door into rock, or between two parts of one room, leaks
  nothing.
- **Doors to the open air** let in a share of the day, the weather and the season beyond
  the room's rock: 9% for a 6 × 6 × 4 cellar (0.1 × 128 ÷ 144). So the valley cellar runs 5
  to 13°C instead of 6 to 12. A 6 × 6 × 4 bedroom with one fire stone is held at 18°C before its door
  leaks; with the door straight onto the valley it falls to 15.7°C, Chilly, on the coldest
  nights. Behind an entry room it stays Comfortable, about 17 to 17.6°C all year, and the entry
  room is about a degree warmer for the fire next door (`HearthRoomTest`). An 8 × 8 × 4
  barracks with its door outside is 16.7°C on a winter night with one fire stone, and a second
  adds nothing. The owner kept this (2026-10-29): entry rooms are worth building, and doors
  to the open air leak as much as any other door. Since 2026-10-30 one fire stone warms a room
  of up to about 600 cells, so a second one, or a hearth, is for a bigger room.
- **Forms.** Temperatures are linear forms, Vector3(base, season share, day-and-weather
  share): a room's own (`own_form`, its rock and heat) and after its doors (`temp_form`).
  A leak blends forms, so the clock moving changes none of them; the Temperature view's
  shader reads `temp_form`. A room whose fires can hold it at the tended 18°C has a flat
  form there; as the season turns it moves between that and rock-plus-fire at the hourly
  recompute, and only then does the view build its tiles again.
- **What the fires and doors add.** The leak is linear, so `HeatSpread.kept_share` runs
  its passes over a room's heat alone to find what the room keeps of it (0.9 behind one
  door to the open air). `climate_at` gives `heat_c`, what a room's fires add after its
  doors, and `door_c`, what its doors add with its own fires left out, so a room's
  temperature is its rock's plus `heat_c` plus `door_c`; and `fire_c`, a fire's warmth in
  open air. `heat_kept(air_cell, units, burning)` gives one source's share of the room's
  tended heat, or for a source not burning what it would add on top of those that burn;
  a room heater's window shows it ("This fire +7.1°C", "+7.0°C while lit") and the
  fire-lighting rule uses it.
- **No warm-up.** All of this settles at once and is never saved: on each game hour, on a
  change of weather and on room rebuilds, and once a frame at most after a fire is lit or
  goes out, a door changes or a block changes within a fire's reach. `warmth_changed(cells)`
  tells the Temperature view which open-air cells changed. Thermal mass can come later if a
  feature needs it, such as an ice house.
- **Big halls:** space past 4,096 cells stays unsealed. Far from open air it sits at rock
  temperature anyway, and fires warm it locally.

| Installed source | Heat units |
|---|---:|
| Log torch | 75 |
| Campfire | 900 |
| Fire stone | 9600 (1600 until 2026-10-30; the Rudimentary hearth until 2026-11-24) |
| Hearth | 19,200 |

The wall torch (100) and the brazier (3200) left the game with the other uncraftable
furniture (doc 234).

The fire stone is made in Crafters → Stonemason → Rooms: two matching logs, four rough stones
and 18 seconds at a mason's bench (on the Rudimentary page until 2026-11-02). The hearth is
made there too: eight rough stones and 30 seconds. **Tended fires (owner, 2026-10-30):**
a sealed room's fires together warm it to `tended_fire_c` (18°C) before its doors leak and
no further: the dwarves feed them only so much. A room they can warm past 18°C is held there;
one whose rock is already warmer gets nothing from them. The 9600-unit fire stone adds 16°C to a
600-cell room, so one keeps Furin's 605-cell bedroom (floor 56, 40% open to the season)
Comfortable all year: 17.9°C lit on a summer night, 16.8°C on the coldest one
(`HearthRoomTest`). Any room up to about 600 cells sits at 18°C less its doors' leak: a
valley cellar under 12 solid blocks stays about 17 to 17.6°C behind an entry room, and falls
to 15.7°C, Chilly, on the coldest nights with its door straight onto the valley. One just
under the summit, its door into the rock, stays at 18°C all year, and a second fire stone adds
nothing (until 2026-10-30 one gave 10 to 16°C and two overheated it to 28°C in summer). A
bigger room gets 9600 ÷ its volume, so past about 600 cells a second fire stone helps, or a
hearth. A hut under a one-block roof feels nearly the whole season (about −2 to 19°C unheated in the valley); its
fire stays unlit on nights the hut is already Comfortable (see "Warm rooms keep their fires
unlit"). A room can still turn Hot from its own rock or a warmer neighbour, never from its
fires. Torches principally supply light.
The campfire stays an outdoor gathering fire in its 3 × 3 camp area; the fire stone is the
small room's heater, its fire-back to a wall and its fire turned into the room (docs 199, 279),
and the hearth the hall's (see "The hearth"). Heating a room needs a detected
enclosed room: a campfire indoors still adds its 900 units; outdoors a fire warms only the
air within a few steps. `heating_contribution()` is the one formula for a room's heat before
the tended cap; a burning source's share is the room's tended heat in proportion to its
units, so several fires never each claim it all, and `heat_kept()` is that share less what
the room's doors leak away. Ghosts, packed and carried pieces emit no heat; removal and save reconstruction
update installed contributions exactly once.

**Nightly fires (owner, 2026-10-28, doc 279).** The campfire and the fire stone hold no wood
of their own. At dusk a worker sets a log in each cold one and lights it, and it burns
until dawn, when the log is gone: one log per fire per night. Dusk and dawn are the sky's
seasonal sunset and sunrise (`WorldClock.is_night()`). A fire heats only while it burns
(`RoomManager.set_fire_lit`); a dwarf going to bed before dusk lights its own (see
"Bedtime fires"). A cold fire still counts as its room's light, so a bedroom keeps its kind
by day. Torches need no fuel. Exhaust is not implemented.
The worker brings the nearest log of any wood, and the fire shows it in its own wood
(`nightly_fire` in `campfire.json` and `fire_stone.json` names the fuel, where the log lies and,
for the fire stone, `light_from: "front"`). `FurnitureFires`, a helper of
`FurniturePlacementController`, runs the fires; a burning one saves its log on the installed
piece (`fire_log`, `fire_log_material`). The panel's status line reads "Cold · lit at dusk",
"No log to light it", "Waiting for a worker to light it", "A worker is bringing a log" or
"Burning until dawn", and the window's Burning row names the log. A burning fire stone's line
names the room it heats instead ("Heating the bedroom · 17.9°C").

**Batch heat (doc 297).** A workshop with `batch_heat` and a `heat_source` (the basic smelter,
2,400 units, radius 4) heats its room only while a batch melts in it: `WorkshopBatch.update_heat`
switches it through `RoomManager.set_fire_lit` when the copper is charged and again when it has
set, is taken off, or spills with the workshop. An idle smelter gives no heat, and a save keeps
a melting batch's heat counted once.

**Warm rooms keep their fires unlit (owner, 2026-10-29, doc 282).** A fire in a sealed room
is lit only while the room is below Comfortable (16°C) without that fire's own heat (what
the room keeps of it past its doors, `RoomManager.heat_kept`). Each
room change re-checks it (`FurnitureFires.needed`, on RoomManager's `room_updated` and
`room_removed`): a job that is no longer needed is retired, and a worker already carrying
the log drops it intact. So a second fire stone stands down once the first has warmed the room,
and a summer hut keeps its log instead of overheating. Its panel line reads "Unlit · the
room is warm enough". A cold fire that would add nothing, because another already holds the
room at the tended 18°C, stays unlit too, even in a room its door leaves Chilly: "Unlit ·
another fire already heats the room" (2026-10-30). A fire outside any sealed room, such as the
campfire, is lit every dusk as before. A lit fire burns until dawn even if the room warms;
being tended, it never takes its room past 18°C.

**Bedtime fires (owner, 2026-10-30).** Furin went to bed at 20:40 on a summer evening, before
the 22:00 dusk, and slept beside his unlit fire. Now a tired dwarf (sleep at the 0.25
threshold) whose first-choice bed (`DwarfBedRest.ranked_beds`) stands in a sealed room
with a cold fire that the room needs lights that fire before lying down, by day too.
- **The job.** The dwarf takes the fire's own light job (`FurnitureFires.bedtime_job`,
  handed over by `TaskManager.assign_to`): it fetches a log from storage or the floor,
  sets it in and lights it, then goes to bed. Ordinary hunger still waits for waking.
- **When it is skipped.** If another worker already has the job, there is no log, the
  nearest log lies more than a short walk from the fire, the dwarf stands on a ladder, or
  the trip passes `rest.bedtime_fire_hours` (2 game hours), the dwarf goes to bed anyway. It
  tries once per bedtime, and by day nobody else takes up a job that its sleeper dropped.
- **A short walk** (2026-11-26, doc 326) is `rest.bedtime_fire_walk` (64) blocks or less on
  foot from the fire to the nearest fuel, as home ground and a meal's seat are near by
  their walk (`FireLightingComponent.fuel_within_walk`, one search of
  `rest.bedtime_fire_cells`, 1,500, at most; a way it does not find counts as far). In the
  season run of 2026-11-25, once the stores held no log, each dwarf before each sleep
  walked 200 steps down to the logs on the low ground and gave the job up: 91 trips of
  about four game hours that lit nothing. A tired dwarf now goes to bed with the fire cold,
  and a free worker brings the log at dusk as ever.
- **Which log** (2026-11-25, doc 325). A fire's job is for the piece of fuel nearest the
  fire, loose or stored (`FireLightingComponent._nearest_fuel`, the fetch planner's own two
  quotes). It keeps a loose log from the haulers only while no stored one lies nearer
  (`ensure_claim`), and a job taken with no plan, as a bedtime fire's is, takes the nearer
  of the two from where the dwarf stands (`reserve_fetch`). Before, the fire claimed the
  nearest loose log however far off it lay and its dwarf fetched that one. In the second
  season run of 2026-11-25 logs lay where trees had been felled, 200 steps from stores full
  of them: every cold fire claimed one out there, the haulers could not bring those in, and
  each dwarf going to bed walked out for its fire's and fell asleep on the way. Nearest is
  by a straight line; a tired dwarf takes the job only when that piece is a short walk from
  the fire ("A short walk", above).
- **Burning by day.** A fire lit by day burns while a dwarf who is asleep, or tired
  enough to sleep, is in its room (`FurnitureFires._slept_in`). It goes out, its log
  spent, at dawn or when the last sleeper wakes (`dwarf_woke`), never on a room
  re-check or a load: rooms are rebuilt a moment after loading, and the clock is restored
  after the furniture. If night falls first, the fire burns until dawn as usual.
- **Panel lines.** A cold fire in a sealed room reads "Cold · lit at dusk or at bedtime";
  one burning by day reads "Burning while a dwarf sleeps here".
- **Heat decides comfort.** With the 1600-unit fire of the day, lighting it took Furin's
  605-cell bedroom only from 10.8°C to 13.4°C, still Chilly. The owner chose stronger
  fires the same day: lit, it now reaches 17.9°C (see "Tended fires" above).
- **Nightly fires only.** A hearth feeds itself and is no bedtime fire.

**The hearth (owner, 2026-11-24).** The owner watched dwarves eat in a dining hall at 7°C: a
nightly fire burns from dusk to dawn only. The piece that had been the hearth became the fire
stone, its rules unchanged, and the name went to a fire for halls that keeps its own fuel and
burns by day too (`kept_fire` in `hearth.json`). `FurnitureFires` runs it beside the nightly
fires, and `FedFire` reads which kind a piece's definition gives it.
- **Where it stands.** It is 4 wide, 1 deep and 3 tall and stands against a wall
  (`placement: "floor_wall"`, the tool rack's rule: solid blocks behind each of its four
  cells, three up). A recess dug four wide, three tall and one deep is ordinary floor to the
  game, so the hearth stands in it and sits flush with the wall; against a flat wall it stands
  a block proud. A recess two blocks tall is too low for it (a floor needs three clear
  blocks), and a wall one block thick has no room for a recess.
- **Fuel.** It holds four pieces, the burning one counted (`holds`). While it has room a job
  brings one more, by day and by night, the worker standing before the opening: the fetch job
  that lights a nightly fire (`FireLightingComponent`), here "Bring fuel to the hearth". The
  first piece set in a cold hearth lights it; the others wait beside the fire, drawn as the
  goods they are (`waiting`).
- **Burning by the clock.** A piece burns for its fuel's hours (`fuels`): a log of any wood
  12 game hours, a coal 24. The installed piece saves the clock at which its burning piece is
  spent (`fire_until`, in `WorldClock.elapsed_days`), so a pause, a load or a skipped clock
  needs no bookkeeping. When a piece is spent the next one waiting burns on from that moment,
  with no gap in the heat. Left unfed it burns what it holds and goes out.
- **Only while the room is cold.** The nightly fire's rule (`FurnitureFires.needed`): it burns
  while its sealed room is below Comfortable without its own heat, and always outside a
  sealed room. In a room warm enough its fuel waits unlit ("Unlit · the room is warm
  enough"), and lights with no worker when the room turns cold. A piece once lit burns out.
  After a load a hearth is left as it was saved until the rooms have been rebuilt, for ten
  seconds at most: until then a sealed room reads as none, and a warm room's hearth would light.
- **Coal by choice.** A fuel marked `by_choice` (coal) burns only where the player has
  switched it on with the hearth's **Burn coal** button, which then reads **Burn wood only**;
  the window's Burns row says "Wood only" or "Coal first, then wood". Switched on, workers
  bring coal while the colony has any, loose or stored, and wood when it has none. Switched
  off, coal already beside the fire still burns in its turn. The switch is saved
  (`fire_choice`), with the waiting pieces (`fire_fuel`).
- **Heat.** 19,200 units, twice the fire stone's, tended to 18°C like every fire. In rock at
  7°C that holds a hall of about 1,700 cells at 18°C and one of about 2,100 Comfortable. A
  first figure, to tune in play.
- **Its window.** Fire: its state. Burning: the piece and its hours ("Pine log · 8 hours
  left"). Fuel: "3 of 4 pieces". Burns: its switch. The compact panel's line is the fuel left
  ("Burning · fuel for 44 hours", whole days from two days up), not the room it heats. The
  states are codes with their words in `kept_fire.lines` (doc 13, "Codes and words"):
  `burning_hours`, `burning_days`, `kindling`, `banked`, `banked_other`, `cold` (marked for
  uninstall), `out_bringing`, `out_waiting`, `out_none`, `out_none_choice`.
- **Its light** stands a little before the opening, not in the fire: a light inside the
  firebox leaves the stones' fronts and the wall round them black.
- **Removed,** the pieces that waited fall where it stood, and the burning one is lost with
  the fire. Marked for uninstall it asks for no more fuel.
- **What it costs.** About two logs a day while its room is cold, against one a night for a
  fire stone. The starter settlement's first two days took its yard from 48 logs to 27: nine
  nightly fires and the hearth.
- **Not built:** dwarves gathering at it, a thought for a meal in a cold hall, charcoal, and
  a choice of fuel beyond the coal switch.

`HearthFuelTest` covers the hearth: placement, fuel by day, the clock, saves, removal, coal
and warm rooms.

## Comfort and sleep thoughts

| Temperature | Room label | Sleep thought |
|---|---|---:|
| Below 8°C | Cold | −20 happiness |
| 8 to below 16°C | Chilly | −5 happiness |
| 16 through 26°C | Comfortable | No penalty |
| Above 26°C | Hot | −15 happiness |

How a temperature feels is a code. `RoomManager.comfort(temp_c)` gives `cold`, `chilly`,
`comfortable` or `hot`, and logic reads that. `comfort_label()` and `temperature_word()` say
it from `words` in `temperature.json`, which also has `frozen` for 0°C and below.

DwarfMood records exposure only while actually asleep, at the bed's room or
ground sleep cell. After one game hour in a category, its thought lasts 24 game
hours and refreshes during continued exposure. Only the strongest remembered
thermal penalty applies, alongside the personal-bedroom +10 bonus. At 4°C the
cold penalty outweighs owning the bedroom. Walking and settling do not count.
Timers follow pause/speed and survive saves. Work-temperature reactions,
injuries, sickness, hunger and thirst remain separate future systems.

Both room inspectors show the actual temperature label, computed heating bonus,
volume, doors and seasonal influence. Mean floor level is diagnostic information,
not a cold-zone label. The character sheet shows happiness in its header and each
thought with its hours left on its Mood tab (doc 23).
An installed fire stone's compact panel ([23](../20_player_interface/23_user_interface.md#object-selection-implemented-2026-10-04))
names its current room and temperature on its status line (a hearth's line is its fuel; its
window has the room and the temperature). Outside a detected room the
status says there is no enclosed room to heat, and hovering the description explains
that walls, a roof and a door are needed. These values are read from
RoomManager's current derived room map; topology and hour changes refresh them.

## Future consumers

`get_room_at(air_cell)` exposes `temp_c`, `heat_bonus_c`, `own_form`, `temp_form`,
`is_frozen_vault` and room classification. `temperature_at(cell)` gives any spot's
temperature, a fire's warmth included. `climate_at(cell)` adds its word (`temperature_word`:
Frozen at 0°C and below, then the sleep words), what sets it (kind `open_sky`, `sheltered`,
`room` or `rock`, with its steps from open air and its cover), its range over a year in
clear weather with today's fires and doors, `fire_c`, `heat_c` and `door_c` (see "Heat and
cold spreading"), and whether the weather is wet. The DEV block inspector prints it for the
inspected air, and the Temperature view's hover card shows it (a heated room's year without
its fires). The view's floors carry each floor's base temperature and shares (`mean_c` and
`exposure` plus a fire's warmth, or a sealed room's `temp_form`), so its shader gives
`temperature_at`'s value from `season_c()` and `day_and_weather_c()`. Frozen status is an actual
temperature of 0°C or below. Food spoilage reads `temperature_at`, `is_open_sky` and
`is_wet` each game hour (doc 42 "Spoilage"), so a frozen room keeps food almost as it is.
Temperature-gated brewing/aging is not implemented; earlier doc 34 freezing-by-depth and
aging examples are superseded, not live mechanics.

`ClimateTest` covers the climate and its spreading, and `TemperatureViewTest` the view; BedroomComfortTest, BedroomPrivacyTest, BedOwnershipTest,
HearthRoomTest and SaveManagerRoundTripTest cover rooms and sleep. The bedroom tests that
measure comfort stack stone on their rooms (`BedroomTest._bury`) so they stand for cellars.
