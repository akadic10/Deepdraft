# 315 — Dwarves socializing

**Status (2026-11-21):** built the same day, all four steps, and not yet seen or heard in
play. The owner's answer to the plan and its five questions: "Proceed with all steps and your
recommended values", which I took as every proposal accepted (my reading). The rules now live
in doc 41 ("Company"), doc 23 ("Dwarf concern badges", Speech bubbles), doc 13 (WorkFeedback,
DwarfAssets), doc 31 and doc 61; what is left is in `00_todo.md`, "Company left for later".
This doc stays until the owner has looked and listened: "accepted" retires it.

From the owner (2026-11-21): "I want to implement Dwarves socializing with each other. When two
dwarves are close or walk by each other, a simple Hello could improve their morale by a small
margin. When two dwarves are idle, they could appraoch each other and talk about a recent task
they completed, maybe talk about their bedroom, or how they recently built a pickaxe, fell a
tree, talk about the weather, etc... Dwarves talking to each other should give them some
positive morale. The audio can be simple when they talk, some cartoony bla bla noise and they
should perhaps have some gestures, movement when they talk to each other. Perhaps two Dwarves
that are dining at the same table could also have a chat. Let's plan a system first then
review".

"Morale" here is the game's happiness (doc 41, "Mood Events").

## What was built

| Step | What the player gets |
|---|---|
| 1 · They meet | A hello in passing (a glance, a wave or a nod); an idle dwarf walking over to another to chat; table talk between dwarves sitting near each other; talking hands and nodding heads; "A friendly hello" +1 and "Had a chat with …" +3; the panel's lines; the journal's lines; DEV: start a chat |
| 2 · What they talk about | What a dwarf did lately is remembered for half a day; eleven kinds of topic; a picture bubble over the speaker; a mime for each topic; "Telling Birna about the copper pick they made." |
| 3 · The voice | A recorded voice saying "blah" in runs while a dwarf has the turn, and a "hey" or "hello" in passing, each dwarf at its own pitch |
| 4 · Character | Charisma sets what a chat with the dwarf gives the other (+1 to +5); Social looks for a chat twice as often and takes a point more; Loner never starts one |

**Where it differs from the plan below:**
- **Three blocks between two talkers, not two.** Heads are two blocks wide: at two blocks the
  first frame sheets showed them almost touching, with the hands squeezed between.
- **Seats within four blocks, not three,** so stools on two sides of a table count. Sitters
  talk whenever both are due, with no roll.
- **The sheet of bubble formats was not drawn first.** The format I recommended is built (a
  small bubble with a tail and the topic's picture), and its pictures are for the owner's look
  now: `tmp/social_20261121/bubbles/`.
- **A tree felled shows the Chop picture,** not that wood's log. The place that knows the log
  is `SurfaceFloraSpawner.gd`, which sits at the lint's 1,500 lines.
- **No "has no bed of its own" topic.** A bed open to anyone is the usual way to start, so the
  grumble would have pointed at nothing wrong.
- **Fruit picked from a tree is not told of,** for the same line limit.
- **Sight is the ray the seats and the badges already use** (`ObjectPicking.terrain_hit`). The
  candle's own line check was left as it is.
- **The layer over the heads was renamed** `DwarfIndicators`, since it draws the bubbles as
  well as the need badges.
- **A chat cut short may be tried again after 20 seconds,** not after the full two game hours.

**Decisions I took while building** (they hold unless the owner says otherwise):
1. **The answer as I read it:** +1 and +3 with only the stronger counting; a job ends a chat
   at once; the recorded voice with a pitch for each dwarf; the eleven topics; step 4 whole.
2. **The made voice is on the listening page only.** I recommended making one beside the
   recorded voice for comparison, so it was made; it is synthesis, it is labelled so, and it
   is in `tmp/` and not in the game.
3. **The voice itself:** a man saying "blah" for the talk, the nearest recording to "bla bla",
   and another man's "hey", "hello" and "yo" for the hellos. All four are CC0 and are the
   public previews, not the lossless originals. Men speak in the lower half of the pitch range
   and women in the upper (0.86 to 1.18 of the recording's pitch).
4. **Two voices at once at most,** hellos included, so a hall of talkers stays quiet.
5. **Tones:** a complaint, a disliked thing, a horrid bedroom and a storm are sour; ore struck,
   a big fish, a fine bedroom, a loved thing and a clear sky are glad; the rest plain.
6. **The bedroom's tone** is the room as the dwarf feels it, tastes included, as its thought is.
7. **The chat's opening wave gives the hello's thought too,** so a chat cut short still left
   something.
8. **A chat may be broken by a board game's invitation,** as any leisure is.
9. **Words:** the lines in `social.json`, three journal lines for a hello and four for a chat,
   and new descriptions for Social and Loner ("Seeks out a chat twice as often as most, and
   comes away from each a little happier."; "Prefers their own company. Never starts a chat,
   shrugs off a hello and takes little from talk."). Charisma's line reads "Others get +4
   happiness from a chat with this dwarf".
10. **The crowd counts once planned for Social and Loner are dropped** (doc 41, "Planned trait
    effects"), as step 4 proposed.
11. **`DwarfSocialTest`, `DwarfSpeechBubbleTest` and `DwarfVoiceAudioTest` are in the dwarves
    area** (the voice test in audio too). The gate stays at 55.

**Not seen, not heard.** I looked at frame sheets and at one real chat in a copy of the owner's
colony; nobody has watched it in play, and nobody has listened to the voice.
- Motion: `tmp/social_20261121/sheets/` (each mime, a chat, table talk, a hello).
- A real chat in a copy of the owner's colony, with its bubbles: `tmp/social_20261121/colony/`.
- Bubbles at the owner's screen and at 1080 lines: `tmp/social_20261121/bubbles/`.
- The listening page, with the installed voice, three other recorded voices and the made one:
  `tmp/dwarf_voices_20261121/review.html`.

**What the build taught:**
- A pose laid over a clip must be taken off before the next frame. Clips that leave a part
  alone (a planning hold, a search) would otherwise gather the turn frame after frame
  (`DwarfBodyRig.begin_frame`).
- The test passed while the DEV button's chat never arrived. The fixture begins a dwarf's
  leisure before starting a chat; the button started one on a dwarf whose leisure had not
  begun, and the next tick reset its state. One real run in the colony showed it.
- The lint counts one line more than `wc -l`: a file at 1,499 lines takes no new line.

---

The plan as the owner took it follows, unchanged. "Where it differs" above says what the
build did otherwise.

## What stands already

- **Happiness** is 50 plus a dwarf's thoughts. A thought is a timed memory with an id, points
  and hours (`DwarfMood`). The Mood tab lists them and the journal tells each as it begins. Two
  are already about company: a board game with a friend and grilled fish with company, +8 each
  for 12 game hours.
- **Idle dwarves keep apart today.** After a wait an idle dwarf strolls up to 5 blocks or sits
  on a free seat within 9, and a stop within 2.4 blocks of another dwarf is refused
  (`DwarfIdleBehavior`). Leisure walks are straight and level, never use a ladder, keep out of
  others' bedrooms, and work ends them at once.
- **A meal is short.** Eating takes 5 seconds. A dwarf who ate on a seat then rests on it for
  18 to 35 seconds, so two diners at one table share their time there mostly after the food.
- **Movement is posed, not rigged.** An idle dwarf's gestures come from one small function of
  the time and the dwarf (`DwarfIdleGesture`), and a seated dwarf turns its head to a fire. A
  talking pose fits the same way.
- **Marks over heads** are 2D pictures a layer projects above a dwarf, hidden by terrain and
  the slice and faded at far zoom (the need badges, doc 23). Hard Rule 7 keeps a bubble there.
- **A dwarf's mouth makes one sound,** the snore: three recorded cues, two at once at most
  (`WorkFeedback`).
- **Nothing remembers what a dwarf did.** A unit of work is finished in one of a few places (a
  block mined, a tree felled, a batch made, a fish landed, a tile pulled), but only the
  experience counts and the Ranger's catch log keep any of it.
- **Three things are dealt at birth and do nothing yet:** the Social and Loner traits, and
  Charisma ("Not active yet: trading, hosting and leading").
- **Time.** A game hour is 30 seconds at ×1, so 8 game hours are 4 minutes.

## The plan in short

Dwarves meet in three ways, and each leaves a small good thought:

1. **A hello.** Two awake dwarves who come within three blocks, in sight of each other, glance
   over, wave or nod, and carry on.
2. **A chat.** An idle dwarf with another idle dwarf near walks over. They face each other and
   talk for 9 to 15 seconds, taking turns, with talking hands and nodding heads.
3. **Table talk.** Two dwarves sitting at one table, round one fire or on neighbouring seats
   talk from where they sit. After a meal this is how the meal ends.

What they say is shown, not written: a picture in a bubble over the speaker (the pick they made,
a tree, the rain, their bed), a mime with the hands, and a mumbling voice.

It is all leisure. Nothing is claimed or reserved; work, food and sleep end it at once; and the
only thing saved is the thought.

## A hello

- **When.** Two dwarves within 3 blocks on one level (a step up or down counts), with no block
  between their heads. Either may be walking, working or idle. Never a sleeper, and never a
  dwarf on a ladder.
- **How often.** The same two greet once in 6 game hours (3 minutes). A dwarf greets at most
  once in 20 seconds, so a walk through a busy hall is not one long wave.
- **How it looks.** Each turns its head to the other for about a second. A dwarf with free
  hands raises the near one and waves; a dwarf carrying, working, eating or sitting nods. Nobody
  stops or slows.
- **How it sounds** (step 3). One short "hey" from each, the second a moment after the first.
- **What it gives.** "A friendly hello", +1 happiness for 4 game hours, renewed by the next. A
  dwarf who works among others keeps it; a dwarf alone in a far tunnel goes without.

## A chat

- **Who.** Two idle dwarves: no job, nothing carried, awake, not hungry or tired, not in a
  board game, not collecting a tool, not leaving a bedroom or a ladder. An Unhappy dwarf may
  chat; it helps.
- **Finding each other.** When an idle dwarf's wait ends it looks for company before it strolls
  or sits: another idle dwarf standing within 9 blocks on its level, reached by a straight,
  level, clear walk, as a stroll is. Half the time it goes; otherwise it strolls or sits as
  today.
- **Meeting.** The one who looked walks over and stops two blocks short. The other waits and
  turns to it. They wave, then talk.
- **Talking.** 9 to 15 seconds at ×1, in turns of about three seconds. The speaker's hands rise
  and beat with the words, the head bobs and the body leans in. The listener nods, tilts its
  head and now and then shakes with a laugh. Both still blink and breathe.
- **How often.** A dwarf chats at most once in 2 game hours (1 minute), and the same two once
  in 6. An idle camp then mixes strolling, sitting and talking, and the pairs change.
- **What it gives.** "Had a chat with Birna", +3 for 8 game hours, to both, once they have
  talked for 6 seconds.
- **What ends it.** A job for either, hunger, sleep, a walk order, a promotion or lost footing:
  the one exit every leisure has. The other dwarf goes back to idling. Under 6 seconds nobody
  earns the thought.
- **Where not.** Nobody walks into another's bedroom to talk, or stops in a doorway, on a
  storage tile or beside a ladder (the stroll's rules). No ladders and no long walks to find
  company.

## Table talk

- **Who.** Two dwarves sitting: at one table, on seats that face one fire, or on seats within
  three blocks. Sitting is the idle rest, and a dwarf who ate on a seat goes straight into it,
  so two diners talk as soon as both have finished.
- **How.** They stay seated. Heads turn to each other, as a head turns to a fire today, and the
  hands talk from the lap. Both sit until the talk ends.
- **What it gives.** The chat's thought, under the chat's limits.
- Round a campfire at night this is a ring of dwarves on stools talking across the fire.

## What they talk about (step 2)

Each turn has a topic, and the topic picks the bubble's picture and the hands' mime.

| Topic | A dwarf has it when | The bubble shows | The hands |
|---|---|---|---|
| Something it made | it finished a batch at a bench | the good: the copper pick | hammering |
| A tree it felled | it felled one | that wood's log | a chop |
| Digging | it dug; ore or a gem it struck comes first | the ore or gem, else the pick | a pick's swing |
| Building | it laid blocks or set down a piece | the piece, else the build picture | a hammer's tap |
| A catch | it landed a fish; a big fish comes first | the fish | hands apart: "this big" |
| A harvest | it pulled a crop or picked fruit | the crop | a pull |
| Its bedroom | it owns a bed | the bed, in the room's tone (pleasant, horrid) | cheek on folded hands |
| Its last meal | it has eaten | the food | a hand on the belly |
| A taste | it has found one | the thing it loves or dislikes | plain talk |
| A complaint | it has a bad thought (slept cold, ate standing) | that need's picture | arms crossed |
| The weather | always | sun, cloud, fog, rain, snow or storm | a point at the sky |

- **Picking.** The newest deed first, and a deed is told to the same listener once. With no
  deed: the bedroom, the meal or a taste. An Unhappy dwarf leads with its complaint. The weather
  is always there.
- **Remembering.** A dwarf keeps what it did for 12 game hours (6 minutes), the newest of each
  kind, as codes: "made" and the good's id. It is not saved. After a load they talk of the
  weather and their rooms until they have done something.
- **In the panel.** "Chatting with Birna", and under it a whole sentence: "Telling Birna about
  the copper pick they made." or "Listening to Birna."
- **The bubble** is a small picture over the speaker for its turn, drawn by the layer that
  draws the need badges, so it hides and fades as they do. A hello has none. Step 2 opens with
  a sheet of bubble formats over the real game, for the owner's pick.
- **A complaint tells the player something.** Two dwarves grumbling under a thermometer have a
  cold bedroom.

## The voice (step 3)

"Cartoony bla bla": syllables with no words, strung together while a dwarf has the turn, and a
short "hey" for a hello. They play as snores do: near the camera, quiet under the work sounds,
two voices at once at most, silent when paused or sliced away, and game speed never changes
their pitch.

Two ways to make it:

- **A · Recorded mumbling.** Real voices saying nothing (CC0 recordings of gibberish and
  grumbling), cut into syllables. It keeps to the sound rule, real recordings, and sits with
  the game's other sounds.
- **B · A made voice.** A short tone for each syllable, as in Animal Crossing or
  Banjo-Kazooie. The most cartoon-like, but it is synthesis, which the sound rule allows only
  on the owner's word.

Either way each dwarf could speak at its own pitch, so voices differ. That changes a
recording's pitch, which the rule also leaves to the owner.

Step 3 opens with a listening page. I cannot listen, so the owner's ear picks.

## Character (step 4, optional)

Small, and it can be struck whole:

- **Charisma** gets its first use. The points a chat gives follow the other dwarf's Charisma,
  one a step: +1 from a Poor talker, +3 from an Average one, +5 from an Excellent one. The sheet
  then says so in place of "Not active yet".
- **Social:** looks for a chat twice as often and gets one point more from each.
- **Loner:** never starts a chat and gets nothing from a hello. A chat someone else starts
  gives it +1.
- These would replace the two traits' planned effects (doc 41, "Planned trait effects": mood
  by how many dwarves stand within five tiles), which need a count every tick and show the
  player nothing.

## The numbers

| Thought | Points | Lasts | Limits |
|---|---|---|---|
| A friendly hello | +1 | 4 game hours (2 minutes) | a pair once in 6 game hours; a dwarf once in 20 seconds |
| Had a chat with … | +3 | 8 game hours (4 minutes) | a dwarf once in 2 game hours; a pair once in 6 |

Only the stronger of the two counts, as with the two board-game thoughts. For scale: a board
game with a friend is +8, one's own bedroom +10, a Ranger's quiet hour +3. Happy begins at 55,
so talk alone never makes a dwarf Happy; with a bedroom or a good room it tips one over.

Every number is in `task_config.json` and is a first guess, to be tuned in play.

## Steps

Each is one session. The owner looks before the next begins.

1. **They meet.** The hello, the chat and table talk, with plain talking hands, nods and
   waves; the two thoughts; the panel's words; the journal's lines; a DEV button that starts a
   chat; tests. Silent, and with no bubbles yet.
2. **What they talk about.** What a dwarf did, the topics, the bubble (its sheet first), the
   mimes and the panel's sentence.
3. **The voice.** Candidates on a listening page, then the picked one installed.
4. **Character,** if the owner wants it: Charisma, Social and Loner.

## For the owner to decide

1. **How much it lifts them.** Proposed: the table above, +1 and +3, only the stronger
   counting. More would let chatter stand in for rooms and tables; less would not show.
2. **Work first.** Proposed: only idle dwarves chat, and a job ends a chat at once, as it ends
   a stroll. The other way: once two dwarves are talking they finish (15 seconds at most), as
   board-game players finish their game. Chats would then always end well, and a new job could
   wait that long.
3. **The voice.** A, recorded mumbling, or B, a made voice; and whether each dwarf may have
   its own pitch. Proposed: A with a pitch for each dwarf, and B made beside it for the
   listening page if the owner allows synthesis for the comparison.
4. **The topics.** The table above. Strike, swap or add.
5. **Character.** Step 4 as written, part of it, or none of it for now.

## Decisions I took

They hold unless the owner says otherwise.

- A meal lasts five seconds, so table talk comes after it, while the diners sit on. Nobody
  talks with a mouthful.
- Standing dwarves chat with standing dwarves and sitting ones with sitting ones. A dwarf on
  its feet does not walk up to a sitter in this version.
- One level only. Company is found as a stroll's stop is, never by a search or a ladder.
- Hungry and tired dwarves do not chat; they eat and sleep. Board-game players and dwarves at
  a grill are left to it, as they earn their own thoughts.
- A chat opens with the hello's wave, and its thought stands in for the hello's.
- A hello has no bubble, and a dwarf with busy hands nods.
- An owner resting in their own bedroom is left alone, by the privacy rule as it stands.
- The journal gives chats one line a day and hellos one, as it does every thought ("A good
  natter by the stockpile. Nothing was decided.").
- Saves keep the two thoughts' hours and the name of who the chat was with, written only while
  they last. Saves from before keep loading.
- The cost is bounded by design: one dwarf a frame is checked against the others, a sight line
  is tested only for a pair that is near and due, and no route is ever searched. Nothing is
  profiled unless a hitch shows.
- `DwarfSocialTest` goes in the dwarves area. The gate stays at 55, and its idle, dining and
  recreation tests stay green.

## Not in this plan

- **Friends and grudges:** who likes whom, favourite company, quarrels.
- **Loneliness:** a bad thought for a dwarf long without company.
- **Breaks from work:** a working dwarf stopping to talk, as an Unhappy one stops for a board
  game.
- **Talk in threes,** a ring that takes turns, stories at the fire.
- **Laughing and singing** as sounds.
- **Journal lines that tell what was said.**
- **Visitors, merchants and the tavern** (doc 51).
- **Words in bubbles.**

## Build notes

- **Owner and shape.** One `DwarfSocial` component for the colony, owned by `DwarfDirector` as
  `BoardGameRecreation` is by the furniture controller; no autoload and no `class_name`, so no
  project reload. It holds the pair limits and the chats under way, and checks one dwarf a
  frame against the rest (more at ×2 and ×3, so a pass is not missed).
- **A chat is leisure.** `DwarfIdleBehavior` gains the states for walking to a chat and
  talking, standing or seated. `cancel()` stays the one exit and tells the chat, so every path
  that ends leisure today ends a chat. Dwarves stay in the idle pool throughout.
- **A planning hold** stops a walk to a chat as it stops a stroll (`hold_for_planning`); a
  chat under way talks on through the hold.
- **Poses.** `DwarfTalkPose` returns the dictionary `DwarfIdleGesture` returns, and
  `DwarfBodyRig.idle_pose` takes either, so the part is shared. The seated pose takes its head
  turn and hands from it too. The hello is laid over whatever clip wrote the frame, after
  `_tick` and before `finish_frame`.
- **Sight.** The candle's line check (`DwarfHatLight._clear_line`) moves to a place both use.
- **Mood.** `record_hello()` and `record_chat(name)`; the rows `hello` (steady, as the quiet
  hour is) and `chat` with the name as a field; points and hours in `mood.company`, the rest
  in a `social` section of `task_config.json`.
- **Rolls.** Company has its own seeded stream beside the leisure one, so today's idle tests
  keep their rolls.
- **Deeds.** Noted as a code with its fields where a unit of work commits, kept on the dwarf.
- **Words.** Topics, their pictures and their whole sentences in `data/dwarves/social.json`,
  read by `DwarfAssets`; filled with `Wording.fill`. States and topics are codes.
- **Bubbles.** The need badges' projection, sight test and zoom fade become a part the bubbles
  use too.
- **Sound.** A voice call on `WorkFeedback` beside the snore's, profiles `chatter` and
  `hello`; masters in `tools/audio_sources/dwarf_voices/` with their generator, by the sound
  workflow.
- **Look.** Frame sheets of a real chat from the owner's camera, through
  `tools/run_offscreen.py`, before handing step 1 over.
