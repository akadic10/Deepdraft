extends RefCounted

## What every behaviour of the colony's cat answers (doc 321). CatAgent holds an ordered list of
## them (`behaviors`, most urgent first) and each frame asks each in turn to `tick`; the first
## to answer true has the cat for that frame and the rest are skipped. The last, CatWander,
## always answers true. A behaviour:
## - takes its tuning from its own key in cat.json (`wander`, `feeding`, `company`);
## - changes the cat only through CatAgent's public functions (`hold`, `hop_to`, `step_toward`,
##   `is_free` and the like), under activity codes that each have words in
##   data/animals/animal_words.json;
## - says through `is_busy(cat)` when business of its own has the cat or wants it (a dwarf's company then
##   waits), and gives back what it holds, a claim or a route, in `let_go()` when the cat leaves the scene;
## - keeps what it needs to resume after a save in `serialize()`: optional keys that CatAgent
##   writes into the saved `pet` dictionary (SaveSnapshotValidator lists them as "?key"), read
##   back by `restore(saved)`, which is given that dictionary.
## No class_name: a behaviour extends this script by its path, and CatAgent assembles the list
## in `_make_behaviors` with one line for each.


## True when this behaviour has the cat for this frame. `seconds` is game seconds (0 while paused,
## and following the speed) and `hours` the game hours the same frame is.
func tick(_cat: Node3D, _seconds: float, _hours: float) -> bool:
	return false


## True while this behaviour has business of its own with the cat that a dwarf's company must
## wait for: a meal under way, or a hunger it has not met (CatAgent.wants_company asks each).
func is_busy(_cat: Node3D) -> bool:
	return false


## Lets go of whatever the behaviour holds, a claim on stored goods or a route, when the cat
## leaves the scene (a load replaces it). Letting go is always cheap and legal, and loses nothing.
func let_go() -> void:
	pass


## What this behaviour keeps across a save: optional keys for the saved `pet` dictionary.
func serialize() -> Dictionary:
	return {}


## Takes back what `serialize` kept, from the saved `pet` dictionary.
func restore(_saved: Dictionary) -> void:
	pass
