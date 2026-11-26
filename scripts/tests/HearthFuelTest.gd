extends "res://scripts/tests/FireLightingTest.gd"

## The hearth (doc 34, "The hearth"), a kept fire: it stands against a wall or in a recess dug for
## it, holds four pieces of fuel that real workers bring by day too, burns a log half a day and a
## coal a whole one by the game clock, takes coal only once the player switches it on, burns only
## while its room is cold without it, and its fuel, its clock and the switch come back from a save.
const KEPT := "base:furniture:hearth"
const COAL := "base:item:coal"
const PINE_WOOD := "base:material:pine"
const ORIGIN := Vector3i(44, 20, 46)   # in a recess in the north face of a wall along X; the fire faces -Z
const FACING := 2
const FUEL_SPOT := Vector3i(50, 21, 43)

var rooms: Node
var fires: RefCounted
var kept_def: Dictionary


func _run() -> void:
	create_timer(170).timeout.connect(func(): push_error("Hearth fuel timed out"); quit(1))
	await _setup_crafting_fixture()
	rooms = root.get_node("RoomManager")
	fires = furniture.get_fires()
	kept_def = furniture.get_defs()[KEPT]
	_test_placement()
	await _test_fuel()
	await _test_coal()
	_test_rooms()
	for failure in failures: push_error(failure)
	print("HEARTH_FUEL_OK: wall and recess placement, fuel by day, four pieces, clock, save, removal, coal by choice, warm rooms" if failures.is_empty() else "HEARTH_FUEL_FAILED: %d" % failures.size())
	quit(0 if failures.is_empty() else 1)


## It stands only against a wall three blocks high, and in a recess only one tall enough for it.
func _test_placement() -> void:
	_set_hour(12.0)
	_expect(kept_def.kept_fire.holds == 4 and load("res://scripts/components/RoomKinds.gd").piece_things(kept_def).has("fires"),
		"the hearth holds four pieces and counts as its room's fire")
	_expect(furniture._floor_placement_reason(kept_def, ORIGIN, FACING) == "wall", "with no wall behind it, the hearth can't be placed")
	_build_recess_wall(0)
	_expect(furniture._floor_placement_reason(kept_def, ORIGIN + Vector3i(0, 0, -1), FACING).is_empty(), "against a flat wall it stands a block proud")
	_build_recess_wall(2)
	_expect(not furniture._floor_placement_reason(kept_def, ORIGIN, FACING).is_empty(), "a recess two blocks tall is too low for it")
	_build_recess_wall(3)
	_expect(furniture._floor_placement_reason(kept_def, ORIGIN, FACING).is_empty(), "a recess four wide, three tall and one deep takes it")
	_expect(furniture._floor_placement_reason(kept_def, ORIGIN + Vector3i(1, 0, 0), FACING) != "", "it does not fit a block along, half out of its recess")
	# The Place tool says why: no wall behind it in the open, and what it is where it fits.
	_expect(_hint(Vector3i(44, 20, 40)).begins_with("Needs solid wall behind it"), "away from a wall the Place tool says it needs one: %s" % _hint(Vector3i(44, 20, 40)))
	_expect(_hint(ORIGIN).begins_with("4 × 1 hearth, against a wall"), "in its recess the Place tool names it: %s" % _hint(ORIGIN))
	furniture.deactivate()


## Real workers fill it by day, one piece burns at a time by the clock, and a save keeps it all.
func _test_fuel() -> void:
	var hearth = _install(KEPT, ORIGIN, FACING)
	var anchor: Vector3i = furniture.room_cells(hearth)[0]
	var units := int(kept_def.heat_source.heat_units)
	fires.tick()
	_expect(hearth.fire_log.is_empty() and not _lit_visuals(hearth) and not rooms._heat_cells.has(anchor), "a hearth installs cold: no flame, no heat")
	_expect(fires.work.size() == 1 and fires.work.get_source(hearth.installed_id).lease_id() < 0 and _code(hearth) == "out_none",
		"by day it asks for fuel at once, and says there is no wood: %s" % _code(hearth))
	_expect(_fire_row(hearth) == "Out · no wood to burn" and _rows(hearth).get("Fuel") == "0 of 4 pieces" and _rows(hearth).get("Burns") == "Wood only",
		"its window says so, and that it burns wood only: %s" % str(_rows(hearth)))
	var source = fires.work.get_source(hearth.installed_id)
	_expect(source.display_name() == "Bring fuel to the hearth" and not COAL in source.fuel_keys and PINE in source.fuel_keys, "its job brings wood, not coal")
	var stands: Array[Vector3i] = source.work_stands(worker.current_cell())
	_expect(not stands.is_empty() and stands.all(func(cell: Vector3i) -> bool: return cell.z == ORIGIN.z - 1), "its worker stands before the opening: %s" % str(stands))
	# Five logs: workers bring four, the first lights it, three wait beside the fire.
	drops.spawn_drop(PINE, 5, FUEL_SPOT)
	fires.update_leases()
	var lit_with := 0
	for i in 6000:
		if hearth.fire_fuel.size() == 3: break
		if lit_with == 0 and not hearth.fire_log.is_empty(): lit_with = _loose(PINE)
		await _fire_tick()
	_expect(lit_with == 4, "the first log a worker brings lights it at once, by day: %d logs were left" % lit_with)
	_expect(hearth.fire_log == PINE and hearth.fire_fuel.size() == 3 and _loose(PINE) == 1 and fires.work.size() == 0 and worker.current_task_id < 0,
		"workers fill it to four pieces and no further: burning %s, waiting %d, loose %d" % [hearth.fire_log, hearth.fire_fuel.size(), _loose(PINE)])
	var waiting: Node3D = hearth.node.get_node_or_null("FireFuel")
	var burning_log: Node3D = hearth.node.get_node_or_null("FireLog")
	_expect(_lit_visuals(hearth) and burning_log != null and String(burning_log.get_meta("item_key", "")) == PINE and waiting != null and waiting.get_child_count() == 3,
		"it shows its flame, the log it burns and the three that wait")
	_expect(burning_log != null and absf(burning_log.global_position.x - 46.0) < .05 and absf(burning_log.global_position.z - 46.5) < .05, "the burning log lies in the middle of the opening")
	if waiting != null and waiting.get_child_count() == 3:
		var lower: Node3D = waiting.get_child(0)
		var upper: Node3D = waiting.get_child(2)
		print("HEARTH_FUEL waiting heights: lower %.3f upper %.3f" % [lower.position.y, upper.position.y])
		_expect(is_equal_approx(lower.position.x, upper.position.x) and upper.position.y > lower.position.y + .2 and upper.position.y < lower.position.y + .6,
			"the third log lies on the first: %.2f over %.2f" % [upper.position.y, lower.position.y])
	_expect(int(rooms._heat_cells.get(anchor, 0)) == units and load("res://scripts/components/FurnitureFires.gd").burning(hearth), "a burning hearth counts its heat once")
	var first_until: float = hearth.fire_until
	clock_node.advance_hours(1.0)
	_expect(_code(hearth) == "burning_hours" and _fire_row(hearth) == "Burning · fuel for 47 hours" and _rows(hearth).get("Burning") == "Pine log · 11 hours left"
		and _rows(hearth).get("Fuel") == "4 of 4 pieces", "an hour on, its window gives the fuel left: %s" % str(_rows(hearth)))
	_expect(String(furniture.get_explorer_data("installed:%d" % hearth.installed_id).status.text) == "Burning · fuel for 47 hours", "and the panel's line is the fuel left")
	# Half a day: the first log is spent, the next burns on from it, and the fifth log is sent for.
	clock_node.advance_hours(11.5)
	fires.tick()
	_expect(hearth.fire_log == PINE and hearth.fire_fuel.size() == 2 and is_equal_approx(hearth.fire_until, first_until + 0.5),
		"after twelve hours the first log is spent and the next burns on from it: until %.3f, was %.3f" % [hearth.fire_until, first_until])
	_expect(int(rooms._heat_cells.get(anchor, 0)) == units and _lit_visuals(hearth) and hearth.node.get_node("FireFuel").get_child_count() == 2, "its heat is still counted once, and two logs wait")
	_expect(fires.work.size() == 1, "with room for a piece it asks for one more")
	for i in 2000:
		if hearth.fire_fuel.size() == 3: break
		await _fire_tick()
	_expect(hearth.fire_fuel.size() == 3 and _loose(PINE) == 0 and fires.work.size() == 0, "a worker brings the fifth log, and it holds four again")
	# A save keeps the burning piece, its clock and the pieces that wait.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(furniture.serialize_state()))
	var entry: Dictionary = saved.installed.filter(func(piece: Dictionary) -> bool: return piece.key == KEPT)[0]
	_expect(entry.fire_log == PINE and entry.fire_fuel.size() == 3 and is_equal_approx(float(entry.fire_until), hearth.fire_until) and not entry.has("fire_choice"),
		"a save holds the burning log, when it is spent and the three that wait")
	var until: float = hearth.fire_until
	furniture._teardown_installed(hearth.installed_id, false)
	_expect(_loose(PINE) == 3 and not rooms._heat_cells.has(anchor) and fires.work.size() == 0, "removing it drops the logs that waited; the burning one is lost with the fire: %d loose" % _loose(PINE))
	_clear_loose()
	furniture.restore_state(saved)
	hearth = furniture._installed.values().filter(func(piece): return piece.furniture_key == KEPT)[0]
	# A load rebuilds the rooms after the furniture, and a kept fire waits for that before it is
	# tended: until then a sealed room reads as none, and a warm room's hearth would light.
	clock_node.advance_hours(60.0)
	fires.tick()
	_expect(hearth.fire_log == PINE and hearth.fire_fuel.size() == 3, "a loaded hearth is left as it was saved until its rooms are known again")
	clock_node.hour -= 12.0
	clock_node.day -= 2
	rooms._rebuild_all_rooms()
	fires.tick()
	_expect(hearth.fire_log == PINE and hearth.fire_fuel.size() == 3 and is_equal_approx(hearth.fire_until, until) and _lit_visuals(hearth)
		and hearth.node.get_node_or_null("FireFuel") != null and hearth.node.get_node("FireFuel").get_child_count() == 3,
		"a loaded hearth burns the same log to the same hour, with its three logs waiting")
	_expect(int(rooms._heat_cells.get(anchor, 0)) == units and fires.work.size() == 0, "and counts its heat once, asking for nothing")
	# Two and a half days with nothing brought: every piece burns in turn, then it is out.
	clock_node.advance_hours(60.0)
	fires.tick()
	_expect(hearth.fire_log.is_empty() and hearth.fire_fuel.is_empty() and not _lit_visuals(hearth) and hearth.node.get_node_or_null("FireFuel") == null
		and not rooms._heat_cells.has(anchor), "left unfed it burns its four logs in turn and goes out")
	_expect(_code(hearth) == "out_none" and fires.work.size() == 1, "then it asks for fuel again")
	# Marked for uninstall it takes no more fuel.
	drops.spawn_drop(PINE, 1, FUEL_SPOT)
	hearth.set_uninstall(true)
	fires.update_leases()
	_expect(fires.work.size() == 0 and furniture.get_fires().choice_action(hearth).is_empty(), "a hearth marked for uninstall asks for no fuel")
	hearth.set_uninstall(false)
	furniture._teardown_installed(hearth.installed_id, false)
	_clear_loose()


## Coal burns twice as long, and only where the player has switched it on.
func _test_coal() -> void:
	var hearth = _install(KEPT, ORIGIN, FACING)
	var id := "installed:%d" % hearth.installed_id
	drops.spawn_drop(COAL, 2, FUEL_SPOT)
	fires.tick()
	fires.update_leases()
	var source = fires.work.get_source(hearth.installed_id)
	_expect(source != null and source.lease_id() < 0 and not COAL in source.fuel_keys and _code(hearth) == "out_none",
		"with coal lying by and the switch off, it still waits for wood")
	_expect(_action(id) == "Burn coal", "its window offers to burn coal: %s" % _action(id))
	furniture.perform_explorer_action(id, "fire_choice")
	_expect(hearth.fire_choice and _action(id) == "Burn wood only" and _rows(hearth).get("Burns") == "Coal first, then wood", "switched on, it burns coal first")
	source = fires.work.get_source(hearth.installed_id)
	_expect(source != null and source.fuel_keys == ([COAL] as Array) and source.lease_id() >= 0, "and its job now brings coal")
	drops.spawn_drop(PINE, 1, FUEL_SPOT + Vector3i(0, 0, 1))
	for i in 6000:
		if hearth.fire_fuel.size() == 2: break
		await _fire_tick()
	var hours: float = (hearth.fire_until - clock_node.elapsed_days()) * 24.0
	_expect(hearth.fire_log == COAL and absf(hours - 24.0) < .01, "a coal burns a whole day: %.2f hours" % hours)
	_expect(hearth.fire_fuel.size() == 2 and String(hearth.fire_fuel[0].item) == COAL and String(hearth.fire_fuel[1].item) == PINE,
		"both coals are brought before the log, which follows once the coal is gone: %s" % str(hearth.fire_fuel))
	_expect(_code(hearth) == "burning_days" and _fire_row(hearth) == "Burning · fuel for 2 days", "sixty hours of fuel read as two days: %s" % _fire_row(hearth))
	# Switched off again, the coal already beside the fire still burns in its turn.
	furniture.perform_explorer_action(id, "fire_choice")
	clock_node.advance_hours(25.0)
	fires.tick()
	_expect(not hearth.fire_choice and hearth.fire_log == COAL and hearth.fire_fuel.size() == 1, "switched off, the coal that waited still burns in its turn")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(furniture.serialize_state()))
	_expect(not saved.installed[0].has("fire_choice"), "a save keeps the switch only while it is on")
	furniture.perform_explorer_action(id, "fire_choice")
	saved = JSON.parse_string(JSON.stringify(furniture.serialize_state()))
	furniture._teardown_installed(hearth.installed_id, false)
	furniture.restore_state(saved)
	rooms._rebuild_all_rooms()
	hearth = furniture._installed.values().filter(func(piece): return piece.furniture_key == KEPT)[0]
	_expect(hearth.fire_choice and hearth.fire_log == COAL, "a loaded hearth keeps its switch and its coal")
	furniture._teardown_installed(hearth.installed_id, false)
	_clear_loose()


## In a sealed room it burns only while the room is cold without it, and a piece once lit burns out.
## The fire tests' 6 x 6 x 4 hut: about 19°C on a summer night and -2°C in winter.
func _test_rooms() -> void:
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	for x in range(80, 88):
		for z in range(60, 68):
			for y in range(21, 26):
				if x in [83, 84] and z == 60 and y < 25: continue
				if x in [80, 87] or z in [60, 67] or y == 25: world.set_block(x, y, z, stone)
	_install("base:furniture:door_2", Vector3i(83, 20, 60))
	var hearth = _install(KEPT, Vector3i(82, 20, 66), 2)
	rooms._rebuild_all_rooms()
	_night("summer", rooms, fires)
	_expect(not rooms.get_room_at(Vector3i(82, 21, 66)).is_empty() and rooms.room_counts(rooms.get_room_at(Vector3i(82, 21, 66))).get("fires", 0) == 1,
		"the hut is a sealed room, and the hearth is its fire")
	fires.feed(hearth, PINE, PINE_WOOD)
	fires.feed(hearth, PINE, PINE_WOOD)
	_expect(hearth.fire_log.is_empty() and hearth.fire_fuel.size() == 2 and _code(hearth) == "banked" and _fire_row(hearth) == "Unlit · the room is warm enough",
		"in a warm room its fuel waits unlit: %s" % _code(hearth))
	_expect(hearth.node.get_node_or_null("FireFuel") != null and not _lit_visuals(hearth), "the waiting logs show beside the cold fire")
	_night("autumn", rooms, fires)
	var cold: float = rooms.get_room_at(Vector3i(82, 21, 66)).temp_c
	_expect(hearth.fire_log == PINE and hearth.fire_fuel.size() == 1, "when the room turns cold it lights from its own fuel, with no worker")
	rooms._rebuild_all_rooms()
	var warmed: float = rooms.get_room_at(Vector3i(82, 21, 66)).temp_c
	_expect(rooms.comfort_label(warmed) == "Comfortable", "and makes the autumn hut comfortable: %.1f°C, from %.1f°C" % [warmed, cold])
	# The next summer: the piece that burns is not put out, but the next one is not lit.
	clock_node.year += 1
	clock_node.season = "summer"
	clock_node.day = 1
	clock_node.hour = 23.0
	hearth.fire_until = clock_node.elapsed_days() + 0.25
	rooms._on_hour_changed(23)
	fires.tick()
	_expect(hearth.fire_log == PINE and not fires.needed(hearth), "a piece once lit burns on though the room no longer needs it")
	clock_node.advance_hours(7.0)
	fires.tick()
	_expect(hearth.fire_log.is_empty() and hearth.fire_fuel.size() == 1 and _code(hearth) == "banked", "when it is spent the next piece waits for the cold: %s" % _code(hearth))


## A wall two blocks thick along X, five high, with a recess four wide and `tall` high in its north face.
func _build_recess_wall(tall: int) -> void:
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	for x in range(42, 50):
		for y in range(21, 26):
			world.set_block(x, y, 47, stone)
			world.set_block(x, y, 46, blocks.AIR_ID if x >= 44 and x <= 47 and y <= 20 + tall else stone)
	# The walkable floor is cached by chunk, and a chunk's change is told a frame later.
	for x in [44, 48]: root.get_node("NavGrid").refresh_mined_block(Vector3i(x, 21, 46))


## The Place tool's hint for the hearth at `origin`, facing as the tests place it.
func _hint(origin: Vector3i) -> String:
	furniture.activate_for(KEPT)
	furniture._yaw = FACING
	furniture._hover_cell = origin
	furniture._hover_valid = furniture._placement_valid(origin)
	furniture._update_hint(origin)
	return String(furniture._visuals.hint_text)


func _clear_loose() -> void:
	for node in drops._loose.keys():
		drops.take(node)
		node.free()


func _code(piece) -> String:
	return String(fires.status(piece).code)


## The text of the hearth's fuel switch in its window, "" when it has none.
func _action(id: String) -> String:
	for action: Dictionary in furniture.get_explorer_data(id).get("actions", []):
		if String(action.id) == "fire_choice": return String(action.text)
	return ""
