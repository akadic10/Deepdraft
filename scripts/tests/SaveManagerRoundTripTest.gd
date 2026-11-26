extends SceneTree

## Headless integration regression for validated save replacement and backup
## recovery. Run from the project root:
##
## godot --headless --path . --script res://scripts/tests/SaveManagerRoundTripTest.gd

const TEST_DIRECTORY := "user://save_manager_round_trip_test"
const TEST_PRIMARY := TEST_DIRECTORY + "/quicksave.json"
const TEST_BACKUP := TEST_DIRECTORY + "/quicksave.backup.json"
const TEST_TEMP := TEST_DIRECTORY + "/quicksave.tmp.json"
const TEST_BACKUP_STAGE := TEST_DIRECTORY + "/quicksave.backup.tmp.json"
const TEST_AUTOSAVE := TEST_DIRECTORY + "/autosave.json"
const TEST_AUTOSAVE_BACKUP := TEST_DIRECTORY + "/autosave.backup.json"
const TEST_AUTOSAVE_TEMP := TEST_DIRECTORY + "/autosave.tmp.json"
const TEST_AUTOSAVE_BACKUP_STAGE := TEST_DIRECTORY + "/autosave.backup.tmp.json"
## A dwarf's stats (doc 41 "Stats"): 18 in all, each a step from 1 to 5.
const STATS := {"base:stat:strength": 4, "base:stat:agility": 2, "base:stat:toughness": 4,
	"base:stat:wits": 3, "base:stat:wisdom": 3, "base:stat:charisma": 2}
const TEST_NAMED := TEST_DIRECTORY + "/named"
const NAMED_ID := "named_before_the_flood"
const WORLD_TIMEOUT_MSEC := 90000
const LOAD_TIMEOUT_MSEC := 90000
const OWNER_GROUP := "save_state_owner"
## The guide's sections (doc 23, "First steps" and "Tips"), the only ones a save may lack.
const GUIDE_SECTIONS := ["first_steps", "tips"]

var _load_completed := false
var _load_succeeded := false
var _load_used_backup := false
var _save_manager: Node = null
var _world_generator: Node = null
var _world_clock: Node = null
## Full scene-owner snapshot captured right after the colony state is built.
## Every load is deep-diffed against it (content equality, not section sizes —
## a stockpile losing its stacks or a ghost losing its yaw used to pass).
var _content_reference: Dictionary = {}
var _terrain_reference: String = ""
var _fixture_origin: Vector2i
var _weather_reference: Dictionary = {}
var _weather_future: Array[String] = []
var _settlement_reference: Dictionary = {}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_save_manager = root.get_node_or_null("SaveManager")
	_world_generator = root.get_node_or_null("WorldGenerator")
	_world_clock = root.get_node_or_null("WorldClock")
	if _save_manager == null or _world_generator == null or _world_clock == null:
		_fail("required autoloads are unavailable")
		return
	_cleanup_test_storage()
	if not bool(_save_manager.call("configure_storage_for_testing", TEST_DIRECTORY)):
		_fail("could not isolate test storage")
		return

	# Use a reproducible world with known flora and wildlife arrival corridors.
	node_added.connect(func(node: Node):
		if node.name == "Renderer" and node.get_script() != null: node.set("world_seed", 1234))
	var scene_error := change_scene_to_file("res://scenes/main/debug_world.tscn")
	if scene_error != OK:
		_fail("could not load debug_world.tscn (%s)" % error_string(scene_error))
		return
	await process_frame
	await process_frame
	if not await _wait_for_world_ready(WORLD_TIMEOUT_MSEC):
		_fail("world generation timed out")
		return
	# Script-launched fixtures can miss the autoload's initial deferred bind.
	# Keep the real sky driver active before the very first menu load too.
	root.get_node("SkyController").rebind_to_current_scene()

	var expected_seed := int(_world_generator.get("world_seed"))
	# An untouched world is usable even before settlement: empty collections
	# are legitimate, but missing owners or malformed fields are not.
	var fresh_error := String(_validate_fixture(_save_manager.call("_build_snapshot")))
	if not fresh_error.is_empty():
		_fail("fresh world rejected: %s" % fresh_error)
		return
	_terrain_reference = _terrain_fingerprint()
	if not _choose_fixture_origin():
		_fail("could not find natural ground for the save fixture")
		return
	var setup_error := _build_nonempty_colony_state()
	if not setup_error.is_empty():
		_fail(setup_error)
		return
	# Founding names the settlement after the world's first suggestion.
	var flag := _owner("settlement_flag")
	_settlement_reference = {"name": flag.settlement_name, "founded_day": flag.founded_day}
	if flag.settlement_name != flag.suggestion(0) or flag.founded_day < 0:
		_fail("founding did not name the settlement or record its day")
		return
	_content_reference = _collect_scene_state()
	# Save non-initial finite volumes, a paused source and a real solid dam.
	var water := root.get_node("WaterManager")
	water.dev_toggle_dam()
	for _i in 50: water.step(0.1)
	water.source_enabled = false
	water.extract(_world_generator.river_layout.outlet,2.345678)
	_content_reference = _collect_scene_state()
	_weather_reference = root.get_node("WeatherManager").serialize_state()
	_weather_future = _weather_forecast()
	var validation_error := _verify_snapshot_validation()
	if not validation_error.is_empty():
		_fail(validation_error)
		return

	# Advancing the timer by one interval must write only the independent
	# autosave slot and must not mutate authoritative scene state.
	var scene_before_autosave := JSON.stringify(_collect_scene_state())
	_autosave_interval()
	if not await _wait_for_save(): _fail("autosave completion failed"); return
	if not FileAccess.file_exists(TEST_AUTOSAVE):
		_fail("five-minute timer did not create an autosave")
		return
	if FileAccess.file_exists(TEST_PRIMARY):
		_fail("autosave overwrote or created the manual quick-save slot")
		return
	var autosave_result: Dictionary = _save_manager.call("_read_snapshot", TEST_AUTOSAVE)
	if not bool(autosave_result.get("ok", false)):
		_fail("autosave did not validate")
		return
	_autosave_interval()
	if not await _wait_for_save(): _fail("autosave completion failed"); return
	if not FileAccess.file_exists(TEST_AUTOSAVE_BACKUP):
		_fail("second autosave did not rotate the previous autosave to backup")
		return
	if scene_before_autosave != JSON.stringify(_collect_scene_state()):
		_fail("autosaving mutated authoritative scene state")
		return

	var scene_before := JSON.stringify(_collect_scene_state())
	if not bool(_save_manager.call("request_save")):
		_fail("first validated save failed")
		return
	if not await _wait_for_save(): _fail("manual save completion failed"); return
	var scene_after := JSON.stringify(_collect_scene_state())
	if String(_save_manager.call("save_slots")[0].colony) != _settlement_reference.name:
		_fail("the Load list does not read the settlement's name from the top of the save")
		return
	if scene_before != scene_after:
		_fail("saving mutated authoritative scene state — %s" % _deep_diff(JSON.parse_string(scene_before), JSON.parse_string(scene_after), "scene"))
		return
	# Save as… keeps the same moment under a name, beside the two slots.
	var named_error: String = await _verify_named_save(expected_seed)
	if not named_error.is_empty():
		_fail(named_error)
		return

	# The second save must rotate the first valid snapshot to the backup.
	_world_clock.call("restore_state", {
		"day": 9,
		"season": "winter",
		"year": 4,
		"hour": 18.5,
		"speed": 3.0,
		"paused": true,
	})
	if not bool(_save_manager.call("request_save")):
		_fail("second save/backup rotation failed")
		return
	if not await _wait_for_save(): _fail("manual backup save failed"); return
	if not FileAccess.file_exists(TEST_BACKUP):
		_fail("validated backup was not created")
		return

	# The autosave must be independently loadable and must not use the manual
	# primary or backup created above.
	# Furniture added after the save must leave no stale light-blocking doors
	# or heat/light registrations when an earlier world is restored.
	var later_furniture := _owner("furniture")
	for pair in [["base:furniture:door_2", 36], ["base:furniture:campfire", 38]]:
		later_furniture.call("_install", pair[0], later_furniture.call("get_defs")[pair[0]], _surface_cell(pair[1], 0), 0)
	_load_completed = false
	_load_succeeded = false
	_load_used_backup = false
	_save_manager.connect("load_finished", _on_load_finished, CONNECT_ONE_SHOT)
	if not _load_through_menu("load_autosave"):
		_fail("autosave load did not start")
		return
	if not await _wait_for_load(LOAD_TIMEOUT_MSEC):
		_fail("autosave load timed out")
		return
	if not _load_succeeded or _load_used_backup:
		_fail("autosave did not load from its independent primary slot")
		return
	var autosave_verification_error := _verify_restored_state(expected_seed)
	if not autosave_verification_error.is_empty():
		_fail("autosave: %s" % autosave_verification_error)
		return
	var autosave_content_diff := _deep_diff(_content_reference, _collect_scene_state(), "scene")
	if not autosave_content_diff.is_empty():
		_fail("autosave content did not round-trip — %s" % autosave_content_diff)
		return
	var named_load_error: String = await _verify_named_load(expected_seed)
	if not named_load_error.is_empty():
		_fail(named_load_error)
		return

	# Fault injection goes through SaveFileStore, the sole save-file I/O owner.
	var corrupt_error := String(_write_fixture(TEST_PRIMARY, "{invalid json"))
	if not corrupt_error.is_empty():
		_fail("could not inject a corrupt primary: %s" % corrupt_error)
		return

	_load_completed = false
	_load_succeeded = false
	_load_used_backup = false
	_save_manager.connect("load_finished", _on_load_finished, CONNECT_ONE_SHOT)
	if not _load_through_menu("load_game"):
		_fail("backup load did not start")
		return
	if not await _wait_for_load(LOAD_TIMEOUT_MSEC):
		_fail("backup load timed out")
		return
	if not _load_succeeded or not _load_used_backup:
		_fail("load did not complete through the backup path")
		return

	var verification_error := _verify_restored_state(expected_seed)
	if not verification_error.is_empty():
		_fail(verification_error)
		return
	var backup_content_diff := _deep_diff(_content_reference, _collect_scene_state(), "scene")
	if not backup_content_diff.is_empty():
		_fail("backup-load content did not round-trip — %s" % backup_content_diff)
		return

	var repaired_primary: Dictionary = _save_manager.call("_read_snapshot", TEST_PRIMARY)
	if not bool(repaired_primary.get("ok", false)):
		_fail("backup load did not repair the primary slot")
		return
	var structural_error := await _verify_structural_recovery(expected_seed)
	if not structural_error.is_empty():
		_fail(structural_error)
		return

	var worker_error: String = await preload("res://scripts/tests/SaveWorkerChecks.gd").run(self,_save_manager)
	if not worker_error.is_empty():
		_fail(worker_error)
		return
	var inflight_error := _run_inflight_carried_case()
	if not inflight_error.is_empty():
		_fail(inflight_error)
		return
	var rejection_error := _verify_rejected_load_preserves_world()
	if not rejection_error.is_empty():
		_fail(rejection_error)
		return
	var slot_delete_error := _verify_slot_delete()
	if not slot_delete_error.is_empty():
		_fail(slot_delete_error)
		return

	print("SAVE_MANAGER_ROUND_TRIP_OK")
	_cleanup_and_quit(0)


func _verify_snapshot_validation() -> String:
	var valid: Dictionary = _save_manager.call("_build_snapshot")
	# Exercise JSON's numeric representation, not only in-memory integers.
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(valid))
	var error := String(_validate_fixture(parsed))
	if not error.is_empty(): return "complete snapshot rejected: %s" % error
	var cases: Array[Dictionary] = []
	var empty_scene := parsed.duplicate(true)
	empty_scene.scene = {}
	cases.append({"name": "empty scene", "snapshot": empty_scene})
	for field: String in ["schema_version", "project", "saved_at_utc", "world_seed", "colony_name", "clock", "weather", "scene"]:
		var missing := parsed.duplicate(true)
		missing.erase(field)
		cases.append({"name": "missing " + field, "snapshot": missing})
	# A save from before the guide was kept with the colony has neither of its sections, and still loads (owner,
	# 2026-11-26); every other section missing is data loss.
	var before_guide := parsed.duplicate(true)
	for section: String in GUIDE_SECTIONS:
		if not before_guide.scene.erase(section): return "the guide's section %s is not saved" % section
	error = String(_validate_fixture(before_guide))
	if not error.is_empty(): return "a save from before the guide was kept with the colony is rejected: %s" % error
	for section: String in parsed.scene:
		var missing := parsed.duplicate(true)
		missing.scene.erase(section)
		if not section in GUIDE_SECTIONS: cases.append({"name": "missing scene." + section, "snapshot": missing})
		for invalid in [null, [], "invalid", false, 12, {}]:
			var malformed := parsed.duplicate(true)
			malformed.scene[section] = invalid
			cases.append({"name": "malformed scene." + section, "snapshot": malformed})
	var journal_line := {"day": 1, "topic": "chilly", "tone": "complaint", "dwarves": [9], "speaker": 9, "name": "Urist", "fields": {}}
	for change in [
		[["scene","journal","lines"],[journal_line.merged({"topic": "no_such_thought"}, true)]],
		[["scene","journal","lines"],[journal_line.merged({"fields": {"taste": "base:material:pine"}}, true)]],
		[["scene","journal","lines"],[journal_line.merged({"fields": {"taste": "base:material:pine", "feeling": "adores"}}, true)]],
		[["scene","journal","lines"],[journal_line.merged({"tone": "boast"}, true)]],
		[["scene","journal","lines"],[journal_line.merged({"dwarves": [7]}, true)]],
		[["scene","journal","lines"],[journal_line, journal_line]],
		[["scene","journal","lines"],[journal_line.merged({"day": -1}, true)]],
		[["scene","journal","lines",0,"dwarves"],["9"]],
		[["scene","settlement_flag","name"],"X"],
		[["scene","settlement_flag","name"],"Brun\"hald"],
		[["scene","settlement_flag","founded_day"],"1"],
		[["scene","settlement_flag","founded_day"],-2],
		[["colony_name"],12],
		[["scene","construction","orders",0,"kind"],"unknown_kind"],
		[["scene","events","next_id"],0],
		[["scene","events","entries",0,"kind"],"rumour"],
		[["scene","events","entries",0,"id"],999999],
		[["scene","events","entries",0,"line"],"no_such_line"],
		[["scene","events","entries",0,"fields"],"Cavern discovered. Bring light to explore it."],
		[["scene","events","entries",0,"fields"],{"item": "base:item:no_such_food"}],
		[["scene","terrain","edits",0,"block"],"base:terrain:unknown"],
		[["scene","construction","orders",0,"materials"],{"base:item:rough_stone":{"":2}}],
		[["scene","construction","orders",0,"materials"],{"base:item:rough_stone":{"":-1}}],
		[["scene","construction","orders",0,"materials"],{"base:item:rough_stone":{"unknown_material":1}}],
		[["scene","construction","orders",0,"materials"],{"base:item:unknown":{"":1}}],
		[["scene","construction","orders",0,"total_blocks"],0],
		[["scene","construction","orders",0,"cells",0,"kind"],"unknown_kind"],
		[["scene","construction","orders",0,"totals"],{"base:item:unknown":1}],
		[["scene","construction","orders",0,"name"],12],
		[["scene","water","flow","cells"],[{"cell":[10,18,10],"units":-1}]],
		[["scene","water","flow","cells"],[{"cell":[10,18,10],"units":1.5}]],
		[["scene","water","flow","cells"],[{"cell":[1024,18,10],"units":100}]],
		[["scene","water","flow","active"],[[10,-1,10]]],
		[["scene","water","accumulator_usec"],-1],
		[["scene","water","layout_version"],preload("res://scripts/components/RiverLayout.gd").VERSION-1],
		[["scene","water","stones","wet","disallowed"],"true"],
		[["scene","water","stones","wet","kind"],"unknown"],
		[["scene","water","stones","wet","placed"],false],
		[["scene","water","next_stone_id"],0],
		[["scene","water","stones"],{}],
		[["scene"], {}], [["scene"], []], [["clock"], {}], [["weather"], {}],
		[["world_seed"], "123"], [["world_seed"], true], [["world_seed"], 1.5],
		[["schema_version"], "1"], [["schema_version"], 1.5], [["schema_version"], true],
		[["schema_version"], int(parsed.schema_version) - 1],
		[["scene","construction","orders",0,"total_blocks"],"1"],
		[["scene","furniture","installed",0,"material_id"],"base:material:unknown"],
		[["scene","furniture","ghosts",0,"required_material_id"],"base:material:unknown"],
		[["scene","stockpiles","zones",0,"storage_filter","tags"],"stockpile_seed"],
		[["scene","dwarves","roster",0,"food","last_dining"],"banquet"],
		[["clock", "paused"], "false"], [["clock", "hour"], []],
		[["clock", "day"], 0], [["clock", "season"], ""],
		[["weather", "rng_state"], 1234], [["weather", "rng_state"], "9223372036854775808"],
		[["scene", "items", "loose"], {}], [["scene", "items", "loose"], [null]],
		[["scene", "items", "loose"], [{}]],
		[["scene", "items", "loose", 0, "position"], [1, "2", 3]],
		[["scene", "items", "loose", 0, "count"], false],
		[["scene", "items", "loose", 0, "disallowed"], "false"],
		[["scene", "dwarves", "roster"], {}], [["scene", "dwarves", "roster"], ["dwarf"]],
		[["scene", "dwarves", "roster", 0, "mood", "bedroom_memory_hours"], -1.0],
		[["scene", "dwarves", "roster", 0, "mood", "personal_sleep_hours"], "many"],
		[["scene", "dwarves", "roster", 0, "mood", "cold_memory_hours"], -1.0],
		[["scene", "dwarves", "roster", 0, "mood", "hot_sleep_hours"], "many"],
		[["scene", "dwarves", "roster", 0, "mood", "recreation_memory_hours"], -1.0],
		[["scene", "dwarves", "roster", 0, "mood", "recreation_retry_hours"], "many"],
		[["scene", "dwarves", "roster", 0, "mood", "solo_recreation_memory_hours"], -1.0],
		[["scene", "dwarves", "roster", 0, "mood", "solo_recreation_memory_hours"], "many"],
		[["scene", "dwarves", "roster", 0, "mood", "pet_hours"], "many"],
		[["scene", "dwarves", "roster", 0, "mood", "pet_bonus"], []],
		[["scene", "dwarves", "roster", 0, "mood", "pet_with"], 3],
		[["scene", "dwarves", "roster", 0, "mood", "pet_retry_hours"], "soon"],
		[["scene", "dwarves", "roster", 0, "mood", "cat_sleep_hours"], "many"],
		[["scene", "dwarves", "roster", 0, "mood", "cat_sleep_with"], 3],
		[["scene", "dwarves", "roster", 0, "mood", "ate_room"], "lovely"],
		[["scene", "dwarves", "roster", 0, "mood", "ate_room_hours"], -1.0],
		[["scene", "dwarves", "roster", 0, "mood", "played_room"], 3],
		[["scene", "dwarves", "roster", 0, "mood", "ate_room_taste"], "base:material:pine"],
		[["scene", "dwarves", "roster", 0, "tastes", "base:furniture:no_such_piece"], "love"],
		[["scene", "dwarves", "roster", 0, "tastes", "base:furniture:bench"], "adore"],
		[["scene", "dwarves", "roster", 0, "found_tastes"], ["base:furniture:dining_table"]],
		[["scene", "dwarves", "roster", 0, "stats"], {"base:stat:strength": 3}],
		[["scene", "dwarves", "roster", 0, "stats", "base:stat:luck"], 3],
		[["scene", "dwarves", "roster", 0, "stats", "base:stat:strength"], 6],
		[["scene", "dwarves", "roster", 0, "stats", "base:stat:wits"], 0],
		[["scene", "dwarves", "roster", 0, "stats", "base:stat:wits"], "clever"],
		[["scene", "dwarves", "roster", 0, "health"], 0.5],
		[["scene", "dwarves", "roster", 0, "health"], "hurt"],
		[["scene", "furniture", "installed", 0, "assigned_dwarf_id"], 999999],
		[["scene", "furniture", "installed", 0, "assigned_dwarf_id"], 0],
		[["scene","furniture","moves","next_id"],1],
		[["scene","furniture","moves","records"],{}],
		[["scene","furniture","moves","records","furniture_move:1","installed_id"],999999],
		[["scene","furniture","moves","records","furniture_move:2","installed_id"],401],
		[["scene","furniture","ghosts",0,"move_id"],"furniture_move:999"],
		[["scene", "exploration", "cells"], [[1, 2]]],
		[["scene", "exploration", "cells"], [[1, 2.5, 3]]],
		[["scene", "wildlife", "rabbits"], [{}]],
		[["scene", "wildlife", "ducks"], [{}]],
		[["scene", "wildlife", "duck_initialized"], "true"],
		[["scene", "wildlife", "cats"], [{}]],
		[["scene", "wildlife", "cats", 0, "pet", "name"], "X1"],
		[["scene", "wildlife", "cats", 0, "pet", "look"], ""],
		[["scene", "wildlife", "cats", 0, "pet", "look"], 2],
		[["scene", "wildlife", "cats", 0, "pet"], {}],
		[["scene", "wildlife", "cats", 0, "activity"], "Napping"],
		[["scene", "wildlife", "cats", 0, "pet", "bonds"], "many"],
		[["scene", "wildlife", "cats", 0, "pet", "bonds", 0, "points"], "lots"],
		[["scene", "wildlife", "cats", 0, "pet", "bonds", 0, "points"], -5],
		[["scene", "wildlife", "cats", 0, "pet", "bonds", 0, "dwarf"], -1],
		[["scene", "wildlife", "cats", 0, "pet", "bonds", 0], {}],
		[["scene", "world_events", "schedules"], []],
		[["scene", "camera", "target_position"], [1, 2]],
		[["scene", "slice", "active"], 1],
		[["scene", "first_steps", "done"], "plant_flag"],
		[["scene", "first_steps", "done"], [""]],
		[["scene", "first_steps", "closed"], "true"],
		[["scene", "tips", "seen"], [7]],
	]:
		var malformed := parsed.duplicate(true)
		var target: Variant = malformed
		var path: Array = change[0]
		for index in range(path.size() - 1): target = target[path[index]]
		target[path.back()] = change[1]
		cases.append({"name": str(path), "snapshot": malformed})
	# Fields the single current format requires: snapshots without them are rejected.
	for path: Array in [
		["scene","construction","orders",0,"total_blocks"],
		["scene","furniture","ghosts",0,"required_material_id"],
		["scene","furniture","installed",0,"material_id"],
		["scene","stockpiles","zones",0,"storage_filter"],
		["scene","dwarves","roster",0,"food","last_dining"],
		["scene","dwarves","roster",0,"mood","recreation_retry_hours"],
		["scene","dwarves","roster",0,"mood","hot_memory_hours"],
		["scene","wildlife","deer_initialized"],
		["scene","wildlife","wolf_initialized"],
		["scene","wildlife","cats"],
		["scene","journal","lines",0,"fields"],
		["scene","events","entries",0,"line"],
		["scene","events","entries",0,"fields"],
	]:
		var stripped := parsed.duplicate(true)
		var parent: Variant = stripped
		for index in range(path.size() - 1): parent = parent[path[index]]
		parent.erase(path.back())
		cases.append({"name": "missing " + str(path), "snapshot": stripped})
	for entry: Dictionary in cases:
		if String(_validate_fixture(entry.snapshot)).is_empty():
			return "invalid snapshot accepted: " + entry.name
	var content_error := _verify_unknown_content_rejected(parsed)
	if not content_error.is_empty(): return content_error
	print("SAVE_VALIDATION_CASES_OK (%d malformed snapshots)" % cases.size())
	return ""


## Saves naming furniture, items, recipes or flora the game no longer defines
## are rejected before restore (doc 258 step 6), and real content still passes.
func _verify_unknown_content_rejected(parsed: Dictionary) -> String:
	var content: Node = root.get_node("ContentRegistry")
	var order := {"id": 1, "recipe": String(content.recipes.keys()[0]), "quantity": 1, "maintain": false,
		"paused": false, "progress": 0.0, "allowed_ingredients": []}
	var known := parsed.duplicate(true)
	known.scene.worker_crafting.orders = [order]
	var error := String(_validate_fixture(known))
	if not error.is_empty(): return "known recipe order rejected: " + error
	var retired_order := order.duplicate()
	retired_order.recipe = "base:recipe:retired"
	var too_many := []
	for id in range(1, int(content.max_craft_orders) + 2):
		var extra := order.duplicate()
		extra.id = id
		too_many.append(extra)
	var cases := 0
	for change in [
		[["scene","furniture","installed",0,"key"],"base:furniture:retired"],
		[["scene","furniture","ghosts",0,"key"],"base:furniture:retired"],
		[["scene","items","loose",0,"item_key"],"base:item:retired"],
		[["scene","stockpiles","zones",0,"stacks"],[{"cell":[10,20,10],"item":"base:item:retired","count":1,"disallowed":false}]],
		[["scene","dwarves","roster",0,"carried_items"],[{"item_key":"base:item:retired","count":1,"disallowed":false}]],
		[["scene","worker_crafting","orders"],[retired_order]],
		[["scene","worker_crafting","orders"],too_many],
		[["scene","flora","trees",0,"species"],"base:flora:retired_tree"],
		[["scene","flora","trees",0,"stage"],"withered"],
		[["scene","surface_details","planted"],[{"id":"plant:retired","definition":"base:flora:retired_bush","origin":[10,20,10],"yaw":0}]],
	]:
		var snapshot := parsed.duplicate(true)
		var target: Variant = snapshot
		var path: Array = change[0]
		for index in range(path.size() - 1): target = target[path[index]]
		target[path.back()] = change[1]
		error = String(_validate_fixture(snapshot))
		var expected := "more orders" if change[1] is Array and change[1].size() > 1 else "start a new world"
		if not error.contains(expected): return "unknown content %s not rejected as expected: %s" % [str(path), error]
		cases += 1
	print("SAVE_UNKNOWN_CONTENT_OK (%d cases)" % cases)
	return ""


func _verify_structural_recovery(expected_seed: int) -> String:
	for autosave in [false, true]:
		var primary := TEST_AUTOSAVE if autosave else TEST_PRIMARY
		var backup := TEST_AUTOSAVE_BACKUP if autosave else TEST_BACKUP
		var original: Dictionary = _save_manager.call("_read_snapshot", primary)
		var original_backup: Dictionary = _save_manager.call("_read_snapshot", backup)
		if not original.ok or not original_backup.ok: return "recovery fixture is invalid"
		var malformed: Dictionary = original.snapshot.duplicate(true)
		if autosave: malformed.scene.dwarves = []
		else: malformed.scene = {}
		var paths: Dictionary = _save_manager.call("_autosave_paths" if autosave else "_quick_save_paths")
		if String(_save_store().call("_commit_snapshot", malformed, _save_manager.call("_absolute_paths", paths))).is_empty():
			return "invalid temporary snapshot was committed"
		for pair in [[primary, original], [backup, original_backup]]:
			var retained: Dictionary = _save_manager.call("_read_snapshot", pair[0])
			if not retained.ok or not _deep_diff(pair[1].snapshot, retained.snapshot, "save").is_empty():
				return "rejected commit changed a healthy save/backup"
		var write_error := String(_write_fixture(primary, JSON.stringify(malformed)))
		if not write_error.is_empty(): return write_error
		if bool(_save_manager.call("_read_snapshot", primary).ok): return "malformed primary passed disk validation"
		# Saving over an invalid primary must retain the previous healthy backup.
		if not bool(_save_manager.call("request_autosave" if autosave else "request_save")):
			return "saving over invalid primary failed"
		if not await _wait_for_save(): return "replacement save completion failed"
		var retained_backup: Dictionary = _save_manager.call("_read_snapshot", backup)
		if not retained_backup.ok or not _deep_diff(original_backup.snapshot, retained_backup.snapshot, "backup").is_empty():
			return "invalid primary replaced the healthy backup"
		write_error = String(_write_fixture(primary, JSON.stringify(malformed)))
		if not write_error.is_empty(): return write_error
		_load_completed = false
		_load_succeeded = false
		_load_used_backup = false
		_save_manager.connect("load_finished", _on_load_finished, CONNECT_ONE_SHOT)
		if not _load_through_menu("load_autosave" if autosave else "load_game"):
			return "structurally invalid primary prevented backup recovery"
		if not await _wait_for_load(LOAD_TIMEOUT_MSEC): return "structural recovery timed out"
		if not _load_succeeded or not _load_used_backup: return "structural corruption bypassed backup recovery"
		var error := _verify_restored_state(expected_seed)
		if not error.is_empty(): return error
		error = _deep_diff(_content_reference, _collect_scene_state(), "scene")
		if not error.is_empty(): return "structural recovery lost colony data: " + error
		var repaired: Dictionary = _save_manager.call("_read_snapshot", primary)
		if not repaired.ok or not _deep_diff(original_backup.snapshot, repaired.snapshot, "save").is_empty():
			return "structural recovery did not repair primary from backup"
	return ""


func _verify_rejected_load_preserves_world() -> String:
	var scene_id := current_scene.get_instance_id()
	var before: Dictionary = _save_manager.call("_build_snapshot")
	var invalid := before.duplicate(true)
	invalid.scene = {}
	for path: String in [TEST_PRIMARY, TEST_BACKUP, TEST_AUTOSAVE, TEST_AUTOSAVE_BACKUP]:
		var error := String(_write_fixture(path, JSON.stringify(invalid)))
		if not error.is_empty(): return error
	for command: String in ["load_game", "load_autosave"]:
		_load_completed = false
		_load_succeeded = true
		_save_manager.connect("load_finished", _on_load_finished, CONNECT_ONE_SHOT)
		if _load_through_menu(command): return "load started with both generations invalid"
		if not _load_completed or _load_succeeded: return "rejected load did not report failure"
		if current_scene.get_instance_id() != scene_id or bool(_save_manager.call("is_loading")):
			return "rejected load replaced the live scene"
		var after: Dictionary = _save_manager.call("_build_snapshot")
		after.saved_at_utc = before.saved_at_utc
		var difference := _deep_diff(before, after, "live")
		if not difference.is_empty(): return "rejected load mutated live world: " + difference
	return ""


## Save as… (doc 23): the colony as it is now under the player's name, in its own file with
## the name inside, never touching the quick save or the autosave; listed with its name,
## colony, world and room; the same name again, capitals aside, replacing it and keeping a
## backup; and a name against the rules refused. Which save Continue picks is
## StartupSaveTest's.
func _verify_named_save(expected_seed: int) -> String:
	var others := {}
	for path: String in [TEST_PRIMARY, TEST_BACKUP, TEST_AUTOSAVE, TEST_AUTOSAVE_BACKUP]:
		others[path] = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	if not bool(_save_manager.call("request_save_as", "  Before   the flood ")): return "Save as… was refused"
	if not await _wait_for_save(): return "the named save did not complete"
	var primary := TEST_NAMED + "/before_the_flood.json"
	var saved: Dictionary = _save_manager.call("_read_snapshot", primary)
	if not bool(saved.get("ok", false)): return "the named save did not validate: %s" % saved.get("error", "missing")
	if String(saved.snapshot.get("save_name", "")) != "Before the flood": return "the named save does not keep its name inside the file"
	for path: String in others:
		if (FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "") != others[path]: return "the named save touched " + path
	var listed: Dictionary = {}
	for slot: Dictionary in _save_manager.call("save_slots"):
		if slot.get("named", false): listed = slot
	if listed.get("id", "") != NAMED_ID or listed.get("name", "") != "Before the flood" or listed.get("colony", "") != _settlement_reference.name \
			or int(listed.get("seed", 0)) != expected_seed or int(listed.get("bytes", 0)) <= 0:
		return "the Load list does not give the named save's name, colony, world and room: " + str(listed)
	if not bool(_save_manager.call("request_save_as", "BEFORE THE FLOOD")): return "saving under the same name was refused"
	if not await _wait_for_save(): return "replacing the named save did not complete"
	if not FileAccess.file_exists(TEST_NAMED + "/before_the_flood.backup.json") or FileAccess.file_exists(TEST_NAMED + "/before_the_flood_2.json"):
		return "the same name, capitals aside, did not replace the save and keep its backup"
	if bool(_save_manager.call("request_save_as", "Before/the flood")) or bool(_save_manager.call("is_saving")):
		return "a name against the rules was saved"
	return ""


## A named save loads as the player loads it, through the game menu, and restores the moment
## it kept. Delete then takes it and its backup away; test storage deletes outright.
func _verify_named_load(expected_seed: int) -> String:
	_load_completed = false
	_load_succeeded = false
	_load_used_backup = false
	_save_manager.connect("load_finished", _on_load_finished, CONNECT_ONE_SHOT)
	if not _load_through_menu("load_" + NAMED_ID): return "the named save's load did not start"
	if not await _wait_for_load(LOAD_TIMEOUT_MSEC): return "the named save's load timed out"
	if not _load_succeeded or _load_used_backup: return "the named save did not load from its own file"
	var error := _verify_restored_state(expected_seed)
	if not error.is_empty(): return "named save: " + error
	var difference := _deep_diff(_content_reference, _collect_scene_state(), "scene")
	if not difference.is_empty(): return "named save content did not round-trip — " + difference
	if int(_save_manager.call("colony_saved_unix")) <= 0: return "the colony loaded from the named save does not count it as its last save"
	if not bool(_save_manager.call("request_delete_save", NAMED_ID)): return "Delete refused the named save"
	if FileAccess.file_exists(TEST_NAMED + "/before_the_flood.json") or FileAccess.file_exists(TEST_NAMED + "/before_the_flood.backup.json"):
		return "Delete left the named save's files"
	for slot: Dictionary in _save_manager.call("save_slots"):
		if slot.get("named", false): return "Delete left the named save in the list"
	# The save the colony came from is gone, so the menu must not say it was saved.
	if int(_save_manager.call("colony_saved_unix")) != 0: return "the colony still counts its deleted save as its last"
	return ""


## The quick save and the autosave can be deleted too, even when neither generation would load:
## both files go (test storage deletes outright) and the Load list shows the slots empty.
func _verify_slot_delete() -> String:
	for id: String in ["quick", "auto"]:
		if not bool(_save_manager.call("request_delete_save", id)): return "Delete refused the %s" % id
	for path: String in [TEST_PRIMARY, TEST_BACKUP, TEST_AUTOSAVE, TEST_AUTOSAVE_BACKUP]:
		if FileAccess.file_exists(path): return "Delete left " + path
	var slots: Array = _save_manager.call("save_slots")
	if slots[0].exists or slots[1].exists: return "the Load list still shows a deleted slot"
	if bool(_save_manager.call("request_delete_save", "quick")): return "Delete accepted a slot that holds no save"
	return ""


## Load as a player does, through the game menu (doc 23): Load game…, the slot's Load,
## then the question's Load. Calling SaveManager directly would miss the menu closing
## before the scene is replaced. Rejected loads use this route too.
func _load_through_menu(command: String) -> bool:
	var menu := root.get_node("GameMenu")
	menu.open()
	menu.call("_choose", "load")
	var id: String = {"load_autosave": "auto", "load_game": "quick"}.get(command, command.trim_prefix("load_"))
	var pick: Button = menu.get("_slots").find_child("Load_" + id, true, false)
	if pick == null or pick.disabled:
		_fail("the Load page offered no " + command)
		menu.close()
		return false
	pick.pressed.emit()
	for button: Button in menu.get("_ask_buttons").get_children():
		if button.text != "Load": continue
		button.pressed.emit()
		if menu.is_open():
			_fail("confirming a load left the game menu open")
			return false
		var loading := bool(_save_manager.call("is_loading"))
		if loading:
			var sky := root.get_node("SkyController")
			if sky._ready_ok or sky._sun != null or sky._moon != null:
				_fail("loading retained the detached scene's sky lights")
				return false
			# Guarantee a sky tick in the detach/replacement gap instead of relying
			# on whether the 20 Hz timer happens to expire during this load.
			sky._process(.1)
		return loading
	return false


func _build_nonempty_colony_state() -> String:
	var mining := _owner("mining")
	var flora := _owner("flora")
	var flag := _owner("settlement_flag")
	var stockpiles := _owner("stockpiles")
	var furniture := _owner("furniture")
	var items := _owner("items")
	var dwarves := _owner("dwarves")
	var camera := _owner("camera")
	var slice := _owner("slice")
	var crafting := _owner("worker_crafting")
	var details := _owner("surface_details")
	if [mining, flora, flag, stockpiles, furniture, items, dwarves, camera, slice, crafting, details].has(null):
		return "one or more save-state owners are missing"
	# The guide (doc 23, "First steps" and "Tips"): a card hidden with two steps ticked, and every tip told. Both then
	# stand still: an open card and a tip untold follow the colony on timers of their own, and would move while a test waits.
	var first_steps := _owner("first_steps")
	var tips := _owner("tips")
	if first_steps == null or tips == null: return "the guide's save-state owners are missing"
	first_steps.call("restore_state", {"done": ["plant_flag", "chop_tree"], "closed": true})
	tips.call("restore_state", {"seen": (tips.get("_tips") as Array).map(func(tip: Dictionary) -> String: return String(tip.id))})
	details.call("initialize_layout")
	var detail_ids: Array = details.get("_records").keys().filter(func(id): return String(id).begins_with("boulder:"))
	detail_ids.sort()
	if detail_ids.size() < 3:
		return "not enough generated boulders for save fixture"
	var scree_ids: Array = details.get("_records").keys().filter(func(id): return String(id).begins_with("scree:"))
	scree_ids.sort()
	if scree_ids.size() < 3: return "not enough generated scree for save fixture"
	var shrub_ids: Array = details.get("_records").keys().filter(func(id): return String(id).begins_with("elderberry:"))
	shrub_ids.sort()
	if shrub_ids.size() < 4: return "not enough generated elderberries for save fixture"
	var flower_ids: Array = details.get("_records").keys().filter(func(id): return String(id).begins_with("flowers:"))
	flower_ids.sort()
	if flower_ids.size() < 3: return "not enough generated flowers for save fixture"
	var reed_ids: Array = details.get("_records").keys().filter(func(id): return String(id).begins_with("reeds:"))
	reed_ids.sort()
	if reed_ids.size() < 3: return "not enough generated reeds for save fixture"
	details.call("restore_state", {"changes": [
		{"id": reed_ids[0], "removed": true, "reason": "cleared", "work_seconds": 1.5},
		{"id": reed_ids[1], "removed": false, "designated": true, "work_seconds": .5},
		{"id": reed_ids[2], "removed": false, "designated": false, "work_seconds": .75},
		{"id": flower_ids[0], "removed": true, "reason": "cleared", "work_seconds": 1.5},
		{"id": flower_ids[1], "removed": false, "designated": true, "work_seconds": .5},
		{"id": flower_ids[2], "removed": false, "designated": false, "work_seconds": .75},
		{"id": detail_ids[0], "removed": true, "reason": "cleared", "work_seconds": 7.0},
		{"id": detail_ids[1], "removed": false, "designated": true, "work_seconds": 2.25},
		{"id": detail_ids[2], "removed": false, "designated": false, "work_seconds": 1.5},
		{"id": scree_ids[0], "removed": true, "reason": "cleared", "work_seconds": 3.0},
		{"id": scree_ids[1], "removed": false, "designated": true, "work_seconds": 1.25},
		{"id": scree_ids[2], "removed": false, "designated": false, "work_seconds": .5},
		{"id": shrub_ids[0], "removed": true, "reason": "cleared", "action": "clear", "work_seconds": 2.0},
		{"id": shrub_ids[1], "removed": false, "designated": true, "action": "harvest", "work_seconds": 1.25, "clear_work_seconds": .4},
		{"id": shrub_ids[2], "removed": false, "designated": false, "action": "harvest", "work_seconds": .75},
		{"id": shrub_ids[3], "removed": false, "designated": false, "action": "harvest", "work_seconds": 0, "harvested_cycle": "3:autumn"},
	]})
	crafting.restore_state({"orders":[
		{"recipe":"base:recipe:crude_workbench","quantity":2,"maintain":false,"paused":true,"progress":2.25,
			"allowed_ingredients":["base:item:pine_log","base:item:juniper_log"]},
		{"recipe":"base:recipe:torch","quantity":8,"maintain":true,"paused":false,"progress":0.0,
			"allowed_ingredients":["base:item:apple_log"]},
		{"recipe":"base:recipe:stone_hammer","quantity":1,"maintain":false,"paused":true,"progress":3.5,
			"allowed_ingredients":["base:item:oak_log"]}]})

	var flag_cell := _surface_cell(0, 0)
	var dwarf_cell := _surface_cell(2, 0)
	var stockpile_cell := _surface_cell(4, 0)
	var furniture_cell := _surface_cell(6, 0)
	var ghost_cell := _surface_cell(8, 0)
	var item_cell := _surface_cell(10, 0)
	var mined_cell := _surface_cell(12, 0)
	var designated_cell := _surface_cell(14, 0)
	# Seven authoritative forestry states, including picked/partial juniper and apple crops.
	# The focused felling/harvest tests cover real
	# workers/visuals; this regression verifies the actual save/reload pipeline.
	flora.call("restore_state", {"trees": [
		{"species": "base:flora:oak_tree", "stage": "mature", "origin": _pack_v3i(_surface_cell(20, 0)),
			"work_seconds": 1.25, "designated": true, "felled": false},
		{"species": "base:flora:pine_tree", "stage": "mature", "origin": _pack_v3i(_surface_cell(24, 0)),
			"work_seconds": .75, "designated": false, "felled": false},
		{"species": "base:flora:apple_tree", "stage": "mature", "origin": _pack_v3i(_surface_cell(28, 0)),
			"work_seconds": 8.0, "designated": false, "felled": true},
		{"species": "base:flora:juniper_tree", "stage": "mature", "origin": _pack_v3i(_surface_cell(32, 0)),
			"work_seconds": 0.0, "action": "harvest", "harvested_cycle": "3:autumn", "harvest_work_cycle": "3:autumn", "designated": false},
		{"species": "base:flora:juniper_tree", "stage": "ancient", "origin": _pack_v3i(_surface_cell(36, 0)),
			"work_seconds": .75, "action": "harvest", "harvest_work_cycle": "3:autumn", "fell_work_seconds": .5, "designated": true},
		{"species": "base:flora:apple_tree", "stage": "mature", "origin": _pack_v3i(_surface_cell(40, 0)),
			"work_seconds": 0.0, "action": "harvest", "harvested_cycle": "3:autumn", "harvest_work_cycle": "3:autumn", "designated": false},
		{"species": "base:flora:apple_tree", "stage": "ancient", "origin": _pack_v3i(_surface_cell(44, 0)),
			"work_seconds": 1.5, "action": "harvest", "harvest_work_cycle": "3:autumn", "fell_work_seconds": .5, "designated": true},
	]})

	mining._mine_block_world(mined_cell)
	mining.call("restore_state", {
		"zones": [{ "id": 101, "blocks": [_pack_v3i(designated_cell)] }],
	})
	# Backfill, freestanding stone, an order to mine that backfill, and unfinished
	# construction must survive the real scene replacement in the correct order.
	var construction := _owner("construction")
	if construction == null: return "construction save owner missing"
	var standing_stone := _surface_cell(16,4)+Vector3i.UP
	var pending_stone := _surface_cell(18,4)+Vector3i.UP
	var pending_grass := _surface_cell(20,4)+Vector3i.UP
	root.get_node("WorldData").restore_terrain({"edits":[
		{"cell":_pack_v3i(mined_cell),"block":String(root.get_node("BlockRegistry").get_key(_world_generator.construction_stone_id(mined_cell)))},
		{"cell":_pack_v3i(standing_stone),"block":String(root.get_node("BlockRegistry").get_key(_world_generator.construction_stone_id(standing_stone)))},
		{"cell":_pack_v3i(_surface_cell(16,6)+Vector3i.UP),"block":"base:construction:log:oak:x"},
		{"cell":_pack_v3i(_surface_cell(18,6)+Vector3i.UP),"block":"base:construction:log:pine:x"}]})
	# A placed blueprint's plan of two goods (doc 276): its grass block names its own kind.
	construction.restore_state({"next_id":702,"orders":[{"id":701,"kind":"stone","name":"Test hut",
		"totals":{"base:item:rough_stone":1,"base:item:soil":1},
		"materials":{"base:item:rough_stone":{"":1}},"total_blocks":2,
		"cells":[{"cell":_pack_v3i(pending_stone),"work":.65},{"cell":_pack_v3i(pending_grass),"work":0.0,"kind":"grass"}]}]})
	var rebuilt_targets: Array[Vector3i] = [mined_cell]
	mining._create_zone(rebuilt_targets,102)
	var caves: Array = _world_generator.get_cave_catalog()
	if caves.is_empty(): return "no cave for discovery/save fixture"
	var cave: Dictionary = caves[0]
	var cave_index := int(cave["columns"][0])
	var cave_wall := Vector3i((cave_index >> 10) - 1, int(cave["floor_y"]) + 1, cave_index % 1024)
	mining._mine_block_world(cave_wall)
	if not root.get_node("InteriorTracker").is_cave_discovered(0): return "cave discovery fixture failed"
	flag.call("_place_flag", flag_cell, false)
	# A journal line, so the journal's records are validated and restored as well.
	root.get_node("ColonyJournal").restore_state({"lines": [{"day": 1, "topic": "chilly", "tone": "complaint",
		"dwarves": [7, 9], "speaker": 9, "name": "Urist", "fields": {}}]})
	stockpiles.call("restore_state", {
		"zones": [{
			"id": 201,
			"cells": [_pack_v3i(stockpile_cell)],
			"storage_filter": {"tags": ["stockpile_seed"], "items": ["base:item:oak_log"],
				"excluded_items": ["base:item:oak_acorn"]},
			"stacks": [{
				"cell": _pack_v3i(stockpile_cell),
				"item": "base:item:oak_acorn",
				"count": 21,
			}],
		}, {
			# A part-spoiled crate keeps its spoil (doc 42 "Spoilage").
			"id": 205,
			"cells": [_pack_v3i(_surface_cell(12, 5))],
			"storage_filter": _accept_all_filter(),
			"stacks": [{"cell": _pack_v3i(_surface_cell(12, 5)), "item": "base:item:blueberry", "count": 9, "spoil": 0.375}],
		}],
	})
	furniture.call("restore_state", {
		"ghosts": [{
			"id": 301,
			"key": "base:furniture:bench",
			"required_material_id": "",
			"origin": _pack_v3i(ghost_cell),
			"yaw": 1,
		}],
		"installed": [{
			"id": 401,
			"key": "base:furniture:log_stool",
			"material_id": "base:material:applewood",
			"origin": _pack_v3i(furniture_cell),
			"yaw": 0,
			"flagged_uninstall": false,
		}, {
			"id": 402, "key": "base:furniture:door_2", "material_id":"base:material:oak",
			"origin": _pack_v3i(_surface_cell(32, 0)), "yaw": 0, "flagged_uninstall": false,
		}, {
			"id": 403, "key": "base:furniture:campfire", "material_id": "",
			"origin": _pack_v3i(_surface_cell(34, 0)), "yaw": 0, "flagged_uninstall": false,
			# Burning before dawn (06:25 in autumn): its log and heat survive the reload (doc 279).
			"fire_log": "base:item:pine_log", "fire_log_material": "base:material:pine",
		}, {
			"id": 406, "key": "base:furniture:log_bed", "material_id": "", "assigned_dwarf_id": 0,
			"origin": _pack_v3i(_surface_cell(46, 0)), "yaw": 1, "flagged_uninstall": false,
		}],
	})
	items.restore_state({
		"loose": [{
			"item_key": "base:item:juniper_berry",
			"count": 17,
			"position": _pack_v3(Vector3(
				float(item_cell.x) + 0.5, float(item_cell.y) + 1.05, float(item_cell.z) + 0.5)),
			"rotation_y": 0.25,
		}],
	})
	for tool in ["copper_hoe", "ranger_kit", "copper_saw", "stone_hammer"]:
		items.restore_loose_item("base:item:"+tool, Vector3(item_cell)+Vector3(.5,1,.5),0,1,"",false,"base:material:juniper")
	dwarves.call("restore_state", {
		"birth_index": 1,
		"settlement_anchor": _pack_v3i(flag_cell),
		"roster": [{
			"id": 0,
			"name": "Testur",
			"gender": "male",
			"appearance": {
				"gender": "male",
				"age_tier": "adult",
				"skin_tone": "medium",
				"eye_color": "grey",
				"hair_color": "brown",
				"hair_style": "short_back",
				"eyebrow_style": "thick_flat",
				"beard_style": "",
				"scar": "none",
			},
			"traits": [],
			"tastes": {"base:furniture:log_bed": "love", "base:material:oak": "like", "base:furniture:bench": "like", "base:material:pine": "dislike"},
			"found_tastes": ["base:furniture:log_bed"],
			"stats": STATS,
			"health": 61.5,
			"profession": "base:profession:miner",
			"profession_experience": { "base:profession:worker": 7, "base:profession:miner": 123 },
			"work_permissions": {"haul": false, "mine": true, "gather": false},
			"position": _pack_v3(Vector3(
				float(dwarf_cell.x) + 0.5, float(dwarf_cell.y) + 1.0, float(dwarf_cell.z) + 0.5)),
			"rotation_y": 0.5,
			"sleep": 0.4,
			"sleeping": true,
			"sleep_hours_left": 2.5,
			"food": {"value":0.32,"last_meal":"base:item:apple","last_dining":"seat_only","hours_since_meal":3.75,"retry_hours":0.1,
				"diet": {"eating_hours":30.0,"kinds":{"fruit":3.75,"fish":26.5}}},
			"mood": {"personal_sleep_hours":1.25,"bedroom_memory_hours":9.5,"dining_outcome":"seat_only","dining_memory_hours":4.25,"cold_sleep_hours":0.5,"cold_memory_hours":2.0,"chilly_sleep_hours":0.0,"chilly_memory_hours":0.0,"hot_sleep_hours":0.0,"hot_memory_hours":0.0,"recreation_memory_hours":8.5,"solo_recreation_memory_hours":4.75,"recreation_retry_hours":2.5,"pet_hours":6.5,"pet_bonus":0.05,"pet_with":"Biscuit","pet_retry_hours":1.5,"cat_sleep_hours":7.5,"cat_sleep_with":"Biscuit","slept_room":"","slept_room_hours":0.0,"ate_room":"beautiful","ate_room_hours":5.5,"played_room":"","played_room_hours":0.0,"slept_room_taste":"","ate_room_taste":"base:furniture:log_bed","played_room_taste":""},
			"carried_items": [],
		}],
	})
	var carpenter_state: Dictionary = dwarves.serialize_state().roster[0].duplicate(true)
	carpenter_state.id = 1
	carpenter_state.name = "Toolur"
	carpenter_state.erase("health")   # a full dwarf, which saves no health
	carpenter_state.profession = "base:profession:carpenter"
	carpenter_state.equipment = {"tool":"base:item:copper_saw", "pending_role":"", "material_id":"base:material:applewood"}
	var pending_state: Dictionary = carpenter_state.duplicate(true)
	pending_state.id = 2
	pending_state.name = "Apprentice"
	pending_state.profession = "base:profession:worker"
	pending_state.sleeping = false
	pending_state.sleep = 1.0
	pending_state.equipment = {"tool":"", "pending_role":"base:profession:carpenter"}
	dwarves.restore_state({"birth_index":3, "settlement_anchor":_pack_v3i(flag_cell), "roster":[carpenter_state,pending_state]})
	camera.call("restore_state", {
		"target_position": _pack_v3(Vector3(520.0, 64.0, 500.0)),
		"zoom": 42.0,
		"pitch": -55.0,
		"orbit_y": 25.0,
	})
	slice.call("restore_state", {
		"active": true,
		"seeded": true,
		"slice_y": 25,
		"last_slice_y": 25,
	})
	_add_transplant_fixtures(details, stockpiles, furniture, items)
	_add_flower_fixtures(details, stockpiles, furniture, items)
	_world_clock.call("restore_state", {
		"day": 7,
		"season": "autumn",
		"year": 3,
		"hour": 6.25,
		"speed": 2.0,
		"paused": true,
	})
	_add_cutting_fixtures(details, furniture, items)
	_add_permission_fixtures(furniture, items)
	_add_furniture_moves(furniture)
	if not _add_ladder_fixtures(): return "could not find two natural ladder sites"
	var wildlife := _owner("wildlife")
	if wildlife == null: return "wildlife save owner missing"
	if not wildlife.initialized: wildlife.initialize_population()
	if wildlife.animals.is_empty(): return "seeded rabbit population missing"
	var rabbit: Node3D = wildlife.animals[0]
	rabbit.hunger = 0.61
	rabbit.fatigue = 0.73
	rabbit.activity = "sleeping"
	rabbit._pose()
	var deer: Array = wildlife.animals_of_species("deer")
	if deer.size() < 12: return "seeded deer herds missing"
	deer[0].hunger = 0.67
	deer[0].activity = "grazing"
	deer[0].timer = 3.5
	deer[0]._pose()
	var wolves: Array = wildlife.animals_of_species("wolf")
	var ducks: Array = wildlife.animals_of_species("duck")
	if ducks.size()<6: return "seeded duck flocks missing"
	var duck_flying := false
	for duck: Node3D in ducks:
		for destination: Dictionary in wildlife.duck_navigation.landing_candidates(duck.position,duck.rng):
			var path: PackedVector3Array = wildlife.duck_navigation.flight_path(duck.position,destination.position)
			if path.is_empty(): continue
			duck.begin_flight(path,destination.cell)
			duck.advance(.7,0,[])
			duck.advance(.15,0,[])
			duck_flying = true
			break
		if duck_flying: break
	if not duck_flying: return "no clear duck flight for save fixture"
	if wolves.size() != 4: return "seeded wolves missing"
	wolves[0].begin_meal(wildlife.wolf_definition.hunting.prey["base:animal:deer"])
	wolves[0].timer = 3.25
	# Store a meal cooldown separately from another wolf's in-flight target.
	var prey: Node3D = wildlife.animals_of_species("rabbit")[0]
	wolves[1].hunger = .9
	wolves[1].satisfied_hours = 0
	wolves[1].retry_hours = 0
	wolves[1].begin_hunt(prey)
	var events := _owner("world_events")
	if events == null: return "arrival save owner missing"
	events.initialize_schedule()
	# Persist an actual edge corridor, one partially entered member, two pending
	# members, a future decision and unrelated local hunting pressure.
	for i in range(3): wildlife.remove_animal(wildlife.animals_of_species("rabbit").back(), "predation")
	var event: Dictionary = events.config.events[0]
	var batch: Dictionary = events.schedules.rabbit_arrival.next.duplicate(true)
	batch.merge({"due": _world_clock.elapsed_days(), "count": 3, "seed": "875323", "issued": 0, "wait": 0.0, "route": [], "edge": ""}, true)
	for attempt in range(64):
		batch.attempt = attempt
		var result: Dictionary = wildlife.prepare_arrival(event, batch, events)
		if result.get("status", "") == "ready":
			batch.merge(result, true)
			break
	if batch.route.is_empty(): return "no arrival corridor for save fixture"
	if wildlife.spawn_arrival_member(event, batch, events) != "spawned": return "could not enter arrival save fixture"
	batch.issued = 1
	batch.wait = .77
	events.schedules.rabbit_arrival.active = batch
	events.schedules.rabbit_arrival.next.due = _world_clock.elapsed_days()+3
	events.record_player_hunt(_surface_cell(0, 0))
	var arrival: Node3D = wildlife.animals.back()
	arrival.advance(.1, 0.0, [])
	arrival.advance(.1, 0.0, [])
	for species in ["deer", "wolf", "duck"]:
		for i in range(2): wildlife.remove_animal(wildlife.animals_of_species(species).back(), "test")
		var settings: Dictionary = {}
		for candidate: Dictionary in events.config.events:
			if candidate.get("species", "") == species: settings = candidate   # the newcomers have no species
		var state: Dictionary = events.schedules[settings.id]
		var group: Dictionary = state.next.duplicate(true)
		group.merge({"due": _world_clock.elapsed_days(), "count": 2 if species == "deer" else 3 if species=="duck" else 1, "seed": "875323", "issued": 0, "wait": 0.0, "route": [], "edge": ""}, true)
		for attempt in range(int(settings.entry_attempts)):
			group.attempt = attempt
			var candidate: Dictionary = wildlife.prepare_arrival(settings, group, events)
			if candidate.get("status", "") == "ready":
				group.merge(candidate, true)
				break
		if group.route.is_empty(): return "no %s arrival corridor for save fixture" % species
		if wildlife.spawn_arrival_member(settings, group, events) != "spawned": return "could not enter %s save fixture" % species
		group.issued = 1
		group.wait = .85
		state.active = group
		state.next.due = _world_clock.elapsed_days()+float(settings.interval_days[0])
		var member: Node3D = wildlife.animals.back()
		member.advance(.1, 0.0, [])
		member.advance(.1, 0.0, [])
		if int(group.issued) == int(group.count): events._finish(settings, state, "arrived")
	# The colony's cat (doc 321): named, mid-nap, saved in its own array.
	var cat: Node3D = wildlife.spawn_pet(_surface_cell(0, 0), "Biscuit", 1234)
	if cat == null: return "no ground for the cat save fixture"
	cat.hold("napping", 41.5)
	# Hungry, a catch behind it and a spell of hunger Events has said so of (doc 321, step 2): hunger and what its behaviours keep.
	cat.hunger = 0.65
	cat.behaviors[0].famished_hours = 3.25
	cat.behaviors[0].hinted = true
	cat.behaviors[0]._ways.hunting.satisfied_hours = 9.5
	# Its bonds (doc 321, step 4): two Friends level on 30 points, the first to get there its person, and an Acquaintance.
	cat.bonds.add(7, 30)
	cat.bonds.add(3, 30)
	cat.bonds.add(9, 4)
	# The event log (doc 23): an entry with a place and a pinned warning round-trip.
	var event_log := root.get_node("EventLog")
	if event_log.post("discovery", "cavern_found", {}, {"place": Vector3i(40, 20, 40)}) <= 0 \
			or event_log.raise("save_fixture", "food_short", {"count": 1}, {"dwarves": [1]}) <= 0:
		return "event log fixture was not recorded"
	return ""


func _add_ladder_fixtures() -> bool:
	var ladders := _owner("ladders")
	if ladders == null: return false
	var entries: Array = []
	for x in range(32, 992, 3):
		for z in range(32, 992, 3):
			var y: int = _world_generator.get_surface_y(x, z)
			var base := Vector3i(x,y,z)
			for yaw in range(4):
				var wall: Vector3i = base + ladders.facing(yaw)
				if _world_generator.get_surface_y(wall.x,wall.z) - y < 5: continue
				var spec: Dictionary = ladders.describe(base,yaw)
				if not String(spec.reason).is_empty() or int(spec.height) < 5: continue
				if not entries.is_empty() and Vector3(base - root.get_node("SaveManager").unpack_v3i(entries[0].base)).length() < 8: continue
				entries.append({"id":entries.size()+1,"key":"base:furniture:crude_ladder","base":_pack_v3i(base),"yaw":yaw,
					"height":int(spec.height),"built":4 if entries.is_empty() else int(spec.height),
					"mode":"build" if entries.is_empty() else "remove", "progress":.7})
				if entries.size() == 2:
					ladders.restore_state({"routes":entries,"next_id":3})
					return true
				break
	return false


func _add_transplant_fixtures(details: Node, stockpiles: Node, furniture: Node, items: Node) -> void:
	var ids: Array = details._records.keys().filter(func(id): return String(id).begins_with("blueberry:"))
	ids.sort()
	assert(ids.size() >= 6)
	var key := "base:item:blueberry_bush"
	# Planted position/yaw and four physical packed-plant locations.
	for i in range(5):
		var state: Dictionary = details._state(ids[i])
		state["harvested_cycle"] = "3:summer"
		state["packed"] = true
		details._remove(ids[i], "uprooted")
	var planted: Dictionary = details._state(ids[0])
	var destination: Vector3i = details._records[ids[0]].origin + Vector3i.RIGHT
	planted["origin"] = _pack_v3i(destination)
	planted["yaw"] = 1
	planted.packed = false
	planted.removed = false
	planted.reason = "transplanted"
	details._relocate_record(ids[0], destination, 1)
	var working: Dictionary = details._state(ids[5])
	working.action = "uproot"
	working.designated = true
	working.work_seconds = .65
	details._ensure_source(ids[5])
	var ground := _surface_cell(18,0)
	# Two stored packed plants in one stockpile, one per cell.
	var second := _surface_cell(22,7)
	stockpiles.restore_state({"zones":[{"id":202,"cells":[_pack_v3i(ground),_pack_v3i(second)],
		"storage_filter":_accept_all_filter(),"stacks":[
		{"cell":_pack_v3i(ground),"item":key,"count":1,"instance_id":ids[1]},
		{"cell":_pack_v3i(second),"item":key,"count":1,"instance_id":ids[2]}]}]})
	furniture.restore_state({
		"ghosts":[{"id":302,"key":"base:flora:blueberry_bush","origin":_pack_v3i(_surface_cell(44,0)),
			"plant_id":ids[4],"plant_work":1.25,"yaw":2}]})
	for i in [3,4]:
		items.restore_loose_item(key,Vector3(_surface_cell(42,i-3))+Vector3(.5,1,.5),0,1,ids[i])


func _add_flower_fixtures(details: Node, stockpiles: Node, furniture: Node, items: Node) -> void:
	var ids: Array = details._records.keys().filter(func(id): return String(id).begins_with("flowers:"))
	ids.sort()
	var registry := root.get_node("SurfaceDetailRegistry")
	for i in range(3,7):
		details._state(ids[i])["packed"] = true
		details._remove(ids[i], "uprooted")
	var item_key: String = registry.packed_item("base:detail:flowers", int(details._records[ids[3]].variant))
	var ground := _surface_cell(18,3)
	var second := _surface_cell(24,7)
	var second_key: String = registry.packed_item("base:detail:flowers", int(details._records[ids[4]].variant))
	stockpiles.restore_state({"zones":[{"id":203,"cells":[_pack_v3i(ground),_pack_v3i(second)],
		"storage_filter":_accept_all_filter(),"stacks":[
		{"cell":_pack_v3i(ground),"item":item_key,"count":1,"instance_id":ids[3]},
		{"cell":_pack_v3i(second),"item":second_key,"count":1,"instance_id":ids[4]}]}]})
	for i in [5,6]:
		item_key = registry.packed_item("base:detail:flowers", int(details._records[ids[i]].variant))
		items.restore_loose_item(item_key,Vector3(_surface_cell(42,i))+Vector3(.5,1,.5),0,1,ids[i])
	furniture._restore_ghost({"id":304,"key":registry.place_key("base:detail:flowers",int(details._records[ids[6]].variant)),
		"origin":_pack_v3i(_surface_cell(44,7)),"plant_id":ids[6],"plant_work":.7,"yaw":1})
	var state: Dictionary = details._state(ids[7])
	state.action = "uproot"
	state.designated = true
	state.work_seconds = .6
	state.clear_work_seconds = .3
	details._ensure_source(ids[7])
	var moved: Dictionary = details._state(ids[8])
	var destination: Vector3i = details._records[ids[8]].origin + Vector3i.RIGHT
	moved["origin"] = _pack_v3i(destination)
	moved["yaw"] = 2
	moved.reason = "transplanted"
	details._relocate_record(ids[8],destination,2)


func _add_cutting_fixtures(details: Node, furniture: Node, items: Node) -> void:
	var ids: Array = details._records.keys().filter(func(id): return String(id).begins_with("blueberry:"))
	ids.sort()
	for i in range(4):
		var original: String = ids[6+i]
		var origin: Vector3i = details._records[original].origin
		details._remove(original, "cleared")
		var id: String = details.plant_cutting("base:flora:blueberry_bush",origin,i)
		details._changes[id].planted_at = _world_clock.elapsed_days() - 1.25
		if i == 1:
			details.dev_mature_shrub(id)
			details._changes[id]["harvested_cycle"] = "3:summer"
		elif i == 2:
			details._remove(id,"cleared")
		elif i == 3:
			details.dev_mature_shrub(id)
			details._changes[id]["packed"] = true
			details._remove(id,"uprooted")
			items.restore_loose_item("base:item:blueberry_bush",Vector3(_surface_cell(42,2))+Vector3(.5,1,.5),0,1,id)
	furniture._restore_ghost({"id":303,"key":"base:flora:blueberry_cutting",
		"origin":_pack_v3i(_surface_cell(44,3)),"plant_work":.8,"yaw":1})


func _add_permission_fixtures(furniture: Node, items: Node) -> void:
	# Exact permissions, active packing and more than one stone pair.
	items.set_disallowed(items._loose.keys()[0],true)
	var water := root.get_node("WaterManager")
	water.stones.wet.disallowed = false
	water.stones.wet.packing = true
	water.stones.wet.work = .65
	furniture._restore_ghost({"id":401,"key":"base:furniture:wet_stone","origin":_pack_v3i(_surface_cell(46,3)),"yaw":0,"stone_id":"wet"})
	for kind in ["wet","dry"]: water.grant_stone(kind,_surface_cell(46,5)+Vector3i.UP)
	var id: String = water.grant_stone("dry",_surface_cell(46,6)+Vector3i.UP)
	for node in items._loose.keys():
		if node.get_meta("instance_id","") != id: continue
		items.set_disallowed(node,false)
		if items.take(node).is_empty(): continue
		node.free() # The stockpile stack below owns this stone now.
	# A stored water stone plus a stored packed chair keeping its material.
	var stone_cell := _surface_cell(8,5)
	var chair_cell := _surface_cell(9,5)
	_owner("stockpiles").restore_state({"zones":[{"id":204,"cells":[_pack_v3i(stone_cell),_pack_v3i(chair_cell)],
		"storage_filter":_accept_all_filter(),"stacks":[
		{"cell":_pack_v3i(stone_cell),"item":"base:item:dry_stone","count":1,"instance_id":id},
		{"cell":_pack_v3i(chair_cell),"item":"base:item:log_stool","count":1,"material_id":"base:material:applewood"}]}]})
	root.get_node("StockpileManager").rebuild_totals()


func _accept_all_filter() -> Dictionary:
	# Load at runtime: the zone script needs autoloads this SceneTree script compiles before.
	return {"tags": load("res://scripts/components/StockpileZoneComponent.gd").DEFAULT_FILTER_TAGS.duplicate(), "items": [], "excluded_items": []}


func _add_furniture_moves(furniture: Node) -> void:
	# Pending source keeping its material, plus an already-packed workbench.
	var source = furniture._installed[401]
	var id: String = furniture._moves.prepare(source)
	source.set_uninstall(true)
	furniture._restore_ghost({"id":408,"key":source.furniture_key,"move_id":id,"required_material_id":source.material_id,
		"origin":_pack_v3i(_surface_cell(6,3)),"yaw":1})
	var key := "base:furniture:crude_workbench"
	var installed_id: int = furniture._next_installed_id
	furniture._install(key,furniture.get_defs()[key],_surface_cell(50,0),0,"base:material:juniper")
	source = furniture._installed[installed_id]
	id = furniture._moves.prepare(source)
	furniture._restore_ghost({"id":409,"key":key,"move_id":id,"required_material_id":"base:material:juniper",
		"origin":_pack_v3i(_surface_cell(50,3)),"yaw":2})
	furniture.dev_remove_installed(installed_id)


func _verify_restored_state(expected_seed: int) -> String:
	var sky := root.get_node("SkyController")
	if not sky._ready_ok or sky._world_env != current_scene.get_node("WorldEnvironment"):
		return "restored scene did not rebind its sky"
	if not is_instance_valid(sky._sun) or not is_instance_valid(sky._moon):
		return "restored celestial lights are invalid"
	if not sky._sun.is_inside_tree() or not sky._moon.is_inside_tree():
		return "restored celestial lights are detached"
	sky._update(float(_world_clock.hour))
	if int(_world_generator.get("world_seed")) != expected_seed:
		return "world seed did not round-trip"
	if _terrain_fingerprint() != _terrain_reference:
		return "regenerated terrain/cave maps changed during save/load"
	if not root.get_node("InteriorTracker").is_cave_discovered(0):
		return "mining did not reconstruct discovered cave after load"
	if current_scene.get_node("Renderer")._discovered_cave_blocks.is_empty():
		return "restored cave is absent from renderer"
	if int(_world_clock.get("day")) != 7 \
			or String(_world_clock.get("season")) != "autumn" \
			or int(_world_clock.get("year")) != 3:
		return "calendar did not restore from the saved snapshot"
	if not is_equal_approx(float(_world_clock.get("hour")), 6.25) \
			or not is_equal_approx(float(_world_clock.get("speed")), 2.0):
		return "clock hour/speed did not restore from the backup snapshot"
	if not bool(_world_clock.get("paused")):
		return "clock paused state did not round-trip"
	if root.get_node("WeatherManager").serialize_state() != _weather_reference:
		return "current weather or exact RNG state did not round-trip"
	if _weather_forecast() != _weather_future:
		return "future weather sequence diverged after load"

	var scene_state := _collect_scene_state()
	var expected_keys := [
		"mining", "flora", "settlement_flag", "stockpiles", "furniture",
		"items", "dwarves", "camera", "slice", "worker_crafting", "surface_details", "ladders",
		"wildlife", "world_events", "construction",
	]
	for key in expected_keys:
		if not scene_state.has(key):
			return "restored scene is missing section %s" % key
	if scene_state.mining.has("mined_blocks") or scene_state.terrain.edits.is_empty():
		return "final terrain was not saved independently"
	if (scene_state["flora"] as Dictionary).get("trees", []).size() != 7:
		return "forestry progress/designations/removals did not round-trip"
	if (scene_state["mining"] as Dictionary).get("zones", []).size() != 2:
		return "mining zones did not round-trip"
	var construction_state: Dictionary = scene_state.construction
	var pending: Array = construction_state.orders[0].cells if construction_state.orders.size()==1 else []
	if construction_state.has("built") or pending.size()!=2 or not pending.any(func(entry: Dictionary) -> bool: return is_equal_approx(entry.work,.65)):
		return "built blocks or unfinished construction did not round-trip"
	if construction_state.orders[0].get("name","")!="Test hut" or construction_state.orders[0].get("totals",{}).size()!=2 \
			or not pending.any(func(entry: Dictionary) -> bool: return entry.get("kind","")=="grass"):
		return "a blueprint plan's name, goods or block materials did not round-trip"
	if int(construction_state.orders[0].get("materials",{}).get("base:item:rough_stone",{}).get("",0))!=1:
		return "staged construction stone did not round-trip"
	for entry: Dictionary in scene_state.terrain.edits:
		var cell := Vector3i(entry.cell[0],entry.cell[1],entry.cell[2])
		if root.get_node("WorldData").get_terrain_block(cell.x,cell.y,cell.z)!=root.get_node("BlockRegistry").get_id(entry.block):
			return "constructed terrain was not restored after mining"
	if not bool((scene_state["settlement_flag"] as Dictionary).get("founded", false)):
		return "settlement flag did not round-trip"
	if _owner("settlement_flag").settlement_name != _settlement_reference.name or _owner("settlement_flag").founded_day != _settlement_reference.founded_day:
		return "the settlement's name or founding day did not round-trip"
	var restored_cat: Node3D = _owner("wildlife").pet()
	if (scene_state["wildlife"] as Dictionary).cats.size() != 1 or restored_cat == null or restored_cat.pet_name != "Biscuit" \
			or restored_cat.activity != "napping" or not is_equal_approx(restored_cat.timer, 41.5):
		return "the colony's cat did not round-trip with its name and what it was doing"
	var saved_look := String((scene_state["wildlife"] as Dictionary).cats[0].pet.look)
	if not _owner("wildlife").cat_definition.looks.has(saved_look) or restored_cat.look != saved_look or restored_cat.icon() != _owner("wildlife").pet_picture(saved_look):
		return "the colony's cat did not round-trip in its look"
	if not is_equal_approx(restored_cat.hunger, 0.65) or not is_equal_approx(restored_cat.behaviors[0].famished_hours, 3.25) or not restored_cat.behaviors[0].hinted \
			or not is_equal_approx(restored_cat.behaviors[0]._ways.hunting.satisfied_hours, 9.5):
		return "the colony's cat did not round-trip with its hunger, its spell of hunger and the wait after its catch"
	if restored_cat.bonds.points(7) != 30 or restored_cat.bonds.points(3) != 30 or restored_cat.bonds.points(9) != 4 or restored_cat.bonds.person() != 7 \
			or restored_cat.bonds.known().size() != 3 or restored_cat.serialize_state().pet.bonds != [{"dwarf": 7, "points": 30}, {"dwarf": 3, "points": 30}, {"dwarf": 9, "points": 4}]:
		return "the colony's cat did not round-trip with its bonds, their order and so its person"
	if (scene_state["stockpiles"] as Dictionary).get("zones", []).size() != 5:
		return "stockpile state did not round-trip"
	var larders: Array = (scene_state["stockpiles"] as Dictionary).zones.filter(func(zone): return int(zone.id) == 205)
	# An hour may pass while the test runs, and spoil only grows.
	if larders.size() != 1 or larders[0].stacks.size() != 1 or float(larders[0].stacks[0].get("spoil", 0.0)) < 0.375 \
			or float(larders[0].stacks[0].get("spoil", 0.0)) >= 0.6:
		return "a part-spoiled crate's spoil did not round-trip"
	var furniture_state := scene_state["furniture"] as Dictionary
	if furniture_state.get("ghosts", []).size() != 7 or furniture_state.get("installed", []).size() != 5:
		return "furniture state did not round-trip"
	var flags: Array = furniture_state.installed.filter(func(piece): return piece.key == "base:furniture:settlement_flag")
	if flags.size() != 1 or flags[0].origin != scene_state.settlement_flag.cell or scene_state.dwarves.settlement_anchor != scene_state.settlement_flag.cell:
		return "settlement flag physical owner or anchor did not round-trip"
	var rooms := root.get_node("RoomManager")
	if rooms.get_door_boundaries().size() != 10 or int(rooms.get_stats().doors) != 1:
		return "door light boundaries did not rebuild from saved furniture"
	var light_cells := {_surface_cell(34, 0) + Vector3i.UP: true}
	if rooms.count_room_lights(light_cells) != 1 or rooms._sum_heat(light_cells) != 900:
		return "installed light/heat duplicated across world reload"
	if (scene_state["items"] as Dictionary).get("loose", []).size() != 13:
		return "loose items did not round-trip"
	var roster: Array = (scene_state["dwarves"] as Dictionary).get("roster", [])
	if roster.size() != 3 or not bool((roster[0] as Dictionary).get("sleeping", false)):
		return "dwarf roster/runtime state did not round-trip"
	if roster[0].food != {"value":0.32,"last_meal":"base:item:apple","last_dining":"seat_only","hours_since_meal":3.75,"retry_hours":0.1,
			"diet": {"eating_hours":30.0,"kinds":{"fruit":3.75,"fish":26.5}}}:
		return "food need, last meal, dining arrangement or retry did not round-trip"
	if roster[0].mood != {"personal_sleep_hours":1.25,"bedroom_memory_hours":9.5,"dining_outcome":"seat_only","dining_memory_hours":4.25,"cold_sleep_hours":0.5,"cold_memory_hours":2.0,"chilly_sleep_hours":0.0,"chilly_memory_hours":0.0,"hot_sleep_hours":0.0,"hot_memory_hours":0.0,"recreation_memory_hours":8.5,"solo_recreation_memory_hours":4.75,"recreation_retry_hours":2.5,"pet_hours":6.5,"pet_bonus":0.05,"pet_with":"Biscuit","pet_retry_hours":1.5,"cat_sleep_hours":7.5,"cat_sleep_with":"Biscuit","slept_room":"","slept_room_hours":0.0,"ate_room":"beautiful","ate_room_hours":5.5,"played_room":"","played_room_hours":0.0,"slept_room_taste":"","ate_room_taste":"base:furniture:log_bed","played_room_taste":""}:
		return "personal-bedroom sleep progress or dining/thermal/recreation/room happiness did not round-trip"
	if roster[0].tastes != {"base:furniture:log_bed": "love", "base:material:oak": "like", "base:furniture:bench": "like", "base:material:pine": "dislike"} \
			or roster[0].found_tastes != ["base:furniture:log_bed"]:
		return "a dwarf's tastes or the ones found did not round-trip"
	var saved_stats := {}
	for id: String in roster[0].stats: saved_stats[id] = int(roster[0].stats[id])
	if saved_stats != STATS:
		return "a dwarf's stats did not round-trip: %s" % saved_stats
	if not is_equal_approx(float(roster[0].get("health", -1.0)), 61.5) or roster[1].has("health"):
		return "a hurt dwarf's health, or a full dwarf's lack of it, did not round-trip"
	if furniture_state.installed.filter(func(piece): return piece.get("assigned_dwarf_id",-1)==0).size()!=1:
		return "personal bed assignment did not round-trip"
	if roster[0].profession != "base:profession:miner" or int(roster[0].profession_experience.get("base:profession:miner", 0)) != 123 or roster[0].work_permissions != {"haul": false, "mine": true, "gather": false}:
		return "profession, retained experience or work permissions did not round-trip"
	if roster[1].profession != "base:profession:carpenter" or roster[1].equipment.tool != "base:item:copper_saw" or roster[1].equipment.material_id != "base:material:applewood":
		return "equipped Carpenter tool did not round-trip"
	if roster[2].profession != "base:profession:worker" or roster[2].equipment.pending_role != "base:profession:carpenter":
		return "pending promotion did not retain current profession and appointment intent"
	var inventory_read_model = load("res://scripts/components/ColonyInventory.gd")
	var equipment_stock: Dictionary = inventory_read_model.snapshot(_owner("items"), _owner("furniture"))
	if int(equipment_stock["base:item:copper_saw"].total) != 2 or int(equipment_stock["base:item:copper_saw"].equipped) != 1:
		return "equipment duplicated or disappeared across scene replacement"
	var camera_state := scene_state["camera"] as Dictionary
	if not is_equal_approx(float(camera_state.get("zoom", 0.0)), 42.0):
		return "camera state did not round-trip"
	var slice_state := scene_state["slice"] as Dictionary
	if not bool(slice_state.get("active", false)) or int(slice_state.get("slice_y", -1)) != 25:
		return "slice state did not round-trip"
	return ""


## Probe upcoming seasonal draws without advancing the colony or RNG stream.
func _weather_forecast() -> Array[String]:
	var weather := root.get_node("WeatherManager")
	var saved_state: int = weather._rng.state
	var sequence: Array[String] = []
	for season in ["spring", "summer", "autumn", "winter"]:
		for day in range(28): sequence.append(weather._weather_for_season(season))
	weather._rng.state = saved_state
	return sequence


func _collect_scene_state() -> Dictionary:
	var result: Dictionary = {"terrain":{"edits":root.get_node("WorldData").serialize_edits()},"exploration":root.get_node("InteriorTracker").serialize_exploration()}
	for state_owner in get_nodes_in_group(OWNER_GROUP):
		if state_owner.has_method("save_section_key") and state_owner.has_method("serialize_state"):
			result[String(state_owner.call("save_section_key"))] = state_owner.call("serialize_state")
	# Diagnostics are re-assessed on load, while stable order identities must
	# round-trip. Physical owner sections still compare every saved field.
	if result.has("jobs"):
		var identities := {}
		for locator: String in result.jobs.records:
			var record: Dictionary = result.jobs.records[locator]
			identities[locator] = {"key":record.key,"label":record.label}
		result.jobs = {"records":identities}
	return result


## Recursive content-equality diff. Floats compare with a small tolerance —
## JSON round-trips numbers through text and node transforms through 32-bit
## Vector3 components, so exact bit equality is not the contract. Returns ""
## when equal, otherwise a "path: detail" description of the FIRST difference,
## so a regression names the exact field it ate (e.g. a container inventory
## clamped on load, a ghost yaw reset, a stack count collapsing to 1).
func _deep_diff(expected: Variant, actual: Variant, path: String) -> String:
	if expected is Dictionary and actual is Dictionary:
		var exp_dict := expected as Dictionary
		var act_dict := actual as Dictionary
		for key in exp_dict:
			if not act_dict.has(key):
				return "%s: missing key '%s'" % [path, str(key)]
			var child := _deep_diff(exp_dict[key], act_dict[key], "%s.%s" % [path, str(key)])
			if not child.is_empty():
				return child
		for key in act_dict:
			if not exp_dict.has(key):
				return "%s: unexpected key '%s'" % [path, str(key)]
		return ""
	if expected is Array and actual is Array:
		var exp_arr := expected as Array
		var act_arr := actual as Array
		if exp_arr.size() != act_arr.size():
			return "%s: array size %d != %d" % [path, exp_arr.size(), act_arr.size()]
		for i in range(exp_arr.size()):
			var child := _deep_diff(exp_arr[i], act_arr[i], "%s[%d]" % [path, i])
			if not child.is_empty():
				return child
		return ""
	if (expected is float or expected is int) and (actual is float or actual is int):
		if absf(float(expected) - float(actual)) > 0.002:
			return "%s: %s != %s" % [path, str(expected), str(actual)]
		return ""
	if typeof(expected) != typeof(actual) or expected != actual:
		return "%s: %s != %s" % [path, str(expected), str(actual)]
	return ""


## In-flight case: a save written mid-haul stores carried item KEYS on the
## dwarf (DwarfAgent.serialize_state). The load contract is Hard Rule 12
## shaped: carried items are re-dropped as loose at the dwarf's feet — never
## destroyed, never left on the freed agent. restore_state is invoked here
## exactly as SaveManager invokes it for the dwarves section, so this is the
## same code path a real load takes.
func _run_inflight_carried_case() -> String:
	var dwarves := _owner("dwarves")
	var items := _owner("items")
	if dwarves == null or items == null:
		return "in-flight case: save-state owners missing after reload"
	var loose_before := ((items.serialize_state() as Dictionary).get("loose", []) as Array).size()
	var move_id := "furniture_move:2"
	for item in items._loose.keys():
		if item.get_meta("instance_id","") == move_id:
			items.take(item); item.free() # Move cargo is restored through the dwarf owner below.
	var carrier_cell := _surface_cell(16, 0)
	var water := root.get_node("WaterManager")
	var stone_id: String = water.grant_stone("wet",carrier_cell+Vector3i.UP,false)
	for item in items._loose.keys():
		if item.get_meta("instance_id","")==stone_id:
			items.take(item)
			item.free() # Saved cargo below owns it, as a real carried item would.
	var details := _owner("surface_details")
	var plant_ids: Array = details._records.keys().filter(func(id): return String(id).begins_with("blueberry:"))
	plant_ids.sort()
	var plant_id := String(plant_ids[10])
	details._state(plant_id)["packed"] = true
	details._state(plant_id)["harvested_cycle"] = "3:summer"
	details._remove(plant_id,"uprooted")
	var flower_ids: Array = details._records.keys().filter(func(id): return String(id).begins_with("flowers:"))
	flower_ids.sort()
	var flower_id := String(flower_ids[9])
	var flower_variant := int(details._records[flower_id].variant)
	var flower_item: String = root.get_node("SurfaceDetailRegistry").packed_item("base:detail:flowers",flower_variant)
	details._state(flower_id)["packed"] = true
	details._remove(flower_id,"uprooted")
	dwarves.call("restore_state", {
		"birth_index": 5,
		"settlement_anchor": _pack_v3i(_surface_cell(0, 0)),
		"roster": [{
			"id": 4,
			"name": "Carrier",
			"gender": "male",
			"appearance": {
				"gender": "male",
				"age_tier": "adult",
				"skin_tone": "medium",
				"eye_color": "grey",
				"hair_color": "brown",
				"hair_style": "short_back",
				"eyebrow_style": "thick_flat",
				"beard_style": "",
				"scar": "none",
			},
			"traits": [],
			"profession": "base:profession:worker",
			"profession_experience": {},
			"position": _pack_v3(Vector3(
				float(carrier_cell.x) + 0.5, float(carrier_cell.y) + 1.0, float(carrier_cell.z) + 0.5)),
			"rotation_y": 0.0,
			"sleep": 0.9,
			"sleeping": true,
			"sleep_hours_left": 5.0,
			"food": {"value":1.0,"last_meal":"","last_dining":"","hours_since_meal":0.0,"retry_hours":0.0,"diet":{"eating_hours":0.0,"kinds":{}}},
			"mood": {"personal_sleep_hours":0.0,"bedroom_memory_hours":0.0,"dining_outcome":"","dining_memory_hours":0.0,"cold_sleep_hours":0.0,"cold_memory_hours":0.0,"chilly_sleep_hours":0.0,"chilly_memory_hours":0.0,"hot_sleep_hours":0.0,"hot_memory_hours":0.0,"recreation_memory_hours":0.0,"recreation_retry_hours":0.0},
			"carried_items": [
				{"item_key":"base:item:crude_workbench","count":1,"instance_id":move_id,"material_id":"base:material:juniper"},
				{"item_key": "base:item:rough_stone", "count": 1, "disallowed":true},
				{"item_key": "base:item:pine_cone", "count": 24},
				{"item_key": "base:item:blueberry_bush", "count": 1, "instance_id": plant_id},
				{"item_key": flower_item, "count": 1, "instance_id": flower_id},
				{"item_key": "base:item:wet_stone", "count": 1, "instance_id":stone_id, "disallowed":true},
			],
		}],
	})
	var loose_after := ((items.serialize_state() as Dictionary).get("loose", []) as Array).size()
	if loose_after != loose_before + 5:
		return "in-flight case: carried items not conserved as loose drops (loose %d -> %d, expected +5)" \
			% [loose_before, loose_after]
	var stone_count := 0
	var furniture_count := 0
	for drop: Dictionary in items.serialize_state().loose:
		if drop.get("instance_id","")==move_id and drop.get("material_id","")=="base:material:juniper": furniture_count+=int(drop.count)
	if furniture_count != 1 or not items.instance_promised(move_id): return "in-flight furniture lost its identity, material or destination claim"
	for drop: Dictionary in items.serialize_state().loose:
		if drop.get("instance_id","")==stone_id and drop.disallowed: stone_count+=int(drop.count)
	if stone_count!=1 or water.stones[stone_id].placed: return "in-flight stone lost its identity, permission or inactive state"
	var carried_cones := 0
	for drop in (items.serialize_state() as Dictionary).get("loose", []):
		if String(drop.item_key) == "base:item:pine_cone":
			carried_cones += int(drop.count)
	if carried_cones != 24:
		return "in-flight case: crate contents were not conserved"
	var plant_count := 0
	for drop: Dictionary in items.serialize_state().loose:
		if drop.get("instance_id", "") == plant_id: plant_count += int(drop.count)
	if plant_count != 1 or details._changes[plant_id].harvested_cycle != "3:summer":
		return "in-flight case: mature shrub identity/crop not conserved"
	var flower_count := 0
	for drop: Dictionary in items.serialize_state().loose:
		if drop.get("instance_id", "") == flower_id and drop.item_key == flower_item: flower_count += int(drop.count)
	if flower_count != 1 or int(details._records[flower_id].variant) != flower_variant or details.flower_blooming(flower_id):
		return "in-flight case: flower identity/variant/dormancy not conserved"
	var roster: Array = (dwarves.call("serialize_state") as Dictionary).get("roster", [])
	for raw in roster:
		if not (raw is Dictionary):
			continue
		var entry := raw as Dictionary
		if int(entry.get("id", -1)) == 4:
			if not ((entry.get("carried_items", []) as Array).is_empty()):
				return "in-flight case: restored dwarf still reports carried items"
			return ""
	return "in-flight case: carrier dwarf missing from the roster after restore"


func _owner(section_key: String) -> Node:
	for state_owner in get_nodes_in_group(OWNER_GROUP):
		if state_owner.has_method("save_section_key") \
				and String(state_owner.call("save_section_key")) == section_key:
			return state_owner
	return null


func _surface_cell(offset_x: int, offset_z: int) -> Vector3i:
	var x := _fixture_origin.x + offset_x
	var z := _fixture_origin.y + offset_z
	return Vector3i(x, int(_world_generator.call("get_surface_y", x, z)), z)


## Locate existing flat lowland for the fixture's row of objects. This never
## changes terrain, clears trees, or adds a production starting-area contract.
func _choose_fixture_origin() -> bool:
	for x in range(36, 956, 32):
		for z in range(48, 976, 32):
			var valid := true
			for dx in range(-4, 44):
				for dz in range(-4, 8):
					if _world_generator.get_surface_y(x + dx, z + dz) != 19 or _world_generator.get_waterline(x + dx, z + dz) >= 0:
						valid = false
						break
				if not valid: break
			if valid:
				_fixture_origin = Vector2i(x, z)
				return true
	return false


func _terrain_fingerprint() -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(_world_generator.get("heightmap")))
	context.update(var_to_bytes(_world_generator.get("domain_map")))
	context.update(var_to_bytes(_world_generator.get("waterline_map")))
	context.update(var_to_bytes(_world_generator.get("_cave_layout")))
	return context.finish().hex_encode()


func _wait_for_world_ready(timeout_msec: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_msec
	while Time.get_ticks_msec() < deadline:
		var stats: Dictionary = _world_generator.call("get_streaming_stats")
		if bool(stats.get("maps_ready", false)) and not bool(_world_generator.call("is_generating")):
			# Terrain completion precedes the main-thread water/wildlife owners.
			# The save fixture needs every population, including water-bound ducks;
			# checking after terrain alone races their first initialization tick.
			var wildlife := _owner("wildlife")
			if wildlife != null and wildlife.initialized and wildlife.deer_initialized \
					and wildlife.wolf_initialized and wildlife.duck_initialized:
				return true
		await process_frame
	return false


func _wait_for_load(timeout_msec: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_msec
	while not _load_completed and Time.get_ticks_msec() < deadline:
		await process_frame
	return _load_completed


func _on_load_finished(success: bool, used_backup: bool) -> void:
	_load_succeeded = success
	_load_used_backup = used_backup
	_load_completed = true


func _fail(message: String) -> void:
	push_error("SAVE_MANAGER_ROUND_TRIP_FAIL: %s" % message)
	_cleanup_and_quit(1)


func _cleanup_and_quit(exit_code: int) -> void:
	if _save_manager != null:
		_save_manager.call("reset_storage_after_testing")
	_cleanup_test_storage()
	quit(exit_code)


func _pack_v3i(value: Vector3i) -> Array:
	return [value.x, value.y, value.z]


func _pack_v3(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _cleanup_test_storage() -> void:
	for path in [
		TEST_PRIMARY, TEST_BACKUP, TEST_TEMP, TEST_BACKUP_STAGE,
		TEST_AUTOSAVE, TEST_AUTOSAVE_BACKUP, TEST_AUTOSAVE_TEMP,
		TEST_AUTOSAVE_BACKUP_STAGE,
	]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# The named saves' folder holds only the test's own save files.
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(TEST_NAMED)):
		for file: String in DirAccess.get_files_at(TEST_NAMED):
			if file.ends_with(".json"): DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_NAMED.path_join(file)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_NAMED))
	var absolute_directory := ProjectSettings.globalize_path(TEST_DIRECTORY)
	if DirAccess.dir_exists_absolute(absolute_directory):
		# The fixed test directory is removed only when the exact files above left it empty.
		DirAccess.remove_absolute(absolute_directory)


## The autosave's five minutes, passed at once. Headless, the world's loading screen never shows
## the world, so it still holds the clock, and no autosave time passes under a hold (as under the
## game menu): the hold is lifted for the tick alone.
func _autosave_interval() -> void:
	var holds: Dictionary = _world_clock._loading_holds.duplicate()
	_world_clock._loading_holds.clear()
	_save_manager.call("_tick_autosave", 300.0)
	_world_clock._loading_holds = holds


func _wait_for_save() -> bool:
	var started:=Time.get_ticks_msec()
	while _save_manager.is_saving():
		_save_manager._poll_save()
		if Time.get_ticks_msec()-started>30000: return false
		await process_frame
	return bool(_save_manager.last_save_profile.get("success",false))


## Save-file fixtures go through SaveManager's real transaction store.
func _save_store() -> RefCounted:
	return _save_manager.call("_file_store")


func _write_fixture(path: String, contents: String) -> String:
	return String(_save_store().call("_write_text_file", ProjectSettings.globalize_path(path), contents))


func _validate_fixture(snapshot: Dictionary) -> String:
	return String(_save_store().call("_validate_snapshot", snapshot))
