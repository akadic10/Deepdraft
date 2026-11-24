# 319 — First steps

**Status (2026-11-22):** all three steps are built, and unplayed. Step 1: the First steps card, the
ring on the dock, the flag tool that starts by itself in a new world, and the note on a
one-tile storage zone. Step 2: six tips that arrive when needed. Step 3: a How to play page,
from the title screen and the game menu. The owner said "Proceed with your recommendations" to
the plan below, then "move to the next steps, I'll test it later", so steps 2 and 3 were built
without waiting for their look at step 1. The "Decisions of mine" lists (1 to 15 for step 1, 16 to
30 for step 2, 31 to 42 for step 3) are what the builds settled without the owner. What is left,
and not planned in detail, is in `00_todo.md`: more tips, Goals after the first steps, a gentle
start, and rings inside the Craft and Place windows. Every test (260, `--all`) and the lint pass
with the three steps in. Nothing to reload: no script added a `class_name` or an autoload.

From the owner (2026-11-22): "I asked my sisters son to play the game, he's 11. His feedback
is that it is too difficult. He did not know to drag a storage area and made 20+ once cell
storage areas. He also had no idea what to do. How can we introduce some quests or perhaps
another way to guide the player initially but not hand hold them forever. Such as plant the
flag. Then maybe chop a tree, get some stone or even a help menu that explains how to get things
going." Then, to the plan: "Proceed with your recommendations."

## What went wrong, from the code

Three different faults, so three different fixes:
- **No goal.** A new colony is five Workers and a flag, with no goods. Nothing on screen asked
  for the flag: its tool started only from Colony → Settlement flag. After it, nothing said
  what a first camp is (a log, a crude workbench, a campfire, a bed).
- **Verbs that cannot be found.** The dock is eleven picture-only buttons, named on hover. The
  Storage tool's only hint was the keycap line "Drag · over clear, walkable ground".
- **No answer to a misuse.** A click in the Storage tool takes one tile, and zones never merge
  (doc 43), so each of the nephew's clicks made a zone of its own, and nothing said so.

## The plan

Three layers, each useful alone, built in this order. "Not hand holding forever" is the rule
for all three: nothing blocks the dock, progress is read from the colony and never asked for,
and each layer ends or goes quiet by itself.

1. **The First steps card** (this step), with the quick wins: the flag tool starts by itself and
   a one-tile storage zone is said out loud.
2. **Tips that arrive when needed** (step 2, built): each fires once per player, in a toast
   with the ring on the dock as its Show me, and is switched off in Settings. The one-tile zone
   note is the first of them. The others: idle dwarves ("waiting for orders", Orders pulsing),
   goods lying about with no storage, the first dusk with no light, food running low.
3. **A How to play book** (step 3, not built) from the title screen and the game menu: re-readable
   pages in the game's own pictures: the first day, orders, storage, rooms, food. Settings'
   Controls page already lists the keys.

Later, and not planned in detail: Goals that follow the colony's real ladder (the profession path
of doc 306), with the dwarves congratulating in the journal.

## Step 1: what is built

**A new world starts the flag tool.** `FirstSteps` starts it three seconds after the world's maps
are ready, in a world that is not loading, and only with a screen. The tool bar says "Click where
your camp should stand". Esc ends it as for any tool, and it is not offered again.

**The card** (`FirstStepsCard`, doc 23 "First steps") is a slab on the left edge, a third of the
way down, on its own layer (21): above the dock, under the windows. Eight steps, each with a
mark; the one to do now is open: its line, how in a few words, the pictures of the buttons to
press and Show me.

| # | Step | Done when | The guide rings |
|---|---|---|---|
| 1 | Plant the flag | the settlement is founded | nothing while the flag tool is on, else Colony → Settlement flag |
| 2 | Chop a tree | a tree is marked for felling, or any log is in the colony | Orders → Chop trees |
| 3 | Gather some stone | a boulder or scree is marked, or a rough stone is in the colony | Orders → Clear stones |
| 4 | Make a storage area | a storage zone of four tiles or more | Zones → Storage |
| 5 | Make a crude workbench | a crude workbench stands | Craft → Rudimentary; nothing while a dwarf makes it; Place when it is made; nothing while Place's tool is on or a dwarf sets it up |
| 6 | Light a campfire | a campfire stands | as 5 |
| 7 | Make a log bed | a log bed stands | as 5 |
| 8 | Dig into the rock | a mining task is open | Orders → Mine blocks |

**The ring** (`GuideRing`) is a hay outline with the dock's cut corners that breathes round the
button to press: the dock's button first, then the shelf's tile or the menu's entry once it
opens (`DockUI.guide_button`). It goes away when the button is pressed, so the player is left to
click in the world.

**The steps are data** (`data/guide/first_steps.json`, read by `FirstSteps`): a step is done when
any of its `done_when` conditions holds, a condition being a fact and its least value. The facts
are in `FirstStepRules.FACTS` and answered by `GuideFacts` from the live colony: flag, tool_on,
tasks, stock, tagged, installed, planned, crafting and zone_cells. `FirstStepRules` is pure and
`FirstStepsTest` runs it on stand-ins. Changing a step, its order or its words is an edit to the
JSON.

**Progress is the colony's, not the save's.** A step done stays done, kept in
`user://first_steps.cfg` under the settlement's name, founding day and world seed, so a colony loaded again
does not start over, and an order that is finished does not un-tick a step. Saves hold nothing,
so none ends. What a colony had done before it loaded is not news.

**When it shows.** For `max_age_days` (4; six since doc 320) after the founding, until the eight are done, and
while the Interface setting **First steps** is on. The card's ✕ and finishing the last step turn
the setting off for later colonies; Settings → Interface → First steps → Show brings it back. A
colony that is older, or done when it loaded, shows nothing.

**A dwarf says each step done.** A line in the colony's events ("Guntris: “Good timber. Now
we're getting somewhere.”"), as a toast and in Events, with Locate to the dwarf who said it.
Planting the flag has no line of its own: the founding has one. The last step adds "That is a
camp. The rest is up to you." and the card shows the finish for twelve seconds.

**A one-tile storage zone is said out loud.** After the click, the tool bar says "That zone is one
tile. Hold the button and drag a box to cover more ground."

**Not built from the plan:** names under the dock's icons while the card shows. The card's
pictures of the buttons to press and the ring do that work without moving the dock.

## Step 1: decisions of mine

1. **Eight steps, in this order.** The owner's own examples (flag, a tree, stone) came first;
   the rest follow the first camp as the Rudimentary page describes it (a bench, light, a bed)
   and end on the game's first verb, Dig.
2. **A step ticks on the order, not on the result,** for chopping, stone and digging: a player
   who clicks should see a tick at once, not wait a minute for a dwarf. The crafts tick when the
   piece stands.
3. **A storage area is four tiles.** A lone click, or a pair, is not a store.
4. **A campfire, not a torch.** A torch hangs on a wall, which a new camp does not have.
5. **Progress lives in `user://first_steps.cfg`, not the save,** under `name@day@seed` (the name
   alone is not enough: two new worlds can suggest the same name on day 1): a reload of a
   young colony is the likeliest thing a child does, and a save field would have ended the
   owner's saves again.
6. **Four in-game days.** About 48 minutes at normal speed after the founding; enough to finish
   and short enough that an older colony never shows it.
7. **The setting is global.** Finishing or ✕ turns First steps off for every later colony, on
   this machine, until Settings turns it on. The owner starts many colonies a week and needs it
   off once; a second player on the machine turns it on.
8. **The card is on the left edge,** where nothing else lives; windows open over it. It is not
   draggable, and folded or not is not kept.
9. **The ring is hay and breathes;** it is put away once the button is pressed, and while a dwarf
   works.
10. **The speaking dwarf is chosen by the line,** so the same line is said by the same dwarf in
    every colony, and the words are mine; two quote recipe flavour ("Every hall began as a stump
    and a dwarf with an axe", "Straw on logs beats stone on stone").
11. **The flag tool starts three seconds after the maps are ready,** so a loading screen is
    over and a saved colony has had time to restore; and not without a screen, so no test sees
    it. If the colony turns out to be founded, the tool is ended.
12. **The one-tile note is on the tool bar, every time,** not a toast: it stays beside the dock
    while the player decides what to do.
13. **Show me takes the camera,** nothing more: the nearest tree or boulder to the flag, or the
    flag. No marker is put on it.
14. **The bed step asks for four logs,** which a colony that has only chopped one tree may not
    have. The card's text says so ("It takes four logs"); a second chop is the player's to order.
15. **A step stays ticked once seen,** even if the evidence goes (the logs are used up). A step
    ticked by another route, such as a log from a stamped crate, ticks too.

## Step 1: not built

- **Tips** (step 2) and the **How to play book** (step 3), as above.
- **Dock names under the icons,** see above.
- **A gentle start** (a few goods at the founding, or Workers doing chores unasked): not
  recommended in the plan, so not built. A guide fixes "no idea what to do"; it does not shorten
  the chain from a log to a bench to a campfire. The owner's call after watching a new player
  with the card.
- **Reading the nephew's play:** the card is a guess at what he needed. The better test is the
  next new player.

## Step 1: what to watch

- Whether the card's words are the words a child reads, and whether eight steps are too many.
- Whether the ring is seen, and whether it is too loud for a player who knows the dock.
- The Craft and Place steps, where the guide only points at buttons: the recipe window and the
  Place window have no ring of their own.
- Reloading a young colony halfway: the ticks should stay.
- The card at the owner's own screen size and UI scale.

## Step 1: how it was checked

- `FirstStepsTest` (new): the data, the rules on stand-ins, the system on a real flag controller
  with tasks and dwarves, the progress file, the events, the setting, the age, the finish, the
  card at 960×540, 1280×720 and 2560×1440 clear of the dock, and `DockUI.guide_button` as the
  shelf and the Craft menu open.
- The gate (55 of 55), the whole ui area (36) and the lint pass (2026-11-22).
- `FirstStepsTest` also checks the one-tile zone's order ("1 cell", "4 cells") and its note on the tool
  bar; it caught the "1 cells" the order used to say.
- Show me, run for real in a new world from 60 blocks away: the camera ended within a block of the
  nearest tree, the nearest loose stone and the flag (`tmp/proposals_20261111/first_steps/ShowMe.gd`).
- Pictures of the card in a new world, from the first screen to a camp under way:
  `tmp/proposals_20261111/first_steps/world/`.

## Step 2: tips that arrive when needed

**What it is.** `GuideTips`, a scene system beside `FirstSteps` (data `data/guide/tips.json`, doc
23 "Tips"): a short word at the moment a player is stuck, once for each player. A tip comes as a
toast in the hay band with the picture of the button it names, and the ring breathes round that
button for twenty seconds, which is its Show me (a toast takes no clicks).

| Tip | Its moment | The ring |
|---|---|---|
| `drag_zone` | two storage zones of one tile, at once, even while the card shows | none: the Storage tool is in hand |
| `loose_goods` | four goods or more on the ground and no store at all, for 20 s | Zones → Storage |
| `storage_full` | four goods or more on the ground, stores standing and none with room, for 30 s | Zones → Storage |
| `idle_dwarves` | three dwarves or more idle, for 60 s | Orders |
| `dark_camp` | night with no campfire or hearth standing, for 20 s | Craft → Rudimentary |
| `no_food` | a day old and no food of any kind in the colony, for 30 s | Orders → Harvest plants |

**How it behaves.**
- **Due** means every `when` fact holds and no `unless` fact does, without a break, for the
  tip's `hold_seconds`. The facts are the first steps' (`GuideFacts`, `FirstStepRules.FACTS`),
  with seven new ones: `age_days`, `night`, `idle`, `loose`, `stores`, `room` and `small_zones`.
  A condition may now say `max` as well as `min`, and `when` is all-of where `done_when` is any-of.
- **One at a time:** not before 60 s of the colony's life, and 120 s between two. An `urgent` tip
  (the one-tile zone) skips both. Tips are **quiet while the First steps card shows,** which says
  the same things, except `drag_zone`.
- **Once for each player:** a tip seen is kept in `user://tips.cfg`, for every colony. Settings →
  Interface → **Tips** (Show or Hide, default Show) switches them off. Nothing is saved with a
  colony, so no save ends. A tip is never in Events: it is about the player, not the colony.
- **Shared parts:** `GuidePoint` (the pictures of the buttons a point names, which the card
  now uses too), `GuideRing.aim`, `ToastStack.show_tip` through `DockUI.show_tip`, and
  `FirstSteps.find` for a tip to ask whether the card shows.
- **Timing counts the system's own ticks** (one a second), not game time, so a tip follows the
  player's attention whatever the speed, and the test sets it without waiting.

**Not as planned:** the plan said "a toast with Show me". Toasts take no clicks, so the ring is
the Show me; a tip about a place in the world (goods on the ground) does not move the camera.
The plan's "food running low" is the earlier "no food" tip, since Events already warns once dwarves
cannot find food.

**Decisions of mine in step 2** (numbered on from step 1's):

16. **Six tips,** the plan's five and `storage_full`: a zone holds one good to a tile, so a
    first four-tile zone is full within minutes and goods lie about again with nothing to say why.
17. **A tip is a toast, not an event.** It is about the player, not the colony's history, so it
    is not in Events or in the save. Its band is hay, to tell it from an event (people), a
    warning (rust) and the player's own message (moss).
18. **The ring is the Show me,** for the reason above.
19. **Once for each player, not each colony,** in `user://tips.cfg`. To hear them again, delete
    the file; Settings has no button for it.
20. **One setting for all tips,** apart from First steps' own: a player may want one without the
    other.
21. **Quiet while the card shows,** since it says the same things; `drag_zone` is the one the card
    cannot prevent, so it is not quiet.
22. **The moment must last,** 20 to 60 seconds, so a dwarf between two jobs is not "waiting for
    orders".
23. **A start delay of a minute and a gap of two minutes,** one word at a time. The numbers are in
    the data.
24. **Three idle dwarves,** not two: with five Workers, two idle is a colony at work.
25. **Idle is the roster's group,** as the dock's count has it, without that count's 2.5 s wait.
26. **A fire is a campfire or a hearth,** not a torch: a torch lights a wall and warms nothing, and
    the words say "light and warmth", which `campfire.json` gives (`light_source`, `heat_source`).
27. **"No food" is no food of any kind,** by the item tag `food`, after a day. Dwarves forage
    when hungry (doc 41), so it is not an emergency, and the words say so before they name
    Harvest plants.
28. **The words are mine,** 80 to 160 letters, three lines of a toast at most; "Undo takes the last
    one back" does not name the key, since the tool bar's Undo is on screen.
29. **A tip's picture is its first point's,** the menu entry's icon, else the dock button's.
30. **The ring ends** when its button is pressed, once seen, or after `ring_seconds`.

**What to watch when it is played.**
- Whether a tip comes too early or too late, and whether three lines of words are read.
- Whether `idle_dwarves` is wrong for a player who wants their dwarves idle (they hear it once,
  and Settings switches it off).
- Whether the toast is long enough on screen (12 seconds) for a child.

**How it was checked.**
- `GuideTipsTest` (new, in the ui area): the data (every fact, dock button, entry, furniture id and
  item tag it names exists), the rules on stand-ins (`min`, `max`, all-of, any-of), the new facts on
  real zones, dwarves, loose goods and the clock, and the system: the urgent tip, once only, the gap,
  a moment that breaks and starts again, the ring and its end, quiet while the card shows, the
  setting, and what a player has seen kept for a later game. Raising a tip's hold time by five
  seconds makes it fail, as it should.
- Pictures of each tip in a new world: `tmp/proposals_20261111/first_steps/world/tip_*.png`.

## Step 3: the How to play book

Built 2026-11-22, after steps 1 and 2, on the owner's "move to the next steps, I'll test it later".
It is the plan's third layer: pages to read again whenever the player wishes, from the title screen
and the game menu. Unplayed. Rules are in doc 23, "How to play".

**What is built.**
- **A How to play… button** on the game menu's page and on the title screen, each beside Settings…
  in one row. It opens a How to play page inside the menu window, as Settings… opens its page
  (`GameMenu.open_page` from the title; Back, ✕ and Esc as for Settings).
- **The page** (`HowToPlayPanel`): a tab for each of eight topics (First day, Getting about, Orders,
  Storage, Crafting, Rooms, Food, Dwarves), the open topic's intro, and its rows: a picture on its
  family tile, a title, a line or two and, for some rows, the keys that do it on keycaps. Fifty
  rows in all.
- **The data** is `data/ui/how_to_play.json`, read through `UIRegistry.get_how_to_play()`. A row's
  picture is a dock button, a menu entry, a time or view button, a good, a piece of furniture or a
  path, so the book shows the same pictures as the buttons it names. Keys come from the input map.
- **`HowToPlayTest`** (new, in the ui area) checks the data, the page from the menu and from the
  title, the tabs and rows, the keys, and the fit at 960×540, 1280×720 and 2560×1440 with every
  topic open. Breaking a picture's id and typing a key in the data each make it fail.
- **The title screen's column** now rises, on a screen too short for it, just far enough for its
  last line to show. It overflowed by 7 px at 960×540 with a save on its board before this.

**Decisions of mine in this step.**

31. **Eight topics, in the order a new player needs them.** From the draft topics all eight stayed
    (none was thin); Place went into Crafting, and the camera, pause and speed, the slice, the views,
    clicking and Events and Inventory into Getting about.
32. **How to play… sits beside Settings…, not on a row of its own,** on the menu and the title. The
    game menu was made to fit 1280×720 and the title's column does not with a save on its board:
    with a fifth stacked button it ran 57 px off a 720 px screen. A pair costs no height.
33. **The title's column rises on short screens** rather than shrinking its buttons, which are sized
    by the screen's height as the rest of the title is (doc 23, "The title screen").
34. **Tabs in rows,** two rows of four for eight topics, each tab filling its row. One row does not
    fit eight tabs at 720 px, and a row of five with three under it looked unfinished.
35. **A row is a picture, a title and a line,** the book's own pictures of the real buttons and goods
    rather than drawings of its own, so what the player reads is what they will find on the dock.
36. **The inset is as tall as the tallest topic and scrolls,** as Settings' is, and the intro stays
    outside it: a topic's first line is always in view and the window never changes size.
37. **Keys are never typed.** A key line names input actions, whose keys come from the input map, and
    the mouse's words are the Controls tab's own; the test fails on any other word.
38. **The data is UIRegistry's,** beside `controls.json`, the key list's data. The page's name, Back
    and the Esc hint stay in code as Settings' captions do.
39. **First day says why, not how.** The First steps card keeps the how-lines, so the page gives each
    step's reason and the same buttons' pictures, with one row on hiding the card and bringing it
    back (Menu, Settings, Interface, First steps).
40. **Less rather than more where unsure.** No number of dwarves (the squad is an export), no claim
    about the Brewer, Trade, animal pasture or hunting (planned), and every other claim from a design
    doc or the data: rooms from doc 34, food from docs 41 and 42 and the changelog, trades from doc 41
    and the recipes, storage from doc 23 and the furniture data.
41. **Lengths are limits the test keeps:** a tab's title 14 letters at most, a row's title 29, a line
    280. Titles like "Blacksmiths" and "Rooms tool" keep one capital, as the naming lint asks.
42. **The page opens on the topic last open,** as Settings opens on its last section.

**What to watch when it is played.**
- Whether the lines are the right length and the words ones a child reads; whether the first
  rows of each topic are the ones wanted.
- Whether two rows of tabs read as tabs at 1080p, and whether the pictures are what a new player
  expects to find ("Click to see" shows the character sheet's picture).
- That the topics stay true as the game changes: a new trade, room type or food belongs in the
  JSON.

**How it was checked.**
- `HowToPlayTest`, and `GameMenuTest` and `TitleScreenTest` unchanged; the lint.
- Pictures of every topic at 1280×720 and 2560×1440, and at 960×540, with the menu's new row and
  the title screen: `tmp/proposals_20261111/how_to_play/pictures/`.
- Not checked: a real session of reading the page with a child.


