extends "res://scripts/components/CatBehavior.gd"

## The colony cat's hunger (doc 321, step 2), first in its list, above its company and its wander. Hunger is the
## shared grazer's number, 0 full to 1 starving, rising slowly (`behavior.hunger_per_hour` in cat.json); it
## is never more than 1 and never hurts the cat. From the appetite each way names (`feeding.<way>.from`) a
## cat that is free tries the ways in the owner's order, `feeding.order`, and runs the first that begins:
## a fish from a store (CatFromStore, from hungry, leaving the stores alone while the colony is Short of
## food), a fish it takes from the water itself (CatFishing, from famished) and a hunt (CatHunting, from
## famished). A way that fails waits its own `retry_hours` before it is tried again, and the next one is
## tried meanwhile. When the cat has been famished for `hint_after_hours` and nothing works, Events says so
## once for that spell, gently (it wants a fish, or the colony is Short and it leaves the food to the dwarves);
## a hungry cat just waits and sits, and does not play (`is_busy`). After a meal
## far from its home the cat walks back by a route (CatRoute), for its wander only drifts home and a wall
## stops it.
## What it keeps across a save: the satisfied time after a hunt (the hunting way's), how long the cat has
## been famished and whether Events has said so. A trip, a claim and a wait are never saved: a cat restored
## from a save is an ordinary cat with its hunger.

const Meal = preload("res://scripts/components/CatMeal.gd")
const Route = preload("res://scripts/components/CatRoute.gd")
const Vitals = preload("res://scripts/components/ColonyVitals.gd")
const Navigation = preload("res://scripts/components/AnimalNavigation.gd")
const FromStore = preload("res://scripts/components/CatFromStore.gd")
const Fishing = preload("res://scripts/components/CatFishing.gd")
const Hunting = preload("res://scripts/components/CatHunting.gd")
## The scripts of the ways, by the codes `feeding.order` names them by.
const WAYS := {"store": FromStore, "fishing": Fishing, "hunting": Hunting}

## Game hours the cat has been famished in this spell (saved), and whether Events has said so (saved).
var famished_hours := 0.0
var hinted := false
var _ways := {}                          # code -> its way
var _way: RefCounted                     # the way running now, or null
var _return: RefCounted                  # the route home after a meal far from it, or null
var _lost := 0                           # times that route was lost to a change in the ground
var _code := ""                          # the running way's code
var _retry := {}                         # code -> game hours until the way is tried again


func _init() -> void:
	for code: String in WAYS: _ways[code] = WAYS[code].new()


func tick(cat: Node3D, seconds: float, hours: float) -> bool:
	var feeding: Dictionary = cat.definition.feeding
	_age(cat, hours)
	if _way != null: return _run(cat, seconds)
	if _return != null: return _go_home(cat)
	var code := _next(cat, feeding)
	if code.is_empty():
		_hint(cat, feeding)
		return false
	if not cat.is_at_ease(): return false
	var way: RefCounted = _ways[code]
	if way.begin(cat, feeding) == Meal.Result.RUNNING:
		_way = way
		_code = code
	else:
		way.cancel()
		_retry[code] = float(feeding[code].retry_hours)
	return _way != null


## A meal under way, or a hunger a dwarf's company must wait on.
func is_busy(cat: Node3D) -> bool:
	return _way != null or _return != null or cat.appetite() != "fed"


func let_go() -> void:
	if _way != null: _way.cancel()
	_way = null
	_return = null


func serialize() -> Dictionary:
	var saved := {"famished_hours": famished_hours, "hinted": hinted}
	for way: RefCounted in _ways.values(): saved.merge(way.serialize())
	return saved


func restore(saved: Dictionary) -> void:
	let_go()
	_retry = {}
	famished_hours = maxf(0.0, float(saved.get("famished_hours", 0.0)))
	hinted = bool(saved.get("hinted", false))
	for way: RefCounted in _ways.values(): way.restore(saved)


## Waits and the spell of hunger pass with the game's hours: a cat that is fed again starts a fresh spell.
func _age(cat: Node3D, hours: float) -> void:
	for code: String in _retry: _retry[code] = maxf(0.0, float(_retry[code]) - hours)
	for way: RefCounted in _ways.values(): way.age(hours)
	var appetite: String = cat.appetite()
	if appetite == "famished": famished_hours += hours
	elif appetite == "fed":
		famished_hours = 0.0
		hinted = false


## One frame of the way under way; when it ends, its claims are given back, and a failure waits.
func _run(cat: Node3D, seconds: float) -> bool:
	var result: int = _way.tick(cat, seconds)
	if result == Meal.Result.RUNNING: return true
	_way.cancel()
	_way = null
	if result == Meal.Result.FAILED: _retry[_code] = float(cat.definition.feeding[_code].retry_hours)
	else:
		_lost = 0
		_begin_return(cat)
	return _return != null   # the frame the meal ends is the walk home's, not the wander's


## After a meal farther from home than the cat is called back from (the species' `home_radius`): a search
## for the way home, to the home cell or beside it.
func _begin_return(cat: Node3D) -> void:
	var away := _away(cat)
	if away <= float(cat.definition.navigation.home_radius): return
	var clearance := int(cat.definition.navigation.clearance)
	var goals: Array[Vector3i] = []
	for step: Vector3i in [Vector3i.ZERO, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
		if Navigation.standable(cat.home + step, clearance): goals.append(cat.home + step)
	if goals.is_empty(): return
	var route: Dictionary = cat.definition.feeding.route
	_return = Route.new(cat.cell, clearance, away * float(route.detour), int(route.nodes), goals, Callable(), float(route.greed))


## The way home, a few cells of search a frame and then a hop at a time, until the cat is where it
## strolls freely again (`wander.stay_within`) or the way fails.
func _go_home(cat: Node3D) -> bool:
	if _away(cat) <= float(cat.definition.wander.stay_within):
		_return = null
		return false
	match _return.advance(int(cat.definition.feeding.route.per_tick), Time.get_ticks_usec() + int(cat.definition.feeding.route.usec)):
		Route.State.NONE:
			_return = null
			return false
		Route.State.FOUND:
			match _return.walk(cat, "wandering"):
				Route.Walk.ARRIVED: _return = null
				Route.Walk.LOST:
					_return = null
					_lost += 1
					if _lost < 3: _begin_return(cat)
	return true


func _away(cat: Node3D) -> float:
	return Vector2(cat.cell.x - cat.home.x, cat.cell.z - cat.home.z).length()


## The code of the first way, in the owner's order, the cat's appetite has reached that is not waiting
## after a failure and is ready, or "".
func _next(cat: Node3D, feeding: Dictionary) -> String:
	for code: String in feeding.order:
		if not cat.appetite_reaches(String(feeding[code].from)) or float(_retry.get(code, 0.0)) > 0.0: continue
		if _ways[code].ready(cat): return code
	return ""


## Events says, once for the spell, that the cat is hungry: famished long enough with nothing working. The
## line depends on why: while the colony is Short of food the cat leaves what there is to the dwarves by
## design (CatFromStore), and the line says food is short; otherwise it is a fish in store the cat wants.
func _hint(cat: Node3D, feeding: Dictionary) -> void:
	if hinted or famished_hours < float(feeding.hint_after_hours): return
	hinted = true
	var line := "cat_hungry_short" if Vitals.is_short(cat.get_tree()) else "cat_hungry"
	EventLog.post("colony", line, {"name": cat.pet_name}, {"picture": cat.icon(), "place": cat.cell})
