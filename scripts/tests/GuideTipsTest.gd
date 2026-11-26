extends SceneTree

## Tips (doc 319): the data names only what exists (facts, docks, entries, furniture, tags); the rules
## read `min` and `max`, all-of `when` and any-of `unless`; GuideFacts answers the new facts (storage
## zones, rooms, loose goods, idle dwarves, night, age); and GuideTips shows a tip as a toast once in
## each colony, only after a tip's moment has lasted, with a gap between two, a start delay, an
## urgent tip that skips both, quiet while the first steps card shows, the ring for a while and
## put away when pressed, the setting that means never in any colony, and what a colony was told
## kept with its save: a load brings it back, and a new world is told every tip again. The
## furniture and the squad are stand-ins.
const Rules = preload("res://scripts/components/FirstStepRules.gd")
const CELL := Vector3i(40, 20, 40)
const TIPS_PATH := "res://data/guide/tips.json"
const LOG := "base:item:pine_log"
const APPLE := "base:item:apple"
var failures: Array[String] = []
var tasks: Node
var scene: Node3D
var dock: Node
var flag: Node
var items: Node
var furniture: Node
var events: Node
var tips: Node
var data: Dictionary
var zones: Array = []


class FurnitureProbe extends Node:
	signal furniture_installed(key: String, cell: Vector3i)
	func install_now(key: String, cell: Vector3i, _yaw: int) -> void: furniture_installed.emit(key, cell)
	var pieces: Array = []   # the beds that stand, for the newcomers' welcome (doc 320)
	func get_catalog_location(_key: String) -> Dictionary: return {}
	func get_installed_pieces() -> Array: return pieces


class FoundingProbe extends Node:
	func set_settlement_anchor(_cell: Vector3i) -> void: pass
	func spawn_squad_at(_x: int, _z: int, _count: int) -> int: return 1


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(120).timeout.connect(func(): push_error("GuideTipsTest timed out"); quit(1))
	await process_frame
	tasks = root.get_node("TaskManager")
	root.get_node("SaveManager").set_process(false)
	tasks.set_process(false)
	root.get_node("EventLog").set_process(false)
	var generator: Node = root.get_node("WorldGenerator")
	var columns: int = root.get_node("WorldData").WORLD_SIZE_X * root.get_node("WorldData").WORLD_SIZE_Z
	generator._maps_ready = true
	generator.world_seed = 1234
	generator.heightmap.resize(columns)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(columns)
	generator.waterline_map.fill(-1)
	generator._cache_block_ids()
	_clock(12.0)
	data = JSON.parse_string(FileAccess.get_file_as_string(TIPS_PATH))
	root.size = Vector2i(1280, 720)
	_test_data()
	_test_rules()
	await _build()
	await _test_unfounded()
	await _test_facts()
	await _test_tips()
	await _test_chapter_two()
	await _test_cadence()
	root.remove_child(scene)
	scene.free()
	for failure in failures: push_error(failure)
	print("GUIDE_TIPS_OK" if failures.is_empty() else "GUIDE_TIPS_FAIL")
	quit(0 if failures.is_empty() else 1)


func _clock(hour: float) -> void:
	root.get_node("WorldClock").restore_state({"year": 1, "season": "autumn", "day": 3, "hour": hour, "speed": 1.0, "paused": true})


# ── The data ─────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var list: Array = data.tips
	_expect(Rules.tip_problems(list).is_empty(), "the tips' data has no mistakes: %s" % [Rules.tip_problems(list)])
	_expect(list.size() == 8, "eight tips: %d" % list.size())
	var dock_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui/dock.json"))
	var content: Node = root.get_node("ContentRegistry")
	for tip: Dictionary in list:
		var id := String(tip.id)
		_expect(String(tip.text).length() <= 190, "tip %s is short enough to read as a toast: %d letters" % [id, String(tip.text).length()])
		for point: Dictionary in tip.get("points", []):
			var menu: Dictionary = dock_data.menus.get(String(point.dock), {})
			var entries: Array = (menu.get("items", []) as Array).map(func(item: Dictionary) -> String: return String(item.id))
			_expect(dock_data.items.any(func(item: Dictionary) -> bool: return item.id == point.dock), "tip %s points at a real dock button" % id)
			_expect(not point.has("entry") or entries.has(String(point.entry)), "tip %s points at a real entry: %s" % [id, point.get("entry", "")])
		for condition: Dictionary in tip.when + tip.get("unless", []):
			var key := String(condition.get("key", ""))
			match String(condition.fact):
				"installed": _expect(content.furniture.has(key), "tip %s names real furniture: %s" % [id, key])
				"tagged": _expect(content.items.values().any(func(item: Dictionary) -> bool: return item.get("material_tags", []).has(key)), "tip %s names a tag some good has: %s" % [id, key])
	var broken: Array[String] = Rules.tip_problems([{"id": "x", "text": "x", "when": [{"fact": "nonsense"}]}, {"id": "x", "text": "", "when": []}])
	_expect(broken.size() == 4, "a tip with an unknown fact, a repeated id, no words and no when is four mistakes: %s" % [broken])


# ── The rules ────────────────────────────────────────────────────────────────

func _facts(table: Dictionary) -> Callable:
	return func(fact: String, key: String) -> int: return int(table.get(fact + "|" + key, 0))


func _test_rules() -> void:
	_expect(Rules.meets({"fact": "stores", "min": 2}, _facts({"stores|": 2})) and not Rules.meets({"fact": "stores", "min": 2}, _facts({"stores|": 1})), "min is at least")
	_expect(Rules.meets({"fact": "stores"}, _facts({"stores|": 1})) and not Rules.meets({"fact": "stores"}, _facts({})), "with neither, one is the least")
	_expect(Rules.meets({"fact": "stores", "max": 0}, _facts({})) and not Rules.meets({"fact": "stores", "max": 0}, _facts({"stores|": 1})), "max 0 asks for none")
	_expect(Rules.meets({"fact": "idle", "min": 1, "max": 3}, _facts({"idle|": 3})) and not Rules.meets({"fact": "idle", "min": 1, "max": 3}, _facts({"idle|": 4})), "min and max bound a fact")
	_expect(Rules.all_hold([], _facts({})) and not Rules.holds([], _facts({})), "no conditions: all hold, none holds")
	var storage_full: Array = data.tips[2].when
	_expect(not Rules.all_hold(storage_full, _facts({"loose|": 5, "stores|": 1, "room|": 1})) and Rules.all_hold(storage_full, _facts({"loose|": 5, "stores|": 1})),
		"storage is full when goods lie loose, stores stand and none has room")
	var dark: Dictionary = data.tips[4]
	var night := _facts({"night|": 1})
	_expect(Rules.all_hold(dark.when, night) and not Rules.holds(dark.unless, night), "a dark camp is night with no fire")
	var fire := _facts({"night|": 1, "installed|base:furniture:campfire": 1})
	_expect(Rules.holds(dark.unless, fire), "a campfire standing is a fire")
	var hearth := _facts({"night|": 1, "installed|base:furniture:fire_stone": 1})
	_expect(Rules.holds(dark.unless, hearth), "so is a hearth")


# ── The scene ────────────────────────────────────────────────────────────────

func _build() -> void:
	scene = Node3D.new()
	root.add_child(scene)
	current_scene = scene
	var manager: Node = load("res://scripts/ui/UIWindowManager.gd").new()
	manager.name = "Windows"
	scene.add_child(manager)
	manager._layout_loaded = false
	manager._layout.clear()
	items = load("res://scripts/systems/ItemDropManager.gd").new()
	scene.add_child(items)
	dock = load("res://scripts/ui/DockUI.gd").new()
	dock.name = "Dock"
	dock.window_manager_path = NodePath("../Windows")
	scene.add_child(dock)
	furniture = FurnitureProbe.new()
	furniture.add_to_group("furniture_controller")
	scene.add_child(furniture)
	events = load("res://scripts/systems/WorldEventDirector.gd").new()   # asked, never run
	events.name = "Events"
	scene.add_child(events)
	events.set_process(false)
	var founder := FoundingProbe.new()
	founder.name = "Founder"
	scene.add_child(founder)
	flag = load("res://scripts/systems/FlagPlacementController.gd").new()
	flag.dock_ui_path = NodePath("../Dock")
	flag.dwarf_director_path = NodePath("../Founder")
	scene.add_child(flag)
	flag.set_process(false)
	await _settle()


## The tips of a world: a new one's, or with `saved` (the save's `tips` section) a loaded colony's.
func _new_tips(saved := {}) -> Node:
	var node: Node = load("res://scripts/systems/GuideTips.gd").new()
	node.name = "GuideTips"
	node.dock_ui_path = NodePath("../Dock")
	scene.add_child(node)
	if not saved.is_empty(): node.restore_state(saved)
	await _settle()
	return node


func _dwarf(id: int) -> Node:
	var factory = load("res://scripts/entities/DwarfFactory.gd").new()
	var agent = factory.spawn(factory.generate(id, {}), id)
	scene.add_child(agent)
	agent.set_process(false)
	agent.set_physics_process(false)
	agent.position = Vector3(38.5 + id % 4, 21, 38.5)
	tasks.register_dwarf(agent)
	return agent


func _zone(id: int, cells: Array[Vector3i]) -> Object:
	var zone = load("res://scripts/components/StockpileZoneComponent.gd").new()
	zone.setup(id, cells)
	root.get_node("StockpileManager").register_zone(zone)
	zones.append(zone)
	return zone


func _drop_zones() -> void:
	for zone in zones: root.get_node("StockpileManager").deregister_zone(zone)
	zones.clear()


func _toast_has(text: String) -> bool:
	for label: Node in dock._toasts.find_children("*", "Label", true, false):
		if (label as Label).text == text: return true
	return false


func _tick(count: int) -> void:
	for turn in count: tips._tick()


# ── The facts the tips use ───────────────────────────────────────────────────

func _test_facts() -> void:
	var facts = load("res://scripts/components/GuideFacts.gd").new(self)
	facts.begin_tick()
	_expect(facts.value("small_zones", "") == 0 and facts.value("stores", "") == 0 and facts.value("room", "") == 0 and facts.value("loose", "") == 0,
		"an empty colony has no zones, stores or loose goods")
	_expect(facts.value("age_days", "") == 0 and facts.value("idle", "") == 0, "before the founding there is no age and no one idle")
	_expect(facts.value("night", "") == 0, "noon is not night")
	_clock(23.0)
	facts.begin_tick()
	_expect(facts.value("night", "") == 1, "eleven at night is night")
	_clock(12.0)
	for id in [501, 502, 503]: _dwarf(id)
	flag._place_flag(CELL)
	var one := _zone(9101, [CELL + Vector3i(2, 0, 0)] as Array[Vector3i])
	var four := _zone(9102, [CELL + Vector3i(4, 0, 4), CELL + Vector3i(5, 0, 4), CELL + Vector3i(4, 0, 5), CELL + Vector3i(5, 0, 5)] as Array[Vector3i])
	facts.begin_tick()
	_expect(facts.value("small_zones", "") == 1 and facts.value("zone_cells", "") == 4 and facts.value("stores", "") == 2 and facts.value("room", "") == 2,
		"a one-tile zone and a four-tile zone: %d small, %d tiles, %d stores, %d with room" % [facts.value("small_zones", ""), facts.value("zone_cells", ""), facts.value("stores", ""), facts.value("room", "")])
	one.cell_stacks[one.tile_cells[0]] = {"item": LOG, "count": 1}
	facts.begin_tick()
	_expect(facts.value("room", "") == 1, "a zone with every tile taken has no room: %d with room" % facts.value("room", ""))
	_expect(facts.value("idle", "") == 3, "three dwarves with nothing to do are idle: %d" % facts.value("idle", ""))
	# A dwarf who has lately played with the colony's cat (doc 321) is the moment of the cat's tip.
	_expect(facts.value("pet_played", "") == 0, "no dwarf has played with the cat")
	var playing: Node = tasks.get_agents()[0]
	playing.get_mood().record_pet("Biscuit")
	facts.begin_tick()
	_expect(facts.value("pet_played", "") == 1, "a dwarf holding the thought of a play with the cat is one who has played: %d" % facts.value("pet_played", ""))
	playing.get_mood().pet_hours = 0.0
	facts.begin_tick()
	_expect(facts.value("age_days", "") == 0, "the colony is not yet a day old")
	root.get_node("WorldClock").advance_hours(30.0)
	facts.begin_tick()
	_expect(facts.value("age_days", "") == 1, "thirty hours on it is a day old: %d" % facts.value("age_days", ""))
	_clock(12.0)
	for index in 5:
		var node: Node3D = items.create_item_visual(LOG, 1)
		items.drop_loose(node, Vector3i(33 + index, 20, 33))
	facts.begin_tick()
	_expect(facts.value("loose", "") == 5, "five logs on the ground are five loose goods: %d" % facts.value("loose", ""))
	_drop_zones()
	_test_newcomer_facts(facts)


## The newcomers' facts (doc 320): each need of the welcome for one more dwarf, the dwarves beyond the founding's, and a visit
## standing open with the welcome wanting. Three dwarves, no bed and no food, a Content mood.
func _test_newcomer_facts(facts: Object) -> void:
	facts.begin_tick()
	_expect(facts.value("welcome", "beds") == 0 and facts.value("welcome", "food") == 0 and facts.value("welcome", "mood") == 1,
		"three dwarves with no bed and no food: only the mood is welcome: beds %d, food %d, mood %d" % [facts.value("welcome", "beds"), facts.value("welcome", "food"), facts.value("welcome", "mood")])
	_expect(facts.value("newcomers", "") == 0 and facts.value("traveler_waiting", "") == 0, "no newcomer has come, and no traveler waits")
	for count in range(3): furniture.pieces.append(_bed())
	facts.begin_tick()
	_expect(facts.value("welcome", "beds") == 0, "a bed for each of the three is no bed to spare")
	furniture.pieces.append(_bed())
	facts.begin_tick()
	_expect(facts.value("welcome", "beds") == 1, "a fourth bed is one to spare")
	var fourth := _dwarf(504)
	facts.begin_tick()
	_expect(facts.value("newcomers", "") == 1, "a dwarf beyond the founding's three is a newcomer")
	tasks.deregister_dwarf(504)
	fourth.free()
	events.schedules["newcomers"] = {"next": {"id": "newcomers:1:1", "due": 99.0}, "active": {}, "draws": 1}
	facts.begin_tick()
	_expect(facts.value("traveler_waiting", "") == 0, "a visit not open is no traveler waiting")
	events.schedules.newcomers.active = {"id": "newcomers:1:1"}
	facts.begin_tick()
	_expect(facts.value("traveler_waiting", "") == 1, "an open visit with a bed to spare but no food is a traveler waiting: %d" % facts.value("traveler_waiting", ""))
	furniture.pieces.clear()
	facts.begin_tick()
	_expect(facts.value("traveler_waiting", "") == 1, "and so is one with nothing to offer")
	# Four beds and two crates of apples are the welcome met: nobody waits who can stay.
	for count in range(4): furniture.pieces.append(_bed())
	var crates: Array = []
	for crate in range(2):
		var apples: Node3D = items.create_item_visual(APPLE, 24)
		items.drop_loose(apples, Vector3i(CELL.x + 20 + crate, 20, CELL.z))
		crates.append(apples)
	facts.begin_tick()
	_expect(facts.value("welcome", "food") == 1 and facts.value("traveler_waiting", "") == 0, "with a bed to spare and food in store an open visit is welcomed: food %d, waiting %d" % [facts.value("welcome", "food"), facts.value("traveler_waiting", "")])
	for apples: Node3D in crates: items.discard(apples)
	events.schedules.erase("newcomers")
	furniture.pieces.clear()


## A bed that stands: an installed piece with a sleep surface.
func _bed() -> RefCounted:
	var piece: RefCounted = load("res://scripts/components/InstalledFurnitureComponent.gd").new()
	piece.def = {"sleep_surface": {"height": 0.75}}
	piece.furniture_key = "base:furniture:log_bed"
	return piece


# ── The tips ─────────────────────────────────────────────────────────────────

func _test_unfounded() -> void:
	var settings: Node = root.get_node("VideoSettings")
	settings.set_value("tips", "on")
	settings.set_value("first_steps", "off")
	tips = await _new_tips()
	_zone(9001, [CELL + Vector3i(2, 0, 0)] as Array[Vector3i])
	_zone(9002, [CELL + Vector3i(4, 0, 0)] as Array[Vector3i])
	_tick(70)
	_expect(not tips.has_seen("drag_zone"), "a colony not yet founded is told nothing, whatever it has made")
	_drop_zones()
	tips.free()


func _test_tips() -> void:
	var settings: Node = root.get_node("VideoSettings")
	var text := {}
	for tip: Dictionary in data.tips: text[tip.id] = String(tip.text)
	tips = await _new_tips()
	# A tip with no hold is no more due when its moment is not here: a colony with no zone at all is told nothing of zones.
	_tick(3)
	_expect(not tips.has_seen("drag_zone"), "a founded colony with no storage zone is not told how to drag one")
	# The urgent tip comes at once, with its toast and no ring.
	_zone(9201, [CELL + Vector3i(2, 0, 0)] as Array[Vector3i])
	_zone(9202, [CELL + Vector3i(4, 0, 0)] as Array[Vector3i])
	_expect(not tips.has_seen("drag_zone"), "nothing is told before a look")
	_tick(1)
	_expect(tips.has_seen("drag_zone"), "two zones of one tile are told at once, before the start delay is over")
	_expect(_toast_has(text.drag_zone), "its words are on a toast")
	_expect(not tips._ring.visible, "a tip that says ring false has no ring")
	_expect(tips.serialize_state() == {"seen": ["drag_zone"]}, "the tip seen is kept with the colony, in its save's section: %s" % [tips.serialize_state()])
	var toasts: int = dock._toasts.get_child_count()
	_zone(9203, [CELL + Vector3i(6, 0, 0)] as Array[Vector3i])
	_tick(5)
	_expect(dock._toasts.get_child_count() == toasts, "a tip comes once")
	# Dwarves idle: the moment must last, and a tip waits out the gap after the last.
	_expect(not tips.has_seen("idle_dwarves"), "three idle dwarves are not yet a tip")
	_tick(114)
	_expect(not tips.has_seen("idle_dwarves"), "the gap after a tip holds the next one back")
	_tick(1)
	_expect(tips.has_seen("idle_dwarves") and _toast_has(text.idle_dwarves), "once the gap is over the idle dwarves are told")
	_expect(tips._ring.visible and tips._ring.get("_target") == dock._button_by_target.orders, "and the ring goes round Orders")
	dock._button_by_target.orders.set_pressed_no_signal(true)
	tips._aim_ring(0.1)
	_expect(not tips._ring.visible and tips.get("_ring_left") == 0.0, "pressing the button puts the ring away for good")
	dock._button_by_target.orders.set_pressed_no_signal(false)
	tips._aim_ring(0.1)
	_expect(not tips._ring.visible, "and it does not come back")
	# A moment that breaks starts again.
	tips.set("_gap", 0.0)
	_clock(23.0)
	_tick(10)
	_clock(12.0)
	_tick(1)
	_clock(23.0)
	_tick(19)
	_expect(not tips.has_seen("dark_camp"), "nineteen seconds of night, after a break, are not twenty")
	_tick(1)
	_expect(tips.has_seen("dark_camp") and _toast_has(text.dark_camp), "twenty seconds of night in a row are")
	_expect(tips._ring.visible and tips.get("_ring_left") > 0.0, "the ring goes round Craft")
	tips._aim_ring(25.0)
	_expect(not tips._ring.visible, "and goes away when its time is up")
	# Loose goods with nowhere to go: the five logs of the facts test are still on the ground.
	_clock(12.0)
	_drop_zones()
	tips.set("_gap", 0.0)
	_tick(19)
	_expect(not tips.has_seen("loose_goods"), "goods lying about for nineteen seconds are not yet a tip")
	_tick(1)
	_expect(tips.has_seen("loose_goods") and _toast_has(text.loose_goods), "goods lying about with no store for twenty are")
	# A day on with no food, but the first steps card is showing: quiet until it goes.
	root.get_node("WorldClock").advance_hours(30.0)
	var steps: Node = load("res://scripts/systems/FirstSteps.gd").new()
	steps.name = "FirstSteps"
	steps.dock_ui_path = NodePath("../Dock")
	scene.add_child(steps)
	settings.set_value("first_steps", "on")
	steps._tick()
	_expect(steps.is_active(), "the first steps card is on")
	var full := _zone(9204, [CELL + Vector3i(8, 0, 0)] as Array[Vector3i])
	tips.set("_gap", 0.0)
	_tick(40)
	_expect(not tips.has_seen("no_food"), "tips are quiet while the card shows")
	settings.set_value("first_steps", "off")
	_expect(not steps.is_active(), "the card is hidden")
	_tick(1)
	_expect(tips.has_seen("no_food") and _toast_has(text.no_food), "the camp with no food is told as soon as the card is gone")
	# A traveler came and could not stay: a visit open with no bed to spare, for a minute.
	events.schedules["newcomers"] = {"next": {"id": "newcomers:1:1", "due": 99.0}, "active": {"id": "newcomers:1:1"}, "draws": 1}
	tips.set("_gap", 0.0)
	_tick(59)
	_expect(not tips.has_seen("no_room"), "a traveler waiting fifty-nine seconds is not yet a tip")
	_tick(1)
	_expect(tips.has_seen("no_room") and _toast_has(text.no_room), "a traveler who came and could not stay, a minute on, is told")
	_expect(tips._ring.visible and tips._ring.get("_target") == dock._button_by_target.craft, "and the ring goes round Craft")
	events.schedules.erase("newcomers")
	# The colony's first play with the cat (doc 321): told once, as a toast with no ring.
	tips.set("_gap", 0.0)
	_tick(3)
	_expect(not tips.has_seen("pet_cat"), "nobody has played with the cat: no word of it")
	var petter: Node = tasks.get_agents()[0]
	petter.get_mood().record_pet("Biscuit")
	_tick(1)
	_expect(tips.has_seen("pet_cat") and _toast_has(text.pet_cat), "a dwarf has played with the cat: the tip, at once")
	_expect(not tips._ring.visible and not text.pet_cat.is_empty(), "it names no button, so there is no ring")
	petter.get_mood().pet_hours = 0.0
	# The setting switches tips off, and they come back with it.
	full.cell_stacks[full.tile_cells[0]] = {"item": LOG, "count": 1}
	settings.set_value("tips", "off")
	tips.set("_gap", 0.0)
	_tick(200)
	_expect(not tips.has_seen("storage_full"), "with Tips hidden nothing comes, however long the moment lasts")
	settings.set_value("tips", "on")
	_tick(29)
	_expect(not tips.has_seen("storage_full"), "a full store for twenty-nine seconds is not yet a tip")
	_tick(1)
	_expect(tips.has_seen("storage_full") and _toast_has(text.storage_full), "a full store, with goods on the ground, for thirty is")
	_expect(tips.get("_timer").is_stopped(), "with every tip seen the system stops looking")
	# What a colony has been told is saved with it: its section passes the save's check, comes back as JSON gives it,
	# and nothing of it is in the player's own files.
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(tips.serialize_state()))
	_expect(saved.seen.size() == data.tips.size() and validator._validate(saved, validator.SCENE["?tips"], "save.scene.tips", {}).is_empty(),
		"the tips told are in the colony's own section, which matches the save's rules: %s" % [saved])
	_expect(not validator._validate({"seen": [3]}, validator.SCENE["?tips"], "save.scene.tips", {}).is_empty()
		and not validator._validate({}, validator.SCENE["?tips"], "save.scene.tips", {}).is_empty(), "and a section with a tip unnamed, or with no list, is refused")
	_expect(not FileAccess.file_exists("user://tips.cfg"), "nothing of the tips told is kept in the player's own files")
	steps.free()
	tips.free()
	# A load brings back what the colony was told, so nothing is said twice in one colony.
	tips = await _new_tips(saved)
	_expect(tips.get("_timer").is_stopped(), "a colony told every tip loads with the looking stopped")
	for tip: Dictionary in data.tips: _expect(tips.has_seen(String(tip.id)), "a colony that has had %s is not told again after a load" % tip.id)
	var toasts_then: int = dock._toasts.get_child_count()
	_zone(9205, [CELL + Vector3i(10, 0, 0)] as Array[Vector3i])
	_zone(9206, [CELL + Vector3i(12, 0, 0)] as Array[Vector3i])
	_tick(5)
	_expect(dock._toasts.get_child_count() == toasts_then, "and the same moment again says nothing")
	# A colony told only some loads with the rest still to tell, and a tip the game no longer has is passed over.
	tips.restore_state({"seen": ["idle_dwarves", "a_tip_long_gone"]})
	_expect(tips.serialize_state() == {"seen": ["idle_dwarves"]} and not tips.get("_timer").is_stopped(),
		"a colony told one tip loads with that one told and the looking on, a tip long gone passed over: %s" % [tips.serialize_state()])
	tips.free()
	# A new world is told every tip again, whatever an earlier colony was told: the same moment speaks at once.
	tips = await _new_tips()
	_expect(not tips.get("_timer").is_stopped(), "a new world looks for its tips")
	for tip: Dictionary in data.tips: _expect(not tips.has_seen(String(tip.id)), "a new world has not been told %s, whatever an earlier colony was" % tip.id)
	_tick(1)
	_expect(tips.has_seen("drag_zone") and tips.serialize_state() == {"seen": ["drag_zone"]}, "and the same moment is told again in a new world: %s" % [tips.serialize_state()])
	tips.free()
	# The setting means never: with Tips set to Hide, no colony is told a tip, a new world's or a loaded one's.
	settings.set_value("tips", "off")
	tips = await _new_tips()
	_tick(5)
	_expect(tips.serialize_state() == {"seen": []}, "with Tips set to Hide a new world is told nothing: %s" % [tips.serialize_state()])
	tips.restore_state({"seen": ["idle_dwarves"]})
	_tick(5)
	_expect(tips.serialize_state() == {"seen": ["idle_dwarves"]}, "nor is a colony loaded while it is set to Hide: %s" % [tips.serialize_state()])
	settings.set_value("tips", "on")
	tips.free()
	_drop_zones()


## The second chapter's card (doc 320) repeats only two tips, so the weeks it shows do not silence the others: a tip it
## does not repeat is told while it shows, the two it does are quiet until it goes.
func _test_chapter_two() -> void:
	var settings: Node = root.get_node("VideoSettings")
	settings.set_value("tips", "on")
	settings.set_value("first_steps", "on")
	# A week on, at night: the first chapter's six days are over, so the card is on the second.
	root.get_node("WorldClock").restore_state({"year": 1, "season": "autumn", "day": 10, "hour": 23.0, "speed": 1.0, "paused": true})
	var steps: Node = load("res://scripts/systems/FirstSteps.gd").new()
	steps.name = "FirstSteps"
	steps.dock_ui_path = NodePath("../Dock")
	scene.add_child(steps)
	await _settle()
	steps._tick()
	_expect(steps.is_active() and steps.view().title == "Room for a newcomer", "a week on, the card is on its second chapter: %s" % [steps.view().get("title")])
	_expect(steps.says_tip("no_food") and steps.says_tip("no_room") and not steps.says_tip("idle_dwarves") and not steps.says_tip("dark_camp"),
		"it repeats the food and the traveler, not the idle dwarves or the dark camp")
	tips = await _new_tips()
	_tick(60)
	_expect(tips.has_seen("idle_dwarves"), "three idle dwarves are told while the second chapter shows: it does not say that")
	_expect(not tips.has_seen("no_food"), "but the food, which the card does say, is quiet")
	# A traveler came and could not stay: the card says so, so the tip waits for it to go.
	events.schedules["newcomers"] = {"next": {"id": "newcomers:1:1", "due": 99.0}, "active": {"id": "newcomers:1:1"}, "draws": 1}
	tips.set("_gap", 0.0)
	_tick(61)
	_expect(not tips.has_seen("no_room"), "a traveler waiting a minute is quiet while the card says so")
	settings.set_value("first_steps", "off")
	_expect(not steps.is_active(), "the card is hidden")
	tips.set("_gap", 0.0)
	_tick(1)
	tips.set("_gap", 0.0)
	_tick(1)
	_expect(tips.has_seen("no_food") and tips.has_seen("no_room"), "and both are told once it has gone")
	events.schedules.erase("newcomers")
	steps.free()
	tips.free()


func _test_cadence() -> void:
	tips = await _new_tips()
	_expect(is_equal_approx(tips.get("_interval"), 1.0) and not tips.get("_timer").is_stopped(), "a young colony is looked at every second")
	root.get_node("WorldClock").advance_hours(24.0 * 6.0)
	tips._tick()
	_expect(is_equal_approx(tips.get("_interval"), 5.0) and is_equal_approx(tips.get("_timer").wait_time, 5.0), "a colony past its first days every five")
	_clock(12.0)
	tips._tick()
	_expect(is_equal_approx(tips.get("_interval"), 1.0), "and a young one again, as the clock says")
	tips.free()


func _settle() -> void:
	for frame in range(6): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
