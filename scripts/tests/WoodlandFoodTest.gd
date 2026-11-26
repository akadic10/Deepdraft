extends "res://scripts/tests/ShrubMoveHandoffTest.gd"

## Woodland food (doc 42): morels, penny buns and wild garlic come up near old trees by the
## season and the rain, are picked once and are gone, and a save keeps what stands. A
## settlement's founding brings the season's plants up once.
const MORELS := "base:flora:morels"
const BUNS := "base:flora:penny_buns"
const GARLIC := "base:flora:wild_garlic"
const OAK := Vector2i(44, 50)        # a wild mature oak, 3 x 3
const PINE := Vector2i(56, 56)       # a wild ancient pine, 3 x 3
const FELLED := Vector2i(36, 36)     # a wild oak the colony felled
const SEEDED := Vector2i(50, 36)     # an oak grown from a seed sown this year
const FLAG := "base:furniture:settlement_flag"
const CAMP := Vector3i(34, 20, 46)   # open grass out of every old tree's reach: where the flag is planted
const MOVED := Vector3i(34, 20, 44)  # where the flag is set up again


## The forest the crops read: the generator's trees by scatter cell, the colony's changes and
## the trees that stand, as SurfaceFloraSpawner answers them.
class Forest extends Node:
	var scatter_cell_size := 14
	var wild := {}
	var changes := {}
	var live := {}
	func generated_tree_candidate(cell_x: int, cell_z: int, _size: int) -> Dictionary: return wild.get(Vector2i(cell_x, cell_z), {})
	func get_tree_change(id: Vector2i) -> Dictionary: return changes.get(id, {})
	func get_trees() -> Dictionary: return live


var forest: Forest
var crops


func _run() -> void:
	create_timer(120).timeout.connect(func(): push_error("Woodland food test timed out"); quit(1))
	_setup_fixture()
	root.get_node("WorldGenerator").domain_map.resize(1024 * 1024)   # whole maps, so the forest is read
	var registry = root.get_node("SurfaceDetailRegistry")
	for key: String in [MORELS, BUNS, GARLIC]: registry.definitions[key].share = 1.0   # every old tree carries, so the hosts can be counted
	forest = Forest.new()
	scene.add_child(forest)
	for tree: Array in [[OAK, "oak", "mature"], [PINE, "pine", "ancient"], [FELLED, "oak", "mature"], [Vector2i(36, 56), "oak", "sapling"]]:
		var id: Vector2i = tree[0]
		forest.wild[Vector2i(floori(id.x / 14.0), floori(id.y / 14.0))] = {"species": {"name": tree[1]}, "stage": tree[2],
			"origin": Vector3i(id.x, 20, id.y), "footprint": 3}
	forest.changes[FELLED] = {"felled": true}
	forest.changes[SEEDED] = {"planted": true, "planted_at": 43.0}
	forest.live[SEEDED] = {"name": "oak", "stage": "mature", "cell": Vector3i(49, 20, 35)}
	crops = details.woodland
	crops.flora = forest

	# ── A season's first day ─────────────────────────────────────────────────────────────────
	_clock("autumn", 1)
	crops._on_season("autumn")
	var up := _standing()
	_expect(up.size() == 2 and _near(up, BUNS, OAK) and _near(up, BUNS, PINE),
		"autumn brings penny buns to the standing old oak and pine, and to no sapling, felled tree or this year's seedling: %s" % [up])
	_expect(crops.wet == false and crops.come_up(BUNS) == 0, "a crop comes up once a day")
	var first := _places(up)
	for id: String in up.keys(): details.forget(id)
	crops._came.clear()
	crops.come_up(BUNS)
	_expect(_places(_standing()) == first, "the same day and trees give the same tiles")
	var events: Array = root.get_node("EventLog").entries().filter(func(entry: Dictionary) -> bool: return String(entry.get("text", "")) == "Penny buns are up in the woods.")
	_expect(events.size() == 1, "Events says once that penny buns are up")

	# ── Picked by order, and gone ────────────────────────────────────────────────────────────
	var oak_buns := _one(BUNS, OAK)
	var cell: Vector3i = details.get_record(oak_buns).origin
	worker.position = Vector3(cell) + Vector3(1.5, 1, .5)
	_expect(details.accepts_tool(oak_buns, "harvest_plants") and not details.accepts_tool(oak_buns, "clear_shrubs"), "a woodland plant is picked, never cleared")
	details._spawn_visual(oak_buns)
	var window: Dictionary = details.get_explorer_data(oak_buns)
	_expect(window.title == "Penny buns" and window.status.text == "Up · day 1 of 3" and window.actions[0].id == "harvest"
		and window.rows[1][1] == "4 × Penny bun · then it is gone", "its window says how long it stands and what a picking gives: %s" % [window.get("rows")])
	_expect(details.designate_detail(oak_buns, "harvest_plants"), "Harvest plants marks it")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(details.serialize_state()))
	_expect(await _advance_until(func(): return details.get_record(oak_buns).is_empty()), "a dwarf picks it and it is gone")
	var loose: Array = drops.serialize_state().loose
	_expect(loose.size() == 1 and loose[0].item_key == "base:item:penny_bun" and int(loose[0].count) == 4, "four penny buns lie where it stood: %s" % [loose])
	_expect(not crops.born.has(oak_buns) and details.get_change(oak_buns).is_empty() and details.ids_in_column(Vector2i(cell.x, cell.z)).is_empty(),
		"nothing is kept about a picked plant")

	# ── A save keeps what stands, and its order ──────────────────────────────────────────────
	worker.abort_task()
	helper.abort_task()
	details.restore_state(saved)
	_expect(_places(_standing()) == first and bool(details.get_change(oak_buns).get("designated", false)) and details.work.has(oak_buns)
		and int(crops.born[oak_buns]) == crops.today(), "a load brings back each plant on its tile, with its day and its order")
	details.cancel_clearing(oak_buns)

	# ── A famished dwarf's own picking ───────────────────────────────────────────────────────
	_expect(details.forage_available(oak_buns) and details.claim_forage(oak_buns, worker.dwarf_id), "a famished dwarf may claim it")
	var stand: Vector3i = details.forage_stands(oak_buns, worker.current_cell())[0]
	_expect(details.advance_forage(oak_buns, worker.dwarf_id, stand, 9.0) == 0.0, "and pick it by hand")
	var before: int = _loose_count("base:item:penny_bun")
	var portion: Node3D = details.take_forage_portion(oak_buns, worker.dwarf_id, stand)
	await process_frame
	_expect(portion != null and _loose_count("base:item:penny_bun") == before + 3 and details.get_record(oak_buns).is_empty(),
		"one portion in hand, three on the ground, and the plant gone")
	if portion != null: portion.free()

	# ── Three days, and the rain ─────────────────────────────────────────────────────────────
	var pine_buns := _one(BUNS, PINE)
	_clock("autumn", 3)
	crops._on_day(3)
	_expect(not details.get_record(pine_buns).is_empty(), "it still stands on its third day")
	_clock("autumn", 4)
	crops._on_day(4)
	_expect(_standing().is_empty(), "and is gone on the fourth, with no rain to bring more")
	crops.wet = true
	_clock("autumn", 5)
	crops._on_day(5)
	_expect(_standing().size() == 2 and not crops.wet, "the day after rain brings penny buns up again")
	_clock("summer", 2)
	crops.wet = true
	crops._on_day(2)
	_expect(_standing().is_empty(), "summer rain brings nothing, and autumn's plants do not outlive autumn")

	# ── Spring: morels at oaks and pines, wild garlic at oaks only ──────────────────────────
	_clock("spring", 1, 2)
	crops._on_season("spring")
	up = _standing()
	_expect(_near(up, MORELS, OAK) and _near(up, MORELS, PINE) and _near(up, GARLIC, OAK) and not _near(up, GARLIC, PINE),
		"spring brings morels to both and wild garlic to the oak alone")
	_expect(_near(up, MORELS, SEEDED) and _near(up, GARLIC, SEEDED), "an oak grown from seed carries them from the year after it was sown")
	var garlic := _one(GARLIC, OAK)
	details._spawn_visual(garlic)
	_expect(details.get_explorer_data(garlic).status.text == "Up until spring ends", "wild garlic stands the season through")
	_clock("spring", 9, 2)
	crops._on_day(9)
	_expect(not details.get_record(garlic).is_empty() and details.get_record(_one_or_none(MORELS, OAK)).is_empty(), "the morels go after three days and the garlic stays")

	# ── Ground lost under a plant takes it ───────────────────────────────────────────────────
	var ground: Vector3i = details.get_record(garlic).origin
	world.set_block(ground.x, ground.y + 1, ground.z, blocks.get_id("base:terrain:rock:rock01"))
	crops._on_hour(13)
	_expect(details.get_record(garlic).is_empty(), "a block built on wild garlic takes it")
	world.set_block(ground.x, ground.y + 1, ground.z, 0)
	_clock("summer", 1, 2)
	crops._on_season("summer")
	_expect(_standing().is_empty() and crops.born.is_empty(), "summer leaves nothing standing")

	_test_founding()
	_test_neighbour_trunk()

	for message: String in failures: push_error(message)
	print("WOODLAND_FOOD_OK" if failures.is_empty() else "WOODLAND_FOOD_FAIL: %s" % str(failures))
	quit(0 if failures.is_empty() else 1)


## A settlement's founding (owner, 2026-11-26). A new world begins on spring's first day, which
## no season turns into, so the founding brings the season's plants up: once, heard from the
## Events line that announces it. A flag packed and set up again is no second founding, and
## neither is a load.
func _test_founding() -> void:
	var events: Node = root.get_node("EventLog")
	var flag = load("res://scripts/systems/FlagPlacementController.gd").new()
	scene.add_child(flag)
	_clock("spring", 1, 3)
	_expect(_standing().is_empty(), "a clock set to spring's first day turns no season, so nothing is up: a new world's start")
	var last: int = 0 if events.entries().is_empty() else int(events.entries()[0].id)
	flag._place_flag(CAMP)
	var up := _standing()
	_expect(flag.is_founded() and _near(up, MORELS, OAK) and _near(up, MORELS, PINE) and _near(up, GARLIC, OAK) and not _near(up, GARLIC, PINE),
		"the founding brings up spring's morels and wild garlic: %s" % [up.keys()])
	var told := _since(events, last)
	_expect(_lines(told) == ["wild_garlic_season", "morels_season", "founded"], "Events says each crop once, after the founding: %s" % [_lines(told)])
	_expect(told.size() == 3 and told[0].has("place") and Vector3i(told[0].place[0], told[0].place[1], told[0].place[2]) in _places(up).values(),
		"and Locate goes to a plant that came up")
	var first := _places(up)

	# The flag packed and set up again, on a later day: its place moves, and nothing comes up.
	_clock("spring", 2, 3)
	flag._place_flag(MOVED)   # the founding is closed: one flag a world
	for piece in furniture.get_installed_pieces():
		if piece.furniture_key == FLAG: furniture.dev_remove_installed(piece.installed_id)
	for item: Node3D in drops.loose_items():   # the packed flag: the test stands in for the dwarf who carries it
		if drops.item_key_of(item) == "base:item:settlement_flag": drops.discard(item)
	furniture.install_now(FLAG, MOVED, 0)
	_expect(flag.flag_cell() == MOVED and _places(_standing()) == first and _lines(_since(events, last)).size() == 3,
		"a flag packed and set up again is no second founding: no plant more, and no word in Events: %s" % [_lines(_since(events, last))])

	# A load: the settlement and its plants come back as the save has them, and nothing comes up.
	var saved_flag: Dictionary = JSON.parse_string(JSON.stringify(flag.serialize_state()))
	var saved: Dictionary = JSON.parse_string(JSON.stringify(details.serialize_state()))
	flag.restore_state(saved_flag)
	details.restore_state(saved)
	_expect(flag.is_founded() and _places(_standing()) == first and _lines(_since(events, last)).size() == 3,
		"a load brings back what stood and brings up nothing: %s" % [_lines(_since(events, last))])


## A plant never comes up in another old tree's trunk, drawn or not. A trunk takes its tiles only
## once it is drawn, and then takes what stands on them, so the camera would decide what came up:
## the founding's plants showed it in the save round trip, where a morel of one oak stood in the
## corner of its neighbour's trunk and was gone when that oak was drawn (2026-11-26).
func _test_neighbour_trunk() -> void:
	for id: String in _standing().keys(): details.forget(id)
	# An ancient oak whose 5 x 5 trunk reaches into the mature oak's ground. Nothing here is drawn.
	var neighbour := Vector2i(37, 47)
	forest.wild[Vector2i(floori(neighbour.x / 14.0), floori(neighbour.y / 14.0))] = {"species": {"name": "oak"}, "stage": "ancient",
		"origin": Vector3i(neighbour.x, 20, neighbour.y), "footprint": 5}
	crops._wild_seed = -1   # the forest is read again
	var trunks := [Rect2i(neighbour, Vector2i(5, 5)), Rect2i(OAK, Vector2i(3, 3))]
	var inside: Array = []
	var came := 0
	for day in range(1, 21):
		_clock("spring", day, 4)
		came += crops.come_up(MORELS) + crops.come_up(GARLIC)
		for id: String in _standing().keys():
			var at: Vector3i = details.get_record(id).origin
			for trunk: Rect2i in trunks:
				if trunk.has_point(Vector2i(at.x, at.z)): inside.append([day, id, at])
			details.forget(id)
	_expect(came >= 100 and inside.is_empty(), "of %d plants in twenty days, none stands in a neighbouring tree's trunk: %s" % [came, inside])
	_expect(crops.in_trunk(Vector3i(39, 20, 49)) and not crops.in_trunk(Vector3i(42, 20, 49)), "a standing tree's trunk is told from the ground beside it")
	forest.changes[neighbour] = {"felled": true}
	_expect(not crops.in_trunk(Vector3i(39, 20, 49)), "and a felled tree's ground is open again")


## The Events entries added after the entry `last`, newest first.
func _since(events: Node, last: int) -> Array:
	return events.entries().filter(func(entry: Dictionary) -> bool: return int(entry.id) > last)


func _lines(entries: Array) -> Array:
	return entries.map(func(entry: Dictionary) -> String: return String(entry.line))


func _clock(season: String, day: int, year := 1) -> void:
	clock_node.restore_state({"year": year, "season": season, "day": day, "hour": 12, "speed": 1, "paused": false})
	root.get_node("StockpileManager").spoilage.clear()


## Standing woodland plants: id -> its record.
func _standing() -> Dictionary:
	var result := {}
	for id: String in crops.born:
		if not details.get_record(id).is_empty() and not bool(details.get_change(id).get("removed", false)): result[id] = details.get_record(id)
	return result


func _places(plants: Dictionary) -> Dictionary:
	var result := {}
	for id: String in plants: result[id] = plants[id].origin
	return result


## Whether `plants` holds one of `key` within five tiles of the 3 x 3 trunk at `tree`, and off it.
func _near(plants: Dictionary, key: String, tree: Vector2i) -> bool:
	for id: String in plants:
		var record: Dictionary = plants[id]
		if record.definition != key or not id.ends_with(":%d:%d" % [tree.x, tree.y]): continue
		var at := Vector2i(record.origin.x, record.origin.z)
		var trunk := Rect2i(tree, Vector2i(3, 3))
		if SEEDED == tree: trunk = Rect2i(Vector2i(49, 35), Vector2i(3, 3))
		return not trunk.has_point(at) and trunk.grow(5).has_point(at) and record.origin.y == 20
	return false


func _one(key: String, tree: Vector2i) -> String:
	var id := _one_or_none(key, tree)
	_expect(not id.is_empty() and not details.get_record(id).is_empty(), "%s stands near the tree at %s" % [key, tree])
	return id


func _one_or_none(key: String, tree: Vector2i) -> String:
	var category := key.get_slice(":", 2)
	for id: String in crops.born:
		if id.begins_with(category + ":") and id.ends_with(":%d:%d" % [tree.x, tree.y]): return id
	return "%s:1234:0:%d:%d" % [category, tree.x, tree.y]


func _loose_count(item: String) -> int:
	var total := 0
	for entry: Dictionary in drops.serialize_state().loose:
		if entry.item_key == item: total += int(entry.count)
	return total
