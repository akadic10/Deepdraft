extends "res://scripts/components/CatMeal.gd"

## The colony cat's first way to eat (doc 321, step 2): a fish from storage, taken as a dwarf takes a meal
## (doc 41 "Food") and not by a copy of it: the dwarves' own quote (StockpileManager.advance_material_quote,
## which ranks an older stack nearer, so the cat finishes a fish before it rots), the portion claim
## (StorageComponent.reserve_portion) and a withdrawal stand beside it. It walks there on its own hops
## (CatRoute: the cat's navigation, never the dwarves'), takes the portion, which is gone from the store
## for good, and eats it, head down. Dwarves come first: it does not touch the stores while the colony
## holds fewer days of food than the Colony page calls Short (ColonyVitals), and checks again at the
## store before it takes the fish. Tuning is `feeding.store` in cat.json.

const Vitals = preload("res://scripts/components/ColonyVitals.gd")
const Navigation = preload("res://scripts/components/AnimalNavigation.gd")
## The claim the cat holds on a stored portion, where a dwarf holds one by its id. A dwarf's id is never
## negative, so no dwarf can ever hold this one: storage only keys the claim by it (nothing resolves it to a
## dwarf: TaskManager.get_agent says none), and `puller_ids` and `claimed_workers` list haulers, never meals.
const CLAIM := -321
enum Phase { SEARCH, PLAN, WALK, EAT }

var _phase := Phase.SEARCH
var _feeding: Dictionary
var _settings: Dictionary
var _items: ItemDropManager
var _keys: Array[String] = []
var _query := {}
var _excluded := {}                     # stacks passed over: no stand the cat can reach, or no way to one
var _passed := 0
var _quote := {}
var _source: StorageComponent
var _token := {}
var _route: RefCounted
var _goals: Array[Vector3i] = []        # the cells the cat can stand on to take the portion
var _lost := 0


func begin(cat: Node3D, feeding: Dictionary) -> Result:
	_feeding = feeding
	_settings = feeding.store
	_items = ItemDropManager.find(cat.get_tree())
	if _items == null or Vitals.is_short(cat.get_tree()): return Result.FAILED
	_keys = []
	for key: String in _items.edible_keys():
		if String(_items.food_definition(key).get("kind", "")) == String(feeding.food_kind): _keys.append(key)
	if _keys.is_empty(): return Result.FAILED
	_query = {}
	_excluded = {}
	_passed = 0
	_phase = Phase.SEARCH
	cat.hold("seeking_fish", 0.0)
	return Result.RUNNING


func tick(cat: Node3D, _seconds: float) -> Result:
	match _phase:
		Phase.SEARCH: return _search(cat)
		Phase.PLAN: return _plan()
		Phase.WALK: return _walk(cat)
	return eating(cat)


## Gives the claim back and forgets the search.
func cancel() -> void:
	if _source != null and not _token.is_empty(): _source.release_outgoing(_token)
	_token = {}
	_source = null
	_quote = {}
	_query = {}
	_route = null


## The stack the dwarves' own quote would send a hungry dwarf to, within the store radius, over a few
## microseconds each frame.
func _search(cat: Node3D) -> Result:
	var margin := float(TaskManager.get_config_section("food").spoilage.route_margin_blocks)
	var deadline := Time.get_ticks_usec() + int(_settings.search_usec)
	var near: Vector3i = cat.cell + Vector3i.DOWN
	if not StockpileManager.advance_material_quote(_keys, near, _query, deadline, _excluded, -1, "", "", margin, 0.0, {}, int(_settings.radius)):
		return Result.RUNNING
	_quote = _query.best
	if _quote.is_empty(): return Result.FAILED
	_source = _quote.source
	var clearance := int(cat.definition.navigation.clearance)
	_goals = []
	for stand: Vector3i in _source.withdrawal_stands(_quote.slot):
		if Navigation.standable(stand + Vector3i.UP, clearance): _goals.append(stand + Vector3i.UP)
	if _goals.is_empty(): return _pass_over()
	_plan_from(cat)
	return Result.RUNNING


## A search for the way to the stands from where the cat is, round walls and through doorways.
func _plan_from(cat: Node3D) -> void:
	var route: Dictionary = _feeding.route
	var radius := float(_settings.radius) * float(route.detour)
	_route = Route.new(cat.cell, int(cat.definition.navigation.clearance), radius, int(route.nodes), _goals, Callable(), float(route.greed))
	_phase = Phase.PLAN


func _plan() -> Result:
	var state: int = _route.advance(int(_feeding.route.per_tick), Time.get_ticks_usec() + int(_feeding.route.usec))
	if state == Route.State.SEARCHING: return Result.RUNNING
	if state == Route.State.NONE: return _pass_over()
	if _token.is_empty():
		_token = _source.reserve_portion(_quote.slot, String(_quote.key), CLAIM)
		if _token.is_empty(): return _pass_over()
	_phase = Phase.WALK
	return Result.RUNNING


func _walk(cat: Node3D) -> Result:
	# The portion stays claimed to the cat; if the store is gone or the stack went another way, so is the meal.
	if not StockpileManager.is_registered(_source) or not _source.portion_available(_token, CLAIM): return Result.FAILED
	match _route.walk(cat, "seeking_fish"):
		Route.Walk.ARRIVED: return _take(cat)
		Route.Walk.LOST:
			_lost += 1
			if _lost > 2: return Result.FAILED
			_plan_from(cat)
	return Result.RUNNING


## At the store: the colony must still have its days of food; then the portion leaves the store for good.
func _take(cat: Node3D) -> Result:
	if Vitals.is_short(cat.get_tree()): return Result.FAILED
	var toward: Vector3 = _source.withdrawal_contact(_quote.slot)
	var portion: Node3D = _source.take_portion(_token, CLAIM, cat.cell + Vector3i.DOWN)
	if portion == null: return Result.FAILED
	_token = {}   # taking it gave the claim back
	_items.discard(portion)
	cat.turn_toward(toward, 1.0)
	cat.feed(float(_feeding.fish_relief))
	eat(cat, _feeding)
	_phase = Phase.EAT
	return Result.RUNNING


## Passes over this stack and looks for the next, a few times at most.
func _pass_over() -> Result:
	_excluded[_quote.cell] = true
	_passed += 1
	if _source != null and not _token.is_empty(): _source.release_outgoing(_token)
	_token = {}
	_source = null
	_quote = {}
	_query = {}
	_route = null
	_phase = Phase.SEARCH
	return Result.FAILED if _passed >= int(_settings.stand_tries) else Result.RUNNING
