# 321 — A cat for the colony

**Status (2026-11-23):** steps 1 to 4 are built (the cat, its eating, playing with it and the bond), and so
are its looks: the owner took all three of the proposal sheet
(`tmp/proposals_20261111/cat_looks/proposal_cat_looks.png`), so a new world brings a tabby, a ginger or a
black cat. All of it is unplayed. Left: step 5, the sounds, and more cats by trade or events, which waits for
those features (`00_todo.md`). The "Decisions of mine" (1 to 20) are what the plan settled without the owner;
the list under each built step is what building it settled.

From the owner (2026-11-22): "My 8 year old niece also said the dwarves should start with a pet, so I was
thinking they start with a cat. Should we create some bond system or at least some benefit for Dwarves playing
with the cat while not busy". Then, to the plan: "agree with all these and the cat needs to eat too, perhaps it
takes a fish from storage and if things get desperate fishes for itself or maybe hunts a rabbit or duck?"
And to the three looks (2026-11-23): "implement all three cats, a new game start picks a random one. The
dwarves will later have the opportunity to get more of them via trade or events".

## The answer

- **Yes to a small bond, built so that each step ships alone:** the cat, then its eating, then playing with it
  (the benefit), then the bond. A flat buff would make the cat wallpaper, and what a child remembers about a pet
  is "it likes Hema best", so the relationship is the feature. It stays one number per dwarf.
- **The cat eats, and never starves.** A hungry cat takes a fish from storage, as a dwarf takes a meal, so long as
  the colony is not short of food; failing that, and only when it is truly famished, it fishes for itself at the
  nearest water, and failing that it hunts a rabbit, or a duck that has come ashore. Hunger changes what the cat
  does and whether it will play; it never hurts it (as for dwarves and rabbits, doc 41 and 45).
- **The benefit is happiness:** a few points for playing, a few for a night with the cat curled up beside the bed,
  more for a best friend. Mood does nothing else in the game today (no work speed, no tantrums), so the cat cannot
  become a chore or an exploit. It does matter in one place: the newcomers' welcome (doc 320) needs the camp's
  average mood at Content or better, and a cat is worth enough to keep a hungry camp above Unhappy.
- **Kept out on purpose:** death, breeding, bowls and baskets, a second pet, any effect on work. The cat never dies
  or leaves, and wolves ignore it. Pet beds stay deferred (doc 62 keeps them "until domestication is approved"): a
  pet is not livestock, and approving the cat does not open the pasture.

## What the game already has

- **Company (doc 315, 41 "Company").** An idle dwarf already looks for company before it strolls or sits
  (`DwarfIdleBehavior` calls `DwarfSocial.start_chat`), under bounded searches and cooldowns, with poses
  (`DwarfTalkPose`), a thought that saves with the mood (`hello_hours`, `chat_hours`, `chat_with`), topics from
  deeds, and journal lines keyed by thought. The cat is a second kind of company, through the same door.
- **Thoughts are small.** A hello is +1 for 4 game hours, a chat +3 for 8, a quiet hour by the water +3 for 8, a
  grilled fish +6 for 12, a bedroom +10 for 24 (`mood` in `task_config.json`).
- **Animals are data and a small agent.** A species is a file in `data/animals/` (the rabbit has three model parts
  and a `visual_pose`), a `GrazerAgent` subclass for what it does, and `WildlifeManager` for spawning, the
  inspector card and the `wildlife` save section (doc 45). The four species' 23 parts are authored in
  `tools/hearthblock/art/wildlife.mjs`.
- **Eating has parts to reuse.** A dwarf finds a stored meal with `StockpileManager.advance_material_quote`, claims
  it with `StorageComponent.reserve_portion`, walks to a `withdrawal_stands` cell and `take_portion`s it, older food
  first (doc 41, "Food"); fish are ordinary items with `food.kind` "fish" (fresh ones keep 2 days, dried 30);
  `FishingSystem` keeps a stock for each water (lake, river, tarn, cave pool), which regrows (doc 42, "Fishing");
  a wolf hunts with a target, a bounded pursuit and `remove_animal(prey, "predation")`, leaving each prey kind a
  `minimum_population` (doc 45, "Wolves"); a duck is `mode` "land" when it is on the bank.
- **A cat can go indoors.** A door has no collision (`collision_regions` is empty in `door_2.json`), so a doorway
  is open ground to an animal, and animal navigation knows nothing of rooms or privacy. A bed is furniture, which
  an animal cannot stand on, so the cat sleeps beside it.
- **The founding card** already asks for the settlement's name (`FoundingCard`, 168 lines).

## The plan

### 1. The cat

- **Its look first.** Three concepts in real Hearthblock cells on a proposal sheet (a tabby loaf, a ginger with
  white socks, a black cat with big eyes), for the owner and their niece to pick from. Hearthblock only (doc 64);
  three parts like the rabbit (body, head, tail), a squash on each step like the others. Until they pick, a crude
  stand-in built through the same pipeline carries the feature.
- **The species:** `data/animals/cat.json`, a `CatAgent` beside `RabbitAgent`: it wanders near the camp (home is
  the flag), naps, and never flees a dwarf. New activity codes with words in `animal_words.json`. The agent runs a
  list of behaviour components in priority order, so eating, play and the bond are added without rewriting it.
- **It arrives with the flag** (Events: "Biscuit the cat has come with the flag"), at the same founding as the
  Workers. Its name is a seeded suggestion that the founding card lets the player type over.
- **Kept safe:** no arrival event, no hunting, no removal, not in a wolf's prey list; saved in the `wildlife`
  section (a `cats` array; saves from before end, as the owner has accepted); selectable, with its name on its card.
- **Not in this step:** eating, sound, play, bond, renaming.

### 2. Eating

- **Hunger** runs slowly: the cat wants about one fish a day. Hungry at half, famished at four fifths.
- **Hungry: a fish from storage.** The cat looks for stored fish within 40 blocks (the dwarves' own meal search,
  oldest fish first, so it finishes the fish before it rots), claims one, walks to the stand beside it, eats it
  (a few seconds), and is fed. **It leaves the stores alone while the colony is short of food** (the Colony page's
  Short line, three days, `ColonyVitals.short_days()`): dwarves come first, and the cat fends for itself.
- **Famished with no fish it may take: it fishes for itself.** At the nearest water within 24 blocks it sits on the
  bank for a minute and takes one fish's worth from that water's stock (`FishingSystem`), failing when the water
  is Fished out. A catch is eaten on the spot.
- **Still famished: it hunts.** A rabbit within 24 blocks, or a duck on land, by a short bounded chase; the
  world keeps a reserve (the cat takes no rabbit below 40 left, no duck below 8), the same rule that stops
  wolves emptying the woods. A catch is eaten there, and the cat is satisfied for a day.
- **Never starves:** if nothing works the cat waits and does not play (a hungry cat is not in the mood), Events
  says once, gently, that it is hungry ("Biscuit is hungry. A fish in storage would be welcome"), and nothing
  hurts it.
- **The cat's fish are counted with the colony's food:** about one a day, a third of a dwarf's portions.

### 3. Playing (the benefit)

- An idle dwarf with nothing in hand, awake and neither hungry nor tired looks for company: another dwarf first (as
  now), else the cat when it is within 12 blocks and not hungry. It walks over, crouches, pets the cat (a new
  `DwarfPetPose` beside the talk poses) for 6 to 10 seconds, and the cat purrs (a bob and a tail curl; the sound
  is step 5).
- **It gives "Played with Biscuit": +3 happiness for 8 game hours,** renewed by the next, once for each dwarf every
  3 game hours (a cooldown, so nobody pets all day). It saves with the mood like a chat.
- **Journal lines** ("Scratched Biscuit behind the ears until he purred like a kettle.") and a topic of talk (the
  newest deed can be "played with the cat"). One tip, once: "Your dwarves pet the cat when they have a moment.
  Select it to see who it likes best." And a row in How to play.

### 4. The bond

- **A bond is 0 to 100 for each dwarf, kept on the cat:** +5 for each play, +2 for a night beside the bed. It
  never decays: nothing to neglect.
- **Three words:** Acquaintance (0 to 19), Friend (20 to 59), Best friend (60 and over). Starting values, in data.
  The cat's person is the dwarf with the highest bond that is a Friend or better.
- **What it changes:** the play thought is one point more for a Friend and two for a Best friend. The cat curls up
  beside its person's bed when they sleep, and a dwarf who wakes with the cat there has "Slept near Biscuit", +3
  for 12 hours.
- **What the player sees:** the cat's card lists who it knows ("Hema · Best friend"), a dwarf's sheet says how
  they stand with the cat, and Events marks each rise ("Biscuit and Hema are friends now", with Locate to both).

### 5. Sounds (can wait)

Real recordings by default (CLAUDE.md, "Sound workflow"): a purr, a short meow when the cat is selected or greets
a dwarf, sourced and levelled the way the fishing and smelter sounds were. Until then the cat is silent, and
nothing else waits for it.

## The numbers (all data, to be tuned in play)

| What | Value |
|---|---|
| Hunger | rises 0.03 an hour; hungry at 0.5, famished at 0.8; a fish takes off 0.6 (one fish about a day) |
| Stored fish sought within | 40 blocks, only while the colony has 3 days of food |
| Fishing for itself | water within 24 blocks, about a minute, one fish's worth of the water's stock |
| Hunting | prey within 24 blocks, about 10 seconds; rabbits above 40 left, ducks above 8 and on land |
| Satisfied after a catch | 24 game hours |
| Play thought | +3 happiness, 8 game hours; +4 at Friend, +5 at Best friend |
| Slept near the cat | +3, 12 game hours |
| A dwarf plays again after | 3 game hours |
| A play lasts | 6 to 10 seconds; the cat is looked for within 12 blocks |
| Bond gained | +5 a play, +2 a night beside the bed |
| Tiers | Friend 20, Best friend 60 |

## Decisions of mine

1. **A small bond, not none and not a system.** One number per dwarf, three words, no decay.
2. **Benefit through mood alone,** so it feeds the welcome and cannot become a chore or a work buff.
3. **A cat, never livestock:** approving one pet does not approve domestication or the pasture.
4. **Hunger yes, death no** (the owner asked that the cat eat): hunger changes what the cat does and whether it
   plays, never its health. The cat never dies, leaves or starves; wolves ignore it.
5. **The cat arrives with the flag,** like the Workers, and is named at the founding.
6. **Play is company's second kind,** through the idle behaviour's existing door, with the same checks.
7. **A cooldown keeps it small:** one play per dwarf per 3 game hours, and a thought that renews, never stacks.
8. **The cat sleeps beside the bed,** since an animal cannot stand on furniture.
9. **Three parts, like the rabbit,** and the owner picks the look from three concepts.
10. **Sound is its own step,** since real recordings take a workflow of their own.
11. **No pet furniture yet.** A basket or a bowl would be the first piece of pet furniture and is doc 62's deferred
    item; it can be a later step if the owner approves it.
12. **The bond lives on the cat,** so a second pet later reuses it.
13. **The order of a meal** is the owner's: a fish from storage, then fishing, then hunting. Fishing and hunting
    wait until the cat is famished, so the colony gets the chance to feed it first.
14. **Dwarves first:** the cat does not take stored fish while the colony is Short of food (the page's line, typed
    once), and fends for itself instead.
15. **The cat's meal is the dwarves' search and claim,** not a copy: the storage quote, the portion claim and the
    withdrawal stand, with a claim id that no dwarf has.
16. **Hunting leaves a reserve,** like the wolf's `minimum_population`, so one cat cannot thin the woods; ducks
    only on land, since a cat does not swim.
17. **A hungry cat does not play,** so feeding it is the player's reason to keep fish in store, and nothing is
    ever punished.
18. **A hint, not an alarm:** Events says once that the cat is hungry, in the same voice as the rest.
19. **Components, not one big agent:** the cat's behaviours are a priority list of small components (wander and
    nap, eat, company), each in its own file.
20. **Renaming the cat later** (the founding card names it once).

## Step 1, built (2026-11-22, unplayed)

The cat arrives with the flag, wanders about the camp, sits and naps, can be selected and is saved. It was a
pipeline stand-in model until the owner picked the looks (all three: "The looks, built", below).
- **Data:** `data/animals/cat.json` (the species, a `settle` radius, a `wander` block), `cat_names.json` (48 names),
  `animal_words.json` (wandering, sitting, napping), `event_log.json` (`founded_with_cat`).
- **Code:** `CatAgent` (extends `GrazerAgent`), `CatBehavior` (the contract: `tick`, `serialize`, `restore`) and
  `CatWander` (the lowest behaviour); `WildlifeManager` gained `find`, `pet`, `spawn_pet`, `pet_spot`,
  `set_pet_home`, `suggest_pet_name` and `add_cat`, protects the cat (never prey, never removed, in no population or
  hunting pressure) and saves it in `wildlife.cats` (`SaveSnapshotValidator`); `FlagPlacementController` and
  `FoundingCard` carry the cat's name (a second field beside the settlement's; an empty one takes the
  suggestion; the same rules as the settlement's name).
- **Art:** a crude stand-in cat through the real Hearthblock pipeline (`wildlife.mjs`, 26 parts then), and an icon
  (`assets/ui/icons/cat.png`); both gave way to the three looks on 2026-11-23.
- **Tests:** `CatTest` is new (areas wildlife and ui); `WildlifeArtTest`, `RabbitWildlifeTest`,
  `WolfWildlifeTest`, `DeerWildlifeTest`, `DuckQueryReuseTest`, `SaveManagerRoundTripTest` and
  `SettlementNamingTest` were brought along.

Decisions made while building step 1:

21. **The wander is measured:** `stay_within` 6 and `home_pull` 1.0 keep the cat within 7.8 blocks of home in ten
    minutes, against 13.5 at the first guess.
22. **The cat starts fed and rested,** and `hunger_per_hour` and `fatigue_per_hour` are 0 until step 2.
23. **A second `spawn_pet` returns the existing cat.** With no standing room there is no cat, and Events names only
    the dwarves.
24. **`remove_animal` refuses the pet for every cause.**
25. **The cat's home is where it is set down** and follows the flag when it moves.
26. **On the founding card the two names share a row,** and Suggest another moved to the bottom row: stacked, the
    card was 342 px against 275 and crowded the flag at 720p. There is no Suggest another for the cat.
27. **A cat's name keeps the settlement name's rules,** and an empty field takes the suggestion.
28. **`founded_with_cat` is used only when dwarves arrived too.**
29. **`CatBehavior` is a base with defaults,** and components act only through the cat's public functions (the lint
    forbids `cat._x`).
30. **The group constant is `WILDLIFE_GROUP`,** because the lint's constants map collides on `GROUP`.
31. **The cat has no `hit_points`,** and its card shows only the Activity row, with "Cat" under its name.
32. **`WildlifeGallery` draws the cat.**

## Step 2, built (2026-11-22, unplayed)

The cat eats, in the owner's order, and is never hurt by being hungry.
- **Hunger** rises 0.03 an hour (the cat starts fed): hungry at 0.5, famished at 0.8; a fish takes off 0.6, about a
  fish a day. `data/animals/cat.json` has a `feeding` block for every number, and `CatFeeding` (the first behaviour)
  holds the order: store, fishing, hunting.
- **A fish from storage** (`CatFromStore`): the dwarves' own quote (`StockpileManager.advance_material_quote`, oldest fish
  first), a claim under id -321 that no dwarf has, `take_portion` at a withdrawal stand; then `CatRoute` plans the
  way once (an incremental search over the animal grid, up to 6,000 cells and about 1 ms a frame, through doorways
  and round walls) and the cat follows it. The radius is 40 blocks as the quote counts them, the route may go to twice
  that. The fish is taken on arrival after a last Short check, and eaten over four seconds. **It leaves the stores
  alone while the colony is Short of food** (`ColonyVitals.short_days()`).
- **Fishing for itself** (`CatFishing`): famished with no fish it may take, at the nearest bank within 24 blocks of a
  water that is not Fished out, a minute on the bank, then one fish's worth drawn from that water's stock
  (`FishingSystem.draw_fish`, written as a catch is).
- **Hunting** (`CatHunting`): a rabbit within 24 blocks (never below 40 left) or a duck on land (never below 8): ducks
  answer `can_be_caught_afoot()`, which every hunter respects, and the capture is the wolf's own machinery
  refactored into `prey_allowed`, `nearest_prey` and `capture_prey`. A catch satisfies the cat for 24 game hours.
- **The hint:** after two famished hours with no way running or ready, Events says once for that spell that the cat is
  hungry. The card gains an Appetite row so the player can see why it will not play, and `wants_company()` is false
  while the cat is hungry or eating.
- **Tests:** `CatFeedingTest` is new (area wildlife); `CatTest`, `DeerWildlifeTest` and `SaveManagerRoundTripTest`
  were brought along.

Decisions made while building step 2:

33. **The 24-hour satisfied time blocks only another hunt,** as the wolf's does, not the store or fishing.
34. **The hint is a text and a detail,** shown after two famished hours with no way running or ready, once for each
    spell; the spell saves (`famished_hours`, `hinted`).
35. **Each way waits its own retry time:** the store 1 hour, fishing 3, hunting 1. Waits are not saved.
36. **The fish is taken on arrival** (after a last Short check) and then eaten, so a save mid-meal loses nothing.
37. **Fishing skips Fished-out waters** when it searches and checks again at the draw.
38. **A hungry cat wakes from a nap to eat,** but not from a sit or from company's hold.
39. **A cat that ate far from home walks home** by route; the wander only drifts.
40. **The card gains an Appetite row,** so the player can see why the cat will not play.
41. **Stalking codes are the prey's own** (`stalking_rabbit`, `stalking_duck`) in `cat.json`.
42. **Ducks answer `can_be_caught_afoot()`** (on land only), and every hunter respects it.
43. **The icon is typed once in `cat.json`.**

A colony needs three days of food for all its dwarves before the cat touches the store (about 63 fish for seven
dwarves), so in practice it will often fend for itself or hint: the rule is one number, the page's Short line.

## Step 3, built (2026-11-22, unplayed)

An idle dwarf plays with the cat, for a few points of happiness.
- **The dwarf's part:** `DwarfIdleBehavior` gained the states `to_pet` and `petting` and asks for the cat right after
  the chat attempt; `DwarfPetPlay` holds the dwarf's part (the chat's own "who may" rules, the cat within 12 blocks
  and `wants_company()`, half the time it goes, a place to stand one block off). `DwarfSocial` shares its
  `free_for_company` check.
- **The cat's part:** `CatCompany` holds the cat in place while it is played with (`being_petted`), faces the dwarf and
  purrs in motion (a bob and a tail curl; no sound yet). `CatCompany.finish_play(dwarf_id, seconds)` is where a
  completed play lands and returns the bond tier (0 until step 4); `release(dwarf_id)` for one that did not complete.
- **The pose:** `DwarfPetPose` through `DwarfBodyRig.pet_overlay`: the dwarf squats beside the cat, drawn 1.0 to its
  left and 0.5 back, the right hand stroking its head (visual only: logic, size and navigation are the dwarf's).
  Pictures at the owner's camera with the dwarf on each side: the cat shows 94 to 98% from the north, east and west,
  and 36 to 65% from the south, where the dwarf's head covers part of it; only a camera-aware offset would fix that
  and it is not built (`tmp/proposals_20261111/cat_play/sheet_v4.png`).
- **What it gives:** "Played with {cat}", +3 happiness for 8 game hours, renewed, with a 3-hour cooldown for each
  dwarf; a play under 6 seconds gives nothing and may be tried again after 20 seconds. It saves with the mood
  (`pet_hours`, `pet_bonus`, `pet_with`, `pet_retry_hours`). The bonus is `mood.pet.bonus + tier * tier_step` (0.01),
  with the tier 0 until step 4.
- **What is said:** journal lines, a deed for talk ("Telling Birna about Biscuit", the `stroke` mime in
  `social.json`), one tip (`pet_cat`, after the colony's first play: the fact `pet_played`) and a row in How to play.
- **Tests:** `DwarfPetPlayTest` is new (area dwarves, by the `Dwarf*` glob); `GuideTipsTest`, `ColonyJournalTest`,
  `DwarfSocialTest`, `SaveManagerRoundTripTest` and `CatTest` were brought along. Three plays ran end to end in the real
  game at triple speed, two after a real walk of about 8 blocks.

Decisions made while building step 3:

44. **The cat is told when the dwarf sets out,** not on arrival: it sits, faces the dwarf and waits up to 20 seconds,
    so the dwarf does not arrive at an empty spot.
45. **The dwarf decides "completed"** (6 seconds or more) once; the cat only hears `finish_play` or `release`.
46. **The thought stacks with a chat's** rather than "only the stronger counts" (it is its own thought); the
    cooldown is an optional save key, and the 20-second retry is not saved.
47. **The dwarf stands one block off the cat;** with the idle spacing that is one dwarf at a time in practice.
48. **Traits are ignored:** a Loner may pet the cat.
49. **The tip waits on the new fact `pet_played`** (dwarves still holding the thought), with no hold, no button and no
    ring; its second sentence ("Select it to see who it likes best") is true from step 4.
50. **`social.json` gains `to_pet` and `petting`** ("Going to pet Biscuit", "Petting Biscuit") and the `stroke` mime.
51. **The pose is a squat beside the cat,** every dwarf drawn the same way round (mirroring odd ids hid the south tile
    at 18 degrees).
52. **The How to play row claims only what is true:** it came with the flag, a dwarf may pet it, the thought cheers for
    hours, and clicking it shows what it does.

## Step 4, built (2026-11-22, unplayed)

A small bond: one number for each dwarf, kept on the cat, three words.
- **`CatBonds`** (owned by the cat): 0 to 100 points for each dwarf, never decaying; Acquaintance, Friend from 20, Best
  friend from 60 (`bond` in `cat.json`); +5 for a completed play and +2 for a night beside the bed, earned only
  through `CatAgent.add_bond(dwarf_id, "play" | "night")`, which returns the tier after. The cat's person is the dwarf
  with the highest bond that is a Friend or better (the first to reach it on a tie). Saved as `pet.bonds`, a list of
  `{dwarf, points}` in the order each last gained points.
- **A play builds it:** `CatCompany.finish_play` adds the points and returns the tier, so the thought is 3, 4 or 5
  happiness (`pet_points(tier)`); every rise is an event ("Biscuit and Hema are friends now", Locate follows the
  dwarf).
- **Sleeping beside the bed** (`CatSleepBeside`, after company, before the wander): while its person sleeps, the cat
  goes to a free cell within 2 of the bed and the dwarf's stand (`going_to_bed`, then napping), by `CatRoute`, and
  goes back to its wander when they wake. Any dwarf who ends a night with the cat within 2.5 blocks has "Slept near
  {cat}": +3 happiness for 12 game hours (`mood.cat_sleep`) and the night's 2 bond points; a dwarf woken early gets
  nothing. `DwarfCatSleep` is the dwarf's part and `DwarfRestBehavior.lying_place` says where a dwarf lies.
- **What the player sees:** the cat's card says who it likes best on the line under its name ("Cat · likes Hema best",
  or "getting to know X" while the top bond is only an Acquaintance) with everyone it knows on that line's hover; a
  dwarf's sheet has a row at the foot of its Overview ("Biscuit: Friend"); and the card has a **Rename** button that
  opens a small name window (`NameWindow`, through `ObjectExplorerController.ask_name`, the settlement name's rules;
  Esc closes it first). The founding card's note now says "rename the settlement in Colony, the cat on its card".
  Journal lines, a deed for talk ("slept near the cat") and the How to play row follow.
- **Tests:** `CatBondTest` is new (areas wildlife and dwarves); `CatTest`, `SaveManagerRoundTripTest`,
  `ColonyJournalTest`, `DwarfPetPlayTest` and `CatFeedingTest` were brought along. **A night in the real game**
  (a new world): a Friend went to bed, the cat went to bed too and was napping 2 blocks away within 3 seconds, on
  waking the dwarf had "Slept near Biscuit" and the bond went from 25 to 27 (`tmp/proposals_20261111/cat_bond/world/`).
  At the owner's camera the cat lies at the bed's far head end behind the sleeper's big head, so only its tail and back
  show; the west view shows it. Choosing the foot end or a long side is a later tuning.

Decisions made while building step 4:

53. **Bonds save as a list** of `{dwarf, points}` in the order each last gained points, not a string-keyed dictionary:
    JSON sorts keys and "the first to reach it on a tie" needs the order. The validator refuses a negative id or
    points.
54. **`CatAgent.add_bond` is the one way to earn points** and returns the tier after; `CatCompany` is made with its cat.
55. **Rise lines are named in the tier data** (`rise`); their fields are `{pet, name}`, with `dwarves: [id]` and no place.
56. **The compact panel never shows `rows` for animals,** so the card also says who the cat likes best on its line under
    the name, and lists everyone it knows on that line's hover.
57. **Rename is a plain button** with no `compact_panel.json` entry (`UiIconDataTest` wants a picture for every entry); it
    opens `NameWindow` through `ObjectExplorerController.ask_name`; `rename_pet` changes only the name.
58. **`UITheme.name_field()` is the shared field;** `FoundingCard` and `SettlementPanel` still carry their own copies.
59. **The cat goes from "settling" to "waking"** to a cell within 2 of the bed and within 2 of the stand (any within 2 if
    none), never a doorway; it sets off once free or napping, and `is_busy` stays false.
60. **Any dwarf who finishes a night with the cat near** gets the thought and the 2 points, its person or not.
61. **There is no route home after a night:** the wander takes the cat out of a bedroom 17 blocks from home within two
    minutes in the test (`CatFeeding`'s return is private; a shared component would make it prompt).
62. **New pieces:** the activity `going_to_bed`, four journal lines, the deed topic `slept_near_cat`, and the sheet row.

## The looks, built (2026-11-23, unplayed)

The owner and their niece took all three looks of the sheet, and a new game brings one of them.
- **Three looks, one species.** `looks` in `cat.json`, by code: `tabby` (the sheet's A, the tabby loaf),
  `ginger` (B, ginger with white socks) and `black` (C, big amber eyes). Each gives its name ("Ginger cat"),
  its three model parts, its own joints and its picture. The parts are the sheet's own cells, moved into
  `tools/hearthblock/art/wildlife.mjs` as `cat/<look>_<part>`: nine models in place of the stand-in's three
  (32 wildlife parts, 532 models in all), each look in swatches of its own (`cat:<look>_<role>` in
  `voxel_wildlife.json`).
- **The seed picks.** `WildlifeManager.pet_look(world_seed)`: a new game has a new seed, so it brings one of
  the three. Of 600 worlds, 208 bring a tabby, 213 a ginger and 179 a black cat. The founding card shows the
  cat that is coming beside the field that names it.
- **A cat keeps its look.** `add_cat(…, look)` makes it in that look and it is saved as `pet.look`; a cat
  restored in each look comes back in it, whatever the world's seed would give.
- **Its own picture everywhere.** Three head icons (`cat_tabby.png`, `cat_ginger.png`, `cat_black.png`), and
  Events, the founding card, a chat's bubble and the row on a dwarf's sheet show the colony's own cat
  (`CatAgent.icon()`; a chat topic's `"picture": "pet"`). How to play shows the ginger.
- **Names by look.** `cat_names.json`: 33 names any cat may have, and 15, 14 and 10 for the tabby, the ginger
  and the black cat alone, so a ginger is not suggested Soot, nor a black cat Marmalade or Nutmeg.
- **Its card** says what kind of cat it is under its name ("Ginger cat · likes Hema best"), and How to play
  says a tabby, a ginger or a black cat comes with the flag.
- **Checked.** `CatTest` (the looks' data, the seed's pick, the names, each look saved and restored, the
  founding card's picture, the card's line), `WildlifeArtTest` (each look posed through all nine of the cat's
  activities: nothing under the ground, nothing over its headroom), `SettlementNamingTest`, `CatBondTest`,
  `CatFeedingTest`, `DwarfPetPlayTest` and `SaveManagerRoundTripTest` were brought along. **A new world in the
  real game** (seed 424242): the founding card showed the tabby and suggested Figgy, its Found brought "3
  dwarves and Figgy the cat have arrived with the flag", and a real play began with each look in turn
  (`tmp/proposals_20261111/cat_looks_built/`). Pictures for the owner: `tmp/cat_looks_build_20261123/`.

Decisions made while building the looks:

63. **The looks are data of one species,** by code, and no script names a look: a fourth is three parts, an
    icon and an entry.
64. **The world's seed picks the look,** as it suggests the cat's name: the founding card can show the cat
    before the flag is planted, and the same seed brings the same cat. A new game's seed is random, so the cat
    is.
65. **The founding card shows the cat and does not offer the others:** the owner asked for a random one.
66. **Each look's colours are its own swatches,** as the drake's and the duck's are: the three looks are three
    shapes, not one shape recoloured.
67. **The ginger has its flank stripes on both sides.** The sheet's ginger had them on its right flank only, a
    slip of the drawing; every other cell of the three is the sheet's.
68. **Each look has its own picture,** and the stand-in's `cat.png` is gone. How to play, which the title screen
    opens with no colony, shows the ginger.
69. **Names by look:** names of a colour are for the looks that have it, and a name two looks may have is in
    both lists.
70. **The card says the look's name** where it said "Cat".
71. **A cat saved in a look the game no longer has comes back in the world's own** rather than ending the load.
    The save check wants the code; the looks are the wildlife owner's, which a save check cannot ask before the
    scene exists.
72. **The poses are the stand-in's.** No look meets the ground in any of them, but the ginger and the black cat
    are leggier than the loaf the poses were tuned on, and nap standing with the head down. It reads at the
    owner's camera; a lying nap is in `00_todo.md` if play wants it.
73. **One cat still.** `pet_look(seed, index)` and `suggest_pet_name(seed, index, look)` already give a second
    and a third cat another look and another name, and each cat keeps its own look and bonds; `spawn_pet` and
    `pet()` still know one. More cats is its own work, with Trade or an event to bring them (`00_todo.md`).

## Risks

- **Animal art needs the owner's pick,** a proposal sheet and a build, and a small UI icon (Events and the card).
- **Wildlife assumes wild animals.** The cat has to be excluded from hunting pressure, removal, wolves' prey and
  arrivals, and the wildlife save schema gains an array.
- **A claim id that is not a dwarf's.** Storage claims are keyed by a dwarf id; the cat needs one that cannot
  collide, and the places that read those ids (`claimed_workers`) must tolerate it.
- **The cat and the fish stock:** a cat fishing a small tarn is a real draw on the Rangers' fish, so its catch is
  one fish's worth a day at most and fails on a Fished-out water.
- **A new dwarf pose** (crouch and pet) is a small animation job like the talk poses, and is where a first build
  can look stiff.
- **Navigation indoors is untested:** an animal's two-cell clearance and cardinal hops through a doorway, and a
  cat in the way of a dwarf in a narrow room (animals do not block dwarves today).
- **The sound workflow is long** (sourcing, licences, levelling, a listening review): hence its own step.

## What I need from the owner

- The looks are settled (all three, 2026-11-23).
- Anything in the eating order above they would change (my picks are in decisions 13 to 18).
