extends "res://scripts/components/CatMeal.gd"

## The colony cat's second way to eat (doc 321, step 2), for a famished cat the stores cannot feed: it
## fishes for itself. It looks, over a few cells a frame, for the nearest bank within the radius it can
## stand on beside a generated water that still has fish (a lake, a river, a tarn, or the spring cave's
## pool once that cave is found, Hard Rule 11), walks there on its own hops, sits for about a minute and
## takes one fish's worth from that water's stock (FishingSystem.draw_fish, saved as a catch is). A water
## that is Fished out has nothing to give and fails the way, so the cat goes on to hunt. The catch is
## eaten on the spot. Tuning is `feeding.fishing` in cat.json.

enum Phase { SEARCH, WALK, FISH, EAT }

var _phase := Phase.SEARCH
var _feeding: Dictionary
var _settings: Dictionary
var _fishing: Node
var _route: RefCounted
var _start := Vector3i.ZERO
var _water := ""                        # the water of the bank the search took
var _lost := 0


func begin(cat: Node3D, feeding: Dictionary) -> Result:
	_feeding = feeding
	_settings = feeding.fishing
	_fishing = cat.get_tree().get_first_node_in_group("fishing_system")
	if _fishing == null: return Result.FAILED
	_lost = 0
	_look(cat)
	cat.hold("going_fishing", 0.0)
	return Result.RUNNING


func tick(cat: Node3D, _seconds: float) -> Result:
	match _phase:
		Phase.SEARCH: return _search()
		Phase.WALK: return _walk(cat)
		Phase.FISH: return _fish(cat)
	return eating(cat)


func cancel() -> void:
	_route = null


## A search from where the cat is for the nearest bank.
func _look(cat: Node3D) -> void:
	_start = cat.cell
	var route: Dictionary = _feeding.route
	var radius := float(_settings.radius) * float(_settings.detour)
	_route = Route.new(cat.cell, int(cat.definition.navigation.clearance), radius, int(route.nodes), [] as Array[Vector3i], _is_bank)
	_phase = Phase.SEARCH


## Whether the cat can fish from `cell` (a cell it stands in): within the radius of where it set out, in
## a cave only if the colony has found it, and beside a generated water with fish left in it.
func _is_bank(cell: Vector3i) -> bool:
	if Vector2(cell.x - _start.x, cell.z - _start.z).length() > float(_settings.radius): return false
	if InteriorTracker.is_hidden_cave(cell): return false
	var water: String = _fishing.water_of_spot(cell + Vector3i.DOWN)
	if water.is_empty() or _fishing.fished_out(water): return false
	_water = water
	return true


func _search() -> Result:
	var state: int = _route.advance(int(_feeding.route.per_tick), Time.get_ticks_usec() + int(_feeding.route.usec))
	if state == Route.State.SEARCHING: return Result.RUNNING
	if state == Route.State.NONE: return Result.FAILED
	_phase = Phase.WALK
	return Result.RUNNING


func _walk(cat: Node3D) -> Result:
	match _route.walk(cat, "going_fishing"):
		Route.Walk.ARRIVED: return _sit(cat)
		Route.Walk.LOST:
			_lost += 1
			if _lost > 2: return Result.FAILED
			_look(cat)
	return Result.RUNNING


## On the bank: facing the water, the cat sits and watches it for about a minute.
func _sit(cat: Node3D) -> Result:
	var cast: Vector3i = _fishing.water_in_front(cat.cell + Vector3i.DOWN)
	if cast.x >= 0: cat.turn_toward(Vector3(cast) + Vector3(0.5, 0.0, 0.5), 1.0)
	var seconds: Array = _settings.seconds
	cat.hold("fishing", cat.rng.randf_range(float(seconds[0]), float(seconds[1])))
	_phase = Phase.FISH
	return Result.RUNNING


## The minute is up: the water gives one fish, if it still has one.
func _fish(cat: Node3D) -> Result:
	if cat.activity != "fishing": return Result.FAILED   # something took the cat from the bank
	if not cat.is_free(): return Result.RUNNING
	if not _fishing.draw_fish(_water): return Result.FAILED
	cat.feed(float(_feeding.fish_relief))
	eat(cat, _feeding)
	_phase = Phase.EAT
	return Result.RUNNING
