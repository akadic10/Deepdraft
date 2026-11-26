extends "res://scripts/tests/ObjectExplorerTest.gd"

## Reuses the isolated flat world/picking helpers, then exercises actual scheduler
## assignment and DwarfAgent execution. No player saves or layout writes.
var tasks
var clock_node
var drops
var worker
var dock
var chop


func _run() -> void:
	create_timer(90).timeout.connect(func(): push_error("Tree felling test timed out"); quit(1))
	_setup_fixture()
	var oak_id := Vector2i(40,40)
	var oak := _spawn_tree("oak", "mature", oak_id)
	_aim_above(oak.position)
	await process_frame
	await process_frame
	# The Orders shelf routes to the existing felling owner and stays available.
	dock._dispatch("open_panel", "orders")
	_expect(dock._button_by_target.orders.button_pressed, "Orders highlights while its shelf is open")
	_expect(not dock._orders._buttons.chop.disabled and not dock._orders._buttons.has("farm"), "chop enabled, future farming omitted")
	dock._orders._buttons.chop.pressed.emit()
	_expect(chop.is_active() and dock._orders.is_open(), "Chop starts directly and keeps shelf open")
	dock._dispatch("open_panel", "orders")
	_expect(not dock._orders.is_open() and chop.is_active(), "closing shelf keeps the active chop tool")
	var screen := camera.unproject_position(oak.position + Vector3.UP)
	_click(screen)
	_expect(flora._tree_changes.has(oak_id), "normal viewport click designates tree")
	_expect(flora._felling_markers.has(oak_id), "designation has a visible marker")
	_expect(flora.get_explorer_data(oak_id).status.tone == "waiting", "a marked tree's line waits in amber: %s" % [flora.get_explorer_data(oak_id).status])
	var source = flora.work.sources.get(oak_id)
	if source == null:
		push_error("Cannot continue: click did not create a felling source")
		quit(1)
		return
	var original_lease: int = source.lease_id
	chop.designate_at_screen(screen)
	_expect(source.lease_id == original_lease and flora.work.sources.size() == 1, "repeat designation is idempotent")
	await _test_rectangle_designation(oak_id)
	dock.tool_requested.emit("mine_precision")
	_expect(not chop.is_active(), "another tool deactivates chop")
	dock._request_order_tool("chop")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	_expect(not chop.is_active(), "Escape exits chop tool")
	var factory = load("res://scripts/entities/DwarfFactory.gd").new()
	var data: Dictionary = factory.generate(101, {})
	data.erase("stats")   # Average in each, so the timings below are the plain ones (doc 41 "Stats")
	worker = factory.spawn(data, 101)
	scene.add_child(worker)
	worker.position = Vector3(34.5,21,40.5)
	worker.set_process(false)
	tasks.register_dwarf(worker)
	_expect(await _until_working(), "scheduler dispatches dwarf to tree perimeter")
	_expect(source.is_work_position(worker.current_cell()), "worker stands outside trunk footprint")
	_check_axe_grips()
	worker._process(1.0)
	var partial: float = source.state.work_seconds
	_expect(partial > 0 and partial < source.duration, "chopping accumulates source progress")
	clock_node.set_paused(true)
	var paused_pose: Transform3D = worker._hand_r.transform
	worker._process(4)
	_expect(is_equal_approx(source.state.work_seconds, partial), "paused chopping does not advance")
	_expect(worker._hand_r.transform.is_equal_approx(paused_pose), "pause freezes the axe and hands")
	clock_node.set_paused(false)
	var timer_before: float = worker._work_execution._swing_timer
	clock_node.set_speed(2)
	worker._process(.05)
	_expect(is_equal_approx(worker._work_execution._swing_timer,fposmod(timer_before-.1,worker._work_execution._swing_time)), "axe animation follows simulation speed")
	clock_node.set_speed(1)
	partial = float(source.state.work_seconds)
	worker.force_interrupt()
	_check_stowed_axe("interruption")
	_expect(source.reserved_by == -1 and source.lease_id == original_lease, "interrupt releases reservation and retains lease")
	_expect(is_equal_approx(source.state.work_seconds, partial), "interrupt preserves work")
	_expect(await _until_working(), "interrupted job resumes")
	worker.dev_make_tired()
	worker._process(.1)
	_expect(worker.is_sleeping() and source.reserved_by == -1, "sleep releases tree")
	_check_stowed_axe("sleep")
	_expect(is_equal_approx(source.state.work_seconds, partial), "sleep preserves work")
	worker.sleep = 1.0 # a whole rest: waking keeps the meter it filled
	worker._wake_up()
	_expect(await _until_working(), "job resumes after waking")
	explorer.select_object(flora, oak_id)
	if OS.get_cmdline_user_args().has("--capture"):
		root.size = Vector2i(1680, 1000)
		explorer._window.position = Vector2(24, 150)
		dock._request_order_tool("chop")
		dock._open_action_panel("orders")
		await _capture(oak, "res://tmp/tree_felling_review/felling.png")
		dock._request_order_tool("")
	explorer._perform_action("cancel_felling")
	_check_stowed_axe("cancel")
	_expect(worker.current_task_id == -1 and not flora.work.sources.has(oak_id), "explorer cancellation stops assigned dwarf")
	_expect(not flora._tree_changes[oak_id].designated and is_equal_approx(flora._tree_changes[oak_id].work_seconds, partial), "cancel preserves partial work")
	# JSON round trip into a fresh owner: restore before a visual exists.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(flora.serialize_state()))
	flora._despawn_column(Vector2i(oak_id.x >> 4, oak_id.y >> 4))
	flora.free()
	flora = load("res://scripts/systems/SurfaceFloraSpawner.gd").new()
	flora.name = "RestoredFlora"
	scene.add_child(flora)
	flora.set_process(false)
	flora.restore_state(saved)
	chop._flora = flora
	# JSON numbers parse as floats; normalize both snapshots before comparing.
	_expect(JSON.parse_string(JSON.stringify(flora.serialize_state())) == saved, "cancelled progress round trips before visual spawning")
	_spawn_tree("oak", "mature", oak_id)
	flora.designate_felling(oak_id)
	_expect(await _until_working(), "restored partial tree can be re-designated")
	source = flora.work.sources[oak_id]
	# Season swap during work: no lost progress, reservation or lease.
	flora._ready_to_spawn = true
	var standing_tree: Node3D = flora._trees[oak_id].node
	flora._on_season_changed("winter")
	_expect(root.get_node("PlacedEntityRegistry").occupies(Vector3i(40,21,40)), "season rebuild preserves trunk navigation occupancy")
	_expect(source.reserved_by == worker.dwarf_id and is_equal_approx(source.state.work_seconds, partial), "season swap preserves live job")
	flora._refresh_tree_crop_visual(oak_id)
	_expect(flora._trees[oak_id].node == standing_tree, "season swaps art without replacing the working tree body")
	_expect(await _until_felled(oak_id), "dwarf completes felling")
	_check_stowed_axe("completion")
	_expect(flora._trees[oak_id].node == null and flora.get_explorer_data(oak_id).is_empty(), "felled tree disappears and cannot be inspected")
	_expect(not flora._felling_markers.has(oak_id), "felling removes the axe marker")
	_expect(not root.get_node("PlacedEntityRegistry").occupies(Vector3i(40,21,40)), "felling removes trunk occupancy")
	var oak_logs := _log_yield("oak", "mature")
	_expect(oak_logs > 0 and _item_count("base:item:oak_log") == oak_logs, "mature oak drops its authored raw logs")
	# The logs lie one to a tile over the cleared 3x3 footprint, not in one heap.
	var log_tiles := {}
	for item: Node3D in drops._loose:
		if drops._loose[item] == "base:item:oak_log":
			var tile: Vector3i = drops.item_floor_cell(item)
			log_tiles[tile] = int(log_tiles.get(tile, 0)) + 1
	_expect(log_tiles.size() == mini(oak_logs, 9) and log_tiles.has(Vector3i(41,20,41)), "felled logs spread one to a tile from the stump's centre")
	_expect(log_tiles.keys().all(func(t: Vector3i) -> bool: return t.y == 20 and t.x >= 40 and t.x < 43 and t.z >= 40 and t.z < 43), "felled logs stay on the cleared footprint")
	# A felled tree gives seed to plant again (owner, 2026-11-26): a mature tree one, every time.
	_expect(_loose_by_tile("base:item:oak_acorn") == {Vector3i(41,20,41): 1}, "a felled mature oak leaves one acorn at the stump's centre: %s" % [_loose_by_tile("base:item:oak_acorn")])
	_expect(not drops._missing_models.has("res://assets/models/items/wood/oak_log.glb"), "oak drops use the real timber model")
	_expect(_item_count("base:item:oak_stave") == 0, "felling never creates crafted staves")
	var drop_count: int = drops.get_stats().loose
	_expect(not source.advance_work(worker.dwarf_id, 100), "completion cannot run twice")
	_expect(drops.get_stats().loose == drop_count, "duplicate completion produces no drops")
	_expect(_spawn_tree("oak", "mature", oak_id) == null, "seasonal/streaming instancing rejects a felled tree")
	saved = JSON.parse_string(JSON.stringify(flora.serialize_state()))
	flora.restore_state(saved)
	_expect(_spawn_tree("oak", "mature", oak_id) == null and drops.get_stats().loose == drop_count, "restoring tombstone does not respawn tree or replay drops")
	# Active designation and partial work reconstruct one unreserved job on load.
	var pine_id := Vector2i(64,40)
	_spawn_tree("pine", "mature", pine_id)
	flora.designate_felling(pine_id)
	_expect(await _until_working(), "second job starts")
	worker._process(.5)
	var pine_work: float = flora._tree_changes[pine_id].work_seconds
	saved = JSON.parse_string(JSON.stringify(flora.serialize_state()))
	flora.restore_state(saved)
	_expect(flora.work.sources[pine_id].reserved_by == -1 and is_equal_approx(flora._tree_changes[pine_id].work_seconds, pine_work), "load rebuilds lease without stale dwarf reservation")
	_expect(await _until_felled(pine_id), "restored pending work completes")
	var cones := _loose_by_tile("base:item:pine_cone")
	_expect(_loose_by_tile("base:item:pine_log").size() == 4 and cones.values() == [1] and cones.keys()[0].x in [64, 65] and cones.keys()[0].z in [40, 41],
		"a felled mature pine leaves a log on each tile of its 2 × 2 stump and one cone on one of them: %s" % [cones])
	# Saplings can be cleared without gaining a timber yield.
	var sapling_id := Vector2i(68,44)
	_spawn_tree("pine", "sapling", sapling_id)
	flora.designate_felling(sapling_id)
	drop_count = drops.get_stats().loose
	_expect(await _until_felled(sapling_id), "sapling clearing completes")
	_expect(drops.get_stats().loose == drop_count, "saplings yield no timber")
	# Tree yields enter the existing haul pipeline and its Wood filter unchanged.
	var storage = root.get_node("StockpileManager")
	storage.set_process(false)
	storage._process(.3)
	var zone = load("res://scripts/components/StockpileZoneComponent.gd").new()
	var cells: Array[Vector3i] = []
	for x in range(52,56):
		for z in range(35,39):
			cells.append(Vector3i(x,20,z))
	zone.setup(501, cells)
	zone.filter_tags.assign(["stockpile_wood"])
	storage.register_zone(zone)
	for item in ["oak_log", "pine_log", "apple_log", "juniper_log"]:
		var definition: Dictionary = drops.get_item_def("base:item:%s" % item)
		_expect(zone.accepts(definition.get("material_tags", [])), "%s matches the Wood stockpile filter" % item)
	for i in range(2400):
		storage._process(.3)
		tasks._run_scheduler()
		worker._process(.1)
		if storage.get_total("base:item:oak_log") == oak_logs:
			break
		if i % 30 == 0:
			await process_frame
	_expect(storage.get_total("base:item:oak_log") == oak_logs and _item_count("base:item:oak_log") == 0, "felled oak logs are hauled into the wood stockpile")
	worker.force_interrupt()
	storage.deregister_zone(zone)
	# Fully blocked work backs off and remains designated.
	var blocked_id := Vector2i(80,80)
	_spawn_tree("juniper", "mature", blocked_id)
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		for y in range(21,26):
			world.set_block(80 + offset.x, y, 80 + offset.y, stone)
	await process_frame
	flora.designate_felling(blocked_id)
	tasks._run_scheduler()
	var blocked_task = tasks.get_task(flora.work.sources[blocked_id].lease_id)
	_expect(blocked_task.retry_at > Time.get_ticks_msec() and flora._tree_changes[blocked_id].designated, "unreachable tree backs off without losing designation")
	# The player is told (doc 31, "No way found"): on the job at once, and once in Events when it
	# has been turned away as often as task_unreachable asks.
	_expect(blocked_task.wait_reason == Task.NO_WAY, "a tree nobody can walk to says so on its job: %s" % blocked_task.wait_reason)
	var events: Node = root.get_node("EventLog")
	var said: int = events.entries().size()
	for turn in range(4):
		if blocked_task.blocked_count >= 3: break
		blocked_task.retry_at = 0
		tasks._run_scheduler()
	events._process(float(events.config.no_way_gather_seconds) + 1.0)
	var told: Dictionary = events.entries()[0] if events.entries().size() > said else {}
	_expect(events.entries().size() == said + 1 and told.get("line", "") == "no_way" and told.get("fields", {}) == {"job": "FELL_TREE", "count": 1}
		and told.get("text", "") == "No way found to a tree marked for felling.",
		"a tree turned away three times is said once in Events: %s after %d turns" % [told, blocked_task.blocked_count])
	blocked_task.retry_at = 0
	tasks._run_scheduler()
	events._process(float(events.config.no_way_gather_seconds) + 1.0)
	_expect(events.entries().size() == said + 1, "and not again while it goes on waiting")
	flora.cancel_felling(blocked_id)
	# A built block on a stump tile is passed over; extra logs wrap round the open tiles.
	world.set_block(90, 21, 90, stone)
	var stump: Array[Vector3i] = [Vector3i(90,21,90), Vector3i(91,21,90)]
	drops.spawn_spread("base:item:juniper_log", 3, stump)
	var spread := {}
	for item: Node3D in drops._loose:
		if drops._loose[item] == "base:item:juniper_log" and drops.item_floor_cell(item).x >= 90:
			var tile: Vector3i = drops.item_floor_cell(item)
			spread[tile] = int(spread.get(tile, 0)) + 1
	_expect(spread == {Vector3i(91,20,90): 3}, "a blocked stump tile is passed over and the logs wrap round the open one")
	# The smallest stump has room for it all: a mature juniper's two logs and its seed share its one tile.
	var small_id := Vector2i(60,46)
	_spawn_tree("juniper", "mature", small_id)
	flora.designate_felling(small_id)
	_expect(await _until_felled(small_id), "a mature juniper is felled")
	var small_logs := _loose_by_tile("base:item:juniper_log")
	small_logs.erase(Vector3i(91,20,90))
	_expect(small_logs == {Vector3i(60,20,46): 2} and _loose_by_tile("base:item:juniper_seed") == {Vector3i(60,20,46): 1},
		"a 1 × 1 stump holds the juniper's two logs and its seed: %s, %s" % [small_logs, _loose_by_tile("base:item:juniper_seed")])
	# Old saves with no forestry changes remain valid.
	flora.restore_state({})
	_expect(flora.serialize_state().trees.is_empty(), "empty legacy forestry state accepted")
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("TREE_FELLING_OK: click/rectangle input, axe markers, worker execution, cancel/sleep/resume, pause, season, JSON restore, timber drops/spread/hauling, occupancy, saplings, unreachable retries")
	quit(0 if failures.is_empty() else 1)


func _setup_fixture() -> void:
	root.get_node("SaveManager").set_process(false)
	root.get_node("RoomManager").set_process(false)
	clock_node = root.get_node("WorldClock")
	clock_node.set_process(false)
	clock_node.set_paused(false)
	clock_node.set_speed(1)
	tasks = root.get_node("TaskManager")
	tasks.set_process(false)
	root.get_node("WorldGenerator").world_seed = 1234
	# This flat synthetic world still services baseline queries during real edits.
	var generator = root.get_node("WorldGenerator")
	generator._cache_block_ids()
	generator.heightmap.resize(1024*1024)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(1024*1024)
	generator.waterline_map.fill(-1)
	world = root.get_node("WorldData")
	blocks = root.get_node("BlockRegistry")
	_build_floor()
	scene = Node3D.new()
	root.add_child(scene)
	current_scene = scene
	manager = load("res://scripts/ui/UIWindowManager.gd").new()
	manager.name = "Windows"
	scene.add_child(manager)
	manager._layout_loaded = false
	drops = load("res://scripts/systems/ItemDropManager.gd").new()
	scene.add_child(drops)
	flora = load("res://scripts/systems/SurfaceFloraSpawner.gd").new()
	flora.name = "Flora"
	scene.add_child(flora)
	flora.set_process(false)
	dock = load("res://scripts/ui/DockUI.gd").new()
	dock.name = "Dock"
	dock.window_manager_path = NodePath("../Windows")
	scene.add_child(dock)
	explorer = load("res://scripts/ui/ObjectExplorerController.gd").new()
	explorer.name = "Explorer"
	explorer.window_manager_path = NodePath("../Windows")
	scene.add_child(explorer)
	chop = load("res://scripts/systems/TreeFellingController.gd").new()
	chop.dock_ui_path = NodePath("../Dock")
	chop.flora_path = NodePath("../Flora")
	chop.explorer_path = NodePath("../Explorer")
	scene.add_child(chop)
	explorer._tools.append(chop)
	camera = Camera3D.new()
	scene.add_child(camera)
	camera.current = true
	root.size = Vector2i(1280, 800)
	root.get_node("WorldGenerator")._maps_ready = true


func _test_rectangle_designation(oak_id: Vector2i) -> void:
	var sapling_id := Vector2i(48,42)
	var juniper_id := Vector2i(48,49)
	var outside_id := Vector2i(70,70)
	_spawn_tree("pine", "sapling", sapling_id)
	_spawn_tree("juniper", "mature", juniper_id)
	_spawn_tree("pine", "sapling", outside_id)
	explorer.clear_selection()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 65
	_aim_above(Vector3(45,21,45))
	await process_frame
	var a := camera.unproject_position(Vector3(38.2,21,38.2))
	var b := camera.unproject_position(Vector3(53.8,21,53.8))
	_mouse_button(a, true)
	_mouse_motion(b)
	_expect(chop._box_select and chop._preview_trees.size() == 3, "ground rectangle previews its three trees")
	_expect(not flora._tree_changes.has(sapling_id), "drag preview does not designate before release")
	# A camera pan must move the canvas projection on the very next frame,
	# even when the slower candidate-count timer has not fired yet.
	var polygon: PackedVector2Array = chop._selection._polygon.duplicate()
	chop._hover_elapsed = 0.0
	camera.position.x += .1
	chop._process(1.0 / 60.0)
	var corner := Vector3(chop._selection_rect.position.x, chop._anchor.y + 1.02, chop._selection_rect.position.y)
	_expect(chop._selection._polygon != polygon and chop._selection._polygon[0].is_equal_approx(camera.unproject_position(corner)), "marquee follows camera on the next frame before count timer")
	camera.position.x -= .1
	chop._process(1.0 / 60.0)
	if OS.get_cmdline_user_args().has("--capture"):
		await _capture_designation("rectangle")
	_mouse_button(b, false)
	_expect(flora.work.sources.size() == 3 and not flora._tree_changes.has(outside_id), "release marks only trees in rectangle")
	var sapling_lease: int = flora.work.sources[sapling_id].lease_id
	# Reverse drags select the same region and never duplicate leases.
	_mouse_button(b, true)
	_mouse_motion(a)
	_mouse_button(a, false)
	_expect(flora.work.sources.size() == 3 and flora.work.sources[sapling_id].lease_id == sapling_lease, "reverse rectangle is idempotent")
	flora._update_felling_marker_positions()
	var marker: Control = flora._felling_markers[sapling_id]
	var registry: Node = root.get_node("UIRegistry")
	var chop_icon: Texture2D = registry.get_dock_icon(registry.get_menu("orders").items.filter(func(entry): return entry.id == "chop")[0])
	_expect(marker.kind == "fell" and marker.get_picture() == chop_icon and marker.visible and marker.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"marked tree shows the Chop trees icon, non-interactive")
	var before := marker.position
	camera.position.x += 5
	flora._update_felling_marker_positions()
	_expect(marker.position != before, "axe follows camera movement")
	flora._on_slice_changed(19)
	_expect(not marker.visible, "slice-hidden tree hides its axe")
	_expect(flora.trees_in_felling_rect(Rect2i(38,38,16,16)).is_empty(), "rectangle excludes slice-hidden trees")
	flora._on_slice_changed(127)
	chop.deactivate()
	flora._update_felling_marker_positions()
	_expect(marker.visible, "axe remains after leaving Chop mode")
	if OS.get_cmdline_user_args().has("--capture"):
		await _capture_designation("axes")
	dock._request_order_tool("chop")
	# Escape discards an unfinished rectangle without marking the outside tree.
	_mouse_button(a, true)
	_mouse_motion(camera.unproject_position(Vector3(75,21,75)))
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	_mouse_button(b, false)
	_expect(not chop._dragging and not flora._tree_changes.has(outside_id), "Escape cancels rectangle")
	# Switching tools / losing window focus cancels a gesture too.
	dock._request_order_tool("chop")
	_mouse_button(a, true)
	_mouse_motion(b)
	dock.tool_requested.emit("mine_precision")
	_expect(not chop._dragging, "tool switch discards rectangle")
	dock._request_order_tool("chop")
	_mouse_button(a, true)
	chop._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_expect(not chop._dragging, "focus loss discards rectangle")
	flora.cancel_felling(sapling_id)
	flora.cancel_felling(juniper_id)
	_expect(not flora._felling_markers.has(sapling_id), "cancelling removes the axe")
	# A UI press must not begin a world drag; a world drag released over UI
	# must cancel instead of getting stuck or committing through that window.
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 30
	scene.add_child(ui_layer)
	var blocker := Panel.new()
	blocker.position = b - Vector2(20,20)
	blocker.size = Vector2(40,40)
	ui_layer.add_child(blocker)
	await process_frame
	_mouse_motion(b)
	_mouse_button(b, true)
	_expect(not chop._dragging, "pressing UI never starts rectangle")
	_mouse_button(b, false)
	_mouse_motion(a)
	_mouse_button(a, true)
	_mouse_motion(b)
	await process_frame
	_mouse_button(b, false)
	_expect(not chop._dragging and not flora._tree_changes[sapling_id].designated, "release over UI cancels rectangle")
	ui_layer.free()
	for id in [sapling_id, juniper_id, outside_id]:
		flora._remove_tree_visual(id)
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_aim_above(flora._trees[oak_id].node.position)
	await process_frame


func _mouse_button(position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	root.push_input(event, true)


func _mouse_motion(position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	root.push_input(event, true)


func _capture_designation(label: String) -> void:
	if scene.get_node_or_null("DesignationEnvironment") == null:
		var environment := WorldEnvironment.new()
		environment.name = "DesignationEnvironment"
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(.12,.16,.19)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color.WHITE
		env.ambient_light_energy = .7
		environment.environment = env
		scene.add_child(environment)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-55,-30,0)
		scene.add_child(sun)
	flora._update_felling_marker_positions()
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://tmp/tree_felling_review")
	root.get_texture().get_image().save_png("res://tmp/tree_felling_review/%s.png" % label)


func _spawn_tree(species_name: String, stage_name: String, id: Vector2i) -> Node3D:
	var species: Dictionary = flora._species_for_key("base:flora:%s_tree" % species_name)
	var stage: Dictionary = species.stages[stage_name]
	var cell := Vector3i(id.x,20,id.y)
	var path: String = flora.resolve_tree_model_for_season(stage, flora._season, cell)
	var node: Node3D = flora._instance_tree(species_name, path, stage_name, stage,
		id.x, id.y, 20, flora._footprint_for(species.placement, stage_name))
	if node != null:
		var column := Vector2i(id.x >> 4, id.y >> 4)
		if not flora._loaded_columns.has(column):
			flora._loaded_columns[column] = []
		flora._loaded_columns[column].append(node)
	return node


func _until_working() -> bool:
	for i in range(1500):
		tasks._run_scheduler()
		worker._process(.1)
		if worker._task_phase == worker.TaskPhase.FELL_WORKING:
			return true
		if i % 30 == 0:
			await process_frame
	return false


func _check_axe_grips() -> void:
	var pose: RefCounted = worker._felling_pose
	var axe: Node3D = pose.axe
	_expect(is_instance_valid(axe) and axe.visible and axe.get_parent() == worker._hand_r, "felling equips an axe on the right hand")
	var previous := Vector3.ZERO
	for phase in [0.0,.2,.36,.48,.56,.8]:
		pose.apply(phase,worker._work_execution._fell_contact)
		var right: Vector3 = worker._hand_r.global_transform * pose.PALM
		var left: Vector3 = worker._hand_l.global_transform * pose.PALM
		_expect(right.distance_to(axe.global_position) < .001, "lower grip stays on the axe shaft")
		_expect(left.distance_to(axe.global_transform * pose.SUPPORT_GRIP) < .001, "supporting hand stays on the axe shaft")
		if phase == .56:
			var edge: Vector3 = axe.global_transform * pose.CUTTING_EDGE
			_expect(edge.distance_to(worker.to_global(worker._work_execution._fell_contact)) < .001, "strike lands on the aimed trunk surface")
		if phase > 0:
			_expect(axe.global_position.distance_to(previous) > .001, "wind-up strike and recovery move the tool")
		previous = axe.global_position
	pose.apply(0.0,worker._work_execution._fell_contact)
	worker.apply_slice(19)
	_expect(not axe.is_visible_in_tree(), "slice hides axe with the dwarf")
	worker.apply_slice(127)
	_expect(axe.is_visible_in_tree(), "revealing dwarf restores visible axe")
	_expect(worker._hand_r.basis.determinant() < 0, "animation preserves right-hand mirroring")


func _check_stowed_axe(reason: String) -> void:
	worker._rig.begin_frame()   # the true pose under any crossfade (doc 298)
	_expect(not worker._felling_pose.axe.visible, "%s stows axe" % reason)
	_expect(worker._hand_r.scale.is_equal_approx(Vector3(-1,1,1)) and worker._foot_r.scale.is_equal_approx(Vector3(-1,1,1)), "%s preserves mirrored hands and boots" % reason)
	var offsets := {worker._hand_l:worker._rig.relaxed_hand(-1),worker._hand_r:worker._rig.relaxed_hand(1),worker._foot_l:Vector3(-.06,0,0),worker._foot_r:Vector3(.06,0,0)}
	for part in [worker._body,worker._head,worker._hand_l,worker._hand_r,worker._foot_l,worker._foot_r]:
		_expect(part.position.is_equal_approx(offsets.get(part,Vector3.ZERO)) and part.rotation.is_zero_approx(), "%s restores Balanced part offsets" % reason)


func _until_felled(id: Vector2i) -> bool:
	for i in range(1800):
		tasks._run_scheduler()
		worker._process(.1)
		if bool(flora._tree_changes.get(id, {}).get("felled", false)):
			return true
		if i % 30 == 0:
			await process_frame
	return false


## Logs a felled tree of this species and stage drops, read from its data.
func _log_yield(species: String, stage: String) -> int:
	var def: Dictionary = root.get_node("ContentRegistry").tree_species("base:flora:%s_tree" % species)
	for drop: Dictionary in def.stages[stage].harvest.yields:
		if drop.item == def.harvest_resource: return int(drop.count)
	return 0


func _item_count(key: String) -> int:
	var count := 0
	for item_key: String in drops._loose.values():
		if item_key == key:
			count += 1
	return count


## Loose goods of one kind by the tile they lie on: tile -> how many.
func _loose_by_tile(key: String) -> Dictionary:
	var tiles := {}
	for item: Node3D in drops.loose_items():
		if drops.item_key_of(item) != key: continue
		var tile: Vector3i = drops.item_floor_cell(item)
		tiles[tile] = int(tiles.get(tile, 0)) + drops.quantity_of(item)
	return tiles
