extends RefCounted

## What every way the colony's cat eats answers (doc 321, step 2): a fish from storage (CatFromStore), a
## fish it takes from the water itself (CatFishing), a catch it hunts (CatHunting). CatFeeding tries them in
## the order of cat.json's `feeding.order` and runs the one that begins. A way:
## - takes its tuning from its own key in `feeding` (`store`, `fishing`, `hunting`);
## - changes the cat only through CatAgent's public functions (`hold`, `hop_to`, `feed` and the like);
## - credits the meal when it is eaten or caught, with `cat.feed`, and then holds the cat eating, head down,
##   for `feeding.eat_seconds`; it is done (FED) when that ends;
## - holds claims only while it runs: `cancel` gives every one back, whenever it is called, and loses nothing
##   (Hard Rule 12). Claims and routes are never saved.
## No class_name: CatFeeding makes each by its path.

const Route = preload("res://scripts/components/CatRoute.gd")
enum Result { RUNNING, FED, FAILED }


## Whether the way may be tried now, beyond the appetite it is tried from and the wait after a failure.
func ready(_cat: Node3D) -> bool:
	return true


## Starts the way, doing little more than choosing what to look for: RUNNING, or FAILED when there is
## nothing it can do now. `feeding` is the cat's `feeding` data.
func begin(_cat: Node3D, _feeding: Dictionary) -> Result:
	return Result.FAILED


## One frame of the way, `seconds` game seconds on.
func tick(_cat: Node3D, _seconds: float) -> Result:
	return Result.FAILED


## Gives back every claim the way holds.
func cancel() -> void:
	pass


## Game hours pass, for a way that keeps a time of its own (`hours` since its last call).
func age(_hours: float) -> void:
	pass


## What the way keeps across a save: optional keys for the cat's saved `pet` dictionary.
func serialize() -> Dictionary:
	return {}


func restore(_saved: Dictionary) -> void:
	pass


## The cat eats, head down, for as long as a meal takes.
func eat(cat: Node3D, feeding: Dictionary) -> void:
	cat.hold("eating", float(feeding.eat_seconds))


## RUNNING while the cat eats; FED once the meal is over, or whatever interrupted it has taken the cat on
## (the meal was credited when it was had).
func eating(cat: Node3D) -> Result:
	return Result.RUNNING if cat.activity == "eating" and not cat.is_free() else Result.FED
