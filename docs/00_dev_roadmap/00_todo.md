# 00 — To do

Work the owner has deferred. Each item has a confirmed cause and a fix direction, but
none is scheduled: start one only when the owner asks. When an item is finished, delete
it here and add an entry to [00 — Changelog](00_changelog.md).

Playtest reports that still need investigating live in [00 — Open issues](00_open_issues.md).

---

## Save and load

Deferred by the owner on 2026-10-21: saving is not a priority during development. The
first two items come from the 2026-10-20 project review (doc 254, §4.7 and §4.9) and
were re-checked against the code on 2026-10-21. The last two were left open by that
review (§4.2) and by the 2026-10-22 code review (doc 258), and were re-checked on
2026-10-26.

### Saves from another build are deleted by the next save

- **What happens.** A save written by a different build fails validation at startup:
  a newer `schema_version`, or a river layout that doesn't match `RiverLayout.VERSION`.
  The game quietly starts a new world, and the next quicksave or autosave deletes the
  old file. The colony is gone, and the player never saw a warning.
- **Why.**
  - `SaveFileStore._rotate_primary_to_backup_if_valid` (`SaveFileStore.gd:88`) won't
    move an invalid primary into the backup slot, and `_replace_primary_with_temp`
    (line 122) then removes it.
  - The notice "No valid save could be loaded…" (`SaveManager.gd:166`) is raised from
    `WorldRenderer._ready` (line 314), before `DockUI` registers (`DockUI.gd:132`). It
    only reaches `push_warning`. Its text also says existing saves are unchanged.
- **Fix direction.** Old saves still don't need to load (no backward compatibility
  during development), but the file must not be destroyed.
  - Delete only a primary that fails to parse as JSON. Rename any other invalid file
    aside, for example `quicksave.rejected-<utc>.json`.
  - Queue notices until the dock registers, so the player sees why a new world started.
- **Done when** a save with a bumped `schema_version` is set aside rather than deleted
  by the next save, and the notice shows on screen.

### Starting with a save present comes back paused

- **What happens.** When the game starts with a save present (the normal startup
  resume), the colony comes back paused. The player's saved pause setting is also
  overwritten with "paused". The review also reported this after Load and New Game;
  only the startup case was re-checked.
- **Why.** `WorldClock.paused` (`WorldClock.gd:33-35`) also reports the loading
  screen's hold. `SaveManager` stores that combined value as the pre-load state
  (`SaveManager.gd:194, 371`) and sets the player's own pause (`set_paused(true)`,
  lines 195 and 376). The loading hold leaks into the player's setting.
- **Test.** `WorldLoadingScreenTest` covers it, but it only fails once a save exists:
  - on a fresh profile it passes, because there is nothing to resume;
  - its second run resumes the quicksave the first run left, and fails "loading hold
    never changes the saved pause preference" and "original running state restored"
    (checked 2026-10-21).
  - It is not in the job gate.
- **Fix direction.** Store the player's own pause (`_player_paused`, through an accessor
  on `WorldClock`) instead of the combined getter, so the loading hold never reaches
  the saved setting. Make the test write its own save first, so it fails on a fresh
  profile too.
- **Done when** that test passes with a save present at startup, and resuming an
  unpaused save comes back running.

### Saves don't record which world generator made them

- **What happens.** A save stores the world seed, not the rules that turn it into a
  world. After a change to `data/world_gen/caves.json`, the macro layout or the block
  rules, an old save still loads. Its terrain edits land on a different base world, and
  its discovered caves, saved as indexes into the cave list
  (`InteriorTracker.serialize_exploration`), can reveal a cave the player never found
  (Hard Rule 11). Named saves (2026-10-26) keep old saves around longer, so this matters
  more.
- **Why.** `SaveSnapshotValidator.validate_captured` checks only `schema_version` and the
  river's `layout_version`; nothing identifies the generation inputs. Cave ids are list
  positions (`CaveLayout`).
- **Fix direction.** Old saves still don't need to load. Save a fingerprint of the
  generation inputs (the world-generation data files and a generator version) and reject
  a mismatch with the "start a new world" notice, as for a schema change. Key discovered
  caves by a stable cell instead of their list index. Until the first item above is
  fixed, a refused save is also deleted by the next save.
- **Done when** editing `caves.json` makes an existing save be refused instead of loading
  with another cave revealed.

### A construction crate can come back on another cell

- **What happens.** On load, a construction project's materials crate moves to another
  cell whenever its saved site no longer passes the site check. The staged stone counts
  are kept. The check fails when furniture was installed or a block built on one of the
  crate's four sides, or a construction plan sits above one; possibly also when a dwarf
  stands in the cell at load.
- **Why.** `ConstructionController.place_materials_crate` rechecks the saved `crate_cell`
  with `_crate_site_clear`, which needs those sides walkable, and otherwise searches for a
  new site.
- **Fix direction.** Restore the crate on its saved cell without the site check.
- **Done when** a saved crate with furniture beside it comes back on the same cell.

---

### The starter settlement left for later

The starter settlement (doc 323; doc 13, "The starter settlement") is one small colony. Found while
building it, and not asked for:
- **Bigger colonies from the same builder.** The performance checks want 5, 20 and 30 dwarves
  (CLAUDE.md). The builder reads one plan (`PLAN_PATH`); a `--plan=` argument and a plan per size
  would make those colonies the same way, each under its own save name.
- **A later colony.** The plan holds what the game has today. As brewing, trade and the military
  arrive, a second plan could stand for a colony some years on, so those are tested in a base that
  already has the first year behind it.
- **The First steps card** shows in the built colony with "Dig into the rock" left, since the rooms were
  dug as DEV Mine digs and no dwarf has mined. A step could count dug rooms, or the builder could have
  the Miner dig one block; the second chapter ("Room for a newcomer") would then show instead.
- **Continue opens it after a rebuild,** being the newest save. A rebuild that keeps the colony's
  other saves loading could stamp the starter with its old time, so Continue still opens what the
  owner played last. The title's "DEV: Starter settlement" opens it at any time, so this only
  matters for Continue.
- **The DEV entry on a 720-high title** leaves no room for a notice under the buttons when a save's
  board shows too (the column is 712 of 720). It could share New game's row, as How to play… and
  Settings… share one.
- **Camp pieces take the nearest ground,** so a tree may stand between them: at the first place the
  campfire sits under a pine. The builder could fell what stands in the camp.
- **The yard fills.** Its 70 cells take one log or one stone each. In the eight days played by script
  on 2026-11-26 the rough stone of one dug bedroom took 32 of them, and from day 2 logs came in only
  as the fires burnt room: nine lay out at the end for want of room, not of a way. A bigger yard, or a
  second zone for stone, is one line of the plan (`camp` in `tools/starter_settlement.json`), then a
  rebuild.

## Dwarves

Found by the 2026-10-20 project review (doc 254) and re-checked against the code on
2026-10-26, apart from the teardown item, which comes from the 2026-10-15 benchmarks.

### Proven routes a worker cannot walk

- **What is left** (hauls, and fetches for placements and fires, were fixed 2026-11-25, doc 325;
  doc 31, "Proven routes"). Work the scheduler proved reachable can still fail once the worker
  sets off, for a craft's or a building site's fetch: the proof may open
  `supervision.maximum_search_nodes` (24,000) cells, the walk searches 6,000
  (`NavGrid.DEFAULT_MAX_NODES`), and only the five-second path cache
  (`NavGrid.remember_reachable_path`) carries the longer proof across. Such a fetch
  (`CraftIngredientPlanner`, `ConstructionWork`) walks to its load within those five seconds, but
  its second leg, from the load to the bench or the site, is searched afresh when it sets out.
  Where that leg is a long way round, the fetch is released (`_fetch_fail_release`). Not seen in
  play for these two.
- **Probably gone since 2026-11-26** (doc 326; doc 32, "Known ways"), and not tested for these two
  fetches. A proof of 48 steps or more is now kept as a way for five minutes, and a walk of full
  allowance rides a kept way, so the second leg is found by the ride where the fresh search used
  to fail.
- **Fix direction.** Hand the fetch its proven second leg as a placement's now gets it
  (`FurnitureGhostComponent.delivery_route`, `DwarfCarryWork._walk_proven_fetch`): a craft order
  holds the plan (`WorkerCraftOrder._preferred_fetch`), and a building site passes on only the
  stand (`ConstructionWork.prefer_fetch_plan`), so its plan must carry the way as well.
- **Done when** a craft's fetch and a building site's whose way from the load to its place needs
  more than 6,000 search cells complete when the walk to the load takes longer than five seconds.
  A test of that as the code now stands may be all that is left.

### A dwarf leaving the scene mid-walk runs job code

- **What happens.** When the world is freed (Load, New game, Quit to main menu) while a
  dwarf walks to haul, its hauling code runs during the teardown: a haul skips to its
  next item, a delivery drops its cargo, and the code reads a global transform after
  leaving the tree. Benchmarks logged the error three times on 2026-10-15 (docs 190, 191
  and 193). Not re-run since, but the call chain is unchanged. The owner's own game logged it
  on quitting, 19 errors each time, in the runs of 2026-11-10 (evening) and 2026-11-12
  (morning): a hauler's search for goods to move read a container's place
  (`ContainerStorageComponent.anchor_position`) after the world had left the tree. Both
  quicksaves were written before it, so no save was touched.
- **Why.** `DwarfAgent._exit_tree()` calls `DwarfRestBehavior.cancel()` whether or not the
  dwarf rests. `cancel()` calls `agent.stop_walking()`, which emits `walk_finished(false)`,
  and `DwarfWorkExecution.walk_finished` takes that as a failed walk
  (`DwarfCarryWork._haul_skip_current`, `drop_carried_at_feet`).
- **Fix direction.** During teardown, clear only the walk (its path or phase) without
  emitting `walk_finished`. Don't reuse `_begin_sleep()`'s way: its `clear_task_state()`
  drops carried goods.
- **Done when** a test frees a world with dwarves walking to haul and to deliver, and the
  log shows no errors and no new drops, skips or task events.

### A dwarf that goes to rest and does not sleep

- **Seen once** (2026-11-24): on the starter settlement's second night, in one of four two-day runs at
  triple speed after the hearth went in, the Farmer went to rest at 22:00 with his sleep at the
  threshold (0.25) and four game hours later was still not asleep, his sleep still 0.25 and no bed
  chosen (`DwarfRestBehavior.bed_rest.bed` empty). The run ended there. The hour before he was
  carrying a log to a fire.
- **Not seen again** in the season runs of 2026-11-25. In the first, 552 game hours at double speed
  (a spring, and two days after a load), no dwarf was gone to rest and not asleep at two hourly
  looks running. In the last (504 hours, doc 325) nine were, and each was walking the long way home
  to its bed from the low ground, which takes over two game hours with the search (doc 41, "The
  long way to bed"); all nine then slept in their beds. A watch for this fault should leave out a
  dwarf on its way to a bed and moving.
- **Not reproduced** in the three other runs. Two of them watched for it:
  `tmp/starter_settlement_20261124/soak.py <hours>` prints `SOAK RESTLESS` for a dwarf gone to rest
  and not asleep two hours on, with its rest state, cell, room and that room's owner, task and
  bedtime fire.
- **Where to look.** `DwarfRestBehavior.begin` goes to `leaving_room` where the dwarf may not sleep
  (`Privacy.allowed`: another dwarf's bedroom, which workers enter at dusk to light its fire) and
  begins again when the way out fails; `finding_bed` and `searching` end only by a bed, a spot or
  `_fallback`. Whether the hearth's fuel job has a part is not known: logs were carried into
  bedrooms at dusk before it too. Since doc 325 a walk to a far bed that stops short begins again
  with the short search and then the long one (`travelling_bed` to `begin`), and nothing bounds how
  often; not seen in 91 such walks.
- **Done when** a run that shows it names the state, or ten watched two-day runs stay silent.

### Long hauls are given to dwarves about to eat or sleep

- **What happens.** Seen on a day-11 save of the starter settlement's spring (2026-11-26, doc 326;
  `tmp/far_hauls_20261126/watch1.log`). With far hauls now given out, a trip for a log on the low
  ground takes about three game hours there and back. Of 23 hauls given out in twenty game hours,
  12 were finished and 9 were let go because the dwarf turned hungry or sleepy on the way. A load
  already lifted is dropped where the dwarf stands (Hard Rule 12), so it ends up nearer the store
  and the next haul for it is shorter; nothing is lost, but the walk out was.
  In eight game days of the same settlement by script (2026-11-26, doc 326), 62 of the 246 hauls
  begun were let go for a meal or sleep, against 25 of 162 in the same eight days before far
  hauls were given out ("Far hauls still wait on searches", under Performance, has the other
  figures and the script that prints both runs).
- **Why.** The scheduler gives a haul to any free dwarf, whatever its meters say and however long
  the proven way is (`haul_pickup_path`, `haul_delivery_path`).
- **Fix direction.** When the proven way there and back is long, pass over a dwarf whose food or
  sleep will run out before it could be walked (the way's steps, the pace and the meters' rates
  give the time), as long as another free dwarf can take it. A dwarf passed over eats or sleeps
  first and is free again after.
- **Done when** the same watch shows no long haul let go for a need within its first walk out.

### Small dwarf defects

- **A promotion treats an exhausted route search as reachable.** `DwarfEquipment._find_tool`
  handles `SEARCHING` and `UNREACHABLE` but lets `BUDGET_EXHAUSTED` through: it reserves
  the tool and starts a walk with no path, and the next tick cancels with "Promotion
  cancelled: the route to the tool changed." instead of trying another tool. Treat it as
  unreachable.
- **Founding dwarves can start in a river.** `DwarfDirector._standable_ground_y` skips
  lake, tarn and occupied cells but never asks `NavGrid.is_walkable`, so a river column
  passes.
- **A dwarf with no bed of its own, far from every free bed, sleeps where it stands.** The long way
  to bed (doc 41, 2026-11-25) goes to the dwarf's own bed from anywhere, and to a free one only
  within `rest.bed_search_radius` (48). Not seen: every dwarf of the starter settlement has a bed.

---

### Stats and hit points left for later

Left open when the stats and hit points milestone was retired (2026-10-31); the rules are
in doc 41 ("Stats", "Health"), doc 45 (animals) and docs 52 and 62 (doors).

- **Calling traits and stats.** A Born Miner with Poor Strength reads oddly. Recommended:
  each calling trait also guarantees its profession's main stat at Good or better, as Iron
  Constitution does for Toughness: Strength for Born Miner and Born Hauler, Wisdom for Green
  Thumb and Brewmaster's Intuition, Wits for Architect's Eye, Charisma for Merchant's Tongue
  and Warm Host.
- **Colony → Dwarves sorted by fit,** to find the best miner among 30. Recommended next to
  the career map's fit.
- **Agility's first live job.** Walking and climbing speed, at a smaller 3% a step, would
  show it now. It touches every trip, so it waits for the owner's word.
- **Charisma** does nothing until a Merchant, an Innkeeper or a squad leader exists.
- **With the Ranger's hunting:** spear blows against animal hit points, fleeing when struck,
  carcasses and experience for each animal; Agility and Wisdom at work (doc 45). Hunting also
  brings the Ranger more workbenches, such as a rack for drying hides into leather (owner,
  2026-11-01).
- **With combat:** invaders breaking doors, armour, weapons, death and forced bed rest;
  Strength, Agility and Toughness in the damage formula; whether dwarves can lock doors
  during a raid, and whether mending a door takes a log (doc 52).
- **A Medic:** Wisdom heals others, and a bed or an infirmary heals faster.
- **Better doors:** iron with the Smelter and Forge, stone with the Stonemason (doc 62).

### The Blacksmith left for later

Left open when doc 297 (the basic smelter) was retired (2026-11-02); the rules are in doc 44
("Specialist workbenches", "The Smelter"), doc 41, doc 31 (COLLECT) and doc 34 (batch heat).

- **Iron:** the Smelter and the Forge as the advanced benches, for a level-2 Blacksmith; tin
  bars with them (owner, 2026-11-02: "tin waits"). No bronze yet. The Forge's forged anvil
  replaces the anvil stone, which works copper and whatever else comes before iron (owner,
  2026-11-14: "copper, bronze, etc... until the iron anvil arrives later"; doc 44, "The anvil
  stone").
- **Bronze:** the owner named it on 2026-11-14 among the metals the anvil stone would work.
  Nothing is planned for it yet; it needs tin and the owner's word on where it sits before iron.
- **Copper tongs and hammer,** the better tool the career map previews.
- **Copper's later use:** the brewery and the aging cellar take copper bars. There are no copper
  fittings (owner, 2026-11-13: "we'll just simplify this scenario and use copper bars").
- **Charcoal** as a fuel of its own. Logs burn in the basic smelter since 2026-11-13 (doc 44, a
  recipe's `one_of`); charcoal would be a good made from them.
- **The fire answering the breath:** the coals could brighten with each breath, and the fire's
  sound could swell with it. Today they glow and burn evenly from the moment the charge is in
  (the smelter's sounds are doc 307; see "The smelter's sounds left for later").
- **Tune in play:** the melt's 4 hours, the smelter's 2,400 heat, the anvil stone's cost (three
  Rough Stones) and where a bar lies on it while it is hammered (the middle of its left cell).
- **The basic smelter's recipe still takes a Soil:** a log, four Rough Stones and a Soil
  (`base:recipe:basic_smelter`). The Soil paid for the first smelter's daub; the boulder shows
  none, and dropping it was left to the owner (open since 2026-11-09). Dropping it is one entry
  in `recipes.json`, with the words in `basic_smelter.json`'s comment, doc 44 ("The basic
  smelter") and doc 62 (the smelter's row).
- **The anvil stone left for later (doc 310):** the casting stone still shows the peck marks of
  the days when tools were hammered on it; the bar always lies along the world's X, so on a
  stone turned a quarter it lies across the face; no binding motion shows the haft going on.

### The profession path left for later

Left open by doc 306 (2026-11-13); the rules are in doc 41 ("The profession path"), doc 44 (at
the top, and "Specialist workbenches"), doc 43 ("Pickaxe upgrades") and doc 23 (the career map).

- **Step 2, the tools in hand.** The copper pick in the mining pose (Workers keep the stone
  pick), the pull saw in the Carpenter's hands with a sawing motion at the bench in place of the
  adze stroke (`craft_tool` and `craft_motion` in `professions.json` still name the stone adze),
  the chisel in the Stonemason's off hand under the maul, and the careers' icons, which still
  show stone tools.
- **Step 3, what copper tools make.** Planks and dressed stone were held "until iron tools"
  (2026-11-01). Planks came with the copper saw on 2026-11-13, and the Carpenter's plank pieces
  with them (doc 44, "Specialist workbenches", Planks). Dressed stone is still held (owner,
  2026-11-13: "Stonemason later"), so the copper Stonemason makes the goods it made with a stone
  kit. See "The Stonemason and the Carpenter left for later" below.
- **Choosing the fuel and the haft.** A batch takes the first choice in stock: a coal before
  logs, pine before the finer woods. When iron needs coal, a colony will want to keep its coal
  from the copper: a switch on the order, or logs first, would do it.
- **Signs of copper on the surface.** Ore is hidden until a tunnel touches it, so a start can
  need a long dig (doc 41 has the numbers). A stained boulder or loose ore among the scree over
  a shallow vein would let a player read the land; it must come from the generated blocks
  (Hard Rules 8, 9 and 11).
- **More than one tool a bar.** Each tool costs a whole bar; tune in play.
- **A Miner loaded without a pick** keeps the trade and digs at a Worker's pace. Nothing sends
  it for a pick.

### The copper tools on the rack and in the arms were not checked

- **What is not known.** The four copper tool goods were drawn for the owner's pick on a sheet
  (2026-11-13, `tmp/profession_path_20261113/tools_sheet.png`). How each sits in a dwarf's arms
  when carried was not checked. On a tool rack, tools on neighbouring hooks can touch by a few
  cells: at most 7 among the sheet's first options, which the owner picked for the pick, the saw
  and the chisel (two of the old masonry kits met in 29). The hoe the owner picked, the
  bent-knee hoe on its side, is broader and taller than the flat blade it was picked over (15 by
  7 cells against 12 by 3), and how far it meets a neighbour on the rack was not measured.
- **Also seen on the sheet.** From above the hoe shows little copper and can read as a hatchet
  from some sides; the owner picked it over the flat blade, which read as a spade.
- **Fix direction.** Look at a rack holding three copper tools, and at a dwarf carrying each,
  in play. If they clash, turn the hoe on its hook or move the hooks (`storage.anchors` in
  `data/furniture/tool_rack.json`); the tool goods are `starter()` in
  `tools/voxel_assets/hearthblock_goods.py`.

### Trade hats left for later

Left open by doc 304 (2026-11-12); the rules are in doc 41 ("Profession System"), doc 41b
("Trade hats"), doc 64 (the dwarves' contracts) and doc 24 ("Underground Lighting Model").

- **A career that goes live needs its `hat`** in `professions.json`, or its dwarves read as
  Workers. (The Farmer's straw hat came with farming, doc 309.)
- **Doors and the candle.** Only rock and built log walls shadow the candle's light, so it
  passes a closed door. A door's leaf could carry the built-wall shadow layer
  (`TerrainLighting.BUILT_LAYER`).
- **The hats on the career map.** Its cards show each career's icon; the hat could sit beside
  it, so a player learns the hats before promoting anyone.
- **Many Miners at once.** Six lit candles cost about half a millisecond of CPU a frame; the
  cost at 30 dwarves with many Miners was not measured.
- **A dwarf at a table or on a ladder in a hat** was not looked at.

### The Stonemason and the Carpenter left for later

Left open when doc 293 was retired (2026-11-02); the rules are in doc 44 ("Specialist
workbenches", with the ladder), doc 41 (Profession System) and doc 64 ("Furniture tiers").

- **Iron tools and the advanced benches.** With the Blacksmith (doc 44): the iron saw and the
  iron chisels, which the career map already previews, then the joiner's and the carver's
  benches made with them. Since 2026-11-13 both trades already start with a copper saw and a
  copper chisel (doc 306), so iron is their second tool. A recipe names the tool its maker must hold (`tool`), so an order
  waits "Needs a Carpenter with an iron saw".
- **Planks arrived with the copper saw** (doc 308, 2026-11-13): the hold of 2026-11-01 ("I
  don't know how the dwarves can make these without a saw yet") ended when every Carpenter came
  to hold one. What is left of them is under "Sawn timber left for later" below.
- **Dressed stone,** still held (owner, 2026-11-13: "Stonemason later"). As planned, a
  Stonemason dresses a Rough Stone into one block of dressed stone, hauled and stored like
  stones; its finer pieces take it, and Build too ("Build textures by progression"). Dressed
  faces want a warm grey like the older stone colours (`stone`, `stone_light`), which the hearth
  wore until 2026-11-11; the Rough Stone's cool grey read as ice on a sunlit wall.
- **Later pieces,** at the owner's choice: a plank bed, a standing stone for appeal and a great
  hearth that can warm a hall. The stone door is under "Better doors" above.
- **Recordings.** The maul borrows the builder's hammer knock (`craft_sound` "hammer" in
  `professions.json`) and the adze the axe's chop. Record an adze on wood and stone struck with
  stone, by the sound workflow; the Worker's chop stays for Rudimentary.

### Copper nails left for later

Left open by doc 313 (2026-11-16); the rules are in doc 44 ("Copper nails" at its top, and
"Trips"), doc 62 ("Copper nails are kept 24 to a crate") and doc 64 ("A nail's head is one
copper cell").

- **Not looked at in play:** a dwarf carrying a crate of nails, nails on the pallet's deck, a
  piece's crate of two or four beside a bench, and the copper heads on plank furniture in a
  colony (they were photographed in the world only).
- **Fish for the drying rack still travel as two small crates.** A recipe's own ingredient is
  never joined into one crate, because its last unit is worked in the Worker's hands; only the
  rack's two fish show it. Joining them needs a crate split at the rack.
- **Iron nails.** Doc 44's Forge table still plans one, six from an ingot, for Build's wooden
  blocks. When iron arrives, decide whether it replaces the copper nail or stands beside it.
- **Build takes no nails:** wooden blocks and walls cost what they did.
- **Tune in play:** a nail to each plank, twelve from a bar.

### Item quality left for later

Left open by doc 318 (2026-11-22); the rules are in doc 44 ("Quality"), doc 41 ("Swapping up"),
doc 31 ("The best crafter"), doc 13 ("`ItemQuality`") and doc 23 ("A tier's tile").

- **With later features:**
  - weapons and armour with the Forge, where a tier moves damage and protection (docs 44 and
    52);
  - prices with the merchants, where a tier multiplies a good's base value (doc 51);
  - drinks with brewing, where the question is whether a batch carries a tier beside its recipe
    and its aging (doc 42);
  - a maker's name on a Legendary piece, and a crafter's pride in one (the make has room for
    it: doc 13, "A good's make").
- **Left out by choice:** quality on food, materials or anything dug, cut or picked; quality
  passed from an ingredient or a tool to the work; dice and lucky strikes (the owner passed over
  both); wear and repair; storage filters and orders by tier ("keep two Fine picks"); a look of
  its own for a tier.
- **Melting a tool back into its bar.** Nothing melts or buys a tool, a tool rack holds three,
  and a colony that forges again twice has two spare sets. It is the first thing to add if old
  tools pile up.

### Item quality: what to watch in play

- **The first work is Poor.** Three dwarves in four make a Poor pick as a new Blacksmith (15% off
  the digging time, where every pick took 20%), and a new Carpenter of Average fit makes Poor
  pieces until level 2: a dining room of a Poor table and two Poor benches is 3 points of appeal
  down. If it reads as a loss, Poor can be made the old figure and the tiers above moved up (a
  tier's `appeal` in `data/items/quality.json`, the pick's `dig_time` in `items.json`).
- **The top is far.** A copper colony gives its Blacksmith about 60 batches, and levels 4 and 5
  take 150 and 400, so Masterwork and Legendary tools wait for iron's work. A Carpenter gets
  there sooner: a table is three batches with its planks.
- **One master.** A lesser crafter never makes a good that carries quality while a better one is
  in the trade. Watch that an order does not seem stuck while the master sleeps or cannot reach
  the bench; unticking the master's Craft hands it on.
- **A Keep order is blind to tiers:** it makes no better pick while a worse spare is in stock. A
  switch on the order, to count only the best work, is the answer if it shows.
- **Furniture does not swap as tools do:** nothing replaces an installed Poor table when a Fine
  one is made. A storage piece counts too: a Legendary crate adds 4 to its room's appeal.
- **Swaps.** A dwarf walks any distance for a better tool, once for each better tier; one Fine
  pick among three Miners can move two or three tools before all rest; a better tool nobody can
  reach is tried by every dwarf of the trade every two game minutes, each giving a job back. If
  it costs too much work, keep the swap to dwarves within some distance of the tool (`swap` in
  `quality.json`, `ItemQuality.BEST_FIRST`).

### Item quality: looks to check

- **Small screens.** The longest name, "Masterwork applewood plank dining table (packed)", fits
  the selected good's band at 1920 × 1080 (the panel grows from 584 to 836 px) and was not
  checked smaller. Under 650 px of height the dining table's board in Place was 5 px too tall
  before quality came.
- **Colours.** The dwarf sheet's own tile and a Fine tool's tile are the two nearest greens in
  the game, and the room's Appeal tab carries two sets of colours (doc 23, "A tier's tile"). The
  owner's look decides both.
- **Place's quality row counts spare pieces,** so it can read higher than "ready to place" by
  the pieces waiting plans have claimed.
- **Two woods of one good look alike in the storage window:** a pine and an oak stool are two
  like pictures, and only the hover names them. A tile shows its tier and not its wood.

### Company left for later

Left open by doc 315 (2026-11-21); the rules are in doc 41 ("Company").

- **Numbers to settle in play.** +1 for a hello and +3 for a chat, their hours, how often a
  dwarf looks for company (half its idle choices), the waits between chats and three blocks
  between two talkers are starting values (`social` and `mood.company` in `task_config.json`).
- **The voice, by ear.** Nobody has listened to it. A woman's "bla" for female dwarves is cut
  and waiting on the listening page; installing it means `play_voice` choosing a bank by the
  dwarf. "Yo" among the greetings may sound too modern.
- **A dwarf on its feet and a dwarf on a seat** do not chat with each other: standing talks
  with standing and sitting with sitting.
- **Fruit picked from a tree** is not something a dwarf tells of. The place that would note it
  is in `SurfaceFloraSpawner.gd`, which is at the lint's 1,500 lines.
- **Journal lines that tell what was said.** The journal gives chats one line a day in general
  words ("A good natter with Birna. Nothing was decided.").
- **Bubbles far out.** A bubble keeps its size on screen, as a badge does, so at a far zoom
  bubbles three blocks apart touch. A fade by camera distance for bubbles alone would thin them.
- **A felled tree's bubble shows the Chop picture,** not that wood's log. The place that knows
  the wood is `SurfaceFloraSpawner.gd`, at the lint's 1,500 lines (the same reason fruit picked
  is not told of). Split that file first; then note the wood on the `felled` deed and give the
  topic `"picture": "thing"` in `data/dwarves/social.json`.
- **Words in bubbles.** A bubble shows a picture only; words were left out of the plan.
- **Lossless originals.** The four voice masters (`tools/audio_sources/dwarf_voices/`) are
  decoded HQ MP3 previews, as the other recorded sounds are; the original uploads need a
  Freesound login.
- **Two sight tests.** The plan was to move the candle's line check
  (`DwarfHatLight._clear_line`) to a place company's sight test would share. Company uses the
  picking ray instead (`ObjectPicking.terrain_hit`, in `DwarfSocial.in_sight`), and the candle's
  check was left as it is (doc 13, "One job, one way").
- **Friends and grudges** (who likes whom), **loneliness** for a dwarf long without company,
  **talk in threes** and stories at the fire, **a break from work to talk**, laughing and
  singing as sounds, and talk with visitors and in the tavern (doc 51).

### Dwarf animation left for later

Left open when doc 298 (the animation pass, 2026-11-03 to 11-06) was retired; the rules are in
doc 41 ("Part Hierarchy in Godot", "Idle and step motion"), doc 44 ("Bench motions") and doc 43
(`visible_swing_seconds`).

- **The owner's look.** Seen and liked: felling's arrival ("he did not glide"), the hammer
  swing, eating, blinking and the ladder ("looked better"); then "So far the animations look
  good, I'll let you know if I spot something unusual." (2026-11-06). Not yet looked at: arrival
  at mining, boulders, building (on a raised floor above all) and bench work; the step back and
  its speed; a sitter called away, whose feet now step while the body rises. The work of
  2026-11-05 (idle gestures, steps, carrying, sitting, lying down, gathering, the fishing wait,
  the crafters' own motions) was checked on sampled frames of staged clips only, never in motion
  on real jobs.
- **Motions that do not exist:** dropping off a ladder (rare), rolling out of bed, taking
  furniture down (`UNINSTALL_WORKING` poses only sources with `advance_removal`), turning to
  face work (a dwarf snaps round), being hurt, drinking, cheering.
- **Scored low on 2026-11-03 and not reworked:** the board game repeats exactly every 2 s, and
  hanging fish on the rack lifts empty hands. Never scored: lighting the bedtime fire. (As doc
  298 had them; not checked against the code since.)
- **Still a glide or an overlap:** a body gap left as a walk starts in a tight spot; a head at a
  wall beside the dwarf, or in a tunnel with no room behind.
- **The scores are old.** `tmp/anim_review_20261103/index.html` predates the pass (34 motions,
  average 5.7 of 10); score again before relying on it. The method: frames from three cameras
  and measurements of every part, weighted reading at game zoom 25%, motion 25%, blending 20%,
  body use 15% and contact 15%; fix priority is (10 − score) × how often the player sees it (1
  to 5). The table of scores went with doc 298 into git history.

### Home ground left for later

Left as built when the owner changed "far" to home ground (2026-11-25; doc 41, "Going home").
Three points, put to the owner as D4 on the decisions page of 2026-11-26
(`tmp/decisions_20261126/decisions.md`), stand as built until play shows a case:

- **The 64-block walk** (`idle.settlement_walk` in `task_config.json`), to be judged in play.
- **Bare walls and floors do not count as built,** so an empty tower is home only once a door, a
  torch or a bed stands in or near it. Counting built blocks themselves needs an index of them.
- **The area is not drawn and cannot be painted,** unlike RimWorld's home area. It waits until
  something else needs it.

## Furniture

Found by the 2026-10-14 review (doc 177, parked by the owner) and the 2026-10-20 project
review (doc 254), and re-checked against the code on 2026-10-26.

### Removing floor furniture tries only the nearest side

- **What happens.** When the nearest side of a floor piece is walled off but another side
  is open, Uninstall backs off with "No route for eligible workers". Every Move starts
  with an uninstall, so Moves stall the same way.
- **Why.** `InstalledFurnitureComponent.nearest_stand_target` picks the nearest walkable
  side without a route check, and the executor walks to that one cell. The scheduler
  probes every side as a goal only for wall pieces and grid fences (`TaskScheduler`).
- **Fix direction.** Probe every walkable side of floor pieces too, and hand the proven
  stand to the executor. Cover Uninstall and Move.
- **Done when** a Log Stool at (45, 20, 40) whose nearest stand (44, 20, 40) is walled in
  is uninstalled from (45, 20, 39).

### Nightly fires left for later

- **Fix direction.** The nightly fires plan (2026-10-28) left four things for later. The
  rules are in doc 34 ("Nightly fires", "Bedtime fires"), doc 31 and doc 62:
  - **a lighting step:** setting the log in is the lighting itself; there is no separate
    action to light the fire;
  - **dark weather by day:** fires light only at dusk or at bedtime, never under a dark sky
    by day as Stonehearth's do. `FurnitureFires` follows `WorldClock.is_night()`; this would
    also read the day's weather (`WeatherManager.current_definition()`) and need a rule for
    when a fire lit by day goes out;
  - **torches** stay lit day and night and take no fuel; feeding them too is the owner's
    call;
  - **`FireLightingTest` in the job gate:** it runs only in the furniture area. Adding it
    makes the gate 57 tests, and the count CLAUDE.md gives changes with it.

### The hearth left for later

The hearth (doc 34, "The hearth"; doc 324) keeps its own fuel and burns by day. Not asked for, or
left out on purpose:
- **Dwarves gathering at it.** Stools already turn to a fire nearby; a hearth could draw idle
  dwarves in the evening, as the campfire does outdoors (doc 62 lists the firepit as Stonehearth's
  social anchor, for the tavern milestone).
- **A thought for where a meal is eaten.** Only sleep has warmth thoughts (doc 34, "Comfort and
  sleep thoughts"). The owner's remark was about eating at 7°C; a hall is warm now, but a cold one
  costs a diner nothing.
- **Charcoal,** and wood by kind: every log burns 12 hours, oak and pine alike.
- **A choice of fuel beyond the coal switch,** such as wood only from one store, or a least count
  of logs the colony keeps back before any go to a hearth.
- **Looks B and C** (`tmp/wall_hearth_20261124/looks.mjs`): the split boulder and the fire with a
  wood nook, drawn and not built.
- **A two-tall hearth.** The owner asked for two or three; three was built, since a recess two tall
  is no floor to the game (three clear blocks) and hides the fire from the play camera.
- **Its own sound.** It crackles with the campfire's loop, as the fire stone does.
- **Tuning:** 19,200 heat units, eight rough stones, 12 and 24 hours, four pieces and appeal 4 are
  first figures, unplayed.
- **`HearthFuelTest` in the job gate:** it runs only in the furniture area, like `FireLightingTest`.

---

## Rooms

### Room types left for later

Left out when the dining room, the pantry and the freezer came (2026-11-12; doc 34, "Room
types").

- **A storage zone set to food only** could count as a food store, so a larder kept on the
  floor would be a pantry too. Today only storage furniture that takes food counts (the food
  shelf): a zone takes every good until the player narrows it. It needs a rule for "food
  only" (the zone's categories and its item exceptions), a count of such zones by room when
  rooms are typed, and a signal from `StockpileManager` when zones or their filters change.
- **"Food only" is by order alone.** A cool room with a food shelf is a pantry whatever else
  stands in it, unless it fits a bed type or the dining room first. If a pantry should hold
  nothing but storage, give the types needs with a `most` of 0 and words for "take out".
- **Room types on the Rooms tool's outlines.** Every sealed room is green and a frozen one icy
  blue. A colour for each type with a legend above the dock (as the Appeal view's scale is)
  would show a colony's rooms at a glance.
- **More types:** a workshop (a career's bench), a storeroom (storage furniture that takes no
  food) and a cellar for aging (doc 42) when aging exists.
- **Seats at the table.** A dining room counts every seat in the room, so a stool by the wall
  or at the board game satisfies it. Counting stools on a dining table's guides would be
  stricter.

## Performance

### The first mined block after a load hitches once

- **What happens.** The first block mined after loading a save stalls the game once,
  for 0.4–0.6 s. Later blocks cost 15–30 ms. Before the 2026-10-21 stutter fix, one
  block in a run showed the same extra ~0.4 s (695 ms against ~280 ms for the others).
- **Measured** on a copy of the owner's save (49k edits, 5 dwarves), headless, with the
  clock paused, across three runs:
  - 47 ms inside `MiningDesignationController._mine_block_world`, then a 394 ms frame;
    the next five blocks took under 1 ms in the call and 15–29 ms per frame;
  - 68 ms in the call, then a 573 ms frame;
  - a 439 ms frame, then 16, 38, 17 and 19 ms.
- **Not the renderer.** The renderer's own work for that block took 16 ms, and its
  overview snapshot patch is negligible. The long frame comes from another system.
  Unchecked candidates: the first dropped item (model load), the first underground
  lighting or NavGrid update after a load, water, and cave discovery.
- **Reproduce** with the shader-slot review in its mining mode. The review and its
  launcher (`ShaderSlotReview.gd`, `RunShaderSlots.ps1`) were deleted in commit
  `b3a95478`: restore the review from git history and start it as doc 13, "Measuring
  performance", describes. Its report lists the mined blocks in order, and the first one
  carries the hitch.
- **Fix direction.** Profile that one frame to find the system doing first-time work,
  then do that work while the loading screen is still up.
- **Done when** the first mined block after a load costs about the same as the next
  ones.

### A season change spikes single frames

- **Observed, not pursued** (performance work is paused). A season change rebuilds the
  whole world's seasonal visuals in one go; single frames reached about 180 ms without
  surface details and about 194 ms with them. Thinning details would not remove it.
- **Fix direction**, if season changes become a playtest problem: profile trees,
  materials and the rebuild together, then spread the rebuild over several frames.

### Duck flight planning spikes a frame

- **Observed, not pursued** (performance work is paused; on 2026-10-15 the owner kept it
  recorded for later investigation). A duck that decides to fly (danger, drained water, a
  blocked flight or its relocation every 70–140 s) samples 24 random landing spots plus
  four nearby columns and sweeps flight arches for each in that one frame
  (`DuckAgent._try_flight`). A failed search repeats every 5 s. Duck processing peaked at
  about 15–17 ms in a frame in the 30-dwarf profile of 2026-10-15 (doc 197).
- **Fix direction**, if duck flights show up as a hitch in play: spread the search across
  frames with `DuckNavigation.begin_flight_path` / `advance_flight_path` under a small
  budget, as arrival preparation does (`DuckArrivalPreparation`), the duck carrying on
  until a path is ready. `DuckQueryReuseTest` compares duck states with a frozen copy that
  has only `flight_path`, so rework or retire it with the change.

### A long soak at 30 dwarves

- **Observed, not pursued** (performance work is paused; on 2026-10-15 the owner kept this
  as a later checkpoint). Every frame-time profile so far ran for a few minutes. In the
  2026-10-15 runs, 30-second frame means rose after a season change (13.8 → 15.0 ms at 5
  dwarves, 17.9 → 19.7 ms at 30) and engine memory grew a few MiB; runs that short can't
  tell a leak from world growth or noise.
- **A season at seven dwarves, twice** (2026-11-25, headless at double speed, 126 minutes each;
  `tmp/season_run_20261125/result.md` and `result_after.md`). Nothing was drawn, so these are the
  simulation's own.
  - *Memory.* In the first season the process grew from 0.9 GB after ten minutes to 3.1 GB at the
    end, 15 to 40 MB a minute for most of the run, while `MEMORY_STATIC` rose from 483 to 634 MB and
    objects from 50,600 to 56,300. The two days after a load grew the same way (0.76 to 1.15 GB in
    12 minutes). The second season, with no dwarf stranded (doc 325), grew alike: 0.9 GB after nine
    minutes and 3.0 GB at the end, `MEMORY_STATIC` from 484 to 604 MB with 658 at its most. So the
    strandings were not the cause. Cause not found; whether a drawn game grows so is not known.
    A lead from the eight days of 2026-11-26 (`tmp/season_run_20261125/machine_farhauls8.jsonl`):
    the process grew from 0.7 to 1.8 GB in steps of 40 to 200 MB at the autosave's five-minute
    beat (`SaveManager.AUTOSAVE_INTERVAL_SECONDS`), at seven of the nine autosaves and at the
    script's own save, while `MEMORY_STATIC` rose 81 MB over the whole run. Not followed.
  - *Slow frames.* In the first season 501 of 449,851 frames took over 100 ms, the worst 678 ms: one
    on day 1, 32 to 42 a day on days 16 to 21. Day by day the count followed the dwarf-hours spent
    stranded a long walk from the hall (correlation 0.92). One `NavGrid.find_path` from there to the
    hall takes 77 to 80 ms in a frame. The 25 autosaves are among them. In the second season 476
    frames did, the worst 242 ms, and they followed the bedtime fetches given up: a tired dwarf
    walked a long way for its fire's log and gave it up. That fault was fixed on 2026-11-26 (a
    tired dwarf whose fire has no fuel within a 64-block walk goes to bed with the fire cold; doc
    34, "Bedtime fires"), and the eight days played after it had 21 frames over 100 ms, the
    worst 187 ms, against 66 in that season's first eight days.
- **Fix direction.** Run 30–60 minutes at normal speed on a copied mature save with 30
  dwarves, through autosaves, arrivals and a season change, recording frame times, engine
  memory, node and resource counts and job progress. Start from
  `tools/performance/LongSessionBenchmark.gd` (started as doc 13, "Measuring performance",
  describes), whose triggers
  squeeze a save, a midnight, arrivals and a season change into the first few minutes.
  First fix its `arrival_finished` handler (`LongSessionBenchmark.gd:90`): a
  three-argument lambda on a signal that now has four. Method: doc 13, "Measuring
  performance".
- **Done when** the run shows no unexplained growth in frame time or memory, or the cause
  of any growth is found.

### Far hauls still wait on searches

- **What was fixed** (2026-11-26, doc 326). In a scripted spring at the starter settlement, wood
  felled 160 to 212 steps from the store was not carried in and every free dwarf stood held for
  planning. A long way is now kept and ridden, long searches take turns, and "no way" is
  remembered (doc 32, "Known ways"; doc 31, "Far hauls"). In the same eight days played again, 95
  logs reached the stores against 30, 9 lay out at the end against 74, the nightly fires were
  alight at 96% of the night looks against 53%, the hall ended at 17.8°C against 9.8°C, and no
  fetch was given up for want of a way against 14. The two runs print side by side with
  `python3 tmp/season_run_20261125/compare.py season3 farhauls8 --hours=192`.
- **What is left.**
  - *Three waits measured on 2026-10-30 in the owner's save, and not since.* The route back to
    storage was searched once per pickup stand. A crowd at the stockpile searched one route per
    dwarf, so with 20 or more idle dwarves heading for the same far loads the wait grew with the
    crowd. Resuming a very long finished search (towards the 24,000-node limit) copied it whole,
    about 8 ms once, when its load was claimed first (`NavGrid.reopen_search`). A kept way now
    serves the way back and the next dwarf's way out for a few hundred cells each (doc 32,
    "Known ways"), so measure before working on any of the three.
  - *The walk home has not been seen in the real settlement.* The holds that stopped it are gone:
    dwarves stood beyond the settlement on a day-11 save are held at 23 to 36 of 151 looks,
    against 130 to 150. But in both probes each was given work within half a minute
    (`tmp/season_run_20261125/homeprobe_farhauls1.log`, `homeprobe_farhauls_nohauls.log`), and in
    the eight days no dwarf stood idle out there long enough to set off. It runs in
    `DwarfLongWayTest` only.
- **Fix direction.** Measure first, in the owner's save with a crowd of 20 or more idle dwarves
  and far loads: `python3 tmp/far_hauls_20261126/run.py <label> <save.json> Watch.gd --seconds=300`
  gives hauls given and done, cells opened, holds and ways ridden in ten-second rows.
  `HaulingFarLoadsTest` (hauling area) counts the wait in scheduler wakes: its first dwarf is sent
  at wake 78 and all three by 208. For the walk home a colony with no work to give is needed: a
  dwarf set down beyond home ground with the job list empty.
- **Done when** that watch shows no wait growing with the crowd, and a free dwarf stood beyond
  the settlement with no work on offer walks home in the real settlement
  (`python3 tmp/season_run_20261125/homeprobe.py <label> <save.json>`).

### Jobs out of reach are found by searching

- **What happens.** A job nobody can walk to, such as a bush or a tree across a river, is found
  out of reach only by a search that runs to the jobs' ceiling of 24,000 cells
  (`supervision.maximum_search_nodes`). Since 2026-11-26 (doc 326; doc 32, "No way found,
  remembered") the answer is kept for a minute for every dwarf on the ground it covered and for
  goals within 32 blocks, and such a job holds nobody for planning. What is left:
  - one search of 24,000 cells a minute for each group of such jobs, while dwarves are free;
  - a guess: for that minute a goal beside one out of reach is taken as out of reach too, though
    a search of its own might have reached it.
- **Fix direction.** A map of connected ground, kept by chunk, answers "can this be reached at
  all" exactly and at once, with no search. It is the larger piece of work, which is why the far
  hauls' fix of 2026-11-26 remembered answers instead (doc 32, "No way found, remembered").
- **Done when** a job out of reach costs no search after its first, and a goal beside it that
  can be reached is not passed over.

---

## Rendering

### Lit-shader per-object slots (8,192 cap)

Owner decision 2026-10-21: log the proper fix and leave `buffer_size` unchanged
(the 2026-10-20 project review, doc 254, §4.3).

- **Limit.** `scripts/shaders/underground_lighting_common.gdshaderinc` declares three
  `instance uniform`s (`actor_sky_access`, `doorway_light_plane`, `doorway_light_span`).
  Every mesh whose shader includes it reserves a 16-slot block of the global shader
  buffer, used or not. `project.godot` sets
  `rendering/limits/global_shader_variables/buffer_size=131072`, which is 8,192 objects.
  Past that, Godot logs "Too many instances using shader instance variables" and the
  extra meshes render black. At the old 4,096 default, a benchmark with the full forest,
  24 dwarves, wildlife and 48 furniture pieces turned some dwarf parts black
  ([24](../20_player_interface/24_world_rendering.md)). Doubling the buffer only moved
  the limit.
- **Measured** on a copy of the owner's save (5 dwarves, 2026-10-20): 4,147 of 8,192 (51%).
  - By system: surface details 2,175, terrain renderer 1,191, wildlife 543, item drops 98,
    furniture 80, dwarves 60.
  - The per-column cavity and built-block meshes (2026-10-21) add one slot per 16×16
    column that has them: +54 at that save's slice (4,201 in all), about +100 with the
    slice off.
  - Most slots go to plants and animals. Each dwarf takes about 12, so 30 dwarves add
    about 300.
- **Proper fix.** Only actors (`actor_sky_access`) and door meshes (`doorway_light_*`)
  read these values. Move the `instance uniform`s into an actor/door-only variant of
  the include, so terrain, plants, props and items reserve no slots. Doors keep their
  values per instance, so cached door materials stay shared across rotations
  (`UndergroundLighting.bind_door_tree`).
- **Fallback.** Raising `buffer_size` lifts the cap at 16 bytes of GPU memory per slot.
  It changes a rendering setting, so it needs the owner's OK.
- **Count** with the shader-slot review (`ShaderSlotReview.gd`, deleted in commit
  `b3a95478`; restore it from git history) on a copy of a save in a throwaway profile. The
  report gives users, the cap and a per-system breakdown.
- **Done when** a slot count over a large save shows only actors and doors reserving
  slots, and dwarves, animals and doorways light exactly as before.

### Sliced lights ignore furniture above the cut

Left open when doc 287 was accepted (2026-10-30); not seen in play.

- **What happens.** While the slice cuts a torch away, its light burns on and the rock above
  the cut still stops it, but furniture above the cut casts no shadow. A closed door above
  the cut no longer stops the light, so it could pass that doorway and reach a shown floor
  beyond, if one lies low enough.
- **Why.** `SliceLightOccluders` keeps only terrain in the shadows, and the slice hides
  furniture through `node.visible`. A hidden node casts nothing (doc 24, "Sliced lights").
- **Fix direction.** While a light is lifted, keep the shadow proxies of hidden doors in its
  reach casting, or add installed doors' boxes to the shadow rock.
- **Done when** a closed door above the cut stops a sliced torch's light as it does with the
  slice off, and nothing else changes for pieces the slice shows.

### The lowland river's head rises

Not seen in play. That the river stands still near its lake is settled: the owner saw it as clear
water on 2026-11-27 and found it fine (doc 33, "A long flat reach carries almost no current").

- **What may happen.** Measured 2026-11-22 in seed 2637052590. A river that crosses a wide plain
  runs hundreds of columns on one flat bed (885 there), and the solver, which equalizes neighbouring
  columns like diffusion, carries almost no current along it, so the spring's water piles up at the
  reach's head. The head rose 0.23 block in 20 minutes of water time. At that pace it reaches its
  banks and spills after an hour or more, but that is extrapolated from twenty minutes, not watched:
  the rise may slow as the water's slope steepens.
- **Fix direction.** Watch it first: some hours of water time in a new world, reading the head's
  level against its banks (`tmp/water_flow_20261122/Long.gd`, scratch, ran twenty minutes at speed
  8). Only if it spills, either grade the lowland bed in steps of a block (falls and steps carry
  water), or let a flat reach conduct faster (a larger `level_reach` or conductance for reaches over
  a given length), measured against the water area's tests and the tick cost.
- **Done when** the head of a long flat reach is seen to stay within its banks over some hours of
  water time, or is made to.

### Clear water left for later

Clear water was built on 2026-11-26 on the owner's three calls (doc 33, "Clear water"). The owner
looked the same day: "Water looks good", "Depth, clarity look good". The falls read as a thin
line and were given a body the same day (doc 33, "Falls"). On 2026-11-27 the owner found the
lowland river that stands still near its lake fine as clear water, the question clear water had left.

- **Shade.** Clear water in a cast shadow is much darker than painted water was, because the bed
  in shadow is near black, and a shadow falls twice, on the surface and on the bed. The owner's
  look raised nothing about it. If it comes up: make water more solid where its surface is in
  shadow, or lift the shade of ground that lies under water.
- **The falls' body in motion.** I checked it by still pictures only. The owner saw the falls
  in play twice on 2026-11-27 ("the waterfall is better", "huge improvement") and raised
  nothing about the white on a crest, which shows as short bars that come and go. If it is
  ever found to flicker, slow the crest's dashes or leave the crest one even tone
  (`water_surface.gdshaderinc`, `crest`). How far a body stands out is `fall_body` and
  `fall_body_share` in `water.json`.
- **A fall's whole drop (2026-11-27), what is left.** The owner played it that morning: "huge
  improvement" (doc 33, "A fall covers its whole drop"). None of these was raised:
  - Two bodies that meet at the corner of a ledge do not join: each ends square, so a notch
    as wide as a body stands out is left between them. Joining them needs `_body` to know
    the side next to it at each end.
  - A wash is still water with the foam of a fall's foot. It could run toward its own drop
    if it carried the current of the water that feeds it.
  - A cliff with more than three dry steps leaves the lowest ones dry (`WASH_LEDGES`).
  - Finding the washes added 0.4 ms to a water tile's capture on the main thread (1.3 ms
    against 0.9). A table of each column's lowest floor would let the capture skip water with
    no lower ground beside it. Performance work is paused: build it only on a hitch.
  - The capture script is `tmp/waterfall_fill_20261127/Fill.gd`, run through `shoot.py`
    beside it over a copy of the owner's quicksave of that morning (scratch): the fall on
    the upper river at x 675, z 363 to 365, with `--probe=` for the ground and the water
    round a place and `--time=` for a tile's capture now and as of the last commit.
- **Deep water as a solid mesh.** Measured at 7680 × 2160, a lake filling the screen takes 8.6 ms
  of GPU time against 5.7 painted, and the colony's river 6.7 against 6.1. Water four blocks
  deep or more is wholly solid, so those columns could be a second, solid surface of the tile,
  which is not shaded twice. It needs the builder to split a tile's quads and a margin from
  banks. Performance work is paused: build it only on a hitch the owner sees.
- **Not photographed:** the fishing float on a bite, a flooded plant, a good on the bed and a
  dam's wet face (each is the stone's and the duck's hull's case, which were); zones, furniture
  ghosts and mining marks over water (the build plan's kind of material, which was); snow,
  cave pools, the widest zoom, anti-aliasing and a render scale under 1.
- **The capture script** is `tmp/play_hour_20261126/see_through/Built.gd`, run through
  `run_built.py` beside it (scratch): each view in each dress, and `--measure` for the cost.
  `tmp/waterfall_body_20261126/shoot.py` runs it over nine views of the settlement's two falls.

### The river runs in bursts

- **Cause.** Found 2026-11-20: the solver moves a river's water in bursts. In the owner's
  colony the reach from the big fall to the crossing records a strong current for three or four
  seconds, then none until the next, every eleven seconds, all along the reach at once. The
  likely cause is the solver's bounded queue (384 cells a tick, `simulation.max_cells_per_tick`
  in `data/world_gen/water.json`) coming round to a reach once a cycle; it was not traced, and
  the solver was not touched.
- **What shows.** The drawn current hides it by averaging over 24 water seconds (doc 33, "The
  current that is drawn"; `WaterSurfaceMotion.STEADY_SECONDS`), so a current that stops is drawn
  for about a minute more. The river's voice still follows the measured current (its gain eases
  over 0.7 s), so it may swell every eleven seconds. Nobody has listened for it.
- **Fix direction.** Trace the cycle in the solver's queue. If a reach can be served every tick
  inside the tick's budget, the average can shorten and the voice steadies; else give
  `WaterSound` the steady current too.

### Painted water left for later

Painted water is step one of the owner's pick (doc 314, 2026-11-20; doc 33, "Voxel
presentation"). The owner looked twice in play (2026-11-22 and 23); both rounds of fixes are
unplayed.

- **Tuning with the owner:** how busy the river is, how white the falls, the seven colours
  (`rendering` in `data/world_gen/water.json`).
- **Not looked at:** ducks on the new water, and the water at the widest zoom.
- **Not measured:** the shader's extra work for each water pixel since the shallows of
  2026-11-23.

### Weather looks left for later

- **Idea.** Left out when rain and snow were redrawn (doc 291, 2026-11-01):
  - snow cover on open ground (its planned rates are in doc 24, "Planned weather effects") and
    wet-looking ground in rain;
  - cloud shadows drifting over the ground, so cloudy days read from the RTS angle: the sky is
    almost never on screen at the default pitch;
  - wind: the drops' `slant` always leans toward −X, and nothing sways trees or grass in a storm.
- **Fix direction.** Snow cover and wet ground can start from the landing map the precipitation
  already keeps, the top solid block and any water in each column (doc 24, "Drops land on what
  is really there"). Wind needs a direction in the weather data that the drops and the foliage
  both read.

---

## UI

### The fonts' licences are not in the export yet

- **Fix direction.** The SIL Open Font License asks that each font's licence travel with
  it. Add `assets/ui/fonts/*.txt` to the Windows export's non-resource files (Project →
  Export → Resources), an export setting the owner keeps. The fonts and their licences are
  in doc 23, "Type".

### The Sky Dial's forecast

- **Idea.** Stonehearth's clock shows the next days' weather. The Sky Dial's plate could
  show tomorrow's and the next day's as small pictures from the dial's own pieces (a
  sun, a cloud, a storm cloud). The forecast was drawn as plate iii in doc 272 and left
  for later (owner, 2026-10-26).
- **Fix direction.**
  - The weather draws each day from one saved stream (`WeatherManager`), so the next days
    can be read exactly by drawing ahead on a copy of the stream, without moving it.
  - Weather changes play since doc 309: on a day of rain or storm every open field is damp, so
    crops grow a quarter faster and pumpkins grow at all. The forecast would now tell the
    player something to act on.
  - The dial's plate is in doc 23, "The Sky Dial".

### Choosing keys

- **Idea.** Settings' Controls tab lists the keys but cannot change them; choosing keys
  was left for later (owner, 2026-10-25), and again for much later on 2026-10-26.
- **Fix direction.**
  - Most keys are input actions in `project.godot`, matched by the key's place on the
    keyboard (doc 23, "Keys"). Hover cards read their keys from the input map, so a
    rebound key shows everywhere.
  - The tools' letter keys became input actions on 2026-11-16 (R, Q and E, Tab and F:
    `tool_rotate`, `tool_material_previous` and `tool_material_next`, `tool_shape_next`,
    `tool_toggle`). Still fixed in code: the mouse, and the tools' Shift, Alt and Ctrl with the
    wheel or a drag, such as Alt + wheel (height) and Shift + wheel (door width) in the
    construction tools.
  - The tool bar still names keys as words ("Key names typed as words on the tool bar", under
    Code health).
  - Rebinding needs a way to pick a key per action in the Controls tab, with a clash
    warning.
  - The choices are saved in the player's settings in `user://`, never in the save.

### Named saves' later ideas

- **Idea.** Two pieces were left for later when Save as… was planned and built (doc 274,
  2026-10-26):
  - renaming a save from the Load page;
  - a picture of the colony on each save. For the title, the owner chose painted art over
    the colony as the save left it (2026-10-25).
- **Fix direction.**
  - A save's name is kept inside its file (`save_name`, doc 13), so Rename means writing
    the whole file again, about 12 MB for a 5-dwarf colony. Do it on the save worker, as
    Blueprints' Rename moves its file (doc 23, "Copy and Blueprints").
  - A picture would be taken when the save is written, beside the file, as Blueprints keep
    theirs.

### The item stamper's later ideas

- **Idea.** The DEV item stamper's first plan had two more pieces, left out of the
  accepted design (owner, 2026-10-25):
  - a short list of recent items to stamp again;
  - stamping furniture already installed, through the normal placement rules.
- **Fix direction.** Both belong to the stamper's window (doc 23, "The item stamper"),
  behind the DEV switch.

### DEV windows still build their own chrome

- **Fix direction.** Move the block inspector (`scripts/components/BlockInspector.gd`)
  and World Build (`DebugLoadingOverlay.gd`) onto `UIWindowManager`, then reword the
  comment above `DockUI._toggle_window` (`scripts/ui/DockUI.gd:667-670`) that says they
  "stay overlay-toggles until their doc 24 Phase U2 migrations land".

### Video settings left for later

- **Fix direction.** The approved Settings concept (2026-10-24) left three video settings
  for later: brightness, a Screen choice for two or more screens, and FSR 2 for Render
  scale. FSR 2 is temporal, so check it against moving dwarves and water first. Each is a
  setting in `data/video/video_settings.json`, which the Video tab builds its rows from,
  with its own case in `VideoSettings._apply()` (doc 23, the Settings page).

### Events left for later

- **Fix direction.** The approved Events concept (2026-10-24) left four things for later:
  - **critical entries in red,** for deaths and invaders, once something produces them
    (doc 52). They need a kind in `data/events/event_log.json`, a tone beside the
    warning's rust in toasts, the Events cards and the bell, and a place in the pinned
    order;
  - **entries that ask for a decision,** such as traders and migrants (doc 51);
  - **filters,** if the log grows busy;
  - **a sound** for new entries.
- The log, its toasts, the window and the bell are in doc 23, "Toasts and the event log".

### A third game speed

- **Idea.** A 3× speed was discussed with the shorter days (2026-10-29) and not added: the
  player has 1× and 2× (`play` and `fast` in `data/ui/time_slice.json`, keys 1 and 2). Other
  colony sims stop at 3× to 7×.
- **Fix direction.** A 3× button beside 2× under the Sky Dial, with its own input action,
  through `WorldClock.set_speed`. Check that a 30-dwarf colony keeps up at 3×.

---

## World start

### Bounded start presentation (optional)

- **Idea.** Before play, frame the camera and fog on the settlement anchor with no
  simulation running. Open question: just frame the existing ~5 s full boot, or
  generate a bounded area.

### Fog of war around the anchor

- **Idea.** Reveal the area around the settlement anchor and fog the rest.
  `TerrainTileMesher.SLICE_CUT_DIM` (slice-cut floor dimming) is meant to fold into that
  fog multiply and be removed.

### Starting wildlife can spawn inside tree trunks

- **What happens.** In a new world, a starting animal can be placed in a cell that a tree
  trunk claims a moment later. Which cells count as free also depends on how fast the
  forest loads. Found by the 2026-10-20 project review (doc 254); re-checked on
  2026-10-26.
- **Why.** `WildlifeManager._process` places the starting population once the maps and
  ground details are ready, but whole-map trunks register their occupancy over several
  later frames (`SurfaceFloraSpawner`, `spawn_budget_per_frame`). `arrival_ready()`
  already waits for the forest (`flora.get_spawn_stats()`: something loaded, nothing
  pending); `initialize_population()` doesn't.
- **Fix direction.** Gate `initialize_population()` on the same forest check.
- **Done when** no starting animal overlaps a trunk, and the same seed places them the
  same way however long the forest takes.

---

## World / caves

Principle for all of these: ordinary tunnelling must stay a viable way to build a
colony. A cave is a choice, not what makes a seed work. Rules for the current caves are
in [43 §Cave discovery](../40_economy_colony/43_mining_materials.md#cave-discovery).

### Cliff passes left for later

The passes are built (2026-11-22); their rules are in
[43, "Cliff passes"](../40_economy_colony/43_mining_materials.md#cliff-passes).

- **Arrivals that walk in.** Merchants, travelers and invaders entering at the map's edge and
  walking the passes (doc 51). An entry node must stand in the walking area the colony is in.
- **The trade road,** if it becomes the marked way through the passes to the flag.
- **Wider and deeper treads.** A pass carries dwarves and rabbits. A deer needs level footing
  two columns square and a wolf four, and a cart or a large invader would need the same. Only
  the width is a dial (`floor_width` in `data/world_gen/passes.json`). A tread's depth is fixed
  in code, one block up a column (`PassLayout._cut`), so deeper treads are code first. Either
  changes the ground a seed makes, so saves end again. The owner keeps the passes as they are
  for now (2026-11-26, R1 a and R2 a), until visitors, invaders and the trade road are designed.
- **A pass onto the summit.** The summit stays whole and is reached by ladder.
- **Lowland behind water.** In 4 of 160 seeds one pocket of lowland (404 to 1,094 columns) is
  cut off by the lake or the river, and no pass can reach it. Nothing is planned for it.
- **Far work.** With the shelves joined, a dwarf can reach a job a long walk away. The season
  runs of 2026-11-25 and 26 met it at the starter settlement (work at the cliff's foot, 189
  steps from the hall's door), and far work is now given out on proven and kept ways (doc 31,
  "Proven routes" and "Far hauls"; doc 32, "Known ways"). What is left of it is under "Long
  hauls are given to dwarves about to eat or sleep" (Dwarves) and "Far hauls still wait on
  searches" (Performance).
- **A mark for passes on a map,** when there is a map.

### Multi-seed cave playtest (deferred)

- **Idea.** A visual and playable pass across several seeds: chamber shape, size,
  spacing, depth and the effort to reach them. Tune from play before adding any of the
  rewards or risks below.

### Cave content and structure

- **Pools, springs and irrigation.** Needs fluid containment, saturation, drainage and
  flooding first; never connect live lakes blindly.
- **Fungi and cave plants.** The farming loop exists (doc 309; doc 42, "Fields"), but a field
  needs the open sky today. The ground is there: cave soil is mined whole and laid again with
  Build (2026-11-23, doc 43). Still needed: water underground, light, art and placement
  ("Farming left for later", Underground crops).
- **Ruins and signs of earlier inhabitants.** Needs discovery content, item uses and
  placement that keeps the space usable.
- **Inhabitants and hazards.** Needs combat/hazard systems, readable warnings and
  counterplay, with no unavoidable early punishment.
- **Multiple levels and shafts.** Needs stairs or ramps, worker reachability,
  floor/ceiling integrity and a usable slice view.
- **Cave specialisations.** Measure ore left after carving, exposed veins and access
  cost before giving regions distinct reasons to explore.
- **Progressive discovery.** Line-of-sight or dwarf exploration, partial reveal
  rendering and saving, beyond the first wall breach.
- **Logistics.** Playtest whether adapting a cave (travel, hauling, light, doors,
  sealing, temperature) beats digging custom rooms.

---

## Surface details

- **Reed/fiber crafting.** Reeds can only be cleared today and yield nothing.
- **Reed regrowth and shallow-water reeds.** Reeds grow only on dry banks near the
  waterline; nothing regrows or roots underwater.
- **Alpine/snow species and cave flora.** No species is designed for high summits or
  caves yet.
- **The blueberry cutting still asks for rocky ground.** Its description says "Plant it
  on rocky high-ground soil for best results" (`base:item:blueberry_cutting` in
  `data/items/items.json`). Since 2026-10-09 (doc 85) cultivated blueberries
  need grass, dirt or soil (`wild.transplant.ground_kinds`), bare rock is refused, and
  neither height nor soil changes growth. Reword it like the elderberry cutting's ("Root
  it in surface soil to grow a new bush"), and check the strawberry cutting's "good
  surface soil" and the unused hops and grape cuttings with it.

---

## Forestry

- **Wild tree growth and regrowth.** Wild trees keep their generated growth stage: wild
  saplings never grow and felled wild trees never come back. Only planted trees grow (doc 42,
  "Planting Seeds"). A sapling, wild or planted, floats if the ground under it is mined.
  - *What that costs a colony,* measured at the starter settlement on 2026-11-26 (eight game
    days by script, doc 326): seven dwarves with ten bedroom fires and the hearth burn 12 to 14
    logs a day. Of the 26 grown trees within 80 blocks each way of the flag a dwarf can walk to
    thirteen, 106 logs: all were felled in the first two days and their logs last about twelve.
    The other thirteen, 98 logs, are across the river, where the settlement has had a crossing
    since the same day. The owner's answer of the same day (R18 a) is planting: a felled tree
    now always gives seed, so a stand can be grown where the wood is burnt (doc 42, "Planting
    Seeds"). Not played: whether a player finds planting by themselves, and what a planted wood
    of the right size is.
- **Forestry Zone and Clear Stumps.** Planned dock actions; neither is in
  `data/ui/dock.json`, and there are no persistent stump objects.

### Tree planting's open picks

Left open when tree planting was retired (2026-11-02); the rules are in doc 42, "Planting
Seeds".

- **Growth speed.** Every species reaches ancient in its first spring: planted on spring's
  first day, a pine is ancient by day 6, a juniper by day 8, an apple by day 10 and an oak by
  day 16. Slower, if planting should feel like a long investment, as the oak's JSON calls it.
  Since 2026-11-26 a felled mature tree always gives one seed and an ancient one two (the
  owner's R18 a: planting pays for itself), so these days now pace a planted wood: a pine
  planted on spring's first day is ancient by day 6 and gives 10 logs and 2 cones.
- **Fix direction.** Growth speed is the owner's pick and data only:
  `stages.*.growth_duration_days` in `data/flora/*_tree.json`. Wild trees don't grow, so the
  growth days change only planted trees.

---

## Construction

Build, Shapes, Copy and Blueprints were built on 2026-10-26 (doc 23, from "Build" to "Copy
and Blueprints"; changelog, doc 273). What follows keeps Deepdraft's per-voxel model: tools
only create ordinary block plans, every block is built and mined on its own, and nothing
becomes a building object (the weak spot of Stonehearth's building editor).

- **Dig and build.** Placing a blueprint also orders the mining of the rock in its way, for
  rooms cut into the mountain. Today that rock shows in rust and its blocks are left out.
  Build's Replace (doc 285) already plans solid blocks and swaps each in one job; a blueprint
  block in rock could be one of those.
- **Replace in Shapes and blueprints** (doc 285): Shapes could take Build's Replace switch,
  for paths and borders inlaid in a floor.
- **Replace's smaller pieces** (doc 285): turning a log in place (today a log of the same wood
  counts as a match, so Replace leaves it), and a picture of its own for the block panel's
  Replace… action, which uses Build's.
- **Furniture in blueprints,** kept as placement plans that wait for their items.
- **To the ceiling.** Walls raised to the rock above, so a room built in a cavern seals.
- **Roofs and other shapes,** only if homes outside the mountain come.
- **Copy inside Blueprints,** if the shelf feels long: Copy can move into the Blueprints
  window. The owner chose two shelf entries on 2026-10-26.
- **Building vision (pencilled in).** Only if Deepdraft gets homes outside the mountain,
  which is undecided: a view toggle that lowers or hides constructed walls and roofs so
  the player can see inside. Underground rooms already have the slice and X-ray's Flat
  mode.
- **Stonehearth's building editor, for reference** (the owner's screenshots,
  `tmp/ui_review_20261023/stonehearth/05_*`). Its shape palette and saved templates are
  built as Shapes and Blueprints; its storey stepper is not, and could come with roofs or
  dig and build. What was not taken is in doc 23 (Construction).

### Other stones and thinner walls

- **What happens.** Build (doc 23) places full blocks of stone, dirt, grass and logs. A
  stone block is always the natural rock of its layer, and nothing is thinner than a
  block.
- **Why.** The owner left other stone and finer geometry for later (2026-10-12, doc 127).
  Logs replaced the planked wood block on 2026-10-26 (doc 275).
- **Fix direction.**
  - Another stone is a kind in `data/construction/blocks.json` with `tool: build`, its
    `item_key`, `block_key`, `cost` and `type_label`. Listed under stone's `kinds` in
    `data/construction/materials.json`, it joins Stone's menu (doc 275).
  - A thinner wall fills cleared space and never covers kept natural terrain; wall
    finishes such as panelling and facing stay out (doc 43, "Built blocks").
- **Done when** the owner's first chosen stone or thin wall plans, stages its material,
  builds, mines and saves like a block.

### Build textures by progression

- **Planned, then held (2026-11-01):** doc 293 proposed dressed stone and planks as the first
  two textures, made by the Stonemason and the Carpenter. Dressed stone joins Stone's menu
  beside native stone and a planked block joins Wood's menu in each wood; each costs one of its
  good and gives it back when mined, and both work with Replace (doc 285), so a dug room's walls
  and floor are dressed in one drag. Each face of them a room shows, floor, walls and ceiling
  alike, adds a little appeal: a 7 × 7 bedroom dressed on its floor and walls shows about 160
  faces and gains about 5. The owner held them until the dwarves have iron tools ("let's hold
  off on these, they look too advanced"); the goods wait with "The Stonemason and the Carpenter
  left for later" (Dwarves).
- **What happens.** Each of Build's materials has one look. The plank and stone floors,
  the only finer looks, were removed on 2026-10-26: every block is a whole cell, so a
  floor is just a block a dwarf stands on, and a floor block could always be stacked into
  a wall (doc 12, "No separate floor blocks").
- **Why.** The owner plans a texture choice under a Build material (stone first) that
  grows with the colony's progression, in place of separate floor tools (owner,
  2026-10-26).
- **Fix direction.** Decisions from the 2026-10-26 review:
  - **Cost or look.** Recommended: each texture costs the good that makes it (dressed
    stone from the Stonemason, planks from the Carpenter), and rough stone stays the
    cheap default. Build's Stone and Wood menus (doc 275) are where new types join, a
    planked block among Wood's beside the logs. A free cosmetic unlock needs its own
    unlock rule. Either way, show locked textures greyed with what unlocks them.
  - **Identity.** Each texture is its own block key, like `base:construction:wood:<log>`,
    never a look the renderer adds (Hard Rule 9; saves store keys). Decide what mining one
    gives back.
  - **Rendering.** A built block is a colour plus its kind's appearance profile, and the
    vertex alpha holds profile ids 1–7, five of them taken (`appearance_profiles.json`).
    Several textures need that packing widened, or authored pieces as built logs have
    (`BuiltLogs`, doc 24).
  - **Appeal.** Let the finished blocks a room shows, floor and walls alike, add appeal,
    so whether a block is "a floor" or "a wall" never matters.
  - **Blueprints** store blocks by material; they need the texture too, and a rule for a
    blueprint whose texture the colony has not unlocked.
- **Done when** the owner's first chosen texture can be picked in Build, costs its good,
  builds, mines and saves like a block, and shows its own look.

### Built logs left for later

- **Fix direction.** The logs plan (2026-10-26) left four things for later. The rules are in
  doc 23 ("Build", "Shapes", "Copy and Blueprints") and doc 24 ("Built logs"):
  - **joints between lying logs and upright posts:** a lying log against an upright one just
    ends;
  - **a Crossed corners switch** for a hollow rectangle of logs: each side runs one block
    past the corner, so every corner is a +, as on the owner's Pokopia reference cabin.
    Today a hollow rectangle's corners are L joints;
  - **choosing the wood when placing a blueprint:** each log keeps the wood it was copied
    in;
  - **ghost logs for pending plans and a blueprint's placing ghost,** which show cubes. Only
    a Build or Shapes drag draws them (`BuiltLogs.ghost`).

### Builders reach only 5 blocks up

- **What happens.** A builder works only from floors at most 5 blocks below a block (doc 31,
  "Reach"), and nothing lifts it higher. On flat ground the owner's Blueprint 7, an 11-tall oak
  cabin with a grass roof, builds 188 of its 367 blocks; everything on layers 6 to 11 needs DEV:
  Finish construction. A Shapes stair flight longer than 8 steps leaves holes at layers 6 and
  up, and its plan stays on "No construction access".
- **The owner's pick (2026-11-09):** the reach stays at 5: "dwarves reaching 5 blocks is good, I
  don't think we should make it higher or lower". `reach_up` is not to change.
- **Fix direction.** Unscheduled. The builder-reach study (`tmp/builder_reach_20261027/README.md`,
  "Options" and "Recommendation") recommends:
  - first, marking the blocks no floor reaches in Place, Build and Shapes, counting them on the
    tag and naming them on the plan's panel;
  - then automatic scaffolding, as its own milestone: towers the plan puts up beside such
    blocks, builds first and takes down when done;
  - not raising `reach_up`: the cabin still fails at 11, and the hammer pose can't strike
    higher.
- **Done when** Blueprint 7 (a copy is `tmp/builder_reach_20261027/blueprint_7.json`), placed
  on flat ground, is finished by dwarves without DEV.

### Smaller construction leftovers

- **The Blueprints card and the placing tag count a shared good twice.** They list each
  construction kind against the stock (`BlueprintLibrary.goods` groups by kind and wood), so the
  Garden terrace shows "24 soil" for its dirt and again for its grass, against the same soil, and
  can miss a shortage. The plan's crate counts right. Count each good once.
- **A plan that starts high can find no crate site.** The crate search looks only 2 blocks up or
  down from the floor under the plan's lowest block (doc 31), so a Build or Shapes plan such as a
  slab off a ledge can stay on "No delivery access". It could search from a floor a builder can
  stand on, as a Replace plan does (`ConstructionController._replace_origin`).
- **More builders for a big project.** One builder works each plan (the owner's pick,
  2026-10-27: in a building the second material mostly waits on the first, so a second builder
  would rarely have work). More can follow if play shows big plans slow.

---

## Storage

- **More storage furniture.** The tool rack and the raw materials crate came first (doc 294;
  doc 31, "Storage priority and storage furniture"). Still to come, each with its own `storage`
  block and under the owner's container rule (doc 23, "The storage window"): barrels and chests
  for food and drink, shelves, and a valuables chest or vault, which is where raw gems go (the
  crate leaves them out). The food shelf came next (doc 299; doc 42, "Spoilage"). A planked shelf would
  come with the iron saw (doc 44), and a shelf for drink or seeds wasn't asked for: nothing makes drink
  yet.

### Haul claims are still filed under stacks

- **What is left of the freeze** (fixed 2026-11-25, doc 325; doc 13, "Freed keys"). A pull's
  `deposits`, `picked` and a fruit haul's `paths` are keyed by the loose item nodes claimed, and a
  node's key outlives it. Nothing loops over them key by key any more, but two freed stacks that had
  one address are one key to a lookup: `skip_item` on a stack that has gone could release the claim
  of a stack already in the basket, and the basket would then be dropped at the store. Not seen.
- **Fix direction.** Key the three by `get_instance_id()` and keep the node beside the claim.

### The finished goods pallet's later goods

- **Built with packed furniture** (doc 296, 2026-11-02): one piece to each of its four quarters.
- **Metal goods joined it** (2026-11-12): copper bars, three to a quarter
  (`per_slot_of` in its `storage`). Copper fittings, which it also took, left the game on
  2026-11-13.
- **Planks joined it** (2026-11-13, doc 308), four to a quarter.
- **Still to come.** Its first plan was "a Finished Goods pallets for metal bars, refined stones,
  planks, etc..." (owner, 2026-11-02). Refined stone waits for the Stonemason's turn (doc 44).
  With it, add its storage category (a `stockpile_*` tag, with its entry in
  `data/ui/storage_filters.json` and in `StockpileZoneComponent.DEFAULT_FILTER_TAGS`), add the
  tag to the pallet's `accepts`, and give it its number to a quarter in `per_slot_of`.
- **A quarter shows one of its goods,** however many it holds, as the crate's quarters do.
  Three bars could lie stacked on it.
- **A pallet placed before a new kind of good joins it keeps its saved choice of goods.** The
  owner's pallets of before 2026-11-12 take furniture only until All is pressed in their
  storage windows. A container could remember what it leaves out instead of what it takes, so
  that new kinds start accepted.

### Storage furniture's small leftovers

- **The storage window is tall for a tool rack.** It keeps the zones' body height
  (`StorageInspectorPanel`), so the rack's five tool pictures sit at the top of a mostly empty
  grid. Furniture may want a shorter body.
- **A crate's quarter shows one good,** whether it holds one or three. A heap would need smaller
  goods or a pile model: a good is 12 cells wide, and a quarter is 12 inside.
- **The settlement's storage meter says "cells used"** and counts a crate's goods among them
  (`SettlementPanel`, from `storage_used()`: a zone's cells, a crate's goods, a shelf's places). Its
  words should fit all three, or furniture should be counted apart.
- **Several food shelves share a line in Events** ("on the food shelf"), one line for each food, where
  each stockpile has its own number.

---

## Code health

### Godot's stricter GDScript warnings are off

- **Fix direction.** The 2026-10-22 code review (doc 258, step 5) postponed Godot's opt-in
  GDScript warnings (untyped declarations, unsafe property and method access) until the
  largest files were split, which its step 8 did. Turning them on changes `project.godot`
  (`debug/gdscript/warnings/...`), so it needs the owner's OK. Then fix what they report.

### Climate, view and spoilage tests are outside the gate

- **Idea.** `ClimateTest`, `TemperatureViewTest` and `FoodSpoilageTest` run in their areas
  (rooms, ui, dwarves and storage) but not in the job gate. Whether they join it was left to the
  owner (2026-10-29).
- **Fix direction.** If the owner agrees, add them to `gate` in `tools/test_suite.json`; the
  gate's test count in CLAUDE.md's Tests rule changes with it.

### FishDryingTest fails

- **What happens.** `FishDryingTest` has failed in every full run since the workshop change of
  2026-11-24 ("A workshop lists only what is made at it"). It expects the rack listed above the
  dried fish on a crafting page that now lists only what is made at the rack ("the page lists its
  workbench, the rack, above the dried fish made on it"). It runs in the fishing area and is
  outside the job gate.
- **Fix direction.** Look once: delete it if the page's new form makes its check stale, as
  CLAUDE.md says for stale tests.

### Plural lines still chosen in code

- **Cause.** 40 lines in 24 scripts choose a word or an ending by whether a count is one
  (`"%d spot%s"`, "day" or "days"). The lint's `glued-plural` rule fails on a new one and
  records these as known in `tools/lint_baseline.json` (still 40 in 24 files on 2026-11-26).
  One of the 40 is not a plural: `CatchLog.gd` leaves the year out in year 1.
- **Fix direction.** When a listed file is next changed, make the line a whole sentence with
  forms (`{"one": …, "other": …}`) in the feature's JSON, filled by `Wording.fill` (doc 13,
  "Codes and words"), then run `python3 tools/lint_project.py --update-baseline`.

### Wording still put together in code

- **Cause.** Seen in the wording pass of 2026-11-16 and left: "Found a taste: " in the journal
  (`ColonyJournal`); the room thought's "… in a … room" and its " · " join (`DwarfMood`); "the
  …" in the tastes; the freshness words and "about N days" for food (`FoodSpoilage`); the
  thoughts' help and effect lines. The thoughts' words are one table in code
  (`DwarfMood.THOUGHT_WORDS`). A season and a map edge are shown as their ids in event
  sentences ("autumn", "north"): the game has no table of season names.
- **Also left as words where a code belongs.** The wildlife's arrival refusals ("population
  cap", "scarce prey") are saved as words in the arrival history and compared by
  `ArrivalEventTest` and `HerdArrivalTest`; only the DEV status shows them. Newcomers'
  `no_corridor` is already a code (doc 51).
- **Fix direction.** Move each to its feature's JSON as a whole sentence when its file is next
  changed (doc 13, "Codes and words"). Making the refusals codes changes the saved history.

### Tests that quote the game's wording

- **Cause.** At least 63 tests compare sentences the player reads (counted 2026-11-16), so
  rewording a line fails tests that are not about wording.
- **Fix direction.** As each is touched, have it check the code and its fields; leave the words
  to the tests that check a table has words for every code (`WordingTest`, `BlueprintTest`,
  `DeerWildlifeTest`).

### A translation

- **Idea.** Not planned (owner, 2026-11-16). When it is: Godot's own system (`tr`, `tr_n`),
  joined at `Wording.fill`; then the captions still in code, the data files' names and
  descriptions, and a second language to test with. The rules are in doc 13, "Codes and words".

### Key names typed as words on the tool bar

- **Cause.** The tool bar's hints (`data/ui/tool_bar.json`: "R", "Q / E", "Tab", "F"), its
  hover cards (`tool_bar_state` in `ConstructionController` and `BlueprintController`) and a few
  tooltips name keys as text. The Controls page and How to play read theirs from the input map,
  so these alone go wrong the day a key changes ("Choosing keys", under UI).
- **Fix direction.** A hint names an input action and the tool bar reads its key, as
  `HowToPlayPanel` does (`key_text` in `DockIconButton.gd`).

### Code review leftovers (2026-11-16)

From the review of approaches of 2026-11-16; the rules are in doc 13, "One job, one way". There
is no sweep: each moves when its file is next changed.

- **An item's facts.** `instance_id` and `stored` are read from the node's metadata outside
  `ItemDropManager` (15 reads on 2026-11-26). Give them functions there, as `item_key_of` and
  `quantity_of` have, and read through those.
- **Panels.** Six small helpers (`_label`, `_text`, `_button`, `_texture`, `_tag`,
  `_settle_layout`) are declared again in 5 to 15 panels each, about 325 lines. They move to one
  place when a panel is next rebuilt.
- **Restore code.** 252 `.get("key", default)` fallbacks in restore functions (counted
  2026-11-16) can never run, because the save check refuses a save with the field missing. New
  restore code reads required fields directly; old ones change when touched.
- **Task routing.** Mining, stockpiles, construction, crafting orders and water stones still
  listen to TaskManager themselves (doc 31). Move one to the shared table only when its routing
  next has to change.
- **Prints in normal play.** Each catch (`FishingSystem`), each harvest (`FarmingSystem`) and
  each furniture plan and install (`FurniturePlacementController`) prints a line. Drop them or
  put them behind one DEV switch.
- **Game time.** Fifteen lines in six scripts still multiply `delta` by `WorldClock.speed`
  themselves (`DwarfAgent`, `DwarfEquipment`, `WildlifeManager`, `WorldEventDirector`,
  `FurniturePlacementController`, `FurnitureDoorAnimation`), where doc 13 asks for
  `WorldClock.game_seconds(delta)`.
- **Finding scene systems.** `static func find(tree)` with the group's name in one constant, in
  place of group names typed as text. Four have it (`ItemDropManager`, `FirstSteps`,
  `WorldEventDirector`, `WildlifeManager`).
- **Small repeated constants.** The pick ray's length is 600 in some tools and 700 in others
  (`RAY_MAX`), "no cell" (`Vector3i(-1, -1, -1)`) is `INVALID` in 4 files and `NOWHERE` in 6,
  and neighbour tables go by five names (`SIDES`, `DIRECTIONS`, `NEIGHBORS`, `DIRS`,
  `CARDINAL`).
- **`SurfaceFloraSpawner.gd` is 1,499 lines** of the lint's 1,500, and the lint counts one more
  than `wc -l`, so the file takes no new line. Its next change needs a split first; its
  inspection card (`get_explorer_data`) could move out, as furniture's did.
- **Mining drops** roll on the engine's shared random source (`MiningZoneWork.gd`, `randf()`).
  Harmless until a seeded test or a replay needs the same drops.

### Data checks that vanish in a build (review 2026-11-09)

- **Cause.** `assert` calls disappear in an exported build. Those that guard data are in
  `BlockRegistry`, `CraftMaterials` and `RiverLayout`. Duplicate ids in a registry silently let
  the last one win (`ContentRegistry`).
- **Fix direction.** Report and refuse instead of asserting, and refuse a duplicate id at load.

---

## Tools and builds

Left from the move to Linux (2026-11-02). Doc 13, "Platform", has the setup.

### The art capture launchers are still PowerShell

- **Cause.** `tools/voxel_assets/Run.ps1`, `tools/sky_art/Run.ps1` and `Verify.ps1`, and
  `tools/terrain_art/Capture.ps1`, `CaptureShoreline.ps1` and `Verify.ps1` were written for
  Windows (the Steam `.exe` path, `APPDATA`) and can't run on Linux. They stay as guides.
- **Fix direction.** When art work needs one, port it to Python on `isolated_env()` in
  `tools/run_job_reliability.py`, as `tools/import_assets.py` is, and delete the `.ps1`.

### No benchmark launcher on Linux

- **Cause.** The Windows benchmark launchers (`tools/performance/Run*.ps1`) were deleted in
  the move, at the owner's pick. Doc 13, "Measuring performance", says how to start a
  benchmark by hand.
- **Fix direction.** When performance work resumes, write one Python launcher: an isolated
  profile, a new label per run, the save copied in as `user://saves/quicksave.json`, and the
  original save's hash checked afterwards. The old launchers are in commit `4a300e8c`.

### A Linux build

- **Cause.** `export_presets.cfg` has one preset, Windows Desktop, still saved with the
  Windows path `D:/Deepdraft.exe`.
- **Fix direction.** Only when the owner asks for a build: install the 4.7.2 export
  templates, add a Linux preset with the fonts' licences ("The fonts' licences are not in
  the export yet", above), and point the Windows preset at `build/windows/manual_export/`.

### A safer playtest build

- **From the owner (2026-11-26, on D7 of the decisions page):** "Not now, leave DEV tools on".
  The game review of 2026-11-25 had proposed it (`tmp/game_review_20261125/report.md`, step 3),
  because the export of 2026-11-24 carried DEV tools on (`enabled` in
  `data/ui/dev_tools.json`). So DEV tools stay on in what friends play: do not turn them off in
  an export.
- **What would remain if asked:**
  - the build's date and commit on the title;
  - a save from an older build set aside with a notice ("Saves from another build are deleted
    by the next save", the first entry under Save and load);
  - the fonts' licences in the export ("The fonts' licences are not in the export yet", under
    UI).

### The year by script

- **From the owner (2026-11-26, on D5 of the decisions page):** "Not Yet, Can you consider
  speeding this up by running it at 4x or 8x if safe for the CPU", to playing the starter
  settlement's full year by script (four seasons, about eight and a half hours at double
  speed). A year by script would replace the model behind "Winter food" (Food) with a
  measurement.
- **Measured the same day** (`tmp/season_run_20261125/`, runs `speed_a` to `speed_d`, one game
  day each from one save):
  - at the player's double speed with the frames uncapped a game day takes 168 seconds against
    360, with the same frames played and the same outcomes, so a year is about four hours
    instead of eight and a half. The switch is `--fixed-fps=60`:
    `python3 tmp/season_run_20261125/season.py <label> <days> --fixed-fps=60`;
  - turning the clock up instead (4×, 8×) gains little more, 128 and 105 seconds a day, because
    the simulation's own work fills the time. At 8× the nightly fires were alight at 70% of the
    night looks against 97 to 100%, and dwarves went hungry twice as long.
- **Before a year is worth playing,** the script must look for trees further off than 80 blocks
  each way of the flag (`tmp/season_run_20261125/Season.gd`, `var reach := 80`). In the eight
  days of 2026-11-26 the thirteen grown trees it could reach were felled in two days; the far
  bank's thirteen, behind the crossing built the same day, are about a week's wood more
  (Forestry, "Wild tree growth and regrowth").
- **Done when** the owner asks for it.

---

## Food

### Winter food

Left open when the temperature and spoilage milestone was retired (2026-11-02); the rules are
in doc 34 and doc 42 ("Spoilage").

- **What happens.** Too little food grows near a start to last a winter. Counted in a copy of
  the owner's colony (2026-10-29), within 48–64 blocks of the flag and three other spots stand
  0–2 apple trees, 2–8 junipers and 0–7 elderberry bushes: 10–25 apples and juniper berries an
  autumn. Five dwarves eat 15 portions a day, 315 in a 21-day winter, and a day-by-day model
  left every start hungry for 15–21 of winter's days, cellar or yard. Given 300 apples and
  juniper berries and six elderberry bushes, a valley cellar fed the whole winter and the yard
  left 12 hungry days, so the keeping times do their job. Fishing (doc 289) came after the
  count.
- **From the owner (2026-10-29):** dwarves stock up for winter, and hunting comes later in the
  game. The keeping times stay; meat will carry its own `keeps_days`.
- **From the owner (2026-11-05):** winter food counts all food: berries, apples, juniper, fresh and
  dried fish, and meat once hunting comes. No single food has to carry it.
- **Counted with all food (2026-11-05):** a day-by-day model from the game's data, not a game run,
  from the real start (summer, day 1), with one Ranger, the plant counts within 64 blocks above, and
  an assumed lake of 240 fish (`tmp/winter_food_20261105/model4.py`, `model5.py`). Hungry winter days
  of 21, cellar and yard:
  - bushy starts, 2 racks: 0 and 4–7 with every bush picked as it ripens. Half picked: 0 and 7–10.
    With 4 racks the yard falls to 0–4;
  - starts with few bushes (the flag, the mountain): 21 and 21. No Ranger: 16–21 anywhere;
  - why: bushes regrow every 1.5 days in season, so they can feed the colony through summer and
    autumn while the fish go to the racks. If dwarves eat the fish before the racks get them, bushy
    starts fall to 13–15 and 18–20, so this needs a game run;
  - three moved elderberry bushes bring the flag to 0 and 3 if every crop is picked, but only 17 and
    17 if half are;
  - no yield or regrowth setting tried fixes poor starts and keeps the gap: where the flag recovers
    (regrowth 0.05, or apple ×6 and juniper ×8) the yard is fed too. Lakes smaller than 240 aren't covered by this.
- **Bushes need marking again after every crop.** A pick clears the harvest mark (`_stamp_crop` in
  `SurfaceDetailManager`), so all this bush food takes a new order every 1.5 game days, 18 minutes at
  ×1.
- **From the owner (2026-11-06):** no standing harvest order. Once the Farmer is built, bushes inside a
  farming zone get picked by the Farmer (doc 42, "Required future connection: bushes in a farming
  zone"). Until then, the "every bush picked" counts above take a new order for every crop.
- **The Farmer is built (2026-11-14, doc 309).** Bushes and fruit trees in a field are picked
  with no order, and a field adds a food the colony sows. The model run again with a field
  (`tmp/farmer_20261114/winter_model.py`: carrots in summer, turnips in autumn, dry soil; a
  model, not a game run). Hungry winter days of 21, cellar and yard:
  - one Ranger and a 6 × 6 field: 0 and 0 at all four starts, the flag and the mountain included,
    which had 21 and 21. A Farmer who arrives only on autumn's first day gives the same;
  - no Ranger, a 6 × 6 field: 14 and 14 at the starts with few bushes, 0 to 3 and 11 at the bushy
    ones. Two such fields: 0 and 11 everywhere;
  - so a field lifts the poor starts, which no yield setting did. But with fish and a field the
    yard is fed too: late turnips last half the winter in the open, and fresh fish carry the
    rest. The cellar still decides it when the field is the colony's only food (0 against 11).
    Whether the yard should fail there is the owner's call; the game run below comes first.
- **The start has changed since the models** (2026-11-22; doc 11): a new world begins on
  spring's first day with three Workers and grows by newcomers, so a colony has 63 days before
  its first winter, against 42 from a summer start. The models above feed five dwarves, and
  those of 2026-11-05 and 2026-11-14 begin on summer's first day, which was the real start
  then; "Done when" below still names a five-dwarf colony. The models were not run again: the
  game run comes first, and a year by script would be one ("The year by script", under Tools
  and builds).
- **From the owner (2026-11-26): "I want the cellar".** The model was brought to today's start
  (`tmp/play_hour_20261126/winter/model.py` and `report.md`; a model, not a game run): seven to
  nine dwarves, a Ranger and a 6 × 6 field. Hungry winter days of 21, cellar and yard, were 2 and
  17 for the starter settlement's kind on its river, 0 and 12 by a lake, 0 and 13 for a colony
  grown by newcomers by a lake and 7 and 17 at the flag by the river: the yard already went
  hungry, mostly because seven eat more than five, but one cellar did not hold and two yards
  were close. **Changed that day:** a tile of turnips gives 6 (4) and the turnip keeps 12 days
  (15). The model then gives 0 and 17, 0 and 14, 0 and 15, 0 and 17 (doc 42, "The cellar decides
  the winter"). The starter settlement's field is 6 × 6 in its plan since then.
- **What only a played year can tell** (the model's own list):
  - whether a Ranger fishes all year ("A Ranger stopped fishing in the played spring", below);
  - what dwarves really eat: the model's waste nothing in a cellar, and in the played spring 57 of
    264 radishes rotted on the pantry's shelves and none of 24 turnips was eaten;
  - whether every bush, tree and mushroom is picked and carried: half picked, the starter
    settlement's kind has 3 hungry cellar days;
  - the second winter: pumpkins and onions keep as long in the yard as dried fish, so once a
    Farmer has learnt them the yard is fed again. The bar is met for the first winter only.
- **Fix direction.** A real game run to replace the model: the year by script ("The year by
  script", under Tools and builds), from the starter settlement and from a new colony. Then tune
  what is left, the supply before the keeping times.
- **Done when** a colony of seven to nine that keeps its autumn harvest in a cool cellar gets
  through its first winter with at most a few hungry days, and one that leaves it in the yard
  goes hungry for most of the winter, in a played year and not only in the model.

### A Ranger stopped fishing in the played spring

- **What happens.** Seen in the scripted spring of 2026-11-25 (`tmp/season_run_20261125/`,
  `season3`), read from its record on 2026-11-26 while modelling winter food. The starter
  settlement's Ranger landed 79 trout by day 11 and none in the ten days after. The fishing
  zone's four spots stopped posting work one after another during a day of rain, with the river
  at 23 of its 79 trout and 17 trout in store against a Keep of 20.
- **Why it matters.** Winter food counts on fish. With a Ranger that stops there, the model's
  cellar colony on the river has 4 hungry winter days after the turnip's change, and had 11
  before it.
- **Fix direction.** Not traced. Load `save_season3_day11.json`, watch the four spots through a
  day of rain, and see what each spot's work source answers when it stops posting: the Keep, the
  water's stock, or the rain.
- **Done when** the cause is named, and a Ranger with a Keep unmet and fish in the water goes on
  fishing.

### The field's window gives the last sowing day a day late

- **What happens.** Found 2026-11-26 while modelling winter food. A field's window reads "Sown
  until Autumn 12" for turnips, but a tile is refused from the first hour of day 12: `sow_until`
  asks at hour 0 and `can_sow` in play adds the hour (`FarmingSystem`). The last day a tile is
  sown is 11.
- **Fix direction.** Make the window's day the last day `can_sow` accepts, by one rule that
  both read.
- **Done when** a tile hoed on the day the window names is sown.

### Woodland food left for later

Left open by doc 316 (2026-11-21 and 22); the rules are in doc 42 ("Woodland food") and
doc 41 ("A balanced diet").

- **The diet's numbers to settle in play:** three days of memory, 16 blocks of lean, −5, +5
  and +8 happiness and 5% of working speed (`food.diet` in `task_config.json`).
- **Cooked food and bread** (the owner: later): a fifth kind, and dishes that count for
  several kinds. The diet is built for both; nothing cooks yet.
- **The diet was run in a colony twice, mostly without its fires** (the season runs of 2026-11-25,
  `tmp/season_run_20261125/result.md` and `result_after.md`). In the first, with most of the dwarves
  stranded, seven ate 207 meals of ten foods, each dwarf five to eight of them; "A rich table"
  showed in 83% of the hours spent at the hall and the same-food thought in 2% of all hours. Of 48
  apples and 24 turnips in store, one of each was eaten. In the second, with all seven at the hall,
  they ate 402 meals of eight foods, each dwarf seven or eight of them; "A rich table" showed in 37%
  of the hours at the hall and the same-food thought never; 14 apples were eaten and no turnip.
  Still to watch: which kinds a dwarf takes with a campfire burning (no meal of either run was
  grilled, and the fires were out from day 6 or 7 for want of wood), how far it walks for one, and
  why turnips are passed over.
- **No Events line for the same food.** The mood, the journal and the sheet say it. Add one
  if a whole colony on one kind goes unnoticed in play.
- **Drying's numbers to settle in play** (step 2, doc 44, "Mushroom rack"): four to a batch, a
  day on the rack, and how many racks a colony wants for a coming-up of about 28 mushrooms.
- **The mushrooms' pale stems** come out grey-blue under their caps at midday, on the rack
  and in the woods, whatever cream is stored (doc 64). A darker, warmer stem, or caps that
  shade less, would be the next thing to try if it bothers the owner.
- **A bigger rack from the Carpenter,** in planks, is an idea of mine from the first sheet of
  looks (the drying bed); the owner has not asked for it.
- **Numbers to settle in play:** a third of the old trees, five tiles from the trunk, 4
  mushrooms and 8 wild garlic a picking, three days standing, and keeping times of 3, 3 and 4
  days (`data/flora/woodland_plants.json`, `items.json`).
- **Orders on far plants.** In a copy of the owner's colony, dwarves picked the two plants on
  the colony's level within 20 seconds and left three for two minutes: two eight blocks below
  the plateau, one 61 blocks along it. Their orders read "Marked for harvest" throughout.
  Not looked into then: whether a route existed, and whether the scheduler's search limit
  (`maximum_search_nodes`) was what stopped it. Far bushes are sent for the same way. Since
  2026-11-26 a job no dwarf can walk to reads "No way found" on the job and once in Events (doc
  31, "No way found"), and a far job's way is kept and ridden (doc 32, "Known ways"), so such
  orders should now be picked or say why; not tried again on these plants. What is left of the
  cause is under "Jobs out of reach are found by searching" (Performance).
- **Finding them.** A plant is one tile near a tree, often in shade. Events gives Locate to the
  nearest one; the rest are found by eye or by dragging Harvest plants over the woods.
- **Not built:** cooking and grilling with them (the owner: later); a sound for picking
  (gathering by hand is silent, "Silent, and seen all the time"); other hosts (apple trees and
  junipers carry nothing); anything for summer or winter.
- **Fix direction.** Play a spring and an autumn first. If plants are too few near home, raise
  `share`; if they are too hard to see, raise `reach` before changing the art.

### Woodland food's art the owner has not seen

- **What is not settled.** The owner picked the looks of the plants and of the mushroom rack
  from sheets. The crates of morels, penny buns, wild garlic and dried mushrooms, the mushroom's
  serving in the hand and the four small pictures of the diet's kinds were drawn in one look
  each. Pictures: `tmp/wild_food_20261121/art/woodland_art_installed.png` and
  `mushroom_rack_installed.png` beside it, and `tmp/diet_20261122/kind_icons.png`.

### Other wild foods looked at and left out

- **Idea.** A fourth berry bush, nuts, reed shoots, eggs and winter forage were named when
  woodland food was planned (doc 316, 2026-11-21) and left out. A count of the owner's world
  ruled out reed shoots: it holds 11 reed clumps. Eggs are left out by doc 45. Winter still has
  no wild food.

### Farming left for later

Left open by doc 309 (2026-11-14); the rules are in doc 42 ("Fields"), doc 41 ("Profession
System"), doc 23 ("Fields") and doc 31 (FARM).

- **Numbers to settle in play.** Every crop's days and yield, the levels (25, 100, 250 and 800
  tiles), the two-day sowing margin and a quarter faster in damp soil are starting values. A
  third round of carrots needs the Farmer to keep pace: the last sowing day is Summer 14.
- **Underground crops.** Mushrooms in the dark, all year, are the dwarves' own crop. A field
  needs grass or dirt under the open sky today. The ground is ready: cave soil is mined whole
  and laid flat with Build (2026-11-23; doc 42, "Underground Crops"). Needed: a field that
  takes cave soil under a roof and keeps it cave soil when hoed (tilled soil mines to plain
  Soil today), water there, a rule for light, the plump helmet's place beside brewing, and the
  level that sows it.
- **The brewing and weaving crops** (hops, grape vine, pig tail), with the Brewer. They join
  `field_crops.json` with a `farmer_level`; their models are still placeholders (doc 64).
- **Cooking.** A pot of stew, the crops that want it (potatoes, beans), and whether a cooked
  meal fills more than a raw portion (also under "Grilling left for later").
- **Seeds from traders:** new crops as goods a merchant brings (doc 51).
- **Wildlife in the fields.** Rabbits and deer leave crops alone. Nibbling wants a small loss a
  plant, a claim so two animals don't share one, and something to keep them out: the log fence
  has no use yet (doc 45, "Planned food connections").
- **A Keep for a field,** if rot becomes a nuisance. The owner chose none (2026-11-14): everything
  ripe is picked and stored.
- **Tending.** No weeding and no watering by hand: a Farmer's work is hoeing, sowing and
  pulling. A bucket from the water would give a field above the spring something but rain.
- **Height and frost.** A crop grows the same in the valley and under the summit, and no frost
  takes it. The calendar's autumn runs from 9°C to −3°C, so a frost rule needs the crops'
  seasons thought through first.
- **Soil that tires, and compost** from food that rots (also under "Food keeping left for later").
- **The harvest's crates** lie in the field until haulers come, in the open, where food spoils
  fastest. A Farmer could carry its own pulls to the store.
- **A field cannot be reshaped:** remove it and lay it again; its tilled soil stays. A tile that
  is dug away stays in the field, and the field's edge is still drawn over the hole.
- **Trees in a field** are found by their trunk's centre inside the field's rectangle, so a tree
  on the edge of an odd-shaped field can be picked without standing on one of its tiles.
- **A plant cannot be inspected.** A click on a tile opens the field's window; the object
  explorer does not know a tile's plant, and there is no hover card for it.
- **Drawing.** A field's plants are a node a tile, as bushes are. 30 dwarves' fields are some
  300 to 1,500 tiles. A tile's model is 56 to 1,536 triangles (ripe kale is the most), and
  its shadow proxy 80 to 764, since a one-cell ridge cannot fill a coarser grid. A full
  16 × 16 field was not profiled. Batch them by crop and stage, or draw the ridges once a
  field, only if a profile shows the need (the standing decision on performance work).
- **A Farmer's craft page** (Crafters → Farmer) is still a preview: beehives and what else a
  Farmer makes.
- **Level 6 and the Green Thumb trait** (doc 41, "Planned trait effects").
- **Picking in a field is silent,** as all hand gathering is ("Actions without a sound of their
  own").
- **The field's sounds wait on the owner's ear** (`tmp/farmer_20261114/sounds/review.html`).
  If the mattock is too heavy for a hoe, a hoe in mud (Freesound 124916) is next to try; if the
  four pulls sound like two things, the weed alone can supply them; the sowing may sit too low
  to hear. The hoe's draw back through the soil has no sound, and all four sources are MP3
  previews, not the lossless originals.

### The Farmer's art waits for the owner's look

- **What is not settled.** The seven crops at their stages, the vegetables' crates and
  servings, the straw hat and the hoe in hand were drawn in one look each (doc 309, 2026-11-14),
  with no sheet of options first, and the owner has not seen them. The pictures are
  `tmp/farmer_20261114/crops_sheet.png`, with `goods_sheet.png` and `preview/` beside it.
- **Known weak spots.** Carrot and pumpkin crates are both orange, told apart only by green
  tops against ribs and stems. The onion's gold is close to the crate's own wood. A ripe onion
  stands only 5 cells high. The straw hat is the broadest of the six and hides the shoulders
  from above.
- **A vegetable is held at eye level at the top of a bite,** because its serving sits above the
  mitten's cuff to show at all. Lowering the meal pose by two cells would bring it to the mouth.

### Other vegetables, if the owner wants a swap

- **Idea.** Beetroot, peas, leek, parsnip and garlic fit the seven crops' rules as they stand (a
  season, days, a yield, a keeping time, a Farmer's level). Potatoes and beans want cooking
  first ("Cooking", under "Farming left for later").

### Food keeping left for later

Left out of the temperature and spoilage milestone (2026-10-29).

- **Ice.** Only cellars just under the summit freeze, for about two weeks around winter's first
  day. A freezer all year needs ice cut in winter and kept in a cellar, or a steeper height
  rule. Ice on the tarn and lake, and fishing through it (doc 289), would come with it.
- **Barrels and chests that slow spoiling,** with storage furniture's later steps (Storage).
- **A rotten item,** when farming wants compost. Rotten food is simply gone today.
- **Wildlife raiding food left outside,** and frost on crops once farm plots exist. A food shelf would be
  a natural answer to the raiding.
- **Fix direction.** Spoilage is one hourly rule (`FoodSpoilage`, `food.spoilage` in
  `data/tasks/task_config.json`; doc 42, "Spoilage"): a container would scale its speed, and a
  rotten item would replace the units it removes. Ice works through a room's temperature, and
  the climate keeps no stored warmth, so ice would be the first feature to need thermal mass
  (doc 34, "No warm-up").

### Sawn timber left for later

Left open by doc 308 (2026-11-13); the rules are in doc 44 ("Specialist workbenches", Planks)
and doc 64 ("Furniture tiers").

- **All seven plank pieces are built** (2026-11-13, doc 308): the plank dining table, the plank
  bench, the tool rack, the raw materials crate, the finished goods pallet, the food shelf and
  the board-game table. The ideas the owner passed over are kept under
  `tmp/plank_pieces_20261113/` and `tmp/plank_look_20261113/`.
- **The fence and the gate stay logs** (doc 308; doc 64, "Field work stays hewn"). Their two
  plank ideas are kept in `tmp/plank_pieces_20261113/fence_gate/` should that change.
- **The saw in the Carpenter's hand.** A Carpenter still swings the stone adze at the bench and
  is heard as an axe ("The profession path left for later", Step 2, under Dwarves; "Actions
  without a sound of their own" below). Sawing planks wants the pull saw, a sawing motion and a
  saw's strokes.
- **A plank bed, a plank door and a plank stool** on the Carpenter's page, beside the camp's
  rough ones.
- **Building with planks** ("Build textures by progression").
- **A new promise for iron.** Planks were the iron saw's reward. It becomes finer work: the
  joiner's bench, joinery and carving (doc 44, the ladder).
- **The Stonemason's turn:** dressed stone and a dressed look, with its copper chisel (owner,
  2026-11-13: "Stonemason later").
- **One recipe for all planks.** Each wood has its own sawing recipe today. If four cards are
  too many, one recipe could take any log and give that wood's planks; a recipe's output would
  then depend on its goods, which standing orders and the cards' counts do not allow for yet.

### Actions without a sound of their own (review 2026-11-13)

From the owner: "can we see what other actions exist that might require sound, do some carpenter
sounds need changed because they have a saw now". A review only: nothing here is chosen or built,
and each wants real recordings (the sound workflow in CLAUDE.md). What plays today is in doc 13
("WorkFeedback").

- **Borrowed today, and due to change with the copper tools in hand** ("The profession path left
  for later", Step 2, under Dwarves):
  - the Carpenter's bench work plays the axe's chop under an adze stroke; with the pull saw it
    wants a saw's strokes, timed to the sawing motion;
  - the Stonemason's bench work plays two stones struck together (the builders' hammer); with the
    chisel under the maul it wants a chisel tapped into stone;
  - the Blacksmith hammering a copper tool plays the same two stones; it wants stone on copper.
  - The sound should come with the motion, as the smelter's did: a saw heard under an adze swing
    would be worse than the chop.
- **A field's work has its own cues** since doc 309 (the hoe in earth, a tile sown, a ripe one
  pulled); picking a bush or a tree in a field is still silent, as below.
- **Silent, and seen all the time:** goods picked up and set down (hauling, and every delivery);
  gathering by hand (stones, berries, apples, juniper; clearing shrubs and plants; uprooting,
  replanting and planting); furniture placed, packed and removed; ladders set and climbed; doors
  swinging on their hinges.
- **Silent, at rest:** eating; the board game; a log put on a nightly fire and the fire catching.
  Grilling's sizzle and the drying rack are under their own headings below.
- **Silent ends:** a mined block breaking and a boulder cleared show dust and make no sound; the
  copper setting.
- **The interface has no sounds** beyond the promotion chime: no click, no order placed, no
  refusal, no event (the event log's own list has "a sound for new entries"). Whether the game
  wants any is the owner's call.
- **Fits as it is:** the Miner's copper pick (the recording is a metal pickaxe on rock, which the
  Worker's stone pick shares), the Worker's axe at the crude workbench, a boulder cleared with
  the pick, built wood taken down with the axe.

### The smelter's sounds left for later

Left open by doc 307 (2026-11-13); the cues are in doc 13 ("WorkFeedback") and doc 44 ("Charging
the basic smelter", "Its batch on show").

- **The owner's listening.** None of it has been heard; levels and choices wait on the owner's
  ear (`tmp/smelter_sounds_20261113/review.html`).
  - *If the bar sounds like a tin:* it is an aluminium ingot on concrete, low-passed at 8 kHz; a
    recording of copper or bronze on stone is the fix.
  - *If the three breaths sound like three different things:* one is a plastic pipe and two a
    cardboard tube; the cardboard tube alone can supply all three.
- **A roar under the crackle.** The fire is a kiln's crackle. No natural recording of a steady
  roar turned up that is long enough to loop and audible on small speakers; one would suit a
  blown fire better.
- **A copper tool hammered on the anvil stone** still knocks as stone on stone (the builders'
  hammer). Stone on copper wants its own recording.
- **The copper setting** is silent: the coals go out and the bar shows. A tick or a hiss could
  mark it.
- **The basic smelter being made, and other benches' work,** have no sounds of their own beyond
  the axe and the hammer.
- **Lossless originals.** The nine masters are decoded HQ MP3 previews, as the other recorded
  sounds are; the original uploads need a Freesound login.

### Fishing sounds left for later

Left open by doc 305 (2026-11-12); the cues are in doc 13 ("WorkFeedback") and doc 42 ("Fishing").

- **The owner's listening.** None of the 17 cues has been heard; levels and choices wait on the
  owner's ear (`tmp/fishing_sounds_20261112/review.html`). The caught fish's tail swing has not
  been seen in play either.
- **Two of the three landings are dull:** their recordings hold little above 5 kHz. If they
  sound muffled beside the third, the third's recording can supply all three
  (`tools/audio_sources/fishing/source.json`, `fish_land_01` to `fish_land_03`).
- **The drying rack is silent:** hanging wet fish and taking down dry ones. Each wants a
  recording of its own, through the sound workflow (CLAUDE.md).
- **The wait is silent** by choice. A line's faint creak or the float's lapping could mark a long
  wait if it reads as empty in play.
- **Lossless originals.** The eight masters are decoded HQ MP3 previews, as the other recorded
  sounds are; the original uploads need a Freesound login. With them the masters could be made
  again from `source.json`'s pages.
- **The grill's sizzle** is under "Grilling left for later".

### Fishing ideas left for later

- **Idea.** Left out when fishing was built (doc 289, 2026-10-31); fishing through ice is in
  "Food keeping left for later":
  - stocking a pond the player made, since water the colony makes holds no fish;
  - fish in cave pools other than the spring cave's, once caves hold water ("World / caves");
  - ducks reacting to fishers;
  - fish in trade.
- **Fix direction.** Each is its own feature. A water a zone can fish is an entry in
  `fishing.waters` (`data/tasks/task_config.json`) matched to a generated footprint by
  `FishingSystem.water_of_cell` (doc 42, "Fishing").

### Grilling left for later

- **Idea.** Left for later when grilling was built (doc 290, 2026-10-31):
  - **the hearth,** also an open fire; the owner's pick was the campfire first;
  - **a sizzle,** which needs a new free recording, downloaded only with the owner's OK; until
    then the campfire's crackle carries the moment;
  - **other foods,** such as meat once hunting brings it (fruit and dried fish aren't grilled);
  - **whether a grilled fish should fill more than a raw one,** once winter food is weighed
    ("Winter food");
  - **a Cook** and cooked meals that can be stored (doc 41's Loves to Cook trait reserves one).
- **Fix direction.**
  - A fire grills when its definition says `grilling` (only `campfire.json` today). A grill's
    places are the stools facing the fire, then the camp area's sides (`DwarfDining`); a hearth
    against its wall needs places of its own.
  - A food grills with `food.grill` in `items.json` and its own stick models, raw and
    grilled (`DwarfAssets.grill_sticks`).
  - The sizzle would be a `fish_sizzle` bank in `data/audio/work_feedback.json`, through the
    sound workflow (CLAUDE.md), played while the fish browns (`DwarfGrillPose`).
  - Grilling's numbers, still to be settled in Play, are `food.grilling` and `mood.grilled` in
    `data/tasks/task_config.json`.

### The Ranger's step 4: rare fish

- **Idea.** The owner's picks (2026-11-01), not built yet: one rare fish for each water,
  perhaps pike in the lake, salmon in the river, golden trout in the tarn and a cave eel in the
  spring cave.
  - They bite from level 4: 3% of catches at level 4 and 6% at level 5, and those levels'
    rewards say so ("rare fish start to bite", "rare fish bite twice as often").
  - A rare fish lands as three portions.
  - The journal names it: "Runbrin landed a pike at the lowland lake".
  - The Ranger gets "Landed a rare fish", +4 for 12 game hours.
  - The catch log gains a rare-fish row.
- **Fix direction.** Art first, in the fish's look (doc 42, "Fishing"): each rare fish in
  crates at three fills, on the line, raw and grilled on the stick, and its inventory picture.
  Then the rare fish in `items.json`, each water's rare fish and odds in `fishing.waters`,
  the rewards' words in the Ranger's `experience` (`professions.json`), the memory in
  `DwarfMood` with its journal lines, and the row in `CatchLog`.

### The Ranger's later ideas

- **Idea.** Left open when the Ranger was built (doc 292, 2026-11-01):
  - **smoked fish,** beside the drying rack's dried fish;
  - **better rods,** made by other careers; the kit's rod is Tier 1;
  - **wild berries and fruit:** whether Rangers also pick them, which is Gather work for
    everyone today;
  - **rare fish worth more than food,** through trade or a trophy on the wall;
  - **the levels and the big-fish odds,** still to be settled in Play (the Ranger's
    `experience` in `professions.json`).
- **Fix direction.** Ask the owner when step 4 or hunting is planned. A career does only the
  work its `work` list in `professions.json` names (doc 41, "Each career's work"), so picking
  for Rangers means adding the harvest tasks there; a better rod is an equipment upgrade (doc
  41, "Agreed equipment progression").

## Guiding a new player (doc 319)

The owner's ask of 2026-11-22, after an 11-year-old's first game: guide a new player at first,
and do not hand hold forever. The plan's three steps (the First steps card, the tips, the How
to play page) are built (doc 319), unplayed; what is left is below.


### What does not yet follow the named dock

Left by the names under the dock's pictures (2026-11-26; doc 23, "Names under the pictures").
While the First steps card shows, the dock is one line taller and what stands on it rises with
it.

- **The Professions page still has its heights typed** (`DwarfProfessionPanel.gd`, `- 104` and a
  body from `viewport.y - 294`). By its formula it can cover up to 19 px of the named dock's top,
  against 2 px without the names. Fix direction: read the dock's top, as the other windows do
  (`DockUI.dock_top()`).
- **Windows already open when the card appears** (the roster, a dwarf's sheet, a room's and a
  store's window) read the dock's top only when they lay out, so one can overlap the dock by up
  to 9 px until its next layout.
- **At 960 × 540 the card still lies over things:** the top of an open shelf's tiles for its
  tallest steps, and the tool bar's top-left corner; with a shelf open and a tool on, the tool
  bar's left end is under the card at 1280 × 720 too. Fix direction: make the card one of the
  tool bar's blockers.
- **At 960 × 540 three names overhang their tiles** by about 3 px a side (Construction,
  Development, Temperature), at the theme's smallest type step. Below 960 px across, which only
  a dragged window reaches, names would crowd.

### More tips

- **Idea.** The eight tips built are the ones a first colony meets (doc 23, "Tips": six came with
  the guide, then `no_room` with the newcomers and `pet_cat` with the cat). Others a new player
  may need, not built: the slice (the mountain's inside is hidden until it is sliced: Slice and
  X-ray at the dock's end), the camera (turn, pan and zoom), a dwarf sleeping on the ground with
  no bed, winter coming with no store of food, and a first room that is not sealed.
- **Fix direction.** A tip is a block of `data/guide/tips.json`; a trigger the facts do not answer
  is one line in `GuideFacts` and its name in `FirstStepRules.FACTS` (doc 23, "Tips"). Ask the
  owner which are worth a toast: each one more is one more thing said to a child.

### Goals after the first steps

- **Idea.** Optional goals that follow the colony's real ladder (the profession path, doc 41: a
  Blacksmith, then each trade's tool), with the dwarves congratulating in the journal.
- **Fix direction.** Not planned in detail. It would reuse the card's data and facts, as a
  further chapter. The first chapter after the First steps is built (2026-11-22; doc 23, "First
  steps", Chapters): "Room for a newcomer", a spare bed, days of food, a good mood, then a first
  newcomer.

### A gentle start

- **Idea.** A few goods at the founding, or Workers doing chores unasked. Not recommended in the
  plan: a guide fixes "no idea what to do" and does not shorten the chain from a log to a bench
  to a campfire. The owner's call after watching a new player with the card.
- **Built instead (2026-11-22, doc 320, unplayed).** The owner asked for a slower first year, not
  free goods: the colony starts with three Workers instead of five and grows by newcomers who walk
  in when the camp has a spare bed, food in store and a good mood.

### Rings inside the windows

- **Idea.** The card points at buttons on the dock, its shelves and its menus. The recipe window
  (Craft) and the Place window have no ring, so the crafting steps say in words which recipe and
  which category to pick.
- **Fix direction.** Give those windows a way to say where a recipe's or a piece's button is, as
  `DockUI.guide_button` does for the dock; worth doing if a new player is lost there.

## Newcomers (doc 320)

The owner's ask of 2026-11-22: a slower first year, and a reason for more dwarves to want to join. Built
and unplayed (doc 320, doc 51 "Newcomers"); what is left is below.

### Newcomers left for later

- **A walk from the map's edge.** The newcomers enter on a ring 60 to 140 blocks round the flag, because a
  path search from the edge found no route in 24,000 nodes. A route planner over the cliff passes (the areas
  and their clefts are in `WorldGenerator.pass_layout`) would let them come the whole way.
- **Entries out of a try's reach** (measured 2026-11-26, `tmp/far_hauls_20261126/visit_ring8*.log`). A try now
  opens up to 16,000 cells (`search_nodes`; the owner's R9 a), and the spring visit that found no way at the
  starter settlement in the season runs walks in at its third try. More than half the ring still has no way
  within 24,000 cells: 140 of 256 entries with the log crossing, 206 without it. Their ways are 390 to 770 steps
  and need 28,000 to 74,000 cells, so they wait for the route planner above. A search is also begun again
  whenever water moves in a chunk it has looked at, two to four times a second by the river, so a way over the
  river's ground is found only if its search fits between two changes, about 3,500 to 5,000 cells there. That is
  the grid's rule for every search (doc 32), jobs included. A visit that finds no way at all searches for about
  95 seconds at 2 ms a frame before Events says so.
- **Bedrooms for later newcomers** (a camp's cot until about eight dwarves, then a room each), **dwarves who
  leave** an unhappy colony, and **a trade for a newcomer** (they are Workers; doc 41, "The profession path").
- **Hopefuls with a caravan,** when Trade is built (doc 51).
- **The starting count.** A colony founds with three Workers (`dwarves` in `data/colony/founding.json`). Four is
  the fallback, one number, if a new player's first week proves thin rather than gentle: time the eight First
  steps, and if they take more than about 8 days, start with four. The First steps card's window (6 days) and
  the idle tip (two idle) were set for three and move with it.
- **The pace of growth,** if play shows years two and three come too fast or too slowly: the dials are in
  `data/world_events/arrivals.json` (`first_days`, `interval_days`, `group_by_population`, `joyful`) and the
  page's Short line.

## A cat for the colony (doc 321)

Built on 2026-11-22 and 23, unplayed: the cat that comes with the flag in one of three looks, its eating, playing
with it and the bond. Left:
- **More cats, by trade or events.** The owner, 2026-11-23: "The dwarves will later have the opportunity to get
  more of them via trade or events". It waits for Trade (doc 51) or a world event to bring one.
  - **Ready for it:** each cat keeps its own look, name and bonds, and the save's `cats` is an array;
    `WildlifeManager.pet_look(seed, index)` gives a second and a third cat the looks the first has not, and
    `suggest_pet_name(seed, index, look)` another name; `add_cat` makes a cat of any look; Colony dwarves' Pets
    tab lists every pet `pets()` holds, a row each (doc 322).
  - **To change when it comes:** `spawn_pet` and `pet()` know one cat (a second call returns the first); every
    cat would claim stored fish under one id (-321, `CatFromStore`); `DwarfPetPlay`, `DwarfCatSleep`, the row on
    a dwarf's sheet (`bond_with`) and the `pet_played` fact ask for "the" cat; a dwarf's thoughts keep one cat's
    name (`pet_with`, `cat_sleep_with`); the species' description says it came with the flag; and the cats would
    need to keep apart (a home each, or one they share).
- **Sounds** (the plan's fifth step, not built): a purr while it is played with, and a short meow when the cat is
  selected or greets a dwarf; real recordings (CLAUDE.md, "Sound workflow"), sourced and levelled as the fishing
  and smelter sounds were. Until then the cat is silent; `feedback` in `data/animals/cat.json` is where its cues
  will be named.
- **The Livestock section** (doc 322; the owner, 2026-11-23: "a section for pets and then even a section for the
  upcoming livestock"). Colony dwarves shows Livestock as a dimmed tab under a Planned tag. When livestock
  comes, with the Animal pasture zone, drop `planned` from its entry in `data/ui/dwarf_roster.json`, give it a
  `title` and a page as `PetRosterPage` is one (a card, if it has one, extends `RosterDetailsCard`). What its
  rows show waits for what livestock does: the kind, the pasture it is kept in, what it gives.
- **Pets in Colony dwarves, if play asks** (doc 322, my decisions): a Pets entry on Colony's page, which would
  open the window on that tab; a note under a pet's activity (whose bed it is by, who is petting it); the
  window opening on the section it showed last.
- **A lying nap.** The poses were tuned on the stand-in, a loaf. The ginger and the black cat are leggier and nap
  standing with the head down. It reads at the owner's camera; if play wants more, give each look a drop of the
  body for the nap and a smaller nod (the lowered head must stay above the ground: `WildlifeArtTest`).
- **Where the cat lies by the bed** (step 4): at the owner's camera it lies at the bed's far head end, behind the
  sleeper's head. The foot end or a long side would show it.
- **The dwarf between the camera and the cat** (step 3): from the south the petting dwarf covers a third to two
  thirds of the cat; only an offset that knows the camera would fix it.
- **Numbers to settle in play,** all first figures in `data/animals/cat.json` and `task_config.json`: a fish a day
  (hunger 0.03 an hour), 24 blocks to water or prey, the reserve of 40 rabbits and 8
  ducks, +3 for a play (+4 a Friend, +5 a Best friend) for 8 hours with a wait of 3, +3 for a night for 12 hours,
  +5 and +2 of bond, Friend at 20 and Best friend at 60. Watch too what a cat fishing a small tarn takes from the
  Rangers' stock.
- **No route home after a night.** The cat leaves its person's bedroom by its wander's drift, within two minutes
  in `CatBondTest`. A wall can stop that drift, which is why a meal far from home ends with a routed walk back
  (doc 45, "After a meal far from home"); that walk is `CatFeeding`'s own. Shared as a behaviour, it would serve
  the morning too.
- **Three name fields.** `UITheme.name_field()` is the shared one and only `NameWindow` uses it;
  `FoundingCard._name_field` and `SettlementPanel` still build their own (doc 13, "One job, one way").
- **No Suggest another for the cat's name** on the founding card; it draws the settlement's next name only.

