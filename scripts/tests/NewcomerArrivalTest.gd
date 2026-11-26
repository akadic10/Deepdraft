extends SceneTree

## The newcomers (doc 320): the welcome asks for a spare bed, days of food in store and a mood step, each
## counted with the newcomers at the table; a group is as large as the camp allows; the scheduler counts
## the first visit from the founding, and one event's draws never change another's. A visit on the real
## scheduler and the real DwarfDirector, on flat ground: it waits for the welcome and says what is
## missing once for each need, searches a way in, and in the morning a dwarf walks in from 60 to 140
## blocks away, out of the task scheduler's reach until it is near the flag; winter is closed, a full
## camp takes nobody, a visit nobody can welcome ends after its wait, and a dwarf on the road keeps
## walking after a save. A try at an entry may open more cells than one walk may: an entry fenced in on
## three sides, whose way leads out at the back and round, is the way in (the starter settlement's one
## visit of the spring found none while a try stopped at 4,000 cells). Only the furniture and the goods
## are stand-ins.
const CELL := Vector3i(300, 20, 300)   # clear of the map's edge, so an entry 60 to 140 blocks out is not clamped
const APPLE := "base:item:apple"
const ARRIVALS := "res://data/world_events/arrivals.json"
## The fence round the far entry, in blocks from it: across to each side, on towards the camp, and back.
const POCKET_HALF := 40
const POCKET_FRONT := 10
const POCKET_BACK := 80
var failures: Array[String] = []
var tasks: Node
var clock: Node
var event_log: Node
var scene: Node3D
var director: Node
var flag: Node
var events: Node
var items: Node
var furniture: Node
var vitals: GDScript
var definition: Dictionary


class SeatingProbe extends RefCounted:
	func is_recreation_seat(_piece: Variant) -> bool: return false
	func facing(_piece: Variant, _radius: float) -> Dictionary: return {}


## The furniture controller as the dwarves and the flag ask it: beds that stand, nothing else.
class FurnitureProbe extends Node:
	signal furniture_installed(key: String, cell: Vector3i)
	var pieces: Array = []
	var seating := SeatingProbe.new()
	func install_now(key: String, cell: Vector3i, _yaw: int) -> void: furniture_installed.emit(key, cell)
	func get_catalog_location(_key: String) -> Dictionary: return {}
	func get_installed_pieces() -> Array: return pieces
	func get_installed_at(_cell: Vector3i) -> Variant: return null
	func get_ghost_at(_cell: Vector3i) -> Variant: return null
	func get_seating() -> RefCounted: return seating


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(150).timeout.connect(func(): push_error("NewcomerArrivalTest timed out"); quit(1))
	await process_frame
	tasks = root.get_node("TaskManager")
	clock = root.get_node("WorldClock")
	event_log = root.get_node("EventLog")
	root.get_node("SaveManager").set_process(false)
	tasks.set_process(false)
	event_log.set_process(false)
	event_log.clear_runtime_state()
	vitals = load("res://scripts/components/ColonyVitals.gd")
	_test_data()
	_test_rules()
	_build()
	await _settle()
	_test_schedule()
	await _test_visit()
	_test_winter_and_cap()
	await _test_wait_ends()
	await _test_far_way()
	await _test_save()
	tasks.reset_runtime_state()
	root.remove_child(scene)
	scene.free()
	event_log.clear_runtime_state()
	for failure in failures: push_error(failure)
	print("NEWCOMER_ARRIVAL_OK" if failures.is_empty() else "NEWCOMER_ARRIVAL_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── The data ─────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ARRIVALS))
	for event: Dictionary in file.events:
		if event.id == "newcomers": definition = event
	_expect(not definition.is_empty() and definition.provider == "dwarves", "arrivals.json has the newcomers, which dwarves provide")
	_expect(float(definition.season_chance.winter) == 0.0 and float(definition.season_chance.spring) == 1.0, "winter is closed, spring is open")
	_expect(int(definition.population_cap) == 30 and definition.first_days[0] < definition.interval_days[0] + 5, "the cap is the colony's 30 and the first visit is due early")
	_expect(not bool(definition.announces), "the newcomers word their own arrivals")
	var lines: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/events/event_log.json")).lines
	for code: String in ["newcomer_walks_in", "newcomers_wait_beds", "newcomers_wait_food", "newcomers_wait_mood", "newcomers_left", "newcomers_no_way"]:
		_expect(lines.has(code), "Events has words for %s" % code)


# ── The rules, on numbers ────────────────────────────────────────────────────

func _test_rules() -> void:
	var welcome: Dictionary = definition.welcome
	var daily: float = vitals.daily_appetite()
	_expect(vitals.short_days() == 3.0 and float(root.get_node("UIRegistry").get_settlement_page().rows.food.short_days) == vitals.short_days(),
		"the food a newcomer wants is the Colony page's Short line: three days")
	# Three dwarves, four beds, food for three days at four mouths, a Content mood.
	var camp := {"dwarves": 3, "beds": 4, "nutrition": daily * 4.0 * 3.0 + 0.5, "points": 50, "step": 2}
	_expect(vitals.welcome(camp, welcome, 1).ok, "a spare bed, three days of food for four and a Content mood is welcome")
	_expect(not vitals.welcome(camp, welcome, 2).ok and vitals.largest_group(camp, welcome, 3) == 1, "two would not fit: one spare bed")
	var no_bed := camp.duplicate()
	no_bed.beds = 3
	_expect(vitals.welcome(no_bed, welcome, 1).missing == ["beds"], "no spare bed alone is missing the bed: %s" % [vitals.welcome(no_bed, welcome, 1).missing])
	var no_food := camp.duplicate()
	no_food.nutrition = daily * 4.0 * 2.9
	_expect(vitals.welcome(no_food, welcome, 1).missing == ["food"], "under three days of food alone is missing the food")
	var gloomy := camp.duplicate()
	gloomy.step = 1
	_expect(vitals.welcome(gloomy, welcome, 1).missing == ["mood"], "an Unhappy camp alone is missing the mood")
	var nothing := {"dwarves": 3, "beds": 0, "nutrition": 0.0, "points": 20, "step": 0}
	_expect(vitals.welcome(nothing, welcome, 1).missing == ["beds", "food", "mood"], "all three, in the order the player is told")
	# The newcomer is counted at the table: food for exactly three days of three is not enough for four.
	var thin := camp.duplicate()
	thin.nutrition = daily * 3.0 * 3.0
	_expect(not vitals.welcome(thin, welcome, 1).checks.food.ok, "three days of food for three is under three days for four")
	_expect(vitals.largest_group({"dwarves": 3, "beds": 8, "nutrition": daily * 200.0, "points": 70, "step": 4}, welcome, 3) == 3, "a rich camp takes the whole group")
	_expect(vitals.largest_group(nothing, welcome, 3) == 0, "a camp with nothing takes nobody")
	var by_population: Array = definition.group_by_population
	var limits := [vitals.group_limit(by_population, 3), vitals.group_limit(by_population, 5), vitals.group_limit(by_population, 6),
		vitals.group_limit(by_population, 11), vitals.group_limit(by_population, 12), vitals.group_limit(by_population, 29)]
	_expect(limits == [1, 1, 2, 2, 3, 3], "a visit brings 1 under 6 dwarves, 2 from 6, 3 from 12: %s" % [limits])
	_expect(vitals.mood_step(25) == 0 and vitals.mood_step(40) == 1 and vitals.mood_step(41) == 2 and vitals.mood_step(55) == 3 and vitals.mood_step(100) == 4,
		"the mood steps are the page's: Miserable to 25, Unhappy to 40, Content to 54, Happy to 64, then Joyful")


# ── A colony ─────────────────────────────────────────────────────────────────

func _build() -> void:
	var generator: Node = root.get_node("WorldGenerator")
	generator._maps_ready = true
	generator.world_seed = 1234
	generator.heightmap.resize(1024 * 1024)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(1024 * 1024)
	generator.waterline_map.fill(-1)
	generator._build_noise_instances()   # a search looks under the ground too, where the ores' noise is read
	generator._cache_block_ids()
	clock.reset_for_new_game()
	scene = Node3D.new()
	root.add_child(scene)
	current_scene = scene
	items = load("res://scripts/systems/ItemDropManager.gd").new()
	scene.add_child(items)
	furniture = FurnitureProbe.new()
	furniture.add_to_group("furniture_controller")
	scene.add_child(furniture)
	director = load("res://scripts/entities/DwarfDirector.gd").new()
	director.name = "Dwarves"
	scene.add_child(director)
	flag = load("res://scripts/systems/FlagPlacementController.gd").new()
	flag.dwarf_director_path = NodePath("../Dwarves")
	scene.add_child(flag)
	flag.set_process(false)
	events = load("res://scripts/systems/WorldEventDirector.gd").new()
	events.name = "Events"
	scene.add_child(events)
	events.set_process(false)


## Before the flag the newcomers have no schedule; from the founding the first visit is due 12 to 16 days
## on, and no other event's draws moved for it, whenever it was scheduled.
func _test_schedule() -> void:
	events.restore_state({})
	events.initialize_schedule()
	_expect(events.schedules.has("rabbit_arrival") and not events.schedules.has("newcomers"), "before the founding the newcomers wait without a date")
	_expect(events.days_until_next("newcomers") < 0.0, "and say so: no days until the next")
	var rabbits: Dictionary = events.schedules.rabbit_arrival.next.duplicate(true)
	flag._place_flag(CELL)
	_expect(flag.is_founded() and director.get_roster().size() == flag.founding_dwarves(), "the flag founds the colony with its dwarves")
	events.initialize_schedule()
	_expect(events.schedules.has("newcomers"), "the founding gives the newcomers a date")
	var due := float(events.schedules.newcomers.next.due)
	var first: Array = definition.first_days
	_expect(due >= flag.founded_day + float(first[0]) and due <= flag.founded_day + float(first[1]),
		"the first visit is due %s to %s days after the founding: day %.1f of a founding on day %d" % [first[0], first[1], due, flag.founded_day])
	_expect(events.schedules.rabbit_arrival.next == rabbits, "the founding does not touch another event's draw")
	events.restore_state({})
	events.initialize_schedule()
	_expect(events.schedules.rabbit_arrival.next == rabbits, "the rabbits' draw is the same when the newcomers are scheduled with them")
	_expect(float(events.schedules.newcomers.next.due) == due, "and the newcomers' own draw is the same too")
	_expect(events.days_until_next("newcomers") > 0.0, "the days until the next visit can be asked")


## A visit: wanting, said once for each need, then welcomed; a dwarf walks in, held out of the scheduler's reach.
func _test_visit() -> void:
	var plan: Dictionary = events.schedules.newcomers.next
	_jump(float(plan.due) + 0.01, 9.0)
	events.advance(0.1)
	_expect(events.is_open("newcomers"), "the visit is open when its day comes")
	_expect(director.get_roster().size() == 3 and _lines("newcomers_wait_beds") == 1, "with no spare bed nobody comes, and the camp is told: %d line(s)" % _lines("newcomers_wait_beds"))
	for round in range(3):
		_look()
		events.advance(0.1)
	_expect(_lines("newcomers_wait_beds") == 1, "the same lack is said once, not at every look")
	# Four beds for three dwarves: the bed is no longer missing, food is.
	for count in range(4): furniture.pieces.append(_bed())
	_look()
	events.advance(0.1)
	_expect(_lines("newcomers_wait_food") == 1 and director.get_roster().size() == 3, "with a bed, the next lack is food, and it is said: %d line(s)" % _lines("newcomers_wait_food"))
	# Forty apples, in two crates, are three days for four mouths.
	for crate in [[24, 33], [16, 34]]:
		var apples: Node3D = items.create_item_visual(APPLE, crate[0])
		items.drop_loose(apples, Vector3i(CELL.x + crate[1] - 33, 20, CELL.z - 7))
	_look()
	for call in range(300):
		events.advance(0.1)
		if director.get_roster().size() > 3 or not events.is_open("newcomers"): break
	var roster: Array = director.get_roster()
	_expect(roster.size() == 4 and not events.is_open("newcomers"), "once welcome, a way in is found and one dwarf enters: roster %d, open %s" % [roster.size(), events.is_open("newcomers")])
	if roster.size() != 4: return
	var walker: Node = roster[3]
	var camp := Vector2(CELL.x + 0.5, CELL.z + 0.5)
	var away := Vector2(walker.global_position.x, walker.global_position.z).distance_to(camp)
	var near: Array = definition.entry_distance
	_expect(away >= float(near[0]) - 2.0 and away <= float(near[1]) + 2.0, "they come in from %.0f blocks out (%s to %s)" % [away, near[0], near[1]])
	_expect(walker.is_walking() and director._arriving.has(walker.dwarf_id), "the newcomer is walking, and is on the road")
	_expect(not tasks._idle_dwarves.has(walker.dwarf_id), "and out of the task scheduler's idle pool: nobody hands them work across the map")
	_expect(tasks.get_agents().size() == 4, "they are a dwarf of the colony from the first step: four registered")
	var told := _entries("newcomer_walks_in")
	_expect(told.size() == 1 and told[0].fields.name == walker.dwarf_name and told[0].dwarves == [walker.dwarf_id] and ["north", "south", "east", "west"].has(told[0].fields.edge),
		"Events names them, says which way they come from, and Locate follows them: %s" % [told])
	_expect(_last().result == "arrived" and _last().count == 1, "the visit is recorded as one arrived")
	await _walk_in(walker)


## The walk: with the clock fast, the dwarf covers the ground and becomes a dwarf of the camp, ready for work.
func _walk_in(walker: Node) -> void:
	clock.set_speed(8.0)
	var waited := 0.0
	while director._arriving.has(walker.dwarf_id) and waited < 25.0:
		await create_timer(0.25).timeout
		waited += 0.25
	clock.set_speed(1.0)
	var camp := Vector2(CELL.x + 0.5, CELL.z + 0.5)
	var distance := Vector2(walker.global_position.x, walker.global_position.z).distance_to(camp)
	_expect(not director._arriving.has(walker.dwarf_id), "the newcomer reached the camp in %.1f s: %.1f blocks from the flag" % [waited, distance])
	_expect(distance <= float(definition.arrive_distance) + 2.0, "they stand within %s blocks of the flag" % definition.arrive_distance)
	_expect(tasks._idle_dwarves.has(walker.dwarf_id) or walker.is_sleeping(), "and are offered work from then on")


## Winter is closed and a full camp takes nobody.
func _test_winter_and_cap() -> void:
	events.restore_state({})
	events.initialize_schedule()
	_jump(64.5, 9.0)   # year 1, winter, day 2
	_expect(clock.season == "winter", "the clock is in winter: %s" % clock.season)
	events.schedules.newcomers.next.due = clock.elapsed_days() - 0.01
	events.advance(0.1)
	_expect(not events.is_open("newcomers") and _last().result == "season" and _last().id.begins_with("newcomers"),
		"a visit due in winter finds the passes closed and passes by: %s" % [_last()])
	var full: Dictionary = definition.duplicate(true)
	full.population_cap = director.get_roster().size()
	var result: Dictionary = director.prepare_arrival(full, {"id": "test:full", "count": 1, "seed": "7", "attempt": 0}, events)
	_expect(result.get("status", "") == "blocked" and result.get("reason", "") == "full", "a full camp takes nobody: %s" % [result])
	director.cancel_arrival_preparation("newcomers")


## A visit nobody can welcome ends after its wait: the traveler walks on, and Events says so.
func _test_wait_ends() -> void:
	furniture.pieces.clear()
	events.restore_state({})
	events.initialize_schedule()
	event_log.clear_runtime_state()
	var plan: Dictionary = events.schedules.newcomers.next
	_jump(float(plan.due) + 0.01, 9.0)
	clock.set_paused(false)
	events.advance(0.1)
	_expect(events.is_open("newcomers") and _lines("newcomers_wait_beds") == 1, "a visit with no spare bed waits and says so")
	_jump(float(plan.due) + float(definition.expiry_days) + 0.2, 9.0)
	events.advance(0.1)
	_expect(not events.is_open("newcomers") and _last().result in ["expired", "missed"], "after its wait the visit is over: %s" % [_last()])
	_expect(_lines("newcomers_left") == 1 or _last().result == "missed", "and Events says the traveler walked on")
	await _settle()


## A try at an entry searches as far as the event allows (`search_nodes`), past what one walk may open
## (NavGrid.DEFAULT_MAX_NODES): from an entry fenced in on three sides the only way leads out at the back
## and round the fence, and that way is found.
func _test_far_way() -> void:
	furniture.pieces.clear()
	for count in range(8): furniture.pieces.append(_bed())
	for crate in range(3): items.drop_loose(items.create_item_visual(APPLE, 24), Vector3i(CELL.x + crate, 20, CELL.z - 9))
	var nav: Node = root.get_node("NavGrid")
	var arrivals: RefCounted = director._newcomers
	var plan := {"id": "far:visit", "count": 1, "seed": "4242", "attempt": 0}
	var entry: Vector3i = arrivals._pick_entry(definition, plan, director.settlement_anchor, director).get("entry", Vector3i(-1, -1, -1))
	_expect(entry.y >= 0, "the visit has an entry to try")
	if entry.y < 0: return
	var fence := _fence_in(entry)
	await _settle()
	var opened := 0
	var route: Dictionary = {}
	for call in range(40):
		_look()
		route = director.prepare_arrival(definition, plan, events)
		if route.get("status", "") != "pending": break
		if not arrivals._candidate.is_empty(): opened = int(arrivals._candidate.cells)
	var path: Array = route.get("route", [])
	_expect(int(definition.search_nodes) > int(nav.DEFAULT_MAX_NODES), "a try may open more cells than one walk: %s" % definition.search_nodes)
	_expect(opened > int(nav.DEFAULT_MAX_NODES), "the fenced-in entry's way needs more cells than one walk may open: %d were open and the search went on" % opened)
	_expect(route.get("status", "") == "ready", "and it is found: %s after %d cells" % [route.get("status", route), opened])
	_expect(not path.is_empty() and root.get_node("SaveManager").unpack_v3i(path[0]) == entry, "the way begins at the entry tried: %s" % [path.front() if not path.is_empty() else entry])
	_expect(path.size() > 2 * POCKET_BACK, "and leads out at the back and round the fence: %d steps" % path.size())
	director.cancel_arrival_preparation("newcomers")
	for handle: int in fence: root.get_node("PlacedEntityRegistry").unregister(handle)
	nav.forget_ways()
	await _settle()


## A dwarf on the road is saved with it and, restored, walks on, still held out of the scheduler's reach.
func _test_save() -> void:
	furniture.pieces.clear()
	for count in range(8): furniture.pieces.append(_bed())
	for crate in range(3):   # the dwarves ate the first apples on the road: a fifth mouth at the table wants a store again
		items.drop_loose(items.create_item_visual(APPLE, 24), Vector3i(CELL.x + crate, 20, CELL.z - 8))
	var plan := {"id": "save:visit", "count": 1, "seed": "99", "attempt": 0}
	var event: Dictionary = definition
	var route: Dictionary = {}
	for call in range(200):
		_look()
		route = director.prepare_arrival(event, plan, events)
		if route.get("status", "") == "ready": break
		plan.attempt = int(plan.attempt) + (1 if route.is_empty() else 0)
	var now_vitals: Dictionary = vitals.read(scene.get_tree())
	_expect(route.get("status", "") == "ready", "a way in is found for a camp with beds and food: %s (camp %s, welcome %s, group %d, attempt %d)" % [
		route.get("status", route), now_vitals, vitals.welcome(now_vitals, definition.welcome, 1), director._newcomers._group, int(plan.attempt)])
	if route.get("status", "") != "ready": return
	_jump(clock.elapsed_days(), 9.0)
	var batch: Dictionary = plan.duplicate(true)
	batch.merge(route, true)
	_expect(director.spawn_arrival_member(event, batch, events) == "spawned", "the dwarf enters")
	var roster: Array = director.get_roster()
	var walker: Node = roster.back()
	var walker_id: int = walker.dwarf_id
	var saved: Dictionary = JSON.parse_string(JSON.stringify(director.serialize_state()))
	_expect((saved.get("arriving", []) as Array).size() == 1 and int(saved.arriving[0].id) == walker_id, "the save holds who is on the road: %s" % [saved.get("arriving", [])])
	var validator: GDScript = load("res://scripts/components/SaveSnapshotValidator.gd")
	var count := roster.size()
	scene.remove_child(director)
	director.free()
	tasks.reset_runtime_state()
	director = load("res://scripts/entities/DwarfDirector.gd").new()
	director.name = "Dwarves"
	scene.add_child(director)
	director.restore_state(saved)
	await _settle()
	var restored: Array = director.get_roster()
	_expect(restored.size() == count, "the roster comes back: %d of %d" % [restored.size(), count])
	var again: Node = tasks.get_agent(walker_id)
	_expect(again != null and director._arriving.has(walker_id), "the dwarf is still on the road")
	_expect(again != null and not tasks._idle_dwarves.has(walker_id), "and still out of the idle pool")
	_expect(again != null and again.is_walking(), "and walks on to the camp")
	_expect(JSON.parse_string(JSON.stringify(director.serialize_state().arriving)) == saved.arriving, "saving again says the same")


# ── Helpers ──────────────────────────────────────────────────────────────────

## A bed that stands: an installed piece with a sleep surface.
func _bed() -> RefCounted:
	var piece: RefCounted = load("res://scripts/components/InstalledFurnitureComponent.gd").new()
	piece.def = {"sleep_surface": {"height": 0.75}}
	piece.furniture_key = "base:furniture:log_bed"
	return piece


## A fence as high as a dwarf on three sides of `entry` (boxes in the placed-entity registry, as tree trunks
## stand): across the line to the camp and along both sides, open only at the back. Returns its handles.
func _fence_in(entry: Vector3i) -> Array[int]:
	var registry: Node = root.get_node("PlacedEntityRegistry")
	var along_x := absi(CELL.x - entry.x) >= absi(CELL.z - entry.z)
	var toward := signi(CELL.x - entry.x) if along_x else signi(CELL.z - entry.z)
	var handles: Array[int] = []
	# Each side as [from, to] along the line to the camp and [from, to] across it, in blocks from the entry.
	for side: Array in [[POCKET_FRONT, POCKET_FRONT, -POCKET_HALF, POCKET_HALF], [-POCKET_BACK, POCKET_FRONT, -POCKET_HALF, -POCKET_HALF],
			[-POCKET_BACK, POCKET_FRONT, POCKET_HALF, POCKET_HALF]]:
		var from := mini(int(side[0]) * toward, int(side[1]) * toward)
		var length := absi(int(side[1]) - int(side[0])) + 1
		var width := int(side[3]) - int(side[2]) + 1
		if along_x: handles.append(registry.register_box(Vector3i(entry.x + from, entry.y + 1, entry.z + int(side[2])), Vector3i(length, 3, width)))
		else: handles.append(registry.register_box(Vector3i(entry.x + int(side[2]), entry.y + 1, entry.z + from), Vector3i(width, 3, length)))
	return handles


## The next welcome look is not made to wait for the clock.
func _look() -> void:
	director._newcomers._next_check_msec = 0


## The calendar at the first `hour` o'clock on or after `elapsed` days, with the clock running.
func _jump(elapsed: float, hour: float) -> void:
	var whole := floorf(elapsed)
	if whole + hour / 24.0 < elapsed: whole += 1.0
	var date: Dictionary = clock.date_at(whole)
	clock.restore_state({"year": date.year, "season": date.season, "day": date.day, "hour": hour, "speed": 1.0, "paused": false})


## The latest result the scheduler recorded, {} before any.
func _last() -> Dictionary:
	return events.history.back() if not events.history.is_empty() else {}


func _entries(line: String) -> Array:
	return event_log.entries().filter(func(entry: Dictionary) -> bool: return entry.line == line)


func _lines(line: String) -> int:
	return _entries(line).size()


func _settle() -> void:
	for frame in range(6): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
