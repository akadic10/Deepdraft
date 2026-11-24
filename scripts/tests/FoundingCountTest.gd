extends SceneTree

## How a settlement begins (doc 320): the world opens in spring, two hours after sunrise, and the
## flag brings founding.json's number of Workers, not the DEV spawn's squad of five. The chain is
## real: the flag controller founds, the real DwarfDirector spawns, and Events says how many came.
## The DEV spawn (`spawn_squad_at` with no count) still spawns `squad_size`, and a count asks for
## exactly that many. Only the furniture is a stand-in.
const CELL := Vector3i(40, 20, 40)
var failures: Array[String] = []
var scene: Node3D
var director: Node
var flag: Node
var events: Node


class FurnitureProbe extends Node:
	signal furniture_installed(key: String, cell: Vector3i)
	func install_now(key: String, cell: Vector3i, _yaw: int) -> void: furniture_installed.emit(key, cell)
	func get_catalog_location(_key: String) -> Dictionary: return {}


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(60).timeout.connect(func(): push_error("FoundingCountTest timed out"); quit(1))
	await process_frame
	events = root.get_node("EventLog")
	root.get_node("SaveManager").set_process(false)
	root.get_node("TaskManager").set_process(false)
	events.set_process(false)
	events.clear_runtime_state()
	_test_calendar()
	_build()
	await _settle()
	await _test_founding()
	await _test_dev_spawn()
	root.get_node("TaskManager").reset_runtime_state()
	root.remove_child(scene)
	scene.free()
	events.clear_runtime_state()
	for failure in failures: push_error(failure)
	print("FOUNDING_COUNT_OK" if failures.is_empty() else "FOUNDING_COUNT_FAIL")
	quit(0 if failures.is_empty() else 1)


## A new world is in spring, day 1 of year 1, in daylight two hours after the equinox sunrise.
func _test_calendar() -> void:
	var clock: Node = root.get_node("WorldClock")
	clock.reset_for_new_game()
	clock.set_paused(true)
	_expect(clock.season == "spring" and clock.day == 1 and clock.year == 1, "a new world starts in spring, day 1 of year 1: %s %d" % [clock.season, clock.day])
	var sunrise: float = float(clock.get_event_times().get("midday", 14.0)) - clock.daylight_hours(clock.day_of_year()) * 0.5
	_expect(is_equal_approx(clock.hour - sunrise, 2.0) and not clock.is_night(),
		"it starts in daylight, two hours after sunrise: %.1f against sunrise %.1f" % [clock.hour, sunrise])


func _build() -> void:
	var generator: Node = root.get_node("WorldGenerator")
	generator._maps_ready = true
	generator.world_seed = 1234
	generator.heightmap.resize(1024 * 1024)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(1024 * 1024)
	generator.waterline_map.fill(-1)
	generator._cache_block_ids()
	scene = Node3D.new()
	root.add_child(scene)
	current_scene = scene
	var furniture := FurnitureProbe.new()
	furniture.add_to_group("furniture_controller")
	scene.add_child(furniture)
	director = load("res://scripts/entities/DwarfDirector.gd").new()
	director.name = "Dwarves"
	scene.add_child(director)
	flag = load("res://scripts/systems/FlagPlacementController.gd").new()
	flag.dwarf_director_path = NodePath("../Dwarves")
	scene.add_child(flag)
	flag.set_process(false)


## Founding brings founding.json's number, whatever the DEV squad's size is, and Events says so.
func _test_founding() -> void:
	var founding: int = flag.founding_dwarves()
	_expect(founding >= 1, "founding.json says how many dwarves arrive with the flag: %d" % founding)
	director.squad_size = founding + 2   # a squad that is not the founding's, so a mix-up shows
	flag._place_flag(CELL)
	await _settle()
	var roster: Array = director.get_roster()
	_expect(flag.is_founded() and roster.size() == founding,
		"the flag brings exactly founding.json's %d dwarves, not the squad's %d: %d came" % [founding, director.squad_size, roster.size()])
	_expect(root.get_node("TaskManager").get_agents().size() == founding, "every one of them is registered for work")
	var entry: Dictionary = events.entries()[0] if not events.entries().is_empty() else {}
	_expect(entry.get("line", "") == "founded_with" and entry.get("fields", {}).get("count", -1) == founding,
		"Events says how many arrived with the flag: %s" % entry.get("fields", {}))


## The DEV spawn still brings a squad of `squad_size`, and a count asks for exactly that many.
func _test_dev_spawn() -> void:
	var before: int = director.get_roster().size()
	var spawned: int = director.spawn_squad_at(300, 300)
	_expect(spawned == director.squad_size and director.get_roster().size() == before + director.squad_size,
		"a spawn with no count is the DEV squad: %d of %d" % [spawned, director.squad_size])
	before = director.get_roster().size()
	spawned = director.spawn_squad_at(500, 500, 2)
	_expect(spawned == 2 and director.get_roster().size() == before + 2, "a spawn with a count brings exactly that many: %d" % spawned)


func _settle() -> void:
	for frame in range(6): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
