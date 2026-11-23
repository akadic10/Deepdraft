# 313 — Copper nails

**Status (2026-11-16):** built the same day on the owner's ask, and not yet seen in play. All
245 tests and the lint pass, and so do the art pipeline's own 76. The rules now live in doc 44 ("Copper nails", at its top), doc 62 ("Copper nails
are kept 24 to a crate") and doc 64 ("A nail's head is one copper cell"). This doc stays
until the owner has looked: "accepted" retires it, and "What is left" moves to `00_todo.md`
then. Later the same day the owner looked at four of the decisions again and picked two: a
piece's nails became one crate ("One crate for a piece's nails", below), and the plank pieces'
pegs became copper nail heads ("Copper nail heads", below). Of the other two, the owner agreed
that the plank pieces are what takes nails, and kept "rough stones" with the stone boards made
to match ("One name for rough stones", below). All 245 tests and the lint pass with the three
in.

## What the owner asked

> I want to introduce copper nails that are made from a copper bar. Copper nails should be
> needed for carpenter or other recipes where it makes sense. 1 copper bar perhaps makes 12
> nails. nails should follow the crate approach just like most food.

## What was built

**The good.** `base:item:copper_nail`, "Copper nail". It is kept 24 to a crate, with low, half
and full crates of its own, and is stored as Metal: in ground storage that takes Metal and on
the finished goods pallet, where a crate takes one quarter. A crate of nails is one heavy
carrying load, whatever it holds, as a crate of log torches is.

**The recipe.** Crafters → Blacksmith → Metal → Copper nails: a Blacksmith hammers one copper
bar into twelve nails on the anvil stone, in 12 seconds. A batch lands as one crate and the
next batch joins it, so two bars fill a crate. Each batch is one Blacksmith experience.

**What takes them.** The Carpenter's seven plank pieces, a nail to each plank:

| Piece | Planks | Nails |
|---|---|---|
| Tool rack | 2 | 2 |
| Plank bench | 2 | 2 |
| Raw materials crate | 4 | 4 |
| Finished goods pallet | 4 | 4 |
| Food shelf | 4 | 4 |
| Plank dining table | 4 | 4 |
| Board-game table | 4 (and its rough stone) | 4 |

One bar's nails make three tables, or six benches. A piece takes its nails one by one out of a
crate, on the ground or in storage, and the crate stays where it is with the rest. Its nails
come in a trip of their own, before the planks: a crate's load is all a dwarf carries.

**Words.**
- The seven pieces' descriptions say "nailed" where they said "pegged", and name their nails:
  "Made from four matching planks and four copper nails."
- A fixed ingredient a recipe takes several of is counted in the good's own words: the board
  heads "INGREDIENTS · 4 planks · 4 copper nails" and lists "4 copper nails · 12 available",
  and an order without them reads "Waiting for 4 copper nails".
- The Blacksmith's page, career card, menu tooltip and anvil stone say nails beside tools.

**The crate's look.** A shadowed heap of copper under loose square nails with pale hammered
heads, lying both ways; a half crate crosses two more over the heap and a full one lays one on
top. Drawn in `hearthblock_goods.nails`, installed through `build.py`, with its menu picture.
The review sheet, beside the copper bar and four other crates at the game's camera pitch, is
`tmp/copper_nails_20261116/review.png` (scratch, not in git).

**Tests.** `CopperNailTest` (new, in the crafting area) covers the good, the recipe, the seven
pieces, a bench that waits for its nails and then takes exactly two from a crate of twelve, two
batches joining into one full crate, and a crate carried onto the pallet and used from there.
Eight older tests that make a plank piece now put nails down first.

## What the player will notice

- **Plank furniture waits for nails.** In a colony from before, a queued plank piece reads
  "Waiting for 4 copper nails" until a Blacksmith has made some. Saves from before keep
  loading: no id changed.
- **Storage that takes Metal takes nails** without being told. A store narrowed to copper bars
  alone does not.
- **A piece's nails are one crate** in the Worker's arms and beside the bench, holding two or
  four (changed the same day, below; until then each nail was a small crate of its own).
- **Plank furniture shows its nails.** A small copper head stands wherever a board is fixed,
  where a dark wooden peg stood (changed the same day, below). Pieces already standing in a
  colony change with the rest.
- **Counts read in lower case** on the crafting board: "1 rough stone", "4 rough stones".

## Three slips found on the way

- **A later ingredient in a fuller crate stalled its order.** The board-game table takes its
  stone first and its nails second. The step that plans a later trip
  (`CraftIngredientPlanner`) saw only single goods, so nails in a crate holding more than one
  read as unreachable: the order said "Waiting for a reachable route" and waited out a retry
  before it went on. It is older than the nails: a second fish out of reach of the first did
  the same at the drying rack. The step now counts a fuller crate, as the first trip's does.
  `CopperNailTest` makes a game table from a crate of twelve and fails on the old line.
- **"Waiting for 1 copper bars".** An order for a copper tool, with no bar in the colony, named
  one bar in the plural, and the nails' order would have too. It reads "Waiting for 1 copper
  bar" now (`CraftingManager`, checked in `CopperNailTest`).
- **Two boards were a line too tall at 1080p.** The nails' own line under INGREDIENTS pushed
  the pallet's and the food shelf's boards past the window. Their descriptions were not the
  cause (four lines at any length tried), so their purposes were shortened to two lines.
  `CraftingBrowserTest` now says how many lines a board's words and ingredients take when one
  does not fit.

## One crate for a piece's nails (2026-11-16, later the same day)

The owner looked at four of the decisions below again. Of the third, shown a real table order
(`tmp/copper_nails_20261116/staging_sheet.png`: four small crates in the Worker's arms, then
set down pushed into each other): "I think we said 24 nails can fit in a crate."

- **What changed.** A piece's nails are still lifted one at a time, from a crate on the ground
  or in storage, but each after the first joins the small crate already in the Worker's arms.
  One crate holding two or four is carried to the bench and waits there. The order takes as
  long as it did.
- **How.** `WorkerCraftOrder` counts the batch's units by what its goods hold, where it
  counted goods; `take_planting_item` joins a lifted unit into the carried crate
  (`ItemDropManager.join_cargo`, which the fruit picker's basket now shares); the pickup shows
  one hand gathering while the other holds the crate, as a picker's does. The rule is in
  doc 44, "Trips".
- **Kept.** A Worker interrupted with the crate at the bench leaves it to the order whole; the
  order counts its nails as its own, and a save and a load keep the claim.
- **Tests.** `CopperNailTest` watches a bench's nails from a loose crate, a game table's after
  its stone and a bench's from the pallet travel and wait as one crate with no nail lost or
  counted twice on the way, and a table's crate of four kept through sleep and a save.
- **Not changed.** The pegs in the drawings were picked next (below). The owner then agreed
  with what takes nails ("2, I agree with plank pieces taking nails") and kept "rough stones"
  (below).

## Copper nail heads (2026-11-16, later the same day)

Shown the seven plank pieces with a copper nail head in place of each peg, and eight ways of
drawing the head (`tmp/proposals_20261111/nail_heads/proposal_nail_heads.png`, scratch), the
owner: "I would go with "One cell" for copper heads". My pick had been the head two cells
square, as large as the peg.

- **What changed.** On the seven plank pieces every peg that fixed a board is a copper nail
  head: one cell, flush, in the copper bar's own colour. There are as many as there were pegs,
  at the same places: twelve on each table, four on the bench, twelve on the pallet, sixteen on
  the crate, eight on the food shelf and two on the tool rack. Their seven menu pictures were
  drawn again.
- **What stays wood,** because it is not a nail: the tool rack's three hooks, the two pegs that
  hold the bench's stretcher, and the board-game table's lines.
- **Where a head sits (my choice).** A peg was two cells square, so one cell cannot stand on
  its middle. On the sheet every head sat in the same corner of the old peg. Built, each sits
  on the middle of its board where the board has a middle cell, and the heads mirror each other
  from one end of a piece to the other: at most a cell from where the sheet showed them. The
  pallet's middle runner is four cells wide, so its row of heads is half a cell off the middle.
- **How.** `nail()` in `tools/hearthblock/art/tier2.mjs` paints the cell; the art data, the
  seven models and the pictures were rebuilt through the usual pipeline. No colour was added:
  the furniture's palette already held this copper (the smelter's bar, the anvil stone), and it
  is no wood's colour, so the game's recolouring for oak, juniper and applewood leaves it.
  Only the pegs' cells changed: each model's other operations are the same as before.
- **Seen.** The installed models were photographed in the game's world from the places and
  cameras of the earlier sheet, and laid beside it:
  `tmp/proposals_20261111/heads_built/nail_heads_built.png` (scratch). At midday the heads are
  small copper dots; by torch they are fainter. The food shelf's are on the outer faces of its
  ends and do not show from the owner's steep camera.
- **Plainer pieces.** The dark pegs were one of the marks that told boards apart at midday
  (doc 64). The strokes, the gaps and the step of tone from board to board still do; the heads
  are too small to.
- **More heads than nails.** A recipe takes a nail to a plank (two or four); the drawing shows
  every place a board is held, as it showed every peg. A dining table takes four nails and
  shows twelve heads. Not changed.

## One name for rough stones (2026-11-16, later the same day)

Asked to explain the fourth decision, I showed the words before and after: the hearth's board
went from "4 Rough stone" to "4 rough stones" and its order from "Waiting for Rough stone" to
"Waiting for 4 rough stones"; the anvil stone's and the stone stool's orders went from "Waiting
for 3 stone" and "1 stone" to "3 rough stones" and "1 rough stone". One loose end: those two
pieces' boards still headed "INGREDIENTS · 3 stone" and "1 stone". Of keeping the plural and
making the headings match, having none ("4 rough stone") or going back to "3 stone", the
owner: "A".

- **What changed.** The anvil stone's board heads "INGREDIENTS · 3 rough stones" and the stone
  stool's "INGREDIENTS · 1 rough stone", and the line under each reads as a fixed good's does:
  "3 rough stones · 5 available" (it read "3 stone · 5 allowed stone available").
- **The same rule for every recipe that can take one good alone,** since the board no longer
  asks which recipe it shows: the four copper tools' and the nails' boards head "1 copper bar"
  (they read "1 copper bars") and the copper bar's "2 copper ore" (it read "2 ore"). Their
  orders already waited in those words.
- **Unchanged.** A recipe that takes one of several goods keeps their kind: "4 planks",
  "2 fish", "2 timber", and "12 allowed planks available". Hints and status lines keep their
  short words: "Click a stone to allow it.", "Carrying stone to the workbench", "Choose allowed
  stone".
- **How.** `CraftingManager.sole_ingredient`, `own_goods_words` and `own_goods_line`; the board
  (`WorkerCraftingPanel`) asks them. `CopperNailTest` checks the words for eight recipes and
  reads the anvil stone's real board.
- **A number that changed with the words.** One good's line counts all of it the colony has,
  as a fixed good's line does. It counted only what the player had allowed, which differs only
  when the player has switched a recipe's single good off.

## Decisions of mine

For the owner's look; each is easy to change.

1. **A nail to each plank,** so two or four a piece. The numbers are in `recipes.json`.
2. **Only the seven plank pieces take nails.** A Worker's camp goods, the doors, the ladder
   and the torch are made before any copper. The carpenter's bench, the fence and the gate
   stay logs and take none. No stone piece and no tool takes any. Agreed by the owner on
   2026-11-16: "I agree with plank pieces taking nails".
3. **The Blacksmith makes them on the anvil stone,** under Metal beside the copper bar, in 12
   seconds, and a batch counts as experience.
4. **Nails are Metal.** They share the copper bar's storage category instead of getting one of
   their own.
5. **The descriptions say "nailed".** The tool rack's board is "nailed to a wall"; its three
   pegs are still pegs.
6. **The models were not redrawn.** The plank pieces' knot-dark pegs stood where the nails
   are. Settled by the owner on 2026-11-16: copper nail heads, one cell ("Copper nail heads",
   above).
7. **The crate's look,** above.
8. **Rough stone has a plural,** "rough stones", so the hearth's board reads "4 rough stones".
   A stone piece's order now waits for "3 rough stones" where it said "3 stone". Kept by the
   owner on 2026-11-16, with the stone boards made to match ("One name for rough stones",
   above).
9. **Two purposes were shortened** to fit the board:
   - the pallet: "Holds a packed piece, three copper bars, a crate of nails or four planks in
     each quarter. It is filled before ground storage." It names planks now, which it had left
     out;
   - the food shelf: "Holds six crates of food, three to a deck. It is filled before ground
     storage, and food keeps as it would on the floor."
10. **The recipe stands last on the Blacksmith's list,** so the anvil stone's window still opens
    at the copper pick.
11. **A new colony starts with no nails,** as it starts with no bars.

## What is left

- **Not seen in play.** The crates were drawn and checked on the review sheet only; a dwarf
  carrying one, nails on the pallet's deck and nails beside a bench have not been looked at.
  The nail heads were photographed in the game's world but not looked at in a colony.
- **Fish for the drying rack still travel as two small crates.** A recipe's own ingredient is
  not joined into one crate, because its last unit is worked in the Worker's hands; only the
  drying rack's two fish show it today. Joining them would need a crate split at the rack.
- **Iron nails.** Doc 44's Forge table still plans an iron nail, six from an ingot, for Build's
  wooden blocks. Whether it replaces the copper nail or stands beside it is for when iron
  arrives.
- **Build takes no nails.** Wooden blocks and walls cost what they did.
