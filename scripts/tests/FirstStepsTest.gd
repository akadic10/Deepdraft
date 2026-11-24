extends SceneTree

## First steps (doc 319): the steps' data names only what exists (facts, docks, entries, goods,
## furniture, recipes, event lines); the rules tick a step from facts and pick the button the guide
## rings, phase by phase; the system ticks from the real colony (flag, tasks), keeps a colony's
## steps between visits, says a step done in the colony's events, ends when the last is done, hides
## itself with the Interface setting and past its age; the card fits at 960×540, 1280×720 and
## 2560×1440 clear of the dock; and DockUI.guide_button finds the dock's button, the shelf's tile or
## the menu's entry as they open. The furniture and the squad are stand-ins.
const Rules = preload("res://scripts/components/FirstStepRules.gd")
const CELL := Vector3i(40, 20, 40)
const STEPS_PATH := "res://data/guide/first_steps.json"
var failures: Array[String] = []
var tasks: Node
var scene: Node3D
var dock: Node
var flag: Node
var steps: Node
var storage: Node
var task_type: Dictionary
var data: Dictionary


class FurnitureProbe extends Node:
	signal furniture_installed(key: String, cell: Vector3i)
	func install_now(key: String, cell: Vector3i, _yaw: int) -> void: furniture_installed.emit(key, cell)
	func get_catalog_location(_key: String) -> Dictionary: return {}
	func get_installed_pieces() -> Array: return []


class FoundingProbe extends Node:
	func set_settlement_anchor(_cell: Vector3i) -> void: pass
	func spawn_squad_at(_x: int, _z: int, _count: int) -> int: return 1


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(120).timeout.connect(func(): push_error("FirstStepsTest timed out"); quit(1))
	await process_frame
	tasks = root.get_node("TaskManager")
	root.get_node("SaveManager").set_process(false)
	tasks.set_process(false)
	root.get_node("EventLog").set_process(false)
	root.get_node("EventLog").clear_runtime_state()
	var generator: Node = root.get_node("WorldGenerator")
	var columns: int = root.get_node("WorldData").WORLD_SIZE_X * root.get_node("WorldData").WORLD_SIZE_Z
	generator._maps_ready = true
	generator.world_seed = 1234
	generator.heightmap.resize(columns)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(columns)
	generator.waterline_map.fill(-1)
	generator._cache_block_ids()
	root.get_node("WorldClock").restore_state({"year": 1, "season": "autumn", "day": 3, "hour": 9.0, "speed": 1.0, "paused": true})
	task_type = load("res://scripts/systems/Task.gd").Type
	data = JSON.parse_string(FileAccess.get_file_as_string(STEPS_PATH))
	root.size = Vector2i(2560, 1440)
	_test_data()
	_test_rules()
	await _build()
	await _test_guide_button()
	_test_zone_note()
	await _test_system()
	await _test_sizes()
	root.get_node("EventLog").clear_runtime_state()
	root.remove_child(scene)
	scene.free()
	for failure in failures: push_error(failure)
	print("FIRST_STEPS_OK" if failures.is_empty() else "FIRST_STEPS_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── The data ─────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var list: Array = data.steps
	var chapters: Array = data.chapters
	_expect(Rules.problems(list, chapters).is_empty(), "the steps' and chapters' data has no mistakes: %s" % [Rules.problems(list, chapters)])
	_expect(chapters.size() == 2 and Rules.steps_of(list, chapters, "camp").size() == 8 and Rules.steps_of(list, chapters, "newcomer").size() == 4,
		"two chapters: the eight first steps the card promises, and four to make room for a newcomer")
	var events: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/events/event_log.json")).lines
	var dock_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui/dock.json"))
	var content: Node = root.get_node("ContentRegistry")
	_expect(events.has("first_steps_done"), "the finish has words in the event log")
	for chapter: Dictionary in chapters: _expect(events.has(String(chapter.done_line)), "chapter %s has the dwarf's finish: %s" % [chapter.id, chapter.done_line])
	for step: Dictionary in list:
		var id := String(step.id)
		_expect(not bool(step.get("praise", true)) or events.has("first_step_" + id), "step %s has the dwarf's line" % id)
		_expect(["", "tree", "stone", "camp"].has(String(step.get("show", ""))), "step %s shows a known place" % id)
		var conditions: Array = step.done_when.duplicate()
		for point: Dictionary in step.get("points", []):
			conditions.append_array(point.get("when", []))
			if point.has("dock"):
				var menu: Dictionary = dock_data.menus.get(String(point.dock), {})
				var entries: Array = (menu.get("items", []) as Array).map(func(item: Dictionary) -> String: return String(item.id))
				_expect(dock_data.items.any(func(item: Dictionary) -> bool: return item.id == point.dock), "step %s points at a real dock button: %s" % [id, point.dock])
				_expect(not point.has("entry") or entries.has(String(point.entry)), "step %s points at a real entry: %s" % [id, point.get("entry", "")])
		for condition: Dictionary in conditions:
			var key := String(condition.get("key", ""))
			match String(condition.fact):
				"stock": _expect(content.items.has(key), "step %s names a real good: %s" % [id, key])
				"installed", "planned": _expect(content.furniture.has(key), "step %s names real furniture: %s" % [id, key])
				"crafting": _expect(content.recipes.has(key), "step %s names a real recipe: %s" % [id, key])
				"tasks": _expect(task_type.has(key), "step %s names a real task type: %s" % [id, key])
				"tagged": _expect(content.items.values().any(func(item: Dictionary) -> bool: return item.get("material_tags", []).has(key)), "step %s names a tag some good has: %s" % [id, key])
				"welcome": _expect(["beds", "food", "mood"].has(key), "step %s asks for a need of the welcome that exists: %s" % [id, key])


# ── The rules ────────────────────────────────────────────────────────────────

func _facts(table: Dictionary) -> Callable:
	return func(fact: String, key: String) -> int: return int(table.get(fact + "|" + key, 0))


func _test_rules() -> void:
	var list: Array = data.steps
	var chop: Dictionary = list[1]
	_expect(not Rules.is_done(chop, _facts({})), "nothing is done before the colony has anything")
	_expect(Rules.is_done(chop, _facts({"tasks|FELL_TREE": 1})), "an order to fell a tree ticks Chop a tree")
	_expect(Rules.is_done(chop, _facts({"tagged|timber": 3})), "a log in the colony ticks it too, whatever was ordered")
	_expect(not Rules.holds([], _facts({"flag|": 1})), "an empty list of conditions never holds")
	var storage: Dictionary = list[3]
	_expect(not Rules.is_done(storage, _facts({"zone_cells|": 3})) and Rules.is_done(storage, _facts({"zone_cells|": 4})),
		"a storage area is four tiles or more, so a lone click is not one")
	var bench: Dictionary = list[4]
	var craft := Rules.point(bench, _facts({}))
	_expect(craft.get("dock") == "craft" and craft.get("entry") == "rudimentary", "with nothing made the guide rings Craft, then Rudimentary: %s" % [craft])
	var making := Rules.point(bench, _facts({"crafting|base:recipe:crude_workbench": 1}))
	_expect(not making.has("dock") and making.how == "making", "while a dwarf makes it, the guide rings nothing and says so: %s" % [making])
	var ready := Rules.point(bench, _facts({"stock|base:item:crude_workbench": 1}))
	_expect(ready.get("dock") == "place" and ready.how == "ready", "once it is made the guide rings Place: %s" % [ready])
	var building := Rules.point(bench, _facts({"stock|base:item:crude_workbench": 1, "planned|base:furniture:crude_workbench": 1}))
	_expect(not building.has("dock") and building.how == "building", "while it is being set up the guide rings nothing: %s" % [building])
	var placing := Rules.point(bench, _facts({"stock|base:item:crude_workbench": 1, "tool_on|furniture": 1}))
	_expect(not placing.has("dock") and placing.how == "placing", "with Place's tool on, it says where to click: %s" % [placing])
	_expect(Rules.current_index(list, {}) == 0 and Rules.current_index(list, {"plant_flag": true}) == 1, "the current step is the first not done")
	var all := {}
	for step: Dictionary in list: all[step.id] = true
	_expect(Rules.current_index(list, all) == -1, "with every step done there is none")
	var broken: Array[String] = Rules.problems([{"id": "x", "line": "X", "how": "x", "done_when": [{"fact": "nonsense"}]}])
	_expect(broken.size() == 1, "an unknown fact is a mistake in the data: %s" % [broken])
	_test_chapters(list)


## Chapters (doc 320): the card is on the first not finished whose window is open; a chapter is reached once the one
## before is finished or its window has closed; the second chapter's steps are the welcome's three needs and the first newcomer.
func _test_chapters(list: Array) -> void:
	var chapters: Array = data.chapters
	var camp_done := {}
	for step: Dictionary in Rules.steps_of(list, chapters, "camp"): camp_done[step.id] = true
	var everything := camp_done.duplicate()
	for step: Dictionary in Rules.steps_of(list, chapters, "newcomer"): everything[step.id] = true
	_expect(Rules.chapter(chapters, list, {}, 0.0) == 0 and Rules.chapter(chapters, list, {}, 5.9) == 0, "a new colony is on the first chapter")
	_expect(Rules.chapter(chapters, list, {}, 6.0) == 1 and Rules.chapter(chapters, list, {}, 39.9) == 1,
		"once the first chapter's window has closed with steps left, the second comes")
	_expect(Rules.chapter(chapters, list, camp_done, 2.0) == 1, "the first finished, the second comes at once")
	_expect(Rules.chapter(chapters, list, camp_done, 40.0) == -1 and Rules.chapter(chapters, list, {}, 40.0) == -1, "past the second's window there is no card")
	_expect(Rules.chapter(chapters, list, everything, 2.0) == -1, "with both finished there is none")
	var second: Array = Rules.steps_of(list, chapters, "newcomer")
	_expect(Rules.steps_of(list, chapters, "camp")[0].id == "plant_flag" and second[0].id == "spare_bed", "a step belongs to its chapter, and to the first when it names none")
	_expect(Rules.is_done(second[0], _facts({"welcome|beds": 1})) and not Rules.is_done(second[0], _facts({"welcome|food": 1})), "a spare bed is done by the bed's need alone")
	_expect(Rules.is_done(second[1], _facts({"welcome|food": 1})) and Rules.is_done(second[2], _facts({"welcome|mood": 1})), "so are the food's and the mood's")
	_expect(Rules.is_done(second[3], _facts({"newcomers|": 1})) and not Rules.is_done(second[3], _facts({})), "a newcomer is welcomed once one has come")
	var bed := Rules.point(second[0], _facts({}))
	_expect(bed.get("dock") == "craft" and bed.get("entry") == "rudimentary", "with nothing made the spare bed rings Craft, then Rudimentary: %s" % [bed])
	var food := Rules.point(second[1], _facts({}))
	_expect(food.get("dock") == "orders" and food.get("entry") == "harvest_plants", "food rings Orders, then Harvest plants: %s" % [food])
	_expect(Rules.point(second[2], _facts({})).is_empty() and Rules.point(second[3], _facts({})).is_empty(), "the mood and the newcomer ring nothing")
	var broken: Array[String] = Rules.problems(list, [{"id": "x", "title": "", "finished": "", "done_line": "", "max_age_days": 0}])
	_expect(broken.size() >= 4, "a chapter with no title, finish, line or window, and steps naming a chapter that is not there, are mistakes: %s" % [broken])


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
	dock = load("res://scripts/ui/DockUI.gd").new()
	dock.name = "Dock"
	dock.window_manager_path = NodePath("../Windows")
	scene.add_child(dock)
	var furniture := FurnitureProbe.new()
	furniture.add_to_group("furniture_controller")
	scene.add_child(furniture)
	var founder := FoundingProbe.new()
	founder.name = "Founder"
	scene.add_child(founder)
	flag = load("res://scripts/systems/FlagPlacementController.gd").new()
	flag.dock_ui_path = NodePath("../Dock")
	flag.dwarf_director_path = NodePath("../Founder")
	scene.add_child(flag)
	flag.set_process(false)
	storage = load("res://scripts/systems/StockpileDesignationController.gd").new()
	storage.window_manager_path = NodePath("../Windows")
	scene.add_child(storage)
	storage.set_process(false)
	await _settle()


func _new_steps() -> Node:
	var node: Node = load("res://scripts/systems/FirstSteps.gd").new()
	node.name = "FirstSteps"
	node.dock_ui_path = NodePath("../Dock")
	scene.add_child(node)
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


# ── The dock's buttons for the ring ──────────────────────────────────────────

func _test_guide_button() -> void:
	var orders: Control = dock._button_by_target.orders
	_expect(dock.guide_button("orders", "chop") == orders, "with no menu open the ring goes round the dock's own button")
	_expect(dock.guide_button("place") == dock._button_by_target.place, "a dock button with no menu is its own target")
	dock._dispatch("open_panel", "orders")
	await _settle()
	var tile: Control = dock.guide_button("orders", "chop")
	_expect(tile != orders and tile.is_visible_in_tree(), "with Orders open the ring goes round the Chop trees tile")
	_expect(dock.guide_button("orders", "mine") != orders, "every entry of the open shelf has its tile")
	_expect(dock.guide_button("zones", "storage_zone") == dock._button_by_target.zones, "a tile in the other group is not on screen, so the dock's Zones button is the target")
	dock._dispatch("open_panel", "orders")
	dock._dispatch("open_panel", "craft")
	await _settle()
	var entry: Control = dock.guide_button("craft", "rudimentary")
	_expect(entry != dock._button_by_target.craft and entry.get_meta("entry_id", "") == "rudimentary" and entry.is_visible_in_tree(),
		"with Craft's menu open the ring goes round Rudimentary")
	dock._close_action_panel()
	dock._orders.set_open(false)
	await _settle()


# ── A click that makes a one-tile zone ───────────────────────────────────────

func _test_zone_note() -> void:
	var receipts: Array[String] = []
	var notes: Array[String] = []
	storage.order_created.connect(func(receipt: Dictionary) -> void: receipts.append(String(receipt.message)))
	storage.order_feedback.connect(func(note: String) -> void: notes.append(note))
	storage._confirm_zone([Vector3i(30, 20, 30)] as Array[Vector3i])
	_expect(receipts == ["Stockpile created · 1 cell"], "a one-tile zone's order says '1 cell', not '1 cells': %s" % [receipts])
	_expect(notes.size() == 1 and notes[0].begins_with("That zone is one tile. Hold the button and drag"), "and the tool bar says to drag: %s" % [notes])
	storage._confirm_zone([Vector3i(30, 20, 32), Vector3i(31, 20, 32), Vector3i(30, 20, 33), Vector3i(31, 20, 33)] as Array[Vector3i])
	_expect(receipts.size() == 2 and receipts[1] == "Stockpile created · 4 cells", "a box of four says '4 cells': %s" % [receipts])
	_expect(notes.size() == 1, "and a box needs no note")
	for zone in root.get_node("StockpileManager").get_zones().duplicate(): root.get_node("StockpileManager").deregister_zone(zone)


# ── The system ───────────────────────────────────────────────────────────────

func _test_system() -> void:
	var settings: Node = root.get_node("VideoSettings")
	var events: Node = root.get_node("EventLog")
	settings.set_value("first_steps", "on")
	DirAccess.remove_absolute("user://first_steps.cfg")
	steps = await _new_steps()
	var view: Dictionary = steps.view()
	_expect(steps.is_active() and view.visible and view.count == "0 of 8" and view.steps[0].current and not view.steps[0].done,
		"before the flag the card shows, at the first step: %s" % [view.get("count")])
	_expect(view.steps[0].pictures.size() == 2 and view.steps[0].can_show == false and String(view.steps[0].how).begins_with("Click the ground"),
		"the first step says where to click, and points at Colony's flag")
	for id in [401, 402]: _dwarf(id)
	flag._place_flag(CELL)
	steps._tick()
	view = steps.view()
	_expect(view.count == "1 of 8" and view.steps[0].done and view.steps[1].current and view.steps[1].can_show,
		"planting the flag ticks it and opens Chop a tree, which can show a tree: %s" % [view.get("count")])
	_expect(steps._ring.visible and steps._ring.get("_target") == dock._button_by_target.orders, "the ring goes round Orders")
	var shelf_tile: Control = dock.guide_button("orders", "chop")
	dock._dispatch("open_panel", "orders")
	await _settle()
	steps._aim_ring()
	_expect(steps._ring.get("_target") == dock.guide_button("orders", "chop") and steps._ring.get("_target") != shelf_tile,
		"opening Orders moves the ring to the Chop trees tile")
	dock.guide_button("orders", "chop").set_pressed_no_signal(true)
	steps._aim_ring()
	_expect(not steps._ring.visible, "once the tile is pressed the ring is put away")
	dock._orders.set_open(false)
	var cfg := ConfigFile.new()
	cfg.load("user://first_steps.cfg")
	var colony := "%s@%d@%d" % [flag.settlement_name, flag.founded_day, root.get_node("WorldGenerator").world_seed]
	_expect(cfg.get_value("colonies", colony, []) == ["plant_flag"], "the step done is kept for this colony: %s" % [cfg.get_value("colonies", colony, [])])
	# A dwarf marks a tree: Chop a tree ticks, and a dwarf says so in the colony's events.
	var tree_task: int = tasks.add_task(task_type.FELL_TREE, CELL)
	steps._tick()
	_expect(steps.done_ids().has("chop_tree") and steps.view().count == "2 of 8", "a tree marked for felling ticks Chop a tree")
	var spoken := ""
	for entry: Dictionary in events.entries():
		if String(entry.text).contains("Good timber"): spoken = String(entry.text)
	var speaker := spoken.split(":")[0]
	_expect(tasks.get_agents().any(func(agent: Node) -> bool: return String(agent.dwarf_name) == speaker), "a dwarf of the colony says it: %s" % spoken)
	tasks.cancel_task(tree_task)
	# Another look finds the order gone: a step done stays done, and a colony loaded again keeps it.
	steps._tick()
	_expect(steps.done_ids().has("chop_tree"), "a step stays ticked after its order is done")
	steps.free()
	steps = await _new_steps()
	_expect(steps.done_ids().has("chop_tree") and steps.done_ids().has("plant_flag"), "a colony loaded again does not start over: %s" % [steps.done_ids()])
	var before: int = events.entries().size()
	steps._tick()
	_expect(events.entries().size() == before, "what a colony had done before it loaded is not news")
	# The setting and the colony's age.
	steps.hide_steps()
	_expect(settings.value("first_steps") == "off" and not steps.is_active() and not steps.view().get("visible", false), "the card's ✕ turns the setting off and hides the card")
	settings.set_value("first_steps", "on")
	_expect(steps.is_active() and steps.view().visible, "Settings brings the card back")
	# The first chapter's window (six days) closes with steps left: the second chapter comes.
	root.get_node("WorldClock").restore_state({"year": 1, "season": "autumn", "day": 11, "hour": 9.0, "speed": 1.0, "paused": true})
	steps._tick()
	_expect(steps.is_active() and steps.view().title == "Room for a newcomer" and steps.view().count == "0 of 4" and steps.view().steps[0].current,
		"eight days on, with the first chapter unfinished, the card is on Room for a newcomer: %s" % [steps.view().get("title")])
	root.get_node("WorldClock").restore_state({"year": 2, "season": "spring", "day": 10, "hour": 9.0, "speed": 1.0, "paused": true})
	steps._tick()
	_expect(not steps.is_active() and not steps.view().get("visible", false), "an old colony does not show the card")
	root.get_node("WorldClock").restore_state({"year": 1, "season": "autumn", "day": 3, "hour": 9.0, "speed": 1.0, "paused": true})
	steps._tick()
	# The last step ends it: its line, the card's finish, then the setting goes off by itself.
	var rest := []
	for step: Dictionary in Rules.steps_of(data.steps, data.chapters, "camp"):
		if step.id != "dig": rest.append(step.id)
	var file := ConfigFile.new()
	file.set_value("colonies", colony, rest)
	file.save("user://first_steps.cfg")
	steps.free()
	steps = await _new_steps()
	_expect(steps.view().count == "7 of 8" and steps.view().steps[7].current, "seven steps kept leaves Dig into the rock")
	var mine: int = tasks.add_task(task_type.MINE, CELL)
	steps._tick()
	_expect(steps.view().finished and steps.view().count == "8 of 8" and not steps.view().steps[7].current, "the last step done shows the finish")
	var done_said := false
	for entry: Dictionary in events.entries():
		if String(entry.text).contains("That is a camp"): done_said = true
	_expect(done_said, "a dwarf says the camp is under way")
	for count in 13: steps._tick()
	_expect(settings.value("first_steps") == "on" and steps.is_active() and steps.view().title == "Room for a newcomer" and steps.view().count == "0 of 4" and not steps.view().finished,
		"after the finish the card goes on to Room for a newcomer, and the setting stays on: %s" % [steps.view().get("title")])
	tasks.cancel_task(mine)
	# Room for a newcomer: three of its four are done (kept), and the fourth comes with a dwarf beyond the founding's.
	var kept: Array = rest.duplicate()
	kept.append_array(["dig", "spare_bed", "pantry", "content_camp"])
	file = ConfigFile.new()
	file.set_value("colonies", colony, kept)
	file.save("user://first_steps.cfg")
	steps.free()
	steps = await _new_steps()
	_expect(steps.view().title == "Room for a newcomer" and steps.view().count == "3 of 4" and steps.view().steps[3].current, "three of the four kept leaves Welcome a newcomer")
	_expect(String(steps.view().steps[3].how).contains("a traveler may walk in"), "and says how it comes: %s" % [steps.view().steps[3].get("how")])
	for id in [403, 404]: _dwarf(id)
	steps._tick()
	_expect(steps.view().finished and steps.view().count == "4 of 4", "a dwarf beyond the founding's three is a newcomer welcomed: the finish shows")
	var colony_said := false
	for entry: Dictionary in events.entries():
		if String(entry.text).contains("That is a colony"): colony_said = true
	_expect(colony_said, "a dwarf says it is a colony")
	for count in 13: steps._tick()
	_expect(settings.value("first_steps") == "off" and not steps.is_active(), "after the last chapter the card goes, and the setting with it")
	settings.set_value("first_steps", "on")
	steps.free()
	steps = await _new_steps()
	_expect(not steps.is_active(), "a colony that was done when it loaded shows nothing")


# ── The card on three screens ────────────────────────────────────────────────

func _test_sizes() -> void:
	var settings: Node = root.get_node("VideoSettings")
	settings.set_value("first_steps", "on")
	var file := ConfigFile.new()
	file.save("user://first_steps.cfg")
	steps.free()
	steps = await _new_steps()
	for chapter in range(2):
		if chapter == 1:   # the second chapter's card: the first one's steps kept, its own words longer
			var kept := ConfigFile.new()
			var camp_ids := []
			for step: Dictionary in Rules.steps_of(data.steps, data.chapters, "camp"): camp_ids.append(step.id)
			kept.set_value("colonies", "%s@%d@%d" % [flag.settlement_name, flag.founded_day, root.get_node("WorldGenerator").world_seed], camp_ids)
			kept.save("user://first_steps.cfg")
			steps.free()
			steps = await _new_steps()
		for screen: Vector2i in [Vector2i(2560, 1440), Vector2i(1280, 720), Vector2i(960, 540)]:
			root.size = screen
			await _settle()
			steps._tick()
			await _settle()
			var card: Control = steps._card
			var dock_top: float = dock._dock_panel.get_global_rect().position.y
			_expect(card.visible and card.get_global_rect().position.x >= 0.0 and card.get_global_rect().end.y <= dock_top and card.get_global_rect().position.y >= 0.0,
				"chapter %d at %s: the card is on screen and clear of the dock: %s, the dock at %d" % [chapter + 1, screen, card.get_global_rect(), dock_top])
			_expect(card.get_global_rect().size.x <= 410.0, "chapter %d at %s: the card stays slim: %d" % [chapter + 1, screen, card.size.x])
	root.size = Vector2i(2560, 1440)
	steps._fold()
	await _settle()
	var folded_height: float = steps._card.size.y
	steps._fold()
	await _settle()
	_expect(folded_height < steps._card.size.y, "folded, the card shrinks to its header and the step to do")


func _settle() -> void:
	for frame in range(6): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
