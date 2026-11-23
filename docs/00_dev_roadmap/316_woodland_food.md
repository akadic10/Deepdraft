# 316 — Woodland food

**Status (2026-11-22):** all three steps are built and none has been seen in play: the plants
and the picking, and drying, on 2026-11-21; the balanced diet on 2026-11-22, on the owner's
"proceed with the diet". The rules live in doc 42 ("Woodland food"), doc 44 ("Mushroom rack")
and doc 41 ("A balanced diet"), with notes in docs 13, 23, 31, 61 and 62; what is left is in
`00_todo.md`, "Woodland food left for later". This doc stays until the owner has looked:
"accepted" retires it. **Saves from before the diet no longer load.**

From the owner (2026-11-21): "I want some more wild food variety the dwarves can use, I am
thinking of mushrooms in the fall. Spring also has no wild foragables for Dwarves, help me see
what makes sense".

The owner's picks, in three answers the same day:
- On the first proposal: mushrooms tied to old trees and rain ("yes, agree with your take"),
  "morels and garlic" for spring, "mushroom drying sounds good, we'll add cooking with them
  later", and "I do want to consider benefits for a balanced diet, or some type of buffs and
  debuffs if they only eat one thing ever".
- On the sheet of looks and the plan: "Mushroom look A / Garlic look A / hmm no moss all year,
  mushrooms should spawn elsewhere near trees that season, players can plant trees that might
  host mushrooms the following year / Diet A, but plan on more cooked food later such as bread /
  5 agree" (5 was the go-ahead for the three steps, one session each).

## What was built (step 1)

| What | What the player gets |
|---|---|
| Morels | Spring. They come up near old oaks and pines on the season's first day and on the day after any day of rain or storm, stand three days, and give 4 a picking |
| Penny buns | Autumn, by the same rule |
| Wild garlic | Spring's first day, near old oaks. A carpet that stands all spring and gives 8 at its one picking |
| Picking | Orders → Harvest plants or the plant's window; any dwarf, 3 seconds; the goods land and the plant is gone. A famished dwarf picks one for itself, and a Farmer picks those in a field |
| Events | "Penny buns are up after the rain." and the like, with Locate to the plant nearest the dwarves |
| Goods | Morel, Penny bun and Wild garlic: crates at three fills, inventory pictures, a mushroom's serving in the hand |

**Where it differs from the plan the owner saw,** all from the owner's second answer:
- **No moss, and no fixed patch.** Each coming-up chooses its trees afresh, about one old tree
  in three, and a tile within five of the trunk. Nothing marks a tree between times.
- **A picked plant is gone.** The plan had a patch that rested and came up again; now a plant
  is one picking, and the next coming-up brings new ones elsewhere.
- **Trees the colony grows count,** from the year after they were sown. The plan had left
  planted trees out and had felling end a patch for good; now felling only leaves one tree
  fewer for the next time.
- **Wild garlic follows the same rule,** chosen afresh each spring, and is gone when picked (the
  sheet's "picked" look, the leaves cut low, is not used).

**Decisions I took while building** (they hold unless the owner says otherwise):
1. **Afresh at every coming-up, not once a season.** The owner's words fit both; with no mark
   between times a season's fixed spots could not be told from fresh ones.
2. **Five tiles from the trunk,** not at its foot. At three, most plants stood in the crown's
   deepest shade or behind the trunk in the first pictures from the colony.
3. **The clump keeps its small moss cushion** from the picked look A; it comes and goes with
   the mushrooms.
4. **A tree grown from seed** counts from the year after its sowing year, and only once
   mature. A pine sown in spring is mature by summer, so "the following year" is the rule
   that waits, not the growing.
5. **Felling takes nothing that stands.** A plant up near a tree stays its three days when the
   tree is felled.
6. **Never cleared.** Clear plants does not take them; building or digging does, without goods.
7. **Everything comes up together,** the world over, so one line in Events is true everywhere;
   Locate goes to the plant nearest the dwarves.
8. **The words:** the three goods' descriptions, the plants' descriptions, five Events lines,
   and the window's "Up · day 2 of 3", "Up until spring ends" and "4 × Penny bun · then it is
   gone". A dwarf's panel reads "Harvesting penny buns".
9. **Names:** Morels, Penny buns and Wild garlic for the plants; Morel, Penny bun and Wild
   garlic for the goods. The plump helmet stays the dwarves' cave crop for later.
10. **The crates and the mushroom serving** are the art fork's designs in the vegetable
    crates' family; the owner has not seen them
    (`tmp/wild_food_20261121/art/woodland_art_installed.png`).
11. **A third of the trees** (`share` 0.34), 4 and 8 a picking, three days, and keeping times of
    3, 3 and 4 days: the plan's starting numbers, in `data/flora/woodland_plants.json`.

**Checked:**
- `WoodlandFoodTest`: the hosts (no sapling, felled tree or this year's seedling), the tiles,
  the same choice for the same day, Events, the window, an order picked by a dwarf, a save and
  load with an order, a famished dwarf's picking, three days, rain, summer, spring's morels and
  garlic, a seeded oak the year after, a block built on a plant.
- The gate (55 of 55) with the lint, and the flora, farming, saves, storage, dwarves, art, ui,
  crafting, world and wildlife areas.
- In a copy of Torvik: 500 penny bun plants on autumn's first day, 481 morels and 337 wild
  garlic on spring's, all on valid ground; four and two within 64 blocks of the colony.
- A real order in that copy: of five penny bun plants within 80 blocks, dwarves picked the two
  on the colony's level within 20 seconds. Three were not taken in two minutes: two lie eight
  blocks below the plateau and one 61 blocks along it. Their orders stayed "Marked for
  harvest"; I did not find out whether a route exists, and far bushes are sent for the same way.
- Cost at the owner's camera: 4.13 ms a frame in summer, 4.35 ms with 818 plants standing,
  4.12 ms with them taken away. A coming-up takes about 20 ms.
- Pictures from the colony copy: `tmp/wild_food_20261121/check/`.

## What was built (step 2)

The owner's picks (2026-11-21): "I think the Ranger should have a different drying rack for
mushroom drying"; on a first sheet of three looks, "I think they all look good, first we need to
discuss if this drying rack is going to be made by the ranger or carpenter. If ranger, I think we
need to review some rudimentary options"; "Let's present a new sheet with the Ranger making
it."; and on that sheet, "1, C / Batch size 4 / Name Mushroom rack / two matching logs is good".

| What | What the player gets |
|---|---|
| Mushroom rack | The Ranger's second workbench: one thick forked trunk with four pointed stubs, on one tile. Crafters → Ranger → Workshops, two matching logs and 12 seconds at the crude workbench, made by a Ranger; installed through Place → Food |
| Dried mushrooms | Crafters → Ranger → Food: four morels or four penny buns, one kind a batch, set on the rack by a Ranger. They dry there for a day, on show, and a Ranger takes down four dried mushrooms, which keep 30 days |
| The rack's window | Dry mushrooms opens the Ranger's page; while a batch dries, "4 penny buns · about 14 hours left" |
| Goods | Dried mushrooms: crates at three fills, an inventory picture, the mushroom serving in a darker brown |

**Decisions I took while building** (they hold unless the owner says otherwise):
1. **One dried good** for morels and penny buns, as proposed before the picks.
2. **Times as the fish rack's:** 12 seconds to set a batch, a day to dry, 4 seconds to take it
   down.
3. **The Ranger's catch log counts fish only.**
4. **The rack shows both kinds** (two penny buns, two morels) whichever kind dries, as the fish
   rack shows the same two fish for every fish.
5. **The stems' colour** is the second sheet's warmer cream (`D6BC88`, a darker neck `B08F5A`).
   Under a cap they still come out grey-blue at midday: pale things in shade take the sky's
   colour (doc 64).
6. **Worked from any side,** hands 1.2 blocks up; its box is one tile, two blocks high.
7. **The words:** both recipes' descriptions, purposes and flavour lines ("What the rain gave,
   the wind keeps."; "Light as bark, and welcome as bread in midwinter."), the piece's
   description, "Dry mushrooms", the Ranger page's description and hint, and the career's two
   lines that named only fish.
8. **The dried mushrooms' crate** is the art fork's design; the owner has not seen it
   (`tmp/wild_food_20261121/art/mushroom_rack_installed.png`).

**Checked:**
- `MushroomRackTest`: the recipe's goods, the rack on the Ranger's page and under Food, its
  window, the order's words, a batch of one kind only, Rangers only, four carried in one trip,
  set by hand and on show, the rack's words while drying, a save, one batch a rack, the
  take-down, and the rack made from two logs by the Ranger.
- A real order in a copy of Torvik: the colony's Ranger, 34 blocks away, brought the four penny
  buns as one crate and had them on the rack ten seconds later at triple speed; the rack read
  "Drying 4 penny buns · about 24 hours left", then "4 dried mushrooms · waiting for a
  Ranger", and four dried mushrooms lay beside it once taken down. Pictures:
  `tmp/wild_food_20261121/check/rack_*.png`.
- The gate with the lint, and the art, crafting, fishing, furniture, storage, ui, dwarves,
  rooms, saves and flora areas.

## What stands already

- **Five wild foods, all fruit.** Wild strawberries ripen in spring and summer, blueberries in
  summer, elderberries in autumn; apples and juniper berries are picked once each autumn; winter
  has nothing. Spring was not empty, but it had no food of its own, and a colony that starts on
  summer's first day meets spring on day 64.
- **Counted in a copy of Torvik's world** (one seed; `tmp/wild_food_20261121/`): 468 strawberry,
  279 blueberry and 302 elderberry bushes, 1,555 old oaks and pines, 11 reed clumps. Picking
  everything within 64 blocks of a site once gave, at the median of 227 low and 77 high sites:

  | | Spring | Summer | Autumn |
  |---|---|---|---|
  | Low ground (up to Y43) | 21 | 33 | 47 |
  | High ground (Y44 and up) | 3 | 6 | 36 |

  Five dwarves eat 15 portions a day.
- **The forest fed no one.** Bushes keep clear of trunks and stop at Y43. A low site has about
  23 old oaks and pines within 64 blocks and a high one about 14.
- **Bushes don't stay wild.** Move and Uproot bring them home: Torvik's save has eleven in a
  grid by summer day 4.
- **Every food is the same meal.** Each fills 0.6 of the Food meter, and no thought notices what
  was eaten. Happiness itself changes nothing a dwarf does: it sets the face, the concern badge
  and a grumble in a chat. Hunger is the one food effect on work (10% and 25% slower).
- **The Ranger's drying rack** takes a batch of two fish of one kind for a day and gives two
  dried fish that keep 30 days (doc 44).

## What was built (step 3)

The owner picked A on 2026-11-21, "but plan on more cooked food later such as bread", and said
"proceed with the diet" on 2026-11-22.

| What | What the player gets |
|---|---|
| Kinds | Every food is fruit, vegetables, fish or mushrooms. Wild garlic is a vegetable, and dried fish and dried mushrooms are the kinds they were |
| Memory | A dwarf remembers a kind for three days after eating it |
| One kind | After three days of one kind alone: "The same food every day", 5 happiness less and work 5% slower |
| Three kinds | "Well fed", 5 happiness more and work 5% faster |
| Four kinds | "A rich table", 8 happiness more and work 5% faster |
| Choosing | A hungry dwarf counts a food up to 16 blocks nearer the longer it has gone without its kind, so it takes its kinds in turn and stocking them is enough |
| Seen | Under Food on the character sheet: a tile for each kind, lit once eaten, and the diet's line. The thought on the Mood tab, lines in the journal, a grumble in a chat |

**Where it differs from the plan the owner saw:**
- **The lean grows.** The plan had a dwarf walk "up to 16 blocks further for a kind it has not
  had lately". Built flat, that only acts once a kind is forgotten, so a well-fed dwarf would
  lose "Well fed" for part of a day every three days. It now grows from nothing just after a
  meal to the full 16 after three days, so a dwarf takes its kinds in turn and keeps them all
  in mind.
- **Grilling gives way once.** A fish to grill came first at every meal near a burning
  campfire. Left so, a colony with a fire and fish would eat fish only and get "The same food
  every day" with fruit on the shelf. Straight after a meal of fish a dwarf now looks at all
  the food; a fish it ends up with is still grilled.
- **The kinds have tiles of their own:** four small pictures. A food's own picture is its
  crate, and four crates look alike at that size.

**Decisions I took while building** (they hold unless the owner says otherwise):
1. **The lean grows over the three days** (above).
2. **Grilling's turn** (above).
3. **The drag waits three days from a dwarf's first meal.** After that, dropping to one kind
   counts at once: fish alone since the fruit was forgotten is already three days of fish.
4. **Two kinds give and take nothing,** and so does no meal remembered.
5. **A step has no hours.** It lasts while the kinds remembered stay as they are, and the
   journal notes it when it begins.
6. **Work is moved wherever hunger moves it,** by the same multiplier: hunger's share times
   the diet's.
7. **Dried food is the kind it was.** Dried fish is fish and dried mushrooms are mushrooms.
8. **The words:** the three thoughts' names are the plan's. Mine are their lines ("Work speed
   −5% until they eat another kind of food", "Work speed +5% while their meals stay this
   varied"), the help ("Stock a second kind of food: fruit, vegetables, fish or mushrooms."),
   the sheet's lines ("2 kinds of food in the last 3 days", "Fish · eaten 5 hours ago",
   "Vegetables · not eaten in the last 3 days") and seven journal lines.
9. **The four tiles' look:** two blueberries under a red berry, a carrot, the lake's perch
   from the side, and penny buns. The owner has not seen them
   (`tmp/diet_20261122/kind_icons.png`).
10. **A kind gone without is dim,** not hidden, so the row always shows all four.
11. **No Events warning.** The mood, the journal and the sheet carry it.
12. **Saves from before end,** by the standing rule: a dwarf's save holds its diet.

**Checked:**
- `DwarfDietTest`: every food has a kind; the memory and its three days; each step and the
  three-day wait; the thought, its points and its lines; hunger and the diet together; the
  lean, loose and stored; a real dwarf walking past the blueberries for the trout; nine meals
  with three kinds side by side (each at least twice, none twice running, well fed from the
  third meal on); saving; the sheet's tiles and lines.
- `CampfireGrillTest`: at a burning fire, straight after fish the meal is the fruit; after
  the fruit a fish is grilled again; with fish alone it grills fish after fish.
- The whole suite with the lint.
- Pictures of the sheet: `tmp/diet_20261122/diet_three.png` (well fed, the same food, and the
  Mood tab).
- **Not checked in a colony:** the owner's saves no longer load, so no real colony was run.
  Dwarves ate through the diet only in the tests' small world.

## Steps

1. **The plants and the picking.** Built 2026-11-21.
2. **Drying.** Built 2026-11-21: the mushroom rack, dried mushrooms and their recipe.
3. **A balanced diet,** A. Built 2026-11-22, so that cooked food and bread can join: a new
   kind is a word on its foods and an entry in `food.diet.kinds`, and a dish of several kinds
   names them all in `food.kinds`.

## Not in this plan

- Cooking with mushrooms and garlic, and bread (the owner: later), and grilling mushrooms at
  the campfire.
- A fourth berry bush, nuts, reed shoots, eggs and winter forage. The count ruled out reed
  shoots (11 clumps in the world) and doc 45 leaves eggs out.
- Mushrooms underground: the plump helmet and cave farming stay as planned.
- Sounds for picking: gathering by hand is silent today (`00_todo.md`).

## Build notes

- **Step 1's code:** `data/flora/woodland_plants.json` and three goods in `items.json`;
  `SurfaceDetailRegistry._load_woodland`; `scripts/components/WoodlandCrops.gd` (when and
  where); in `SurfaceDetailManager`, `_is_woodland`, `_complete_woodland`, `forget`,
  `_woodland_explorer` and the `woodland` part of its save; five lines in `event_log.json`;
  `WoodlandFoodTest`. The art is `tools/voxel_assets/woodland.py` with its palette under
  `woodland` in `tools/art_data/voxel_plants.json`.
- **`SurfaceFloraSpawner.gd` is at 1,499 of the lint's 1,500 lines.** Step 1 reads it only
  through `generated_tree_candidate`, `get_trees` and `get_tree_change`.
- **A new good touches** pinned counts: `ItemArtTest` (81 goods, 147 presentations),
  `FoodShelfTest` and `DwarfFoodTest` (21 foods), and the art tools' own
  (`test_coverage.py`, `voxel_expected.json`). A new piece and its recipes touch
  `FurnitureArtTest` (34 forms, 29 definitions), `WorkshopWindowTest` (seven workshops,
  sixteen recipes at the crude workbench) and `data/ui/place_catalog.json` (42 entries).
- **Step 2's code is data:** `data/furniture/mushroom_rack.json`, two goods, two recipes, the
  Place catalogue's entry and `MushroomRackTest`; no script changed for it. The art is
  `mushroomRack()` and `mushroomRackMushrooms()` in `tools/hearthblock/art/tier1.mjs`.
- **A first sheet's drying bed** (`tmp/proposals_20261111/mushroom_rack/`) could be a
  Carpenter's rack in planks later, taking more at a batch. That is my idea; nobody has asked.
- **Step 3's code:** `scripts/components/DwarfDiet.gd` (the memory, the steps, the lean, the
  sheet's words) owned by `DwarfFoodBehavior`; `key_margins` in both
  `advance_material_quote` searches; the thought in `DwarfMood.thoughts()` and its words in
  `thought_text()`; the row in `DwarfInspectorPanel`; `food.diet` in `task_config.json`,
  `kind` on the 21 foods, journal lines and the chat's picture; `DwarfDietTest`.
- **A new thought touches** `journal_lines.json` (its lines), `ColonyJournalTest`'s list, and
  `social.json`'s `complaint_pictures` when it is a bad one.
- **A food's picture is its crate.** Use an icon where a food has to read small.
- **Far orders:** in the colony copy, orders on plants below the plateau or far along it were
  not taken in two minutes. If the owner meets this in play, look at the scheduler's route
  search (`maximum_search_nodes`) before the plants.
