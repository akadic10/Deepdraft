extends "res://scripts/components/CatMeal.gd"

## The colony cat's last way to eat (doc 321, step 2): a famished cat that no store or water has fed hunts.
## It picks the nearest prey in plain sight within the radius, a rabbit or a duck that has come ashore,
## and chases it by a bounded search of its own, giving up after about ten seconds; inside the capture
## radius it takes it. The prey rules are the wolf's and the manager's own (WildlifeManager.nearest_prey,
## prey_allowed, capture_prey: the prey table is cat.json's, so each kind keeps its reserve alive, and a
## duck is prey only on land); a catch is removed as predation, never as hunting pressure, and the cat
## is satisfied after it for the prey's `satisfied_hours` and hunts no more meanwhile, as a wolf is. The
## catch is eaten on the spot. Tuning is `feeding.hunting` in cat.json.

enum Phase { CHASE, EAT }

## Game hours left that the cat is satisfied after a catch, and so does not hunt again (saved).
var satisfied_hours := 0.0
var _phase := Phase.CHASE
var _feeding: Dictionary
var _settings: Dictionary
var _wildlife: Node
var _prey: Node3D
var _left := 0.0


func ready(_cat: Node3D) -> bool:
	return satisfied_hours <= 0.0


func age(hours: float) -> void:
	satisfied_hours = maxf(0.0, satisfied_hours - hours)


func serialize() -> Dictionary:
	return {"satisfied_hours": satisfied_hours}


func restore(saved: Dictionary) -> void:
	satisfied_hours = maxf(0.0, float(saved.get("satisfied_hours", 0.0)))


func begin(cat: Node3D, feeding: Dictionary) -> Result:
	_feeding = feeding
	_settings = feeding.hunting
	_wildlife = cat.wildlife
	if _wildlife == null: return Result.FAILED
	_prey = _wildlife.nearest_prey(cat.position, _settings.prey, float(_settings.radius))
	if _prey == null: return Result.FAILED
	_left = float(_settings.chase_seconds)
	_phase = Phase.CHASE
	cat.hold(_stalking(), 0.0)
	return Result.RUNNING


func tick(cat: Node3D, seconds: float) -> Result:
	if _phase == Phase.EAT: return eating(cat)
	_left -= seconds
	# Gone (taken by a wolf), out of reach (a duck took to the water) or at its reserve: no hunt.
	if _left <= 0.0 or not _wildlife.prey_allowed(_prey, _settings.prey): return Result.FAILED
	if not cat.is_free(): return Result.RUNNING   # a hop under way
	var meal: Dictionary = _wildlife.capture_prey(_prey, _settings.prey, cat.position, float(_settings.capture_radius))
	if meal.is_empty():
		if cat.step_toward(_prey.position, _stalking(), float(_settings.capture_radius), int(_settings.route_budget), float(_settings.stride_seconds)):
			return Result.RUNNING
		return Result.FAILED
	_prey = null   # caught: gone from the world
	cat.feed(float(meal.meal_relief))
	satisfied_hours = float(meal.satisfied_hours)
	eat(cat, _feeding)
	_phase = Phase.EAT
	return Result.RUNNING


func cancel() -> void:
	_prey = null


## What the cat is doing as it chases this prey, by the code its kind gives in the prey table.
func _stalking() -> String:
	return String(_settings.prey[_prey.definition.id].stalking)
