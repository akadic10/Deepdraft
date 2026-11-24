# 320 — A slower start, and newcomers

**Status (2026-11-22):** all three steps are built, and unplayed. Step 1: a new colony starts with three
Workers, in spring. Step 2: newcomers walk in through the arrival scheduler when the camp has a spare bed,
food in store and a good mood. Step 3: the Colony page's Newcomers row, the guide's second chapter, one tip
and a row in How to play. The owner said "proceed with your proposals and also let's consider if the game
should start in the summer or Spring, I think most colony sims start in the Spring": the evidence below
agreed, and a new world starts on spring day 1. The "Decisions of mine" (1 to 18 in the plan, 19 on
while building) are what this settles without the owner. Nothing to reload (no `class_name` or autoload
was added). **Saves from before no longer load:** the arrival scheduler's save changed (doc 51,
"Newcomers").

From the owner (2026-11-22): "let's plan a gameplay loop and decide how many Dwarves the game should
start with so that first year becomes a little slower to get things going. Also, what mechanic causes
more Dwarves to want to join? Is it open beds, x amount of food storage, a combination of things?"

## The answer

- **Start with three Workers,** not five.
- **A newcomer walks in when the camp has a spare bed, three days of food in store and an average mood
  above Unhappy.** All three, counted with the newcomer. Any one alone fails: beds alone bring people to an
  empty larder, food alone to the ground, and both to an unhappy camp.
- **A slow clock decides when the check is made,** not how many beds there are. The first visit is due on
  colony day 14, then one every 9 to 13 days, none in winter. Building thirty beds makes every visit
  succeed; it does not make visits come sooner.
- **Growth is comfort; danger is wealth.** Doc 51 already ties raiders to `wealth_score` and
  `trade_reputation`. Newcomers read neither, so a player can grow without drawing a raid.
- **A new world starts in spring,** at 10:00 on day 1.

## What the code said before this build

- **Five Workers at the founding** (`DwarfDirector.squad_size`), and nothing that could add a dwarf
  afterwards. Doc 11 says Trade brings "new hopeful dwarf recruits", and doc 51 planned a caravan Migrant
  Wave (population under 10, `trade_reputation` over 50); Trade is not built, and that row would have
  stopped growth at ten. The 30-dwarf cap was "an implementation task for recruitment".
- **The calendar started in summer,** so the first winter began on colony day 43. Winter grows nothing
  (doc 11), and the only food that keeps for it ripens in autumn: apples (autumn) keep 15 days and juniper
  berries 40, while strawberries (spring, summer) keep 2, blueberries (summer) 4, elderberries (autumn) 2,
  morels (spring) 3, wild garlic (spring) 4 and penny buns (autumn) 3.
- **A dwarf eats 3 portions a day** (food drains 0.075 an hour, a fruit gives 0.6). A crate holds 24 and a
  food shelf six crates. Three dwarves need 189 portions for a 21-day winter, five need 315. Hunger never
  kills (doc 41): a famished dwarf is 15 points unhappier and works 25% slower.
- **Nothing asked for a spare bed.** A dwarf with no bed sleeps on sheltered ground (doc 41), and a bed's
  only reward is the bedroom thought, which needs a sealed room, a door and a light.
- **The Colony page already measured what a newcomer would look at** (doc 23): Food as days at today's
  appetite (goal 10: Short under 3, Low under 10, then Plenty), Beds (dwarves in their own bedroom) and
  Happiness (Miserable up to 25, Unhappy 40, Content 54, Happy 64, then Joyful).
- **An arrival scheduler existed** (`WorldEventDirector`, doc 51), used only by wildlife.

## The plan, as built

### Start with three

`data/colony/founding.json` says how many Workers arrive with the flag (3); `FlagPlacementController` reads
it and asks `DwarfDirector.spawn_squad_at(x, z, count)`. The DEV spawn keeps `squad_size` (5). Why three: the
colony is short of hands for as long as the player is short of a bed, a store and a trade, so the first
weeks stay about choices; the First steps card and the nephew's twenty zones (doc 319) point the same way;
and three is still company (hellos, chats and a game of stones need two). The First steps card shows for six
days now (it was four; `chapters[0].max_age_days` in `first_steps.json`), and the idle tip fires at two idle
dwarves (it was three). If a new world shows three is too thin, four is one number.

### The welcome: a bed, a bite and a good mood

A visit is *due* on a clock (below). When it is, the provider checks, with the newcomers counted:

| Need | What counts | Value |
|---|---|---|
| A bed waiting | beds standing (a `sleep_surface` piece, not packed away) minus dwarves | `beds_each`: 1 for each newcomer |
| A bite in store | the Colony page's days of food, for the dwarves plus the newcomers | the page's Short line: 3 days |
| A good mood | the colony's average happiness | `mood_step` 2: Content (41 or more) |

Food is *stock*, never storage capacity, and days of food grows with the table, so each newcomer raises the
bar. A bed is any bed, not a bedroom. **The food need is typed once:** it is `rows.food.short_days` of
`settlement_page.json`, which the Colony page already used for its rust tone, so the page's "Short" and the
welcome cannot disagree (`ColonyVitals.short_days()`). The same component, `ColonyVitals`, reads the numbers
for the page and for the welcome.

### The clock

| Dial | Value |
|---|---|
| First visit due | colony day 14 (12 to 16, drawn from the seed) |
| Between visits | 9 to 13 days; a Joyful colony's are a third shorter |
| Seasons | spring, summer and autumn; **winter is closed** (the passes are snowed in) |
| An open visit waits | 3 days for the welcome to hold (`pending`, then `expired`) |
| Group size | 1 under 6 dwarves; 1 to 2 from 6; 1 to 3 from 12; never more than the spare beds and food allow |
| They set out | between 8:00 and 14:00 |
| Cap | none at 30 dwarves ("full") |

A visit that finds the welcome wanting waits three days and says what is missing, once for each need, in
Events ("A traveler has come to the edge of camp, but there is no spare bed"). If the visit ends with nobody,
"The traveler walked on." All of it is in `data/world_events/arrivals.json` and `data/events/event_log.json`.

### A newcomer walks in

`DwarfDirector` is the arrival provider for dwarves, `NewcomerArrivals` does what it answers, and the
scheduler's contract grew three small parts (doc 51, "Newcomers"). The way in is an entry cell on a **ring 60
to 140 blocks round the flag**, found by an incremental path search under the scheduler's 2 ms deadline; the
route is saved in the visit. A newcomer is the next dwarf off the roster's stream (a Worker; the same name,
looks and traits for the same world) and is on the roster and registered with the task manager from the first
step, but held out of the idle pool until it is within 8 blocks of the flag. A newcomer is a Worker: trades are
earned through the Blacksmith's tools (doc 306), and a new pair of hands is a reason to make the next tool.

### What the player sees

- **Colony's page** has a sixth row, **Newcomers**: a tag each for *A spare bed*, *Food in store* and *Good mood*
  (moss when met, rust while wanting, the numbers on hover: "Food in store: 1.6 of 3 days, with a newcomer at
  the table") and one line on where the next visit stands: "A traveler is waiting at the edge of camp" (a visit
  is open and the welcome wanting), "A traveler is on the road" (open and met), "The passes are closed until
  spring", "The hall is full", "Word of the camp is getting round: a first visit in about N days" (before day 12),
  "Next visit in about N days". The page and the welcome read the same numbers (`ColonyVitals`).
- **First steps has a second chapter, Room for a newcomer:** make a bed to spare, stock up on food, keep the camp
  content, welcome a newcomer. It opens when the first chapter is finished or its six days have passed, lasts up
  to 40 days, and a dwarf says each step done, as before.
- **One tip, `no_room`:** a traveler waited a minute with the welcome wanting ("A traveler came to the camp and
  could not stay. A spare bed, food in store and happy dwarves bring newcomers."), the ring on Craft ->
  Rudimentary.
- **How to play** has a Newcomers row at the end of the Dwarves topic.
- **Events** words each visit: what is missing (once for each need), who walks in and from which side (Locate
  follows them), and that the traveler walked on.

### The first year, with a spring start

| Colony day | Season | The player | Newcomers |
|---|---|---|---|
| 1 to 6 | Spring | First steps: flag, tree, stone, store, bench, fire, bed | none; no visit is due |
| 7 to 21 | Spring | beds for all three; strawberries, morels, wild garlic; a first dig | the first visit opens on day 14 |
| 22 to 42 | Summer | rooms and tools through the Blacksmith; blueberries; fish | one or two more |
| 43 to 63 | Autumn | the harvest: apples, juniper berries, elderberries, penny buns; stores for winter | one or two more |
| 64 to 84 | Winter | stores run down; smelting, crafting and building indoors | none; the passes are closed |

Targets, unplayed: a thriving colony is seven to nine dwarves by the first winter, a middling one four to
six, and a struggling one stays at three or four and is told why. The old five-dwarf start is earned in the
first month. **Read the table against the food:** three Workers eat 9 portions a day, and the first spring's
forage is thin (see "Spring or summer"), so the first newcomer needs a store the player has to make (fish,
a field, apples in autumn); it may well wait for the autumn harvest.

### The loop

```
  WORK ── chop · gather · dig · forage ──────────────────────────────┐
    │                                                                 │
    ▼                                                                 │
  SHELTER AND STORE ── a bed for each, a pantry, a fire ── content? ──┤
    │                                                                 │
    ▼                                                                 │
  THE WELCOME ── a spare bed + days of food + a good mood ── a visit  │
    │                                                                 │
    ▼                                                                 │
  A NEWCOMER ── new hands, and a tool for them to earn ───────────────┘
```

Doc 11's Dig, Brew, Trade rides on it: **Dig** makes bedrooms and a cool cellar (food keeps longer in cold,
doc 42); **Brew** adds drinks to the mood the welcome reads; **Trade** adds wealth, which brings raiders, and a
caravan that carries a few hopefuls under the same welcome (doc 51, "Hopefuls").

## Spring or summer

The owner asked it, thinking most colony sims start in spring. Evidence gathered on 2026-11-22:
- **The year lines up.** A spring start gives the colony 63 days before its first winter against 42, and
  colony year 1 is the calendar's year 1.
- **Light.** The equinox sunrise is 8:00 (solar noon 14:00 less half of 12 hours of daylight), so the start
  is 10:00, two hours into the day as the summer start's 08:00 was. The sun pitch is -42 degrees at spring
  10:00 against -39 at summer 08:00; the first screen is about 15% brighter. No dim dawn.
  Pictures: `tmp/slower_start_20261122/pictures/start_spring_against_summer.png`, and spring in rain, fog and
  overcast in `start_spring_weathers.png`.
- **Weather.** Spring's table is 19% rain and 5% storm against 10% and 5% in summer. No snow, and the palette
  is fine.
- **The suite.** 257 of 261 with the spring start; the one failure the season caused was `ArrivalEventTest`,
  which set a summer clock by hand, and it now restores the clock it started with.
- **Food on day 1** (the game's own Harvest plants test, 15 dry sites per seed within 40 blocks of a typical
  flag; a strawberry bush gives 3 berries every 1.5 days):

  | Seed | Spring strawberry bushes (mean) | Summer strawberry + blueberry (mean) | Sites with any food |
  |---|---|---|---|
  | 2750874779 | 2.4 | 2.4 + 1.3 | 13 of 15 spring, 14 of 15 summer |
  | 20261113 | 1.8 | 1.8 + 0.9 | 11 of 15 both |
  | 2637052590 | 0.5 | 0.5 + 0.9 | 5 of 15 spring, 10 of 15 summer |

  Three Workers eat 9 portions a day; strawberries near a typical site cover about half, and almost none on the
  last seed. Spring is thinner than summer for the first 21 days, though five dwarves would be worse.
- **A gap found:** wild garlic and morels come up only when a season changes, not at a new world's start, so a
  world that begins on spring day 1 gets no garlic until the next spring and morels only after rain. Measured:
  bringing them up at a new world's start adds about 3 morels and 1.3 to 1.5 garlic spots within 40 blocks. Not
  built (it is woodland food's, doc 42); it is in `00_todo.md`.

Decision: **spring** (decision 3). The thin first three weeks is better mended by the woodland start-roll than
by a summer start.

## What is built

**Step 1, the slower start.** `data/colony/founding.json` (3); `spawn_squad_at(x, z, count)`;
`data/calendar/calendar.json` starts spring day 1 at 10:00 (and `WorldClock`'s own fallback is spring);
First steps' `max_age_days` 6; the idle tip's `min` 2. `FoundingCountTest` is new; `SettlementNamingTest`,
`SettlementFlagMoveTest`, `SettlementPanelTest`, `FirstStepsTest`, `GuideTipsTest` and `ArrivalEventTest` were
brought along.

**Step 2, newcomers.**
- `scripts/components/ColonyVitals.gd` (new): the colony's numbers for the page and the welcome, and the
  welcome's rules.
- `scripts/components/NewcomerArrivals.gd` (new), held by `DwarfDirector`, which answers the scheduler's
  provider calls and makes the dwarf (`spawn_newcomer`), holds a walker out of the idle pool, saves and restores
  walkers (`dwarves.arriving`).
- `WorldEventDirector`: each event draws from its own seeded stream (no shared generator, no `rng` in the save,
  a `draws` count for each schedule); a provider says where its days are counted from (`arrival_pace`); an event
  may word its own arrivals (`announces`); `arrival_missed` is emitted when an opportunity ends with nobody; four
  small accessors. `WildlifeManager` answers `arrival_pace` like before. The reason `no corridor` became the code
  `no_corridor`.
- `data/world_events/arrivals.json` (the `newcomers` event), `data/events/event_log.json` (six lines),
  `SaveSnapshotValidator`.
- `NewcomerArrivalTest` (new): the data, the rules on numbers, the schedule (before and after the founding, and
  one event's draws never moving another's), a whole visit on the real scheduler and director on flat ground
  (says what is missing once for each need, a way in, one dwarf in the morning, out of the idle pool, in from
  60 to 140 blocks, offered work on arrival), winter, a full camp, a visit that ends after its wait, and a save
  round trip with a dwarf on the road. `ArrivalPreparationTest`, `DuckPopulationTest` and `ArrivalEventTest`
  (the replay now keeps every digit of a float) and `SaveManagerRoundTripTest` were brought along.

**Step 3, what the player sees.**
- `SettlementPanel` reads `ColonyVitals` for the numbers it shared with the welcome (happiness, food, the mood
  step, the Short line) and shows the Newcomers row; its words are data in `settlement_page.json`.
- The guide has chapters (`first_steps.json`: a chapter is its id, title, window, finish words, done line and the
  tips it repeats; a step names its chapter). New facts `welcome` (beds, food or mood) and `newcomers`
  (`GuideFacts`, `FirstStepRules.FACTS`); new tip fact `traveler_waiting`; `FirstSteps`, `FirstStepsCard` and
  `GuideTips` follow the chapters.
- Data: `settlement_page.json`, `first_steps.json`, `tips.json`, `how_to_play.json`, `event_log.json` (five
  lines more, a dwarf's, for the second chapter). Tests: `SettlementPanelTest`, `FirstStepsTest`,
  `GuideTipsTest` (and `HowToPlayTest`) carry the new checks. Doc 23 is updated.
- Pictures of the page at 1280x720 and 960x540 (before the first visit, a traveler waiting, the welcome met,
  and the chapter-two card): `tmp/slower_start_20261122/pictures/page_*.png`.

## Found while building

- **A* from the map's edge does not work.** In two new worlds, 21 starts on the edge to a flag found no route
  within 24,000 nodes, and a 6,000-node search costs about 200 ms. Entry cells on a ring 60 to 100 blocks out
  reach the camp on about half of the tries (a rocky plateau about one in five), so a visit tries up to 32
  entries a second apiece, never more than the scheduler's 2 ms a frame.
- **On real ground** (a new world, `tmp/proposals_20261111/slower_start/Walk.gd`): the colony founded, four
  log beds and apples, the clock on the first visit's day at 8:00 and run at four times. At an easy site the
  newcomer walked 60 blocks and was offered work in four seconds; on a rocky plateau (the flag at height 91) the
  visit needed 14 tries, then the dwarf climbed a cliff pass from height 80 to 92 and arrived.
- **A scheduler's draws were order-dependent.** With one generator for every event, the day the player
  planted the flag would have changed the rabbits' dates. Each event now has its own stream.

## Decisions of mine

1. **Three Workers, not four** (owner's call). Four is the fallback after the step 1 measure.
2. **The count is data,** not `squad_size`; the DEV spawn keeps five.
3. **A spring start** (owner's call, asked "summer or spring"): the evidence above. The start hour is 10:00.
4. **All three needs, not one.** Each alone is a loophole, and the third lets the cosy systems (company,
   rooms, meals, the fire) decide growth.
5. **Stock, not storage; a bed, not a bedroom;** a mood floor, not a score.
6. **The needs count the newcomer,** so each one raises the bar and a colony cannot take more than it can
   house and feed.
7. **Three days of food, not a week.** Only autumn food stores, so a week's bar would close summer's visits
   for most players. The page's Plenty line (10 days) is a later dial.
8. **Above Unhappy,** read from the page's own steps, so a new colony (baseline 50, Content) passes and a
   colony in trouble does not.
9. **Winter is closed** (owner's call), the first breather and the thaw's payoff.
10. **The first visit is due on day 14,** after the card's days and long enough for a bed and a pantry; **the
    gap is 9 to 13 days** against wildlife's 1.5 to 9, because people are rarer.
11. **An open visit waits three days.** A moment's shortfall does not lose it, and the player is told what is
    missing in time to mend it.
12. **A Joyful colony's visits come a third sooner:** the one reward for mood, so the cosy work pays.
13. **Group sizes grow with the camp** (1, then 1 to 2, then 1 to 3), never past the spare beds.
14. **Newcomers are Workers,** with the factory's seeded name, looks and traits.
15. **They walk in,** rather than appear at the flag: a dwarf coming over the ridge is the best moment the
    system has. Built from a ring 60 to 140 blocks out, not the map's edge or a pass mouth (the probe above).
16. **Comfort draws newcomers; wealth draws raiders,** as separate dials.
17. **The numbers live in one place each.** The food a newcomer wants is the Colony page's Short line, in
    `settlement_page.json` (the plan said a colony rules file; this is one fewer file and cannot drift).
18. **The cap is enforced by the provider,** which is the "recruitment" task doc 11 left open.
19. **A chapter** is an id, a title, a window, its finish words, a `done_line` and the `tips` it repeats; a step
    names its chapter (the first by default).
20. **Chapter two opens** when chapter one is finished (after its 12-second finish) or its window closes, and
    chapter one's undone steps are then dropped. It lasts up to 40 days.
21. **Chapter two's steps use `ColonyVitals`** through new facts, so the card, the page's row and the visit all
    count the same. The mood step usually ticks silently when the chapter opens (a new colony is Content).
22. **No Show me for chapter two.** The bed step copies the log bed step's rings, food rings Orders -> Harvest
    plants, and the pantry's `{days}` comes from `short_days()`.
23. **Tips are quiet tip by tip:** a chapter lists the tips its card repeats. Quiet for the whole card would have
    silenced six tips for up to 40 days. Chapter one lists five; chapter two lists `no_food` and `no_room`, so
    `no_room` fires once the card goes.
24. **A bug fixed on the way.** A tip with `hold_seconds` 0 (`drag_zone`) fired a second after every founding
    even with no zones, because the hold check ignored whether its moment held. Fixed, with a regression check in
    `GuideTipsTest`.
25. **The page's status line** by precedence: full, then open (waiting or coming), then closed (names the season
    it reopens), then quiet, first or next. "First" applies before day 12.
26. **The short size's rows lie 3 px closer** (`rows` in `SIZES`): the six rows were 11 px too tall at 1280x720.
    Other sizes are unchanged.
27. **The card's title wraps** in the room the count and the keys leave, so "Room for a newcomer" does not widen
    the card.
28. **The Short line is typed once,** in `settlement_page.json` (this reads decision 17).
29. **`FurnitureProbe` in three tests** gained `get_installed_pieces()`, since the page and the facts read beds
    through `ColonyVitals.beds`.
30. **The entry is a ring 60 to 140 blocks out** (decision 15), found by an incremental search that looks at six
    spots per try before giving a try up, and tries at most 32 times.
31. **Each event draws from a stream of its own,** and the shared generator and its `rng` left the save: a
    player founding on one day must not move the rabbits.
32. **`DwarfDirector` is the provider,** with `NewcomerArrivals` and `ColonyVitals` as preloaded components, so
    there is no scene edit and nothing to reload.
33. **A newcomer is on the roster and registered at once** but held out of the idle pool until it is within 8
    blocks of the flag; a walk that ends short is ordered once more, and then it works from where it stands. The
    walkers are saved.
34. **They set out in the morning,** between 8:00 and 14:00 (`entry_hours`), so nobody walks in after dark; a
    group enters one at a time, eight seconds apart, and each looks at the welcome again. A welcome that fails
    after the way is found makes the traveler wait out the visit rather than go.
35. **Events says what is missing once for each need,** first need first, and again if the first need changes;
    a visit that ends with nobody says "The traveler walked on."; a visit with no way in says so. A full camp
    says nothing: the page does.
36. **The reason `no corridor` became the code `no_corridor`,** since the new line reads it and the lint keeps
    wording out of logic. The wildlife's refusals ("population cap", "scarce prey") stay as they were (doc 311).
37. **`ArrivalEventTest` keeps every digit of a float** in its JSON replay (a rabbit's fatigue differed in the
    last place once the draws changed), and the two tests that took the last event as the duck's now ask by id.

## Not planned

- **Bedrooms for later newcomers** (a camp's cot until about eight dwarves, then a room each).
- **Reputation, or any score the player cannot see.** The page's three ticks are the whole rule.
- **Dwarves who leave an unhappy colony.**
- **Recruits from Trade** until Trade is built (doc 51, "Hopefuls").
- **A walk from the map's edge.** It needs a route planner over the passes; the ring does the job.

## What to watch when it is played

- The Newcomers row and the second chapter in a real first month: whether a player reads "why nobody came" from
  the tags and the Events lines, and whether four more steps on the card are too many.

- Whether the first visit (day 14) feels earned or far away, and whether a player can read why nobody came.
- The first spring's food: three Workers eat 9 portions a day, and a store of 3 days for four is 36 portions.
- The first winter of a colony of three to five: its stores against the 189 to 315 portions it needs.
- Whether three Workers make a new player's first week slow rather than gentle (time the eight First steps; if
  they take more than about 8 days, start with four).
- Whether the walk in reads well, and whether a second pair of eyes finds a newcomer popping in too near.

## How it was checked

- `NewcomerArrivalTest`, `FoundingCountTest`, and the changed `SettlementPanelTest`, `FirstStepsTest`,
  `GuideTipsTest`; the arrival tests, the saves area (10), and then the whole suite once, 262 of 262 in 377 s
  (2026-11-22), with the lint (no new violations).
- The real-ground walk-ins and the probes: `tmp/proposals_20261111/slower_start/` (`World.gd` for the path
  probes, `Walk.gd` for the walk) and their logs.
- Spring against summer: `tmp/slower_start_20261122/pictures/`.
