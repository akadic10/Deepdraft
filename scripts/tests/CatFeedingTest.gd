extends "res://scripts/tests/ObjectExplorerTest.gd"

## The colony cat eats (doc 321, step 2), on flat ground with a pond, real stores and goods, the real
## wildlife owner, drop manager, fishing system and Events; only the colony's dwarves are missing. Hunger
## rises 0.03 an hour and is capped; a hungry cat takes the OLDEST stored fish (the dwarves' own search and
## claim) and the stack loses one; a store 30 blocks off, round a hall's wall and through its doorway, is
## reached; a colony Short of food feeds it all the same, down to its last fish (the owner, 2026-11-26);
## claims are given back when a trip is interrupted, the store is removed or the stack goes; a famished cat
## takes a stored fish before it fishes; with no fish in the store a hungry cat waits, and a famished one
## fishes for itself (the water's stock falls by one; a Fished-out water fails it), then hunts a rabbit
## above its reserve or a duck on the bank, and none that are swimming; ten game days with no food leave it
## alive and quiet with one Events hint for the spell, which asks for a fish; hunger and the wait after a
## catch save, and a cat mid-trip restores as an ordinary cat; a hungry or eating cat does not want company.
const PERCH := "base:item:perch"
const APPLE := "base:item:apple"
const HOME := Vector3i(30, 21, 40)
const POND := Rect2i(60, 26, 8, 8)       # x 60..67, z 26..33: the lake, its bank at x 59
const HALL := Rect2i(57, 43, 11, 13)     # walls at x 57 and 67, z 43 and 55, a roof at y 24
var wildlife
var cat
var clock_node
var events_log
var events_probe
var drops
var fishing
var water
var stockpiles
var vitals
var Navigation
var Route
var zones := []
var seen := {}
var stats := {}


## World events as the wildlife owner calls them: counts the hunting pressure it is told of.
class EventsProbe extends Node:
	var hunts := 0
	func record_player_hunt(_cell: Vector3i) -> void: hunts += 1


func _run() -> void:
	create_timer(170).timeout.connect(func(): push_error("CatFeedingTest timed out"); quit(1))
	Navigation = load("res://scripts/components/AnimalNavigation.gd")
	Route = load("res://scripts/components/CatRoute.gd")
	vitals = load("res://scripts/components/ColonyVitals.gd")
	for service in ["SaveManager", "TaskManager", "RoomManager", "WorldClock", "WaterManager", "StockpileManager"]: root.get_node(service).set_process(false)
	clock_node = root.get_node("WorldClock")
	clock_node.set_paused(false)
	clock_node.set_speed(1)
	clock_node.hour = 8.0
	events_log = root.get_node("EventLog")
	events_log.set_process(false)
	events_log.clear_runtime_state()
	stockpiles = root.get_node("StockpileManager")
	var generator = root.get_node("WorldGenerator")
	generator.world_seed = 1234
	generator._maps_ready = true
	generator.heightmap.resize(1024 * 1024)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(1024 * 1024)
	generator.waterline_map.fill(-1)
	generator._build_noise_instances()
	generator._cache_block_ids()
	world = root.get_node("WorldData")
	blocks = root.get_node("BlockRegistry")
	_build_floor()
	var grass: int = blocks.get_id("base:terrain:surface:grass")
	for x in range(20, 100):
		for z in range(20, 100): world.set_block(x, 20, z, grass)
	_pond(generator)
	scene = Node3D.new()
	root.add_child(scene)
	current_scene = scene
	wildlife = load("res://scripts/systems/WildlifeManager.gd").new()
	scene.add_child(wildlife)
	wildlife.set_process(false)
	wildlife.initialized = true
	wildlife.deer_initialized = true
	wildlife.wolf_initialized = true
	wildlife.duck_initialized = true
	events_probe = EventsProbe.new()
	events_probe.add_to_group("world_events")
	scene.add_child(events_probe)
	drops = load("res://scripts/systems/ItemDropManager.gd").new()
	scene.add_child(drops)
	fishing = load("res://scripts/systems/FishingSystem.gd").new()
	fishing.name = "Fishing"
	scene.add_child(fishing)
	fishing.set_process(false)
	fishing.config.waters.lake.stock_per_cell = 3.0   # the pond's 64 columns hold 192 fish
	cat = wildlife.add_cat("cat:feeding", HOME, 77, "Biscuit")
	_test_data()
	_test_hunger()
	_test_oldest_fish()
	_test_long_trip()
	_test_short_colony()
	_test_claims()
	_test_fishing()
	_test_hunting()
	_test_company_and_card()
	_test_poses()
	_test_saves()
	_test_hint_lines()
	_test_starving()
	for failure in failures: push_error(failure)
	print("CAT_FEEDING_OK: %s" % [stats] if failures.is_empty() else "CAT_FEEDING_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── The fixture ──────────────────────────────────────────────────────────────────────────────

## A pond marked as the lake, with water a block deep in it, as FishingTest's.
func _pond(generator: Node) -> void:
	var geometry := {}
	for x in range(POND.position.x, POND.end.x):
		for z in range(POND.position.y, POND.end.y):
			world.set_block(x, 20, z, blocks.AIR_ID)
			geometry[Vector2i(x, z)] = [Vector2i(20, 128)]
			generator.lake_columns[Vector2i(x, z)] = true
	generator.river_layout = {"columns": {}}
	water = root.get_node("WaterManager")
	water.flow = load("res://scripts/components/WaterFlow.gd").new()
	water.flow.spans_at = func(column: Vector2i): return geometry.get(column, [Vector2i(21, 128)])
	water.initialized = true
	water._config = {"irrigation": {"radius": 0, "wet_hours": 2.0, "dry_hours": 24.0}}   # block edits after this reach the water manager
	for column: Vector2i in geometry: water.flow.seed_column(Vector3i(column.x, 20, column.y), .75)


## A store of ground cells (floor cells), registered with the real stockpile manager.
func _zone(id: int, cells: Array[Vector3i]):
	var zone = load("res://scripts/components/StockpileZoneComponent.gd").new()
	zone.setup(id, cells)
	stockpiles.register_zone(zone)
	zone.drop_manager = drops
	zones.append(zone)
	return zone


## `count` of a good in a store's cell, with the spoil it has.
func _stock(zone, cell: Vector3i, key: String, count: int, spoil := 0.0) -> void:
	zone.cell_stacks[cell] = {"item": key, "count": count}
	if spoil > 0.0: zone.cell_stacks[cell]["spoil"] = spoil
	drops.restore_stored_item(key, cell, count, "", false, "", spoil)
	stockpiles.rebuild_totals()


func _count(zone, cell: Vector3i) -> int:
	return int(zone.cell_stacks.get(cell, {}).get("count", 0))


## The stores and every good in them and loose, gone.
func _clear_stores() -> void:
	for zone in zones: stockpiles.deregister_zone(zone)
	zones.clear()
	for node in drops._loose.keys():
		drops.take(node)
		node.free()
	for child in drops.get_children():
		if child is Node3D and bool(child.get_meta("stored", false)): child.free()
	stockpiles.rebuild_totals()


## The colony's days of food, as the Colony page counts them.
func _days() -> float:
	var state: Dictionary = vitals.read(self)
	return vitals.food_days(float(state.nutrition), int(state.dwarves))


func _feeding():
	return cat.behaviors[0]


## The cat set down at `at` with `hunger`, as a new colony's: nothing under way, no waits, no spell.
func _put_cat(at: Vector3i, hunger: float) -> void:
	_feeding().let_go()
	cat.cell = at
	cat.target = at
	cat.home = at
	cat.position = Navigation.centre(at)
	cat.hop_progress = 1.0
	cat.timer = 0.0
	cat.activity = "idle"
	cat.hunger = hunger
	cat.fatigue = 0.0
	_feeding().restore({})
	seen.clear()


## One step of the game, 0.1 s of the clock at its speed, with what the cat did noted.
func _step() -> void:
	wildlife.advance(0.1, [])
	seen[cat.activity] = true


## Steps until `done` says so or `limit` seconds pass; whether it did.
func _until(done: Callable, limit: float) -> bool:
	for step in range(roundi(limit / 0.1)):
		_step()
		if done.call(): return true
	return false


func _run_for(seconds: float) -> void:
	for step in range(roundi(seconds / 0.1)): _step()


func _is_eating() -> bool:
	return cat.activity == "eating"


func _is_fishing() -> bool:
	return cat.activity == "fishing"


func _has_claim(zone) -> bool:
	return not zone._outgoing.is_empty()


## The hunger hints in Events, newest first.
func _hints() -> Array:
	return events_log.entries().filter(func(entry: Dictionary) -> bool: return entry.line == "cat_hungry")


func _rabbit(id: String, at: Vector3i) -> Node3D:
	var rabbit: Node3D = wildlife.add_rabbit(id, at, 11)
	rabbit.timer = 99999.0   # it grazes where it is
	return rabbit


# ── The data ─────────────────────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var data: Dictionary = wildlife.cat_definition
	var feeding: Dictionary = data.feeding
	_expect(float(data.behavior.hunger_per_hour) == 0.03 and float(feeding.hungry_at) == 0.5 and float(feeding.famished_at) == 0.8 and float(feeding.fish_relief) == 0.6,
		"hunger rises 0.03 an hour, hungry at 0.5 and famished at 0.8, and a fish takes off 0.6")
	_expect(feeding.order == ["store", "fishing", "hunting"] and feeding.store.from == "hungry" and feeding.fishing.from == "famished" and feeding.hunting.from == "famished",
		"the owner's order: a fish from storage when hungry, then fishing, then hunting when famished")
	_expect(int(feeding.store.radius) == 40 and int(feeding.fishing.radius) == 24 and int(feeding.hunting.radius) == 24 and float(feeding.hunting.capture_radius) == 1.2 and float(feeding.hunting.chase_seconds) == 10.0,
		"a store within 40 blocks, water and prey within 24, caught inside 1.2 after a chase of 10 seconds")
	var prey: Dictionary = feeding.hunting.prey
	_expect(int(prey["base:animal:rabbit"].minimum_population) == 40 and int(prey["base:animal:duck"].minimum_population) == 8
		and float(prey["base:animal:rabbit"].meal_relief) == 0.6 and float(prey["base:animal:duck"].satisfied_hours) == 24.0, "rabbits are left 40 and ducks 8; a catch takes off 0.6 and satisfies for a day")
	for code: String in ["seeking_fish", "going_fishing", "fishing", "eating", "stalking_rabbit", "stalking_duck"]:
		_expect(wildlife.words_of("activity", code) != code, "the activity '%s' has its words: %s" % [code, wildlife.words_of("activity", code)])
	for pair: Array in [["fed", "Fed"], ["hungry", "Hungry"], ["famished", "Famished"]]:
		_expect(wildlife.words_of("appetite", pair[0]) == pair[1], "the appetite '%s' has its words" % pair[0])
	var lines: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/events/event_log.json")).lines
	var hunger_lines: Array = lines.keys().filter(func(code: String) -> bool: return code.begins_with("cat_hungry"))
	_expect(hunger_lines == ["cat_hungry"] and lines.cat_hungry.text == "{name} is hungry." and lines.cat_hungry.detail == "A fish in storage would be welcome.",
		"Events has one gentle line for a hungry cat, that a fish is wanted: %s" % [hunger_lines])
	_expect(ResourceLoader.exists(cat.icon()) and cat.icon() == wildlife.pet_picture(cat.look), "the cat's own picture is installed: %s" % cat.icon())
	_expect(vitals.short_days() == 3.0 and _days() == 0.0, "the Colony page's Short line is three days, and there is no food yet")


# ── Hunger ───────────────────────────────────────────────────────────────────────────────────

func _test_hunger() -> void:
	_put_cat(HOME, 0.0)
	_expect(cat.appetite() == "fed" and cat.hunger == 0.0, "it starts fed")
	cat.advance(1.0, 1.0, [])
	_expect(is_equal_approx(cat.hunger, 0.03), "an hour makes it 0.03 hungrier: %.4f" % cat.hunger)
	var lines := {0.49: "fed", 0.5: "hungry", 0.79: "hungry", 0.8: "famished", 1.0: "famished"}
	for hunger: float in lines:
		cat.hunger = hunger
		_expect(cat.appetite() == lines[hunger], "hunger %.2f is %s: %s" % [hunger, lines[hunger], cat.appetite()])
	cat.advance(1.0, 100.0, [])
	_expect(cat.hunger == 1.0 and cat in wildlife.animals and wildlife.pet() == cat and not cat.definition.has("hit_points"),
		"hunger stops at 1, and nothing hurts or removes the cat: %.2f" % cat.hunger)
	cat.feed(0.6)
	_expect(is_equal_approx(cat.hunger, 0.4), "a fish takes off 0.6")
	cat.feed(5.0)
	_expect(cat.hunger == 0.0, "and never below fed")


# ── A fish from storage ──────────────────────────────────────────────────────────────────────

## Three stacks, the oldest a little farther than the freshest: it takes the older, one fish.
func _test_oldest_fish() -> void:
	_put_cat(HOME, 0.6)
	var fresh = _zone(1, [Vector3i(38, 20, 40)] as Array[Vector3i])
	var old = _zone(2, [Vector3i(44, 20, 42)] as Array[Vector3i])
	var middle = _zone(3, [Vector3i(55, 20, 40)] as Array[Vector3i])
	_stock(fresh, Vector3i(38, 20, 40), PERCH, 6)
	_stock(old, Vector3i(44, 20, 42), PERCH, 6, 0.9)
	_stock(middle, Vector3i(55, 20, 40), PERCH, 12, 0.2)
	_expect(_days() >= 3.0 and stockpiles.get_total(PERCH) == 24, "24 fish are more than three days of food: %.1f days" % _days())
	var claimed := [""]
	var meal := func() -> bool:
		for named: Array in [["fresh", fresh], ["old", old], ["middle", middle]]:
			if not named[1]._outgoing.is_empty(): claimed[0] = named[0]
		return cat.activity == "eating"
	_expect(_until(meal, 40.0), "a hungry cat goes for a fish and eats it: %s" % [seen.keys()])
	_expect(claimed[0] == "old" and seen.has("seeking_fish"), "it claims the OLDEST stack, though it is farther: %s" % claimed[0])
	_expect(_count(old, Vector3i(44, 20, 42)) == 5 and _count(fresh, Vector3i(38, 20, 40)) == 6 and _count(middle, Vector3i(55, 20, 40)) == 12,
		"that stack lost one fish and no other did: %d %d %d" % [_count(old, Vector3i(44, 20, 42)), _count(fresh, Vector3i(38, 20, 40)), _count(middle, Vector3i(55, 20, 40))])
	_expect(stockpiles.get_total(PERCH) == 23 and old._outgoing.is_empty() and drops.loose_items().is_empty(), "the fish is gone from the world, and the claim with it")
	_expect(cat.hunger < 0.1 and cat.appetite() == "fed" and not cat.wants_company(), "its hunger fell by a fish, and while it eats it wants no company: %.2f" % cat.hunger)
	_run_for(6.0)
	_expect(not seen.is_empty() and cat.activity != "eating" and cat.wants_company() and _feeding()._way == null, "then it is its own again and fed: %s" % cat.activity)
	_clear_stores()


## The doorway of a hall: a stand 30 blocks off round a wall and through the door is reached.
func _test_long_trip() -> void:
	_build_hall()
	var start := Vector3i(30, 21, 50)
	var stack := Vector3i(60, 20, 49)
	var long = _zone(4, [stack] as Array[Vector3i])
	_stock(long, stack, PERCH, 12)
	var goals: Array[Vector3i] = [Vector3i(59, 21, 49)]
	var route = Route.new(start, 2, 60.0, 3000, goals)
	var began := Time.get_ticks_usec()
	var state: int = route.advance(100000)
	stats.route_usec_a_cell = snappedf(float(Time.get_ticks_usec() - began) / maxf(1.0, float(route.looked())), 0.1)
	var legal: bool = state == route.State.FOUND and route.path.size() > 3
	if legal:
		for index in range(1, route.path.size()): legal = legal and Navigation.can_hop(route.path[index - 1], route.path[index], 2, 1)
	stats.route_hops = route.path.size() - 1
	stats.route_cells = route.looked()
	_expect(legal and route.path.size() - 1 >= 55 and route.looked() < 3000, "the cat's own search finds the way round the wall and through the door, %d hops over %d cells" % [route.path.size() - 1, route.looked()])
	_expect(route.step_from(start) == route.path[1] and route.step_from(route.path.back()) == route.path.back() and route.step_from(Vector3i(30, 21, 70)) == Route.OFF,
		"the route says the next cell, that it has arrived, and that a cell is off it")
	var shut: Array[Vector3i] = [Vector3i(59, 21, 49)]
	var walled = Route.new(Vector3i(62, 21, 46), 2, 6.0, 3000, shut)
	_expect(walled.advance(100000) == Route.State.FOUND, "and inside the hall a stand is a few steps")
	_put_cat(start, 0.6)
	var through := [false]
	var inside := [false]
	var meal := func() -> bool:
		if cat.cell.x == 67 and cat.cell.z in [49, 50]: through[0] = true
		if cat.cell.x > 57 and cat.cell.x < 67 and cat.cell.z > 43 and cat.cell.z < 55: inside[0] = true
		return cat.activity == "eating"
	_expect(_until(meal, 120.0), "the cat reaches the stand in the hall and eats: at %s, %s" % [cat.cell, seen.keys()])
	_expect(through[0] and inside[0] and _count(long, stack) == 11, "through the doorway, into the hall, and one fish from the stack: %s %s" % [through, _count(long, stack)])
	# Fed, 30 blocks from home and behind a wall, it walks back, round the wall and through the doorway: its wander would only drift at the wall.
	_run_for(90.0)
	var back := Vector2(cat.cell.x - start.x, cat.cell.z - start.z).length()
	stats.back_from_the_hall = snappedf(back, 0.1)
	_expect(back <= float(wildlife.cat_definition.wander.stay_within) + 4.0 and not _feeding().is_busy(cat),
		"after the meal it walks home through the doorway, and is back among its strolls %.1f blocks from home" % back)
	# With the doorway walled up there is no way in: the stack is passed over, nothing is claimed, and the cat waits.
	_clear_stores()
	_edit(_shut_door)
	var sealed = Route.new(start, 2, 60.0, 3000, goals)
	_expect(sealed.advance(100000) == Route.State.NONE and sealed.path.is_empty() and sealed.looked() <= 3000, "the cat's search says there is no way into a hall that is shut, and stops: %d cells" % sealed.looked())
	long = _zone(5, [stack] as Array[Vector3i])
	_stock(long, stack, PERCH, 12)
	_put_cat(start, 0.6)
	var claimed := [false]
	var watch := func() -> bool:
		claimed[0] = claimed[0] or not long._outgoing.is_empty()
		return false
	_until(watch, 40.0)
	_expect(not claimed[0] and _count(long, stack) == 12 and cat.hunger >= 0.6 and seen.has("seeking_fish") and _feeding()._retry.has("store"),
		"a hall shut to the cat is no meal: it looked, claimed nothing and waits to try again")
	_clear_stores()
	_remove_hall()


## Block edits with the water manager looking away (its own reaction needs a whole game's setup).
func _edit(edit: Callable) -> void:
	water.initialized = false
	edit.call()
	water.initialized = true
	Navigation.clear_cache()


func _build_hall() -> void:
	_edit(_raise_hall)


func _raise_hall() -> void:
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	for x in range(HALL.position.x, HALL.end.x):
		for z in range(HALL.position.y, HALL.end.y):
			world.set_block(x, 24, z, stone)
			if not (x == HALL.position.x or x == HALL.end.x - 1 or z == HALL.position.y or z == HALL.end.y - 1): continue
			for y in range(21, 24):
				if x == HALL.end.x - 1 and z in [49, 50]: continue   # the doorway, in the east wall
				world.set_block(x, y, z, stone)


func _remove_hall() -> void:
	_edit(_lower_hall)


func _lower_hall() -> void:
	for x in range(HALL.position.x, HALL.end.x):
		for z in range(HALL.position.y, HALL.end.y):
			for y in range(21, 25): world.set_block(x, y, z, blocks.AIR_ID)


func _shut_door() -> void:
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	for z in [49, 50]:
		for y in range(21, 24): world.set_block(HALL.end.x - 1, y, z, stone)


## The cat may always take a stored fish (the owner, 2026-11-26): a colony Short of food feeds it all the
## same, down to its last fish.
func _test_short_colony() -> void:
	var stack := Vector3i(38, 20, 40)
	var zone = _zone(6, [stack] as Array[Vector3i])
	_stock(zone, stack, PERCH, 4)
	_expect(_days() < 3.0 and _days() > 1.0, "four fish are Short of food: %.2f days" % _days())
	_put_cat(HOME, 0.6)
	_expect(_until(_is_eating, 60.0) and seen.has("seeking_fish") and _count(zone, stack) == 3 and cat.hunger < 0.1,
		"a hungry cat takes a stored fish though the colony is Short of food: %s, %d left, hunger %.2f" % [seen.keys(), _count(zone, stack), cat.hunger])
	_expect(stockpiles.get_total(PERCH) == 3 and zone._outgoing.is_empty(), "the fish is gone from the store, and the claim with it")
	# The colony's last fish is the cat's too.
	_clear_stores()
	var last = _zone(7, [stack] as Array[Vector3i])
	_stock(last, stack, PERCH, 1)
	_expect(_days() < 1.0 and stockpiles.get_total(PERCH) == 1, "one fish is all the food the colony has: %.2f days" % _days())
	_put_cat(HOME, 0.6)
	_expect(_until(_is_eating, 60.0) and _count(last, stack) == 0 and stockpiles.get_total(PERCH) == 0 and _days() == 0.0 and cat.hunger < 0.1,
		"it takes the colony's last fish: %d left, %.2f days, hunger %.2f" % [_count(last, stack), _days(), cat.hunger])
	_clear_stores()


## A trip interrupted, the store removed, the stack gone: each gives the claim back and loses nothing.
func _test_claims() -> void:
	var stack := Vector3i(52, 20, 40)
	var zone = _zone(9, [stack] as Array[Vector3i])
	_stock(zone, stack, PERCH, 12)
	_put_cat(HOME, 0.6)
	_expect(_until(_has_claim.bind(zone), 30.0) and _feeding()._way != null, "the cat claims its fish on its way")
	var token: Dictionary = zone._outgoing[stack].portions.values()[0]
	_expect(int(token.owner) < 0 and stockpiles.is_registered(zone) and zone.puller_ids().is_empty() and zone.claimed_workers().is_empty()
		and root.get_node("TaskManager").get_agent(int(token.owner)) == null,
		"the claim is keyed by an id no dwarf has: %d, and nothing lists it as a hauler or resolves it to a dwarf" % int(token.owner))
	_feeding().let_go()
	_expect(zone._outgoing.is_empty() and not bool(token.active) and _count(zone, stack) == 12, "an interrupted trip gives the claim back and loses nothing")
	# The store is removed while the cat walks to it.
	_put_cat(HOME, 0.6)
	_expect(_until(_has_claim.bind(zone), 30.0), "it claims again")
	stockpiles.deregister_zone(zone)
	zones.erase(zone)
	_run_for(1.0)
	_expect(zone._outgoing.is_empty() and _feeding()._way == null and cat.activity != "seeking_fish", "a store removed under it ends the trip and the claim: %s" % cat.activity)
	_clear_stores()
	# The stack is taken from under it.
	var gone = _zone(10, [stack] as Array[Vector3i])
	_stock(gone, stack, PERCH, 12)
	_put_cat(HOME, 0.6)
	_expect(_until(_has_claim.bind(gone), 30.0), "it claims a third time")
	gone.cell_stacks.erase(stack)
	stockpiles.rebuild_totals()
	_run_for(1.0)
	_expect(gone._outgoing.is_empty() and _feeding()._way == null, "a stack gone from under it ends the trip and the claim")
	_clear_stores()


# ── Fishing for itself ───────────────────────────────────────────────────────────────────────

func _test_fishing() -> void:
	var route: Dictionary = wildlife.cat_definition.feeding.route
	route.per_tick = 100000   # a search ends within a frame, as it does in play, however long this test's steps are
	route.usec = 100000000
	# A store by the water holds one fish and four apples, and the colony is Short: a famished cat takes the stored fish first.
	var fish_cell := Vector3i(40, 20, 33)
	var apple_cell := Vector3i(40, 20, 35)
	var larder = _zone(13, [fish_cell, apple_cell] as Array[Vector3i])
	_stock(larder, fish_cell, PERCH, 1)
	_stock(larder, apple_cell, APPLE, 4)
	_expect(_days() < 3.0, "a fish and four apples are Short of food: %.2f days" % _days())
	_expect(not fishing.fished_out("lake") and fishing.stock("lake") == 192.0 and fishing.water_of_spot(Vector3i(59, 20, 30)) == "lake", "a full lake holds 192 fish")
	_put_cat(Vector3i(45, 21, 30), 0.9)
	_expect(_until(_is_eating, 60.0) and seen.has("seeking_fish") and not seen.has("going_fishing") and _count(larder, fish_cell) == 0 and fishing.stock("lake") == 192.0,
		"a famished cat by the water takes the stored fish first, though the colony is Short, and the lake keeps its fish: %s" % [seen.keys()])
	# Now the store holds apples and no fish, and apples are not the cat's food. Hungry, it waits.
	_expect(stockpiles.get_total(PERCH) == 0 and _count(larder, apple_cell) == 4, "the store holds four apples and no fish")
	_put_cat(Vector3i(45, 21, 30), 0.6)
	_run_for(30.0)
	_expect(not seen.has("going_fishing") and not seen.has("fishing") and not seen.has("eating") and cat.hunger >= 0.6 and _feeding()._retry.has("store"),
		"with no fish in the store a hungry cat, not yet famished, waits and does not fish for itself: %s" % [seen.keys()])
	# Famished, it fends for itself.
	_put_cat(Vector3i(45, 21, 30), 0.9)
	var sitting := [0]
	var catch_hunger := [-1.0]
	var first := [true]
	var fished := func() -> bool:
		if cat.activity == "fishing": sitting[0] += 1
		elif cat.activity == "eating" and first[0]:
			first[0] = false
			catch_hunger[0] = cat.hunger
		return cat.activity == "eating"
	_expect(_until(fished, 150.0), "a famished cat with no fish in store goes to the water, sits and eats: %s" % [seen.keys()])
	stats.fishing_seconds = snappedf(float(sitting[0]) * 0.1, 0.1)
	_expect(seen.has("going_fishing") and fishing.water_of_spot(cat.cell + Vector3i.DOWN) == "lake" and cat.cell.x == 59,
		"it walked to the bank and sat there: %s at %s" % [seen.keys(), cat.cell])
	_expect(sitting[0] >= 495 and sitting[0] <= 705, "for about a minute: %.1f seconds" % (float(sitting[0]) * 0.1))
	_expect(absf(fishing.stock("lake") - 191.0) < 0.01 and absf(float(fishing.serialize_state().stocks.lake.fish) - 191.0) < 0.01, "it took one fish's worth from the lake's stock, and the stock saves: %.2f" % fishing.stock("lake"))
	_expect(catch_hunger[0] < 0.4 and catch_hunger[0] > 0.2, "and the catch took 0.6 off its hunger: %.2f" % catch_hunger[0])
	_expect(_count(larder, apple_cell) == 4 and larder._outgoing.is_empty(), "and the apples in the store were left alone")
	# A Fished-out lake gives nothing: the cat does not go, and the stock is left alone.
	fishing._stocks["lake"] = {"fish": 5.0, "day": clock_node.elapsed_days()}
	_expect(fishing.fished_out("lake") and not fishing.draw_fish("lake") and not fishing.draw_fish("") and is_equal_approx(fishing.stock("lake"), 5.0), "a Fished-out water, and a water that is not one, refuse the draw")
	_put_cat(Vector3i(45, 21, 30), 0.9)
	_run_for(60.0)
	_expect(not seen.has("fishing") and is_equal_approx(fishing.stock("lake"), 5.0) and cat.hunger >= 0.9 and _feeding()._retry.has("fishing"), "a Fished-out water fails the way: the cat does not sit there and the stock stays: %s" % [seen.keys()])
	# The water is fished out while it sits: the minute ends with no fish.
	fishing._stocks["lake"] = {"fish": 192.0, "day": clock_node.elapsed_days()}
	_put_cat(Vector3i(45, 21, 30), 0.9)
	_expect(_until(_is_fishing, 60.0), "it sits again")
	fishing._stocks["lake"] = {"fish": 5.0, "day": clock_node.elapsed_days()}
	_run_for(80.0)
	_expect(cat.hunger >= 0.9 and is_equal_approx(fishing.stock("lake"), 5.0) and not seen.has("eating") and _feeding()._retry.has("fishing"), "it fails on a water fished out meanwhile and takes nothing: %.2f" % cat.hunger)
	fishing._stocks["lake"] = {"fish": 192.0, "day": clock_node.elapsed_days()}
	_clear_stores()


# ── Hunting ──────────────────────────────────────────────────────────────────────────────────

func _test_hunting() -> void:
	var prey: Dictionary = wildlife.cat_definition.feeding.hunting.prey
	prey["base:animal:rabbit"].minimum_population = 1   # small fixture populations, as the wolf's test does
	prey["base:animal:duck"].minimum_population = 0
	var table: Dictionary = prey
	var spot := Vector3i(30, 21, 70)   # far from the water: no bank within 24 blocks
	_put_cat(spot, 0.9)
	var lone: Node3D = _rabbit("rabbit:lone", Vector3i(36, 21, 70))
	_expect(not wildlife.prey_allowed(lone, table) and wildlife.nearest_prey(cat.position, table, 24.0) == null, "the last rabbit at its reserve is no prey")
	_run_for(40.0)
	_expect(lone in wildlife.animals and not seen.has("stalking_rabbit") and cat.hunger >= 0.9, "a cat does not hunt at the reserve: %s" % [seen.keys()])
	var other: Node3D = _rabbit("rabbit:other", Vector3i(38, 21, 72))
	_expect(wildlife.prey_allowed(lone, table) and wildlife.nearest_prey(cat.position, table, 24.0) == lone, "with a second rabbit above the reserve the nearest is prey")
	_put_cat(spot, 0.6)
	_run_for(20.0)
	_expect(not seen.has("stalking_rabbit") and lone in wildlife.animals and other in wildlife.animals and cat.hunger >= 0.6, "a hungry cat, not yet famished, waits and does not hunt: %s" % [seen.keys()])
	_put_cat(spot, 0.9)
	var hunted := _until(_is_eating, 40.0)
	_expect(hunted and seen.has("stalking_rabbit") and wildlife.animals_of_species("rabbit").size() == 1 and lone not in wildlife.animals,
		"a famished cat with no fish and no water in reach hunts the nearer rabbit: %s" % [seen.keys()])
	_expect(cat.hunger < 0.45 and cat.hunger > 0.25 and events_probe.hunts == 0, "the catch takes 0.6 off its hunger and is no hunting pressure: %.2f, %d" % [cat.hunger, events_probe.hunts])
	var satisfied: float = _feeding()._ways.hunting.satisfied_hours
	_expect(satisfied > 23.0 and satisfied <= 24.0, "and it is satisfied for a day: %.2f hours" % satisfied)
	# Satisfied it hunts no more; a rabbit above the reserve is safe until the day is over.
	var third: Node3D = _rabbit("rabbit:third", Vector3i(34, 21, 72))
	_run_for(10.0)
	cat.hunger = 0.9
	_run_for(40.0)
	_expect(third in wildlife.animals and wildlife.animals_of_species("rabbit").size() == 2, "satisfied after a catch, the cat takes no second rabbit that day")
	_feeding()._ways.hunting.satisfied_hours = 0.0
	_feeding()._retry.clear()
	_expect(_until(_is_eating, 40.0) and wildlife.animals_of_species("rabbit").size() == 1, "and it hunts again when the day is over: %s" % [seen.keys()])
	# Ducks: on the bank they are prey, swimming or flying they are not.
	for animal in wildlife.animals_of_species("rabbit"): wildlife.remove_animal(animal, "test")
	var bird = wildlife.add_duck("duck:bank", Vector3i(36, 21, 66), 9, "test")
	bird.timer = 99999.0
	var swimmer = wildlife.add_duck("duck:swim", Vector3i(62, 20, 30), 10, "pond")
	swimmer.timer = 99999.0
	_expect(bird.mode == "land" and swimmer.mode == "water", "a duck on the bank is on land and one on the pond is swimming: %s %s" % [bird.mode, swimmer.mode])
	_expect(wildlife.prey_allowed(bird, table) and not wildlife.prey_allowed(swimmer, table), "a duck on land is prey and a swimming one is not")
	bird.mode = "air"
	_expect(not wildlife.prey_allowed(bird, table), "nor one that is flying")
	bird.mode = "land"
	_expect(not wildlife.prey_allowed(cat, table) and not wildlife._eligible_prey(cat), "the cat is never prey")
	table["base:animal:duck"].minimum_population = 2
	_expect(wildlife.animals_of_species("duck").size() == 2 and not wildlife.prey_allowed(bird, table), "ducks are left their reserve too")
	table["base:animal:duck"].minimum_population = 1
	_put_cat(spot, 0.9)
	_feeding()._retry.clear()
	var caught := _until(_is_eating, 40.0)
	_expect(caught and seen.has("stalking_duck") and bird not in wildlife.animals and swimmer in wildlife.animals, "the cat hunts the duck on the bank and leaves the swimmer: %s" % [seen.keys()])
	prey["base:animal:rabbit"].minimum_population = 40
	prey["base:animal:duck"].minimum_population = 8
	for animal in wildlife.animals.duplicate():
		if not animal.is_pet(): wildlife.remove_animal(animal, "test")


# ── Company and the card ─────────────────────────────────────────────────────────────────────

func _test_company_and_card() -> void:
	_put_cat(HOME, 0.0)
	_expect(cat.wants_company(), "a fed cat at rest wants company")
	cat.hunger = 0.49
	_expect(cat.wants_company(), "just under the hungry line it still does")
	cat.hunger = 0.5
	_expect(not cat.wants_company(), "a hungry cat does not")
	cat.hunger = 1.0
	_expect(not cat.wants_company(), "nor a famished one")
	cat.hunger = 0.0
	cat.hold("eating", 5.0)
	_feeding()._way = load("res://scripts/components/CatFishing.gd").new()
	_expect(not cat.wants_company(), "nor one with a meal under way")
	_feeding()._way = null
	var data: Dictionary = wildlife.get_explorer_data(cat)
	_expect(data.rows.slice(0, 2) == [["Activity", "Eating"], ["Appetite", "Fed"]], "the card says what it does and how hungry it is: %s" % [data.rows])
	cat.hunger = 0.6
	_expect(wildlife.get_explorer_data(cat).rows[1] == ["Appetite", "Hungry"], "hungry on the card")
	cat.hunger = 0.9
	_expect(wildlife.get_explorer_data(cat).rows[1] == ["Appetite", "Famished"], "famished on the card")


# ── Poses ────────────────────────────────────────────────────────────────────────────────────

## Eating, fishing and stalking each have a pose of their own; a hunt's hop is quicker than a stroll's.
func _test_poses() -> void:
	_put_cat(HOME, 0.0)
	cat.pose_time = 1.0
	cat.hold("eating", 5.0)
	cat._pose()
	var eating_head: float = cat.head.rotation.x
	cat.hold("fishing", 5.0)
	cat._pose()
	var fishing_head: float = cat.head.rotation.x
	cat.hold("stalking_rabbit", 5.0)
	cat._pose()
	var stalking_head: float = cat.head.rotation.x
	var stalking_tail: float = cat.tail.rotation.x
	cat.hold("sitting", 5.0)
	cat._pose()
	_expect(eating_head < -0.45 and fishing_head > -0.45 and fishing_head < -0.25 and is_equal_approx(stalking_head, -0.3) and stalking_tail > 0.4 and absf(cat.head.rotation.x) < 0.1,
		"each has its pose, head down at the food, low over the water, low and the tail down when stalking: %.2f %.2f %.2f" % [eating_head, fishing_head, stalking_head])
	var sitting_stalks: bool = cat.is_stalking()
	cat.hold("stalking_duck", 1.0)
	var duck_stalks: bool = cat.is_stalking()
	cat.hold("fishing", 1.0)
	_expect(not sitting_stalks and duck_stalks and not cat.is_stalking(), "only the prey's own codes are stalking")
	cat.hold("idle", 0.0)
	var step: Vector3i = cat.hop_cells()[0]
	cat.hop_to(step, "wandering")
	var stroll: float = cat.hop_seconds
	cat.hop_progress = 1.0
	cat.target = cat.cell
	cat.hop_to(step, "stalking_rabbit", 0.0, 0.25)
	_expect(is_equal_approx(stroll, 0.4) and is_equal_approx(cat.hop_seconds, 0.25), "a hunt's hop takes its stride's seconds, a stroll's the species': %.2f, %.2f" % [stroll, cat.hop_seconds])
	cat.hop_progress = 1.0
	cat.target = cat.cell
	cat.hold("idle", 0.0)


# ── Saves ────────────────────────────────────────────────────────────────────────────────────

func _test_saves() -> void:
	var stack := Vector3i(52, 20, 40)
	var zone = _zone(11, [stack] as Array[Vector3i])
	_stock(zone, stack, PERCH, 12)
	_put_cat(HOME, 0.7)
	_feeding().famished_hours = 1.5
	_feeding().hinted = true
	_feeding()._ways.hunting.satisfied_hours = 12.5
	var saved: Dictionary = JSON.parse_string(JSON.stringify(wildlife.serialize_state()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var section: Dictionary = validator.get_script_constant_map()["SCENE"]["wildlife"]
	var pet: Dictionary = saved.cats[0].pet
	_expect(is_equal_approx(float(saved.cats[0].hunger), 0.7) and is_equal_approx(float(pet.satisfied_hours), 12.5) and is_equal_approx(float(pet.famished_hours), 1.5) and bool(pet.hinted),
		"hunger, the wait after a catch and the spell are saved: %s" % [pet])
	_expect(validator._validate(saved, section, "wildlife", {}).is_empty(), "the section passes the save check: %s" % validator._validate(saved, section, "wildlife", {}))
	var bad: Dictionary = saved.duplicate(true)
	bad.cats[0].pet.hinted = "yes"
	_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a spell that is not true or false is refused")
	wildlife.restore_state(saved)
	cat = wildlife.pet()
	_expect(is_equal_approx(cat.hunger, 0.7) and is_equal_approx(_feeding()._ways.hunting.satisfied_hours, 12.5) and is_equal_approx(_feeding().famished_hours, 1.5) and _feeding().hinted,
		"they come back: %.2f %.1f" % [cat.hunger, _feeding()._ways.hunting.satisfied_hours])
	# A cat mid-trip: its claim is given back when a load replaces it, and the new cat is an ordinary one with its hunger.
	_put_cat(HOME, 0.6)
	_expect(_until(_has_claim.bind(zone), 30.0), "a hungry cat claims a fish and sets out")
	var mid: Dictionary = JSON.parse_string(JSON.stringify(wildlife.serialize_state()))
	var traveller: Node3D = cat
	wildlife.restore_state(mid)
	cat = wildlife.pet()
	_expect(cat != traveller and zone._outgoing.is_empty() and _feeding()._way == null and cat.hunger >= 0.6 and _count(zone, stack) == 12,
		"a cat restored mid-trip is an ordinary cat with its hunger, and the claim was given back: %.2f" % cat.hunger)
	_expect(_until(_is_eating, 60.0) and _count(zone, stack) == 11, "and it goes for its fish again")
	_clear_stores()


# ── What the hint says ───────────────────────────────────────────────────────────────────────

## The hint asks for a fish, once for the spell: with food in store but no fish, and the same with the
## colony Short and nothing in store at all, for a stored fish would feed the cat either way.
func _test_hint_lines() -> void:
	var route: Dictionary = wildlife.cat_definition.feeding.route
	route.per_tick = 100000   # a search ends within a frame, as it does in play
	route.usec = 100000000
	events_log.clear_runtime_state()
	var larder = _zone(14, [Vector3i(34, 20, 82)] as Array[Vector3i])
	_stock(larder, Vector3i(34, 20, 82), APPLE, 24)
	_expect(_days() >= 3.0 and stockpiles.get_total(PERCH) == 0, "twenty-four apples are more than three days of food, and there is no fish: %.1f days" % _days())
	_put_cat(Vector3i(30, 21, 80), 0.9)
	_run_for(100.0)   # famished for over two game hours (60 seconds), and nothing works: no fish, no bank, no prey
	var wanted := _hints()
	_expect(wanted.size() == 1 and wanted[0].line == "cat_hungry" and wanted[0].kind == "colony" and wanted[0].fields == {"name": "Biscuit"}
		and wanted[0].text == "Biscuit is hungry." and wanted[0].detail == "A fish in storage would be welcome.",
		"with food in store but no fish the cat asks for a fish: %s" % [wanted.map(func(entry: Dictionary) -> String: return "%s | %s" % [entry.line, entry.detail])])
	_run_for(200.0)
	_expect(_hints().size() == 1, "and says it once for the spell: %d line(s)" % _hints().size())
	# The colony is Short, with nothing in store at all: the cat asks for a fish all the same.
	_clear_stores()
	events_log.clear_runtime_state()
	_put_cat(Vector3i(30, 21, 80), 0.9)
	_expect(_days() < 3.0, "with nothing in store the colony is Short: %.1f days" % _days())
	_run_for(100.0)
	var short := _hints()
	_expect(short.size() == 1 and short[0].kind == "colony" and short[0].fields == {"name": "Biscuit"}
		and short[0].text == "Biscuit is hungry." and short[0].detail == "A fish in storage would be welcome.",
		"with the colony Short the cat asks for a fish all the same: %s" % [events_log.entries().map(func(entry: Dictionary) -> String: return "%s | %s" % [entry.line, entry.detail])])
	_run_for(200.0)
	_expect(_hints().size() == 1, "and says it once for the spell: %d line(s)" % _hints().size())
	events_log.clear_runtime_state()


# ── Starving ─────────────────────────────────────────────────────────────────────────────────

## Ten game days with no food anywhere: alive, unhurt, near home, and Events says once.
func _test_starving() -> void:
	events_log.clear_runtime_state()
	_put_cat(Vector3i(30, 21, 80), 0.0)
	var farthest := 0.0
	for step in range(2400):   # a step is three game seconds at the clock's speed: 0.1 of an hour
		wildlife.advance(3.0, [])
		farthest = maxf(farthest, Vector2(cat.cell.x - 30, cat.cell.z - 80).length())
		seen[cat.activity] = true
		if step == 400: _expect(_hints().size() == 1, "famished with nothing working, Events says so: %d line(s) at day %.1f" % [_hints().size(), clock_node.elapsed_days()])
	var hints := _hints()
	_expect(hints.size() == 1 and cat in wildlife.animals and cat.hunger == 1.0 and cat.appetite() == "famished",
		"ten game days with no food leave the cat alive and hungry, and Events said so once: %d line(s)" % hints.size())
	stats.farthest_from_home = snappedf(farthest, 0.1)
	_expect(farthest <= 12.0, "it stayed about its home, quiet: %.1f blocks away" % farthest)
	if not hints.is_empty():
		var hint: Dictionary = hints[0]
		_expect(hint.kind == "colony" and hint.fields == {"name": "Biscuit"} and hint.text == "Biscuit is hungry."
			and hint.detail == "A fish in storage would be welcome." and hint.picture == cat.icon() and hint.place.size() == 3,
			"the line is gentle, kind colony, with the cat's icon and place: %s | %s | %s" % [hint.text, hint.detail, hint.picture])
	# Fed once, it is a fresh spell: hungry again, Events says once more.
	var stack := Vector3i(34, 20, 82)
	var zone = _zone(12, [stack] as Array[Vector3i])
	_stock(zone, stack, PERCH, 12)
	var ate := _until(_is_eating, 60.0)
	_run_for(0.5)
	_expect(ate and _count(zone, stack) == 11 and cat.hunger < 0.5 and not _feeding().hinted and _feeding().famished_hours == 0.0,
		"fish in store feed it and end the spell: hunger %.2f" % cat.hunger)
	_clear_stores()
	for step in range(1200): wildlife.advance(3.0, [])
	_expect(_hints().size() == 2 and cat.hunger == 1.0 and cat in wildlife.animals, "starved again, a new spell has its own hint, and still only one: %d line(s)" % _hints().size())
	events_log.clear_runtime_state()
