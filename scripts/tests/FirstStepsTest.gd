extends SceneTree

## First steps (doc 319): the steps' data names only what exists (facts, docks, entries, goods,
## furniture, recipes, event lines); the rules tick a step from facts and pick the button the guide
## rings, phase by phase; the system ticks from the real colony (flag, tasks), keeps a colony's
## steps with its save (a load brings them back, and a new world starts the card again whatever an
## earlier colony did), says a step done in the colony's events, ends when the last is done, is
## hidden for one colony by the card's ✕ and for every colony by the Interface setting, which
## nothing else sets, and goes past its age; the card fits at 960×540, 1280×720 and
## 2560×1440 clear of the dock, whatever step is open; the dock's buttons are named under their
## pictures while the card shows, each name whole, and the dock is its own height again when the card
## goes; and DockUI.guide_button finds the dock's button, the shelf's tile or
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


## The first steps of a world: a new one's, or with `saved` (the save's `first_steps` section) a loaded
## colony's, whose section comes back before the first look, as SaveManager restores it.
func _new_steps(saved := {}) -> Node:
	var node: Node = load("res://scripts/systems/FirstSteps.gd").new()
	node.name = "FirstSteps"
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
	_expect(steps.serialize_state() == {"done": ["plant_flag"], "closed": false}, "the step done is kept with the colony, in its save's section: %s" % [steps.serialize_state()])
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
	# Another look finds the order gone: a step done stays done. Saved and loaded, the colony keeps it: its section passes
	# the save's check, comes back as JSON gives it, and nothing of it is in the player's own files.
	steps._tick()
	_expect(steps.done_ids().has("chop_tree"), "a step stays ticked after its order is done")
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(steps.serialize_state()))
	_expect(validator._validate(saved, validator.SCENE["?first_steps"], "save.scene.first_steps", {}).is_empty(), "the section matches the save's rules: %s" % [saved])
	_expect(not validator._validate({"done": [""], "closed": false}, validator.SCENE["?first_steps"], "save.scene.first_steps", {}).is_empty()
		and not validator._validate({"done": []}, validator.SCENE["?first_steps"], "save.scene.first_steps", {}).is_empty(), "and a section with a step unnamed or no word on the card is refused")
	steps.free()
	steps = await _new_steps(saved)
	_expect(steps.done_ids() == ["plant_flag", "chop_tree"] and steps.view().count == "2 of 8", "a colony loaded again does not start over: %s" % [steps.done_ids()])
	var before: int = events.entries().size()
	steps._tick()
	_expect(events.entries().size() == before, "what a colony had done before it loaded is not news")
	_expect(not FileAccess.file_exists("user://first_steps.cfg"), "nothing of a colony's steps is kept in the player's own files")
	steps.free()
	steps = await _new_steps({"done": ["plant_flag", "a_step_long_gone"], "closed": false})
	_expect(steps.done_ids() == ["plant_flag"], "a step the game no longer has is passed over on a load: %s" % [steps.done_ids()])
	steps.free()
	steps = await _new_steps(saved)
	# The card's ✕ hides the steps for this colony and leaves the setting alone. Settings does not bring them back
	# there; a load of the colony as it was saved before the ✕ does, and a new world starts with the card.
	steps.hide_steps()
	_expect(settings.value("first_steps") == "on", "the card's ✕ leaves the setting alone")
	_expect(not steps.is_active() and not steps.view().get("visible", false) and steps.serialize_state().closed, "and hides the card for this colony")
	settings.set_value("first_steps", "off")
	settings.set_value("first_steps", "on")
	_expect(not steps.is_active(), "a card hidden in a colony stays hidden there, whatever the setting is set to")
	var hidden: Dictionary = JSON.parse_string(JSON.stringify(steps.serialize_state()))
	steps.free()
	steps = await _new_steps(hidden)
	_expect(not steps.is_active() and not steps.view().get("visible", false), "a colony saved with its card hidden loads with it hidden")
	steps.free()
	steps = await _new_steps(saved)
	_expect(steps.is_active() and steps.view().count == "2 of 8", "the same colony as it was saved before the ✕ loads with its card: %s" % [steps.view().get("count")])
	steps.free()
	steps = await _new_steps()
	_expect(steps.is_active() and steps.view().title == "First steps" and steps.view().steps[1].current and not steps.serialize_state().closed,
		"a new world starts with the card, from its first chapter, after another colony hid its own: %s" % [steps.view().get("title")])
	# The setting means never: set to Hide, no colony shows the card, a new world's or a loaded one's.
	settings.set_value("first_steps", "off")
	_expect(not steps.is_active() and not steps.view().get("visible", false), "with First steps set to Hide a new world shows no card")
	steps.free()
	steps = await _new_steps(saved)
	_expect(not steps.is_active(), "nor does a colony loaded while it is set to Hide")
	settings.set_value("first_steps", "on")
	_expect(steps.is_active() and steps.view().visible and steps.view().count == "2 of 8", "set to Show again, the colony's card is where the colony left it: %s" % [steps.view().get("count")])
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
	# The last step ends the chapter: its line, the card's finish, then the next chapter.
	var rest := []
	for step: Dictionary in Rules.steps_of(data.steps, data.chapters, "camp"):
		if step.id != "dig": rest.append(step.id)
	steps.free()
	steps = await _new_steps({"done": rest, "closed": false})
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
	steps.free()
	steps = await _new_steps({"done": kept, "closed": false})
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
	_expect(not steps.is_active() and not steps.view().get("visible", false), "after the last chapter the card goes")
	_expect(settings.value("first_steps") == "on" and not steps.serialize_state().closed, "and finishing it leaves the setting alone: the colony is done, and nothing is switched off")
	# A colony that finished its card loads with nothing to show, and a new world starts the card again.
	var finished: Dictionary = JSON.parse_string(JSON.stringify(steps.serialize_state()))
	steps.free()
	steps = await _new_steps(finished)
	_expect(not steps.is_active(), "a colony that was done when it was saved shows nothing after a load")
	steps.free()
	steps = await _new_steps()
	_expect(steps.is_active() and steps.view().title == "First steps" and steps.view().steps[1].current,
		"a new world starts with the card, from its first chapter, after another colony finished its own: %s" % [steps.view().get("title")])


# ── The card on three screens ────────────────────────────────────────────────

func _test_sizes() -> void:
	var settings: Node = root.get_node("VideoSettings")
	settings.set_value("first_steps", "on")
	steps.free()
	steps = await _new_steps()
	for chapter in range(2):
		if chapter == 1:   # the second chapter's card: the first one's steps kept, its own words longer
			var camp_ids := []
			for step: Dictionary in Rules.steps_of(data.steps, data.chapters, "camp"): camp_ids.append(step.id)
			steps.free()
			steps = await _new_steps({"done": camp_ids, "closed": false})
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
			# While the card shows, the dock's buttons are named under their pictures and the dock is taller by that
			# line; the card keeps the windows' gap over it. With the card gone (Settings' Hide) the dock is as it was.
			var where := "chapter %d at %s" % [chapter + 1, screen]
			_expect_dock(true, screen, where)
			_expect(card.get_global_rect().end.y <= dock_top - 8.0, "%s: the card stands clear of the named dock: %s, the dock at %d" % [where, card.get_global_rect(), dock_top])
			var ringed: Control = steps._ring.get("_target")
			_expect(steps._ring.visible and is_instance_valid(ringed) and ringed.get_parent() == dock._dock_row and ringed.ring_rect().encloses(ringed.name_rect()) and ringed.ring_rect().size.y > ringed.size.y,
				"%s: the ring goes round the button to press and its name: %s" % [where, ringed])
			# A real click on a name presses its button: Orders opens, and a second click closes it.
			var orders: Control = dock._button_by_target.orders
			_click(orders.name_rect().get_center())
			await _settle()
			var opened: bool = dock._orders.is_open("orders")
			_click(orders.name_rect().get_center())
			await _settle()
			_expect(opened and not dock._orders.is_open("orders"), "%s: a click on Orders' name opens Orders, and another closes it" % where)
			settings.set_value("first_steps", "off")
			await _settle()
			_expect(not card.visible, "%s: set to Hide, the card goes" % where)
			_expect_dock(false, screen, where)
			settings.set_value("first_steps", "on")
			await _settle()
			_expect(card.visible and is_equal_approx(dock._dock_panel.get_global_rect().position.y, dock_top), "%s: set to Show, the card and the names are back: the dock at %d, was %d" % [where, dock._dock_panel.get_global_rect().position.y, dock_top])
	root.size = Vector2i(2560, 1440)
	steps._fold()
	await _settle()
	var folded_height: float = steps._card.size.y
	steps._fold()
	await _settle()
	_expect(folded_height < steps._card.size.y, "folded, the card shrinks to its header and the step to do")
	# The card leaves with its world: the names go with it, and the dock is as it was.
	steps.free()
	await _settle()
	_expect_dock(false, Vector2i(2560, 1440), "the card gone with its world")
	steps = await _new_steps()
	await _test_every_card()


## Every step as the one to do, with each thing its card can say (its `how`, and each of its `hows` with the
## pictures its point shows), at the three screens: the card stands on the screen and clear of the dock, which is
## at its tallest while the card shows; and from 1280×720 up it stands clear of the Orders shelf too, which opens
## under it and holds the tile the card says to press (at 960×540 there is not the room for both). The card draws
## the view it is handed, so each is handed to it here, built as FirstSteps builds it.
func _test_every_card() -> void:
	var point: GDScript = load("res://scripts/components/GuidePoint.gd")
	var card: Control = steps._card
	var base: Dictionary = steps.view().duplicate(true)
	for screen: Vector2i in [Vector2i(2560, 1440), Vector2i(1280, 720), Vector2i(960, 540)]:
		root.size = screen
		await _settle()
		dock._orders.set_open(true, "orders")
		await _settle()
		var shelf: Rect2 = dock._orders.shelf_rect()
		dock._orders.set_open(false)
		_expect(card.visible and shelf.has_area() and is_equal_approx(shelf.end.y, dock._dock_panel.get_global_rect().position.y - 8.0),
			"at %s the Orders shelf stands on the named dock: %s over %s" % [screen, shelf, dock._dock_panel.get_global_rect()])
		for chapter: Dictionary in data.chapters:
			var chapter_steps: Array = Rules.steps_of(data.steps, data.chapters, String(chapter.id))
			for index in chapter_steps.size():
				var step: Dictionary = chapter_steps[index]
				var spots: Array = step.get("points", [])
				for spot: Dictionary in spots if not spots.is_empty() else [{}]:
					var rows: Array = []
					for other in chapter_steps.size():
						var row := {"id": String(chapter_steps[other].id), "line": String(chapter_steps[other].line), "done": other < index, "current": other == index}
						if other == index:
							row.how = String(step.hows[spot.how]) if spot.has("how") else String(step.how)
							row.pictures = point.pictures(spot)
							row.can_show = not String(step.get("show", "")).is_empty()
						rows.append(row)
					var view := base.duplicate(true)
					view.merge({"title": chapter.title, "count": "%d of %d" % [index, chapter_steps.size()], "folded": false, "finished": false, "steps": rows}, true)
					card.show_view(view)
					await _settle()
					var rect: Rect2 = card.get_global_rect()
					var dock_top: float = dock._dock_panel.get_global_rect().position.y
					_expect(card.visible and rect.position.y >= 0.0 and rect.end.y <= dock_top - 8.0,
						"at %s the card for '%s', saying '%s', is on screen and clear of the named dock: %s, the dock at %d" % [screen, step.line, String(rows[index].how).left(28), rect, dock_top])
					_expect(screen.x < 1200 or rect.end.y <= shelf.position.y,
						"at %s the card for '%s', saying '%s', is clear of the Orders shelf: %s, the shelf %s" % [screen, step.line, String(rows[index].how).left(28), rect, shelf])
	root.size = Vector2i(2560, 1440)
	card.show_view(steps.view())
	await _settle()


## The dock's row (doc 23, "Names under the pictures"). With the card (`named`), every button shown is named under
## its picture by its own name: whole, on one line in the type scale's small step, centred under its tile, inside
## the dock and clear of the name before it; the name takes the pointer as the tile does, and the dock is taller by
## that line. Without the card no button is named, each is its tile alone, and the dock is its own height. Its foot
## stays where it is either way.
func _expect_dock(named: bool, screen: Vector2i, where: String) -> void:
	var slab: Rect2 = dock._dock_panel.get_global_rect()
	var plain: StyleBox = UITheme.dock_panel_style()
	var own := {}   # the dock's own buttons, each with the name dock.json gives it
	for item: Dictionary in root.get_node("UIRegistry").get_dock_items(): own[dock._button_by_target[String(item.target)]] = String(item.label)
	var step: int = (UITheme.TYPE_MEDIUM if screen.x >= 1200 else UITheme.TYPE_SMALL).small
	var tile := 0.0
	var room := 0.0
	var last := Rect2()
	var names: Array[String] = []
	for button: Node in dock._dock_row.get_children():
		if not button is Button or not button.visible: continue
		tile = button.size.y
		var label: Label = button.get_node_or_null("Name")
		var tile_rect: Rect2 = button.get_global_rect()
		var under := Vector2(button.size.x * 0.5, button.size.y + 6.0)   # a point under the tile, where a name stands
		if not named:
			_expect((label == null or not label.visible) and button.name_room() == 0.0 and button.ring_rect() == tile_rect and not button._has_point(under),
				"%s, without the card: %s has no name and is its tile alone" % [where, button.name])
			continue
		if label == null or not label.visible:
			_expect(false, "%s: %s has its name under it" % [where, button.name])
			continue
		var rect: Rect2 = button.name_rect()
		var font: Font = label.get_theme_font("font")
		var size: int = label.get_theme_font_size("font_size")
		var words: Vector2 = font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
		names.append(label.text)
		_expect(label.text == button.caption and (not own.has(button) or label.text == own[button]), "%s: %s is named by its own name: %s" % [where, button.name, label.text])
		_expect(size == step and font == UITheme.display_font() and not label.clip_text and label.autowrap_mode == TextServer.AUTOWRAP_OFF and label.get_line_count() == 1
			and rect.size.x >= words.x - 0.5 and rect.size.y >= words.y - 0.5,
			"%s: %s is whole, on one line in the small step: the label %s, the words %s at %d" % [where, label.text, rect.size, words, size])
		_expect(absf(rect.get_center().x - tile_rect.get_center().x) <= 1.0 and rect.position.y >= tile_rect.end.y and slab.encloses(rect),
			"%s: %s is centred under its picture, inside the dock: %s under %s in %s" % [where, label.text, rect, tile_rect, slab])
		_expect(not last.has_area() or rect.position.x - last.end.x >= 4.0, "%s: %s stands clear of the name before it: %s after %s" % [where, label.text, rect, last])
		_expect(button._has_point(under) and button.ring_rect().encloses(rect) and button.ring_rect().encloses(tile_rect),
			"%s: %s takes the pointer on its name, and the ring's rect holds both: %s" % [where, label.text, button.ring_rect()])
		room = button.name_room()
		last = rect
	if named: _expect(names.size() > own.size() and own.size() >= 10 and room > 0.0, "%s: the dock's own buttons and the views after them are named: %s" % [where, names])
	_expect(is_equal_approx(slab.size.y, tile + plain.content_margin_top + plain.content_margin_bottom + room) and is_equal_approx(slab.end.y, screen.y - dock.DOCK_BOTTOM_MARGIN),
		"%s, %s: the dock is its tiles and %d for names tall, and its foot stays: %s, tiles of %d" % [where, "named" if named else "not named", room, slab, tile])


func _click(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		root.push_input(event, true)


func _settle() -> void:
	for frame in range(6): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
