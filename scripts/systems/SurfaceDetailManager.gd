extends Node3D

## Stable seeded identities + saved edits, including transplanted shrub locations.
## Logical occupancy is installed
## for the whole layout before visual spawning, and never depends on the camera.
const Placement = preload("res://scripts/components/SurfaceDetailPlacement.gd")
const Pictures = preload("res://scripts/components/Pictures.gd")
const ClearingSource = preload("res://scripts/components/TreeFellingComponent.gd")
const Picking = preload("res://scripts/components/ObjectPicking.gd")
const Lighting = preload("res://scripts/components/UndergroundLighting.gd")
const Shrub = preload("res://scripts/components/ShrubSeason.gd")
const Woodland = preload("res://scripts/components/WoodlandCrops.gd")
@export var flora_path: NodePath
@export var slice_controller_path: NodePath
@export var visual_budget := 12
var _placement := Placement.new()
var _picking := Picking.new()
var _flora: Node
var _slice_y := SliceController.MAX_SLICE_Y
var _initialized := false
var _records: Dictionary = {}
var _changes: Dictionary = {}
var work := preload("res://scripts/components/WorkSourceTable.gd").new() # detail id -> clearing/harvest source
var _columns: Dictionary = {}
var _visual_queue: Array[String] = []
const SeasonalRefresh = preload("res://scripts/components/SeasonalRefreshQueue.gd")
var _seasonal_refresh := SeasonalRefresh.new()
var _models: Dictionary = {}
const OrderMarker = preload("res://scripts/ui/OrderMarker.gd")
var _markers: Dictionary = {} # detail id -> OrderMarker (projected UI, never a pick target)
var _marker_layer: CanvasLayer
var _material: StandardMaterial3D
var _initializing := false
var _registering_id := ""
var diagnostics: Dictionary = {}
var _next_plant_id := 1
var _growing: Dictionary = {} # Only player-created young shrubs; no world-wide tick scan.
var _regrowing: Dictionary = {} # Only harvested planted bushes awaiting another crop.
var _forage_claims: Dictionary = {} # Transient personal meals; crop progress stays in _changes.
## Woodland food (doc 42): when and where the wild crops near old trees come up and go.
var woodland := Woodland.new()


func _ready() -> void:
	add_to_group("surface_details")
	add_to_group("object_explorer_provider")
	add_to_group(SaveManager.OWNER_GROUP)
	_flora = get_node_or_null(flora_path) if not flora_path.is_empty() else get_tree().get_first_node_in_group("surface_flora")
	woodland.setup(self, _flora)
	_marker_layer = CanvasLayer.new()
	_marker_layer.layer = 19
	add_child(_marker_layer)
	_material = StandardMaterial3D.new()
	_material.vertex_color_use_as_albedo = true
	_material.roughness = 1.0
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	WorldData.block_changed.connect(_on_block_changed)
	WorldClock.season_changed.connect(_on_season_changed)
	WorldClock.hour_changed.connect(_on_growth_tick)
	PlacedEntityRegistry.occupancy_changed.connect(_on_occupancy_changed)
	var slice := get_node_or_null(slice_controller_path) if not slice_controller_path.is_empty() else null
	if slice != null:
		slice.connect("slice_changed", apply_slice)
		_slice_y = int(slice.call("get_slice_y"))


func _process(_delta: float) -> void:
	if not _initialized:
		if _flora == null or not bool(WorldGenerator.get_streaming_stats().get("maps_ready", false)):
			return
		initialize_layout()
	for i in range(mini(visual_budget, _visual_queue.size())):
		_spawn_visual(_visual_queue.pop_back())
	_seasonal_refresh.drain(_spawn_visual)
	_update_markers()


## True once the detail layout has been built (visuals may still be queued).
func is_initialized() -> bool:
	return _initialized

## Detail ids whose footprint touches this column.
func ids_in_column(column: Vector2i) -> Array:
	return _columns.get(column, [])

## The saved change for a detail id, or {}.
func get_change(id: String) -> Dictionary:
	return _changes.get(id, {})

## The generated record for a detail id, or {}.
func get_record(id: String) -> Dictionary:
	return _records.get(id, {})


func is_loading_complete() -> bool:
	return _initialized and _visual_queue.is_empty() and _seasonal_refresh.loading_pending_count()==0


func initialize_layout(reverse_order := false) -> void:
	if _initialized or _flora == null:
		return
	var started := Time.get_ticks_usec()
	_initializing = true
	var keys: Array = SurfaceDetailRegistry.definitions.keys()
	keys.sort()
	var candidates: Array[Dictionary] = []
	for key: String in keys:
		var definition := SurfaceDetailRegistry.get_definition(key)
		if not definition.has("placement"): continue # Woodland food comes up by the day, not with the world.
		var size := int(definition.placement.cell_size)
		var cells: Array[Vector2i] = []
		for x in range(ceili(float(WorldData.WORLD_SIZE_X) / size)):
			for z in range(ceili(float(WorldData.WORLD_SIZE_Z) / size)):
				cells.append(Vector2i(x, z))
		if reverse_order: cells.reverse()
		for cell: Vector2i in cells:
			var record := _placement.candidate(key, definition, cell, _flora)
			if not record.is_empty(): candidates.append(record)
	# Arbitrate immutable candidates before applying player removals. Clearing a
	# boulder must never create a previously rejected scree clump on reload.
	candidates.sort_custom(func(a: Dictionary, b: Dictionary):
		var ap := int(SurfaceDetailRegistry.get_definition(a.definition).get("placement_priority", 0))
		var bp := int(SurfaceDetailRegistry.get_definition(b.definition).get("placement_priority", 0))
		return ap > bp if ap != bp else a.id < b.id)
	var occupied_base: Dictionary = {}
	var plant_areas: Dictionary = {}
	for record: Dictionary in candidates:
		var definition := SurfaceDetailRegistry.get_definition(record.definition)
		var width := int(definition.footprint)
		var margin := int(definition.placement.get("detail_margin", 0))
		var overlap := false
		for x in range(record.origin.x - margin, record.origin.x + width + margin):
			for z in range(record.origin.z - margin, record.origin.z + width + margin):
				if occupied_base.has(Vector2i(x,z)): overlap = true
		var area := Placement.planting_area(definition, record.origin)
		if definition.has("planting_radius"):
			for x in range(int(area.position.x), int(area.end.x)):
				for z in range(int(area.position.z), int(area.end.z)):
					for other: AABB in plant_areas.get(Vector2i(x,z), []):
						if area.intersects(other): overlap = true
		if overlap:
			_placement.reject("detail_overlap")
			continue
		for x in range(record.origin.x, record.origin.x + width):
			for z in range(record.origin.z, record.origin.z + width): occupied_base[Vector2i(x,z)] = true
		if definition.has("planting_radius"):
			for x in range(int(area.position.x), int(area.end.x)):
				for z in range(int(area.position.z), int(area.end.z)):
					var col := Vector2i(x,z)
					if not plant_areas.has(col): plant_areas[col] = []
					plant_areas[col].append(area)
		register_record(record)
	_initialized = true
	_initializing = false
	woodland.read_forest()
	diagnostics = {"seed": WorldGenerator.world_seed, "accepted": _records.size(),
		"rejections": _placement.rejection_counts.duplicate(), "layout_ms": (Time.get_ticks_usec() - started) / 1000.0}
	var counts: Dictionary = {}
	for record: Dictionary in _records.values():
		var category := String(SurfaceDetailRegistry.get_definition(record.definition).category)
		counts[category] = int(counts.get(category, 0)) + 1
	diagnostics["categories"] = counts
	print("Surface details: ", diagnostics)


func register_record(record: Dictionary) -> void:
	var id := String(record.id)
	if _records.has(id): return
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var width := int(definition.footprint)
	record["generated_origin"] = record.origin
	if _changes.get(id, {}).has("origin"):
		record.origin = SaveManager.unpack_v3i(_changes[id].origin)
		record.yaw = int(_changes[id].get("yaw", record.yaw))
	var origin: Vector3i = record.origin
	record["occupancy"] = -1
	record["node"] = null
	_records[id] = record
	for x in range(origin.x, origin.x + width):
		for z in range(origin.z, origin.z + width):
			var col := Vector2i(x, z)
			if not _columns.has(col): _columns[col] = []
			_columns[col].append(id)
	if bool(_changes.get(id, {}).get("removed", false)): return
	if not _supported(record) or _occupied(record):
		_remove(id, "terrain_or_structure")
		return
	if bool(definition.get("blocking", true)):
		_install_occupancy(record, definition)
	_visual_queue.append(id)
	if bool(_changes.get(id, {}).get("designated", false)): _ensure_source(id)


func _install_occupancy(record: Dictionary, definition: Dictionary) -> void:
	_registering_id = String(record.id)
	var width := int(definition.footprint)
	record.occupancy = PlacedEntityRegistry.register_box(record.origin + Vector3i.UP, Vector3i(width, int(definition.height), width))
	_registering_id = ""


func _block(pos: Vector3i) -> int:
	if WorldData.get_chunk_if_exists(pos.x >> 4, pos.y >> 4, pos.z >> 4) != null:
		return WorldData.get_block(pos.x, pos.y, pos.z)
	return WorldData.get_live_block(pos.x, pos.y, pos.z)


func _supported(record: Dictionary) -> bool:
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var o: Vector3i = record.origin
	for x in range(o.x, o.x + int(definition.footprint)):
		for z in range(o.z, o.z + int(definition.footprint)):
			if not BlockRegistry.is_solid(_block(Vector3i(x, o.y, z))): return false
			for y in range(o.y + 1, o.y + int(definition.height) + 1):
				# Flood damage is not enabled. Water blocks new planting but must
				# not delete existing plants during a later support check/load.
				if BlockRegistry.is_solid(_block(Vector3i(x, y, z))): return false
	return true


func _occupied(record: Dictionary) -> bool:
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var o: Vector3i = record.origin
	var exclude: Array[int] = [int(record.occupancy)]
	for x in range(o.x, o.x + int(definition.footprint)):
		for z in range(o.z, o.z + int(definition.footprint)):
			for y in range(o.y + 1, o.y + int(definition.height) + 1):
				if PlacedEntityRegistry.occupies(Vector3i(x, y, z), exclude): return true
	return false


func _spawn_visual(id: String) -> void:
	if not _records.has(id) or bool(_changes.get(id, {}).get("removed", false)): return
	var record: Dictionary = _records[id]
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var path := Shrub.model(definition, _changes.get(id, {})) if _is_shrub(id) else String(definition.models[int(record.variant)])
	if _is_decorative_plant(id): path = String(definition.seasonal_models[WorldClock.season][int(record.variant)])
	if is_instance_valid(record.node):
		if String(record.get("model_path", "")) == path: return
		record.node.visible = false
		record.node.queue_free()
		record.node = null
	record["model_path"] = path
	if not _models.has(path): _models[path] = load(path)
	var packed := _models[path] as PackedScene
	if packed == null: return
	var blocking := bool(definition.get("blocking", true))
	var body: Node3D = StaticBody3D.new() if blocking else Node3D.new()
	body.name = String(definition.display_name).replace(" ", "")
	if body is StaticBody3D:
		body.collision_layer = 2 # Terrain/camera layer 1 remains untouched.
		body.collision_mask = 0
	var width := int(definition.footprint)
	body.position = Vector3(record.origin) + Vector3(width * .5, 1, width * .5)
	var visual := packed.instantiate() as Node3D
	visual.rotation.y = int(record.yaw) * PI * .5
	body.add_child(visual)
	for mesh in preload("res://scripts/components/VoxelShadowSetup.gd").visual_meshes(body): mesh.material_override = _material
	if blocking:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(width, float(definition.height), width)
		shape.shape = box
		shape.position.y = box.size.y * .5
		body.add_child(shape)
	add_child(body)
	record.node = body
	record["bounds"] = Picking.world_bounds(visual)
	body.visible = record.origin.y <= _slice_y
	Lighting.bind_world_tree(body)
	_sync_marker(id)


func apply_slice(y: int) -> void:
	_slice_y = y
	for record: Dictionary in _records.values():
		if is_instance_valid(record.node): record.node.visible = record.origin.y <= y
	_update_markers()


func pick_explorer_object(start: Vector3, end: Vector3) -> Dictionary:
	var result := {}
	var nearest := start.distance_to(end)
	for id: String in _records:
		var bounds := get_explorer_bounds(id)
		if bounds.size == Vector3.ZERO or bounds.intersects_segment(start, end) == null: continue
		var distance := _picking.hit_distance(_records[id].node, start, end)
		if distance < nearest:
			nearest = distance
			result = {"id": id, "distance": distance}
	return result


func get_explorer_bounds(id: Variant) -> AABB:
	var record: Dictionary = _records.get(id, {})
	var node: Node3D = record.get("node")
	return record.get("bounds", AABB()) if is_instance_valid(node) and node.is_visible_in_tree() else AABB()


func get_explorer_data(id: Variant) -> Dictionary:
	if get_explorer_bounds(id).size == Vector3.ZERO: return {}
	var record: Dictionary = _records[id]
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var state: Dictionary = _changes.get(id, {})
	if _is_shrub(String(id)): return _shrub_explorer(String(id), definition, state)
	if _is_woodland(String(id)): return _woodland_explorer(String(id), definition, state)
	if definition.get("kind") == "flower": return _flower_explorer(String(id), definition, state)
	var marked := bool(state.get("designated", false))
	var gathering := String(definition.clearing.get("method", "break")) == "gather"
	var plant := _is_decorative_plant(String(id))
	var status := "Marked for gathering" if marked and gathering else "Marked for clearing" if marked else "Available" if gathering else "Standing"
	if plant: status = "Marked for clearing" if marked else "Partial work kept" if float(state.get("work_seconds",0)) > 0 else "Not marked"
	# An order's tone is settled with its words: amber while it waits, red while no route
	# reaches it, plain once work is under way.
	var tone := "waiting" if marked else "fine"
	var source: RefCounted = work.get_source(id)
	if source != null:
		var task := TaskManager.get_task(int(source.get("lease_id")))
		if task != null:
			if task.retry_at > Time.get_ticks_msec():
				status = "Awaiting reachable route"
				if marked: tone = "blocked"
			elif task.status == Task.Status.ASSIGNED: status = "Worker approaching"
			elif task.status == Task.Status.IN_PROGRESS:
				status = "Gathering stones" if gathering else "Breaking stone"
				tone = "fine"
			if plant and task.status == Task.Status.IN_PROGRESS:
				status = definition.clearing_activity
				tone = "fine"
	if float(state.get("work_seconds", 0)) > 0:
		status += " · %d%%" % mini(99, floori(float(state.work_seconds) / float(definition.clearing.work_seconds) * 100))
	if plant:
		return _compact({"title": definition.display_name, "rows": [
			["Appearance", definition.seasonal_labels[WorldClock.season]], ["Clearing", status]],
			"details": definition.description,
			"actions": [{"id": "cancel" if marked else "clear", "text": "Cancel clearing" if marked else definition.clear_label}]},
			id, status if marked else String(definition.seasonal_labels[WorldClock.season]), tone)
	var item := String(definition.clearing.item)
	return _compact({"title": definition.display_name, "rows": [
		["Clearing", status], ["Yield", "%d × Rough stone" % int(definition.clearing.count)]],
		"details": "Walkable loose stones. A worker can gather this clump. Construction displaces it without a yield. Partial work is kept if cancelled." if gathering else "Blocks movement and construction. A worker can break it from an open side. Partial work is kept if cancelled.",
		"actions": [{"id": "cancel" if marked else "clear", "text": "Cancel gathering" if marked and gathering else "Cancel clearing" if marked else "Gather stones" if gathering else "Clear boulder",
			"icon": "res://assets/ui/icons/cancel.png" if marked else "res://assets/ui/icons/clear_stones.png"}],
		"badge": {"icon": Pictures.item(item), "value": str(int(definition.clearing.count)),
			"tooltip": "Clearing yields %d rough stone" % int(definition.clearing.count)}},
		id, status, tone)


## The compact panel's fields (doc 260): the object itself as a live portrait, and one
## status line in its tone (an order waits in amber, a blocked one is red). The caller settles
## the tone where it settles the words.
func _compact(data: Dictionary, id: String, status: String, tone: String) -> Dictionary:
	data.family = "work"
	data.portrait = _records[id].node
	data.status = {"text": status, "tone": tone}
	return data


func perform_explorer_action(id: Variant, action: String) -> void:
	if action == "clear": designate_clearing(String(id))
	elif action == "harvest": designate_detail(String(id), "harvest_plants")
	elif action == "cancel": cancel_clearing(String(id))
	elif action == "uproot": designate_uproot(String(id))
	elif action == "move":
		var placer := get_tree().get_first_node_in_group("furniture_controller")
		if placer != null: placer.begin_shrub_move(String(id))
	elif action == "dev_mature": dev_mature_shrub(String(id))


func _state(id: String) -> Dictionary:
	if not _changes.has(id):
		_changes[id] = {"removed": false, "designated": false, "work_seconds": 0.0}
	return _changes[id]


func designate_clearing(id: String) -> bool:
	return designate_detail(id, "clear_shrubs" if _is_shrub(id) or _is_decorative_plant(id) else "clear_stones")


func _is_shrub(id: String) -> bool:
	return _records.has(id) and String(SurfaceDetailRegistry.get_definition(_records[id].definition).get("kind", "")) == "shrub"


func _is_transplantable(id: String) -> bool:
	return _records.has(id) and SurfaceDetailRegistry.get_definition(_records[id].definition).has("transplant")


func _is_decorative_plant(id: String) -> bool:
	return _records.has(id) and String(SurfaceDetailRegistry.get_definition(_records[id].definition).get("kind", "")) in ["flower", "reed"]


## Woodland food: up until it is picked or its days are over, and then gone (doc 42).
func _is_woodland(id: String) -> bool:
	return _records.has(id) and String(SurfaceDetailRegistry.get_definition(_records[id].definition).get("kind", "")) == "woodland"


func accepts_tool(id: String, tool: String) -> bool:
	if not _records.has(id) or bool(_changes.get(id, {}).get("removed", false)): return false
	if _is_woodland(id): return tool == "harvest_plants"
	if _is_decorative_plant(id):
		return tool == "clear_shrubs" and not (bool(_changes.get(id, {}).get("designated", false)) and _changes[id].get("action") == "uproot")
	var shrub := _is_shrub(id)
	if tool == "clear_stones": return not shrub
	if not shrub or tool not in ["harvest_plants", "clear_shrubs"]: return false
	var state: Dictionary = _changes.get(id, {})
	var action := "harvest" if tool == "harvest_plants" else "clear"
	if bool(state.get("designated", false)) and String(state.get("action", "clear")) != action: return false
	return tool == "clear_shrubs" or Shrub.available(SurfaceDetailRegistry.get_definition(_records[id].definition), state)


## The origin of the detail nearest a column that `tool` takes, looking `radius` columns around
## it, or (-1, -1, -1) when there is none: the first steps' Show me for stones (doc 319).
func nearest_for_tool(tool: String, from: Vector2i, radius: int) -> Vector3i:
	var best := Vector3i(-1, -1, -1)
	var best_distance := INF
	for x in range(from.x - radius, from.x + radius + 1):
		for z in range(from.y - radius, from.y + radius + 1):
			for id: String in ids_in_column(Vector2i(x, z)):
				var distance := Vector2(x - from.x, z - from.y).length_squared()
				if distance < best_distance and accepts_tool(id, tool):
					best_distance = distance
					best = _records[id].origin
	return best


func designate_detail(id: String, tool: String) -> bool:
	if not accepts_tool(id, tool): return false
	var state := _state(id)
	if _is_transplantable(id):
		var action := "harvest" if tool == "harvest_plants" else "clear"
		if String(state.get("action", "clear")) != action:
			state[String(state.get("action", "clear")) + "_work_seconds"] = state.work_seconds
			state.work_seconds = float(state.get(action + "_work_seconds", 0))
		state["action"] = action
	state.designated = true
	_ensure_source(id)
	_sync_marker(id)
	return true


func cancel_clearing(id: String) -> void:
	if not _changes.has(id): return
	_changes[id].designated = false
	work.retire(id, true)
	_sync_marker(id)
	var placer := get_tree().get_first_node_in_group("furniture_controller")
	if placer != null: placer.cancel_shrub_moves(id)


func get_slice_y() -> int:
	return _slice_y


## The live source is an opaque order token. Cancelling/reissuing or restoring
## a save creates a different source, so an old Undo cannot cancel new work.
func get_clearing_order_token(id: String) -> RefCounted:
	return work.get_source(id)


## Standing details whose footprint centre is in `rect` and that `tool` takes; "" takes all.
func details_in_rect(rect: Rect2i, tool: String) -> Array[String]:
	var result: Array[String] = []
	for id: String in _records:
		if get_explorer_bounds(id).size == Vector3.ZERO: continue
		if not tool.is_empty() and not accepts_tool(id, tool): continue
		var record: Dictionary = _records[id]
		var definition := SurfaceDetailRegistry.get_definition(record.definition)
		var half := float(definition.footprint) * .5
		var center := Vector2i(floori(record.origin.x + half), floori(record.origin.z + half))
		if rect.has_point(center): result.append(id)
	return result


func marked_stones_in_screen_rect(rect: Rect2, camera: Camera3D) -> Array[String]:
	var result: Array[String] = []
	for id: String in work.sources:
		var bounds := get_explorer_bounds(id)
		if bounds.size == Vector3.ZERO: continue
		var center := bounds.get_center()
		if not camera.is_position_behind(center) and rect.has_point(camera.unproject_position(center)):
			result.append(id)
	return result


func _ensure_source(id: String) -> void:
	if work.has(id): return
	var record: Dictionary = _records[id]
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var source := ClearingSource.new()
	source.task_type = Task.Type.GATHER_SCREE if String(definition.clearing.get("method", "break")) == "gather" else Task.Type.CLEAR_BOULDER
	source.removed_key = "removed"
	source.origin = record.origin
	source.footprint = int(definition.footprint)
	source.duration = float(definition.clearing.work_seconds)
	source.state = _state(id)
	source.state["feedback_block"] = definition.clearing.feedback_block
	source.state["plant_kind"] = definition.get("kind", "")
	source.state["display_name"] = definition.display_name
	source.complete_callback = _complete_clearing.bind(id)
	if _is_transplantable(id):
		var harvest := String(source.state.get("action", "clear")) == "harvest"
		var uproot := String(source.state.get("action", "")) == "uproot"
		source.task_type = Task.Type.HARVEST_SHRUB if harvest else Task.Type.UPROOT_SHRUB if uproot else Task.Type.CLEAR_SHRUB
		source.duration = float(definition.harvest.work_seconds if harvest else definition.transplant.uproot_seconds if uproot else definition.clearing.work_seconds)
		source.complete_callback = _complete_shrub.bind(id)
	if _is_woodland(id):
		source.task_type = Task.Type.HARVEST_SHRUB
		source.duration = float(definition.harvest.work_seconds)
		source.state["crop_label"] = String(definition.display_name).to_lower()
		source.complete_callback = _complete_woodland.bind(id)
	if _is_decorative_plant(id) and String(source.state.get("action", "clear")) != "uproot":
		source.task_type = Task.Type.CLEAR_PLANT
		source.state["display_name"] = definition.display_name
		source.state["clearing_activity"] = definition.clearing_activity
	source.contact_distance_callback = _contact_distance.bind(id)
	if source.task_type in Task.GATHER_WORK: source.work_contact_callback = _gather_contact.bind(id)
	source.feedback_visible_callback = func(): return get_explorer_bounds(id).size != Vector3.ZERO
	work.add(id, source)
	source.ensure_lease()


func _gather_contact(from: Vector3, id: String) -> Vector3:
	if not _records.has(id): return from # A woodland plant that went while its picker was still turning to it.
	var record: Dictionary = _records[id]
	var width := float(SurfaceDetailRegistry.get_definition(record.definition).footprint)
	var center := Vector3(record.origin) + Vector3(width * .5, 1.2, width * .5)
	if _is_shrub(id) or _is_decorative_plant(id) or _is_woodland(id):
		var height := float(SurfaceDetailRegistry.get_definition(record.definition).height)
		center.y = record.origin.y + 1.0 + minf(1.25, height * .4)
	var toward := Vector3(center.x - from.x, 0, center.z - from.z).normalized()
	return Vector3(from.x, center.y, from.z) + toward * minf(1.15, Vector2(center.x - from.x, center.z - from.z).length())


func _contact_distance(start: Vector3, end: Vector3, id: String) -> float:
	if not _records.has(id): return INF
	var node: Node3D = _records[id].node
	return _picking.hit_distance(node, start, end) if is_instance_valid(node) else INF


func _complete_clearing(dwarf: int, id: String) -> bool:
	var source: RefCounted = work.get_source(id)
	if source == null or int(source.get("reserved_by")) != dwarf: return false
	var state := _state(id)
	if bool(state.removed) or not bool(state.designated) or float(state.work_seconds) < float(source.get("duration")): return false
	var record: Dictionary = _records[id]
	var definition := SurfaceDetailRegistry.get_definition(record.definition)
	var drops := ItemDropManager.find(get_tree())
	var has_yield := int(definition.clearing.count) > 0 and not String(definition.clearing.item).is_empty()
	if has_yield and drops == null: return false
	var origin: Vector3i = record.origin
	var was_visible := get_explorer_bounds(id).size != Vector3.ZERO
	_remove(id, "cleared", false) # Tombstone before rewards; finishing worker owns lease completion.
	if was_visible and String(definition.clearing.get("method", "break")) != "gather":
		WorkFeedback.block_mined(origin + Vector3i.UP, BlockRegistry.get_id(definition.clearing.feedback_block))
	if has_yield: drops.spawn_drop(definition.clearing.item, int(definition.clearing.count), origin + Vector3i.UP)
	return true


func _complete_shrub(dwarf: int, id: String) -> bool:
	var source: RefCounted = work.get_source(id)
	if source == null or int(source.get("reserved_by")) != dwarf: return false
	var state := _state(id)
	if bool(state.removed) or not bool(state.designated) or float(state.work_seconds) < float(source.get("duration")): return false
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	var drops := ItemDropManager.find(get_tree())
	if drops == null: return false
	if String(state.get("action", "clear")) == "uproot":
		var cargo: Node3D = drops.create_item_visual(SurfaceDetailRegistry.packed_item(_records[id].definition, int(_records[id].variant)), 1, id)
		if cargo == null: return false
		if _is_shrub(id): Shrub.pause_regrowth(definition,state)
		_regrowing.erase(id)
		state["packed"] = true
		state["uproot_work_seconds"] = 0.0
		state.work_seconds = 0.0
		_remove(id, "uprooted", false)
		drops.drop_loose(cargo, _records[id].origin)
		var placer := get_tree().get_first_node_in_group("furniture_controller")
		if placer != null: placer.claim_moved_shrub(id, dwarf)
		return true
	if String(state.get("action", "clear")) == "clear":
		var origin: Vector3i = _records[id].origin
		_remove(id, "cleared", false)
		# Like tree seeds: one stable position/seed roll, after permanent removal.
		# Cancelling, seasons and loading cannot reroll or replay a cutting drop.
		var yields: Array = definition.clearing.get("yields", [])
		for i in range(yields.size()):
			var drop: Dictionary = yields[i]
			var roll := float(Placement.hash_cell(WorldGenerator.world_seed, origin.x, origin.z, int(definition.salt) + 17001 + i)) / 2147483648.0
			if roll < float(drop.get("chance", 1.0)):
				drops.spawn_drop(String(drop.item), int(drop.get("count", 1)), origin + Vector3i.UP)
		return true
	if not Shrub.available(definition, state): return false
	_stamp_crop(id, state)
	drops.spawn_drop(definition.harvest.item, int(definition.harvest.count), _records[id].origin + Vector3i.UP)
	var picker := TaskManager.get_agent(dwarf)
	if picker != null: picker.note_deed("harvested", {"thing": String(definition.harvest.item)})
	return true


## A woodland plant's one picking, by order: its goods land where it stood and it is gone.
func _complete_woodland(dwarf: int, id: String) -> bool:
	var source: RefCounted = work.get_source(id)
	if source == null or int(source.get("reserved_by")) != dwarf: return false
	var state := _state(id)
	if bool(state.removed) or not bool(state.designated) or float(state.work_seconds) < float(source.get("duration")): return false
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	var drops := ItemDropManager.find(get_tree())
	if drops == null: return false
	var origin: Vector3i = _records[id].origin
	_remove(id, "picked", false) # Gone before its goods land; the finishing worker owns the lease's end.
	drops.spawn_drop(definition.harvest.item, int(definition.harvest.count), origin + Vector3i.UP)
	var picker := TaskManager.get_agent(dwarf)
	if picker != null: picker.note_deed("harvested", {"thing": String(definition.harvest.item)})
	forget.call_deferred(id)
	return true


## Takes a woodland plant, or any detail that came with the day, out of the world for good:
## its record, its visual, its order and what was kept about it.
func forget(id: String) -> void:
	if not _records.has(id) or not bool(_records[id].get("wild_crop", false)): return
	if not bool(_changes.get(id, {}).get("removed", false)): _remove(id, "gone")
	var column := Vector2i(_records[id].origin.x, _records[id].origin.z)
	if _columns.has(column): _columns[column].erase(id)
	_records.erase(id)
	_changes.erase(id)
	_forage_claims.erase(id)
	_visual_queue.erase(id)
	woodland.forgotten(id)


func _stamp_crop(id: String, state: Dictionary) -> void:
	# Both harvest orders and emergency meals commit here, before publishing loot.
	state["harvested_cycle"] = Shrub.cycle()
	state["regrow_started_at"] = WorldClock.elapsed_days()
	state["regrow_credit"] = 0.0
	_regrowing[id] = true
	state.designated = false
	state.work_seconds = 0.0
	state["harvest_work_seconds"] = 0.0
	work.retire(id, false)
	_visual_queue.append(id)
	_sync_marker(id)
	_forage_claims.erase(id)


func forage_available(id: String, dwarf := -1) -> bool:
	if not _is_shrub(id) and not _is_woodland(id): return false
	var state: Dictionary = _changes.get(id, {})
	if bool(state.get("designated", false)) or bool(state.get("packed", false)) or bool(state.get("removed", false)): return false
	if _forage_claims.has(id) and int(_forage_claims[id]) != dwarf: return false
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	if (_is_shrub(id) and not Shrub.available(definition, state)) or int(definition.harvest.count) <= 0: return false
	var drops := ItemDropManager.find(get_tree())
	return drops != null and not drops.food_definition(definition.harvest.item).is_empty()


## Scan only nearby origin columns, yielding to the caller's CPU budget.
func advance_forage_candidates(from: Vector3i, radius: int, query: Dictionary, deadline: int) -> bool:
	if query.is_empty(): query.merge({"index":0,"candidates":[],"seen":{}})
	var width := radius*2+1
	while int(query.index) < width*width:
		var index := int(query.index)
		query.index = index+1
		var column := Vector2i(from.x-radius+index%width,from.z-radius+floori(float(index)/width))
		for id: String in _columns.get(column, []):
			if query.seen.has(id): continue
			query.seen[id] = true
			if not forage_available(id): continue
			var record: Dictionary = _records[id]
			if Vector3(record.origin-from).length() > radius+1: continue
			query.candidates.append({"id":id,"cell":record.origin})
		if Time.get_ticks_usec() >= deadline: return false
	query.candidates.sort_custom(func(a,b): return Vector3(a.cell-from).length_squared() < Vector3(b.cell-from).length_squared())
	return true


func forage_stands(id: String, from: Vector3i) -> Array[Vector3i]:
	if not _records.has(id): return []
	var source := ClearingSource.new()
	source.origin = _records[id].origin
	source.footprint = int(SurfaceDetailRegistry.get_definition(_records[id].definition).footprint)
	return source.stand_cells(from)


func claim_forage(id: String, dwarf: int) -> bool:
	if not forage_available(id, dwarf): return false
	_forage_claims[id] = dwarf
	return true


func release_forage(id: String, dwarf: int) -> void:
	if int(_forage_claims.get(id,-1)) == dwarf: _forage_claims.erase(id)


func advance_forage(id: String, dwarf: int, stand: Vector3i, seconds: float) -> float:
	if int(_forage_claims.get(id,-1)) != dwarf or not forage_available(id,dwarf): return -1.0
	if stand not in forage_stands(id,stand): return -1.0
	var state := _state(id)
	var duration := float(SurfaceDetailRegistry.get_definition(_records[id].definition).harvest.work_seconds)
	var progress := float(state.get("work_seconds",0)) if state.get("action","") == "harvest" else float(state.get("harvest_work_seconds",0))
	progress = minf(duration,progress+maxf(0.0,seconds))
	state["harvest_work_seconds"] = progress
	if state.get("action","") == "harvest": state.work_seconds = progress
	return duration-progress


func take_forage_portion(id: String, dwarf: int, stand: Vector3i) -> Node3D:
	if advance_forage(id,dwarf,stand,0.0) != 0.0: return null
	var drops := ItemDropManager.find(get_tree())
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	if drops == null or drops.food_definition(definition.harvest.item).is_empty(): return null
	var portion := drops.create_item_visual(definition.harvest.item,1)
	if portion == null: return null
	var origin: Vector3i = _records[id].origin
	if _is_woodland(id):
		_remove(id, "picked")
		forget.call_deferred(id)
	else: _stamp_crop(id,_state(id))
	if int(definition.harvest.count)>1:
		drops.spawn_drop(definition.harvest.item,int(definition.harvest.count)-1,origin+Vector3i.UP)
	return portion


func _on_season_changed(_season: String) -> void:
	_on_growth_tick(0)
	var seasonal: Array = []
	for id: String in _records:
		if (not _is_shrub(id) and not _is_decorative_plant(id)) or bool(_changes.get(id, {}).get("removed", false)): continue
		var state: Dictionary = _changes.get(id, {})
		if bool(state.get("designated", false)) and String(state.get("action", "clear")) == "harvest":
			if not Shrub.available(SurfaceDetailRegistry.get_definition(_records[id].definition), state): cancel_clearing(id)
		seasonal.append(id)
	# Initial spawning, harvesting and relocation keep their immediate queue.
	# Existing seasonal art stays visible until its replacement is due.
	_seasonal_refresh.begin(seasonal, WorldClock)


func _shrub_explorer(id: String, definition: Dictionary, state: Dictionary) -> Dictionary:
	if Shrub.is_young(definition, state):
		var fraction := clampf(Shrub.grown_days(definition, state) / float(definition.growth_days), 0, 1)
		var marked_young := bool(state.get("designated", false))
		var dormant := float(definition.planting.seasonal_growth[WorldClock.season]) <= 0
		return _compact({"title": definition.display_name, "rows": [
			["Growth", "%d%% · %.1f growth days remaining" % [floori(fraction * 100), maxf(0, float(definition.growth_days) - Shrub.grown_days(definition, state))]],
			["Season", "Dormant · growth paused" if float(definition.planting.seasonal_growth[WorldClock.season]) <= 0 else WorldClock.season.capitalize()],
			["Order", "Clearing" if marked_young else "Growing"]],
			"details": "Grown from one cutting. Berries, Move and Uproot become available at maturity. Clearing recovers one cutting; construction removes it without a drop. Winter preserves the plant and pauses growth.",
			"actions": [{"id":"cancel" if marked_young else "clear", "text":"Cancel clearing" if marked_young else "Clear plant"},
				{"id":"dev_mature", "text":"DEV: Grow to maturity", "variant":"dev"}]},
			id, "Marked for clearing" if marked_young else "Dormant · growth paused" if dormant else "Growing · %d%%" % floori(fraction * 100), "waiting" if marked_young else "fine")
	var ripe := Shrub.available(definition, state)
	var marked := bool(state.get("designated", false))
	var harvest := String(state.get("action", "clear")) == "harvest"
	var uproot := String(state.get("action", "")) == "uproot"
	var status := "Ready to harvest" if ripe else "Regrowing · %.1f game days remaining" % Shrub.regrow_remaining(definition,state) if WorldClock.season in definition.harvest.seasons else "Out of season · regrowth paused"
	var tone := "fine"
	if marked:
		status = "Marked for harvest" if harvest else "Marked for uprooting" if uproot else "Marked for clearing"
		tone = "waiting"
		var source: RefCounted = work.get_source(id)
		var task := TaskManager.get_task(int(source.get("lease_id"))) if source != null else null
		if task != null:
			if task.retry_at > Time.get_ticks_msec():
				status = "Awaiting reachable route"
				tone = "blocked"
			elif task.status == Task.Status.ASSIGNED: status = "Worker approaching"
			elif task.status == Task.Status.IN_PROGRESS:
				status = "Harvesting berries" if harvest else "Uprooting shrub" if uproot else "Clearing plant"
				tone = "fine"
		var duration := float(definition.harvest.work_seconds if harvest else definition.transplant.uproot_seconds if uproot else definition.clearing.work_seconds)
		if float(state.get("work_seconds", 0)) > 0: status += " · %d%%" % mini(99, floori(float(state.work_seconds) / duration * 100))
	var actions: Array = []
	if marked: actions.append({"id": "cancel", "text": "Cancel harvest" if harvest else "Cancel uprooting / move" if uproot else "Cancel clearing"})
	else:
		if ripe: actions.append({"id": "harvest", "text": "Harvest berries"})
		actions.append({"id": "move", "text": "Move"})
		actions.append({"id": "uproot", "text": "Uproot"})
		actions.append({"id": "clear", "text": "Clear plant"})
	var seasons: Array[String] = []
	for season: String in definition.harvest.seasons: seasons.append(season.capitalize())
	var clearing_yields: Array[String] = []
	var items := ItemDropManager.find(get_tree())
	for drop: Dictionary in definition.clearing.get("yields", []):
		var item_key := String(drop.item)
		var item: Dictionary = items.get_item_def(item_key) if items != null else {}
		var label := String(item.get("display_name", item_key.get_slice(":", item_key.get_slice_count(":") - 1).capitalize()))
		clearing_yields.append("%d × %s (%d%% chance)" % [int(drop.get("count", 1)), label, roundi(float(drop.get("chance", 1.0)) * 100)])
	var data := _compact({"title": definition.display_name, "rows": [
		["Crop", status], ["Harvest", "%d berries · %s" % [int(definition.harvest.count), " / ".join(seasons)]]],
		"details": "Berries regrow after %.1f planted days in season. Regrowth pauses out of season and while packed. Move and Uproot preserve its crop and progress; neither grants berries or a cutting. Clearing removes it permanently.\n\nPossible clearing yield: " % float(definition.harvest.regrow_days) + ", ".join(clearing_yields) + ".\nPlant cuttings through Place › Plants. Construction removes plants without a drop.",
		"actions": actions}, id, status, tone)
	if ripe and not marked:
		data.badge = {"icon": Pictures.item(String(definition.harvest.item)),
			"value": str(int(definition.harvest.count)), "tooltip": "%d berries ready to pick" % int(definition.harvest.count)}
	return data


## A woodland plant's window: how long it stands, what its one picking gives, and its order.
func _woodland_explorer(id: String, definition: Dictionary, state: Dictionary) -> Dictionary:
	var marked := bool(state.get("designated", false))
	var stand := int(definition.stand_days)
	var stands := "Up · day %d of %d" % [woodland.day_of(id), stand] if stand > 0 else "Up until %s ends" % WorldClock.season
	var status := stands
	var tone := "fine"
	if marked:
		status = "Marked for harvest"
		tone = "waiting"
		var source: RefCounted = work.get_source(id)
		var task := TaskManager.get_task(int(source.get("lease_id"))) if source != null else null
		if task != null:
			if task.retry_at > Time.get_ticks_msec():
				status = "Awaiting reachable route"
				tone = "blocked"
			elif task.status == Task.Status.ASSIGNED: status = "Worker approaching"
			elif task.status == Task.Status.IN_PROGRESS:
				status = "Harvesting " + String(definition.display_name).to_lower()
				tone = "fine"
	var items := ItemDropManager.find(get_tree())
	var good := String(items.get_item_def(String(definition.harvest.item)).get("display_name", "")) if items != null else ""
	var data := _compact({"title": definition.display_name, "rows": [
		["Crop", stands], ["Harvest", "%d × %s · then it is gone" % [int(definition.harvest.count), good]]],
		"details": definition.description,
		"actions": [{"id": "cancel" if marked else "harvest", "text": "Cancel harvest" if marked else "Harvest"}]}, id, status, tone)
	if not marked:
		data.badge = {"icon": Pictures.item(String(definition.harvest.item)), "value": str(int(definition.harvest.count)),
			"tooltip": "One picking gives %d × %s" % [int(definition.harvest.count), good]}
	return data


func _remove(id: String, reason: String, cancel_task := true) -> void:
	_growing.erase(id)
	var state := _state(id)
	state.removed = true
	state.designated = false
	state["reason"] = reason
	work.retire(id, cancel_task)
	var record: Dictionary = _records[id]
	var handle := int(record.occupancy)
	record.occupancy = -1
	if handle >= 0: PlacedEntityRegistry.unregister(handle)
	var node: Node3D = record.node
	record.node = null
	if is_instance_valid(node):
		node.visible = false
		if node is CollisionObject3D: node.collision_layer = 0
		node.queue_free()
	_sync_marker(id)
	if not bool(state.get("packed", false)):
		var placer := get_tree().get_first_node_in_group("furniture_controller")
		if placer != null: placer.cancel_shrub_moves(id)


func _on_block_changed(pos: Vector3i, _old: int, _new: int) -> void:
	for id: String in _columns.get(Vector2i(pos.x, pos.z), []):
		if bool(_changes.get(id, {}).get("removed", false)): continue
		if not _supported(_records[id]): _remove(id, "support_changed")


func _on_occupancy_changed(box_min: Vector3i, box_size: Vector3i) -> void:
	if _initializing: return
	for x in range(box_min.x, box_min.x + box_size.x):
		for z in range(box_min.z, box_min.z + box_size.z):
			for id: String in _columns.get(Vector2i(x, z), []):
				if id == _registering_id: continue
				if bool(_changes.get(id, {}).get("removed", false)): continue
				if _occupied(_records[id]): _remove(id, "structure")


func _sync_marker(id: String) -> void:
	if _markers.has(id):
		_markers[id].queue_free()
		_markers.erase(id)
	if not bool(_changes.get(id, {}).get("designated", false)): return
	# The Orders icon for the order (doc 259): stones are cleared; shrubs are harvested,
	# uprooted or cleared; flowers and reeds are uprooted or cleared.
	var action := String(_changes[id].get("action", "clear"))
	var kind := "clear_stones"
	if _is_shrub(id): kind = "harvest" if action == "harvest" else "uproot" if action == "uproot" else "clear_plants"
	if _is_woodland(id): kind = "harvest"
	if _is_decorative_plant(id): kind = "uproot" if action == "uproot" else "clear_plants"
	var marker := OrderMarker.new()
	marker.setup(kind, UIRegistry.get_order_marker(kind), UIRegistry.get_order_marker_tile())
	marker.visible = false
	_marker_layer.add_child(marker)
	_markers[id] = marker


func _update_markers() -> void:
	var camera := get_viewport().get_camera_3d()
	for id: String in _markers:
		var marker: Control = _markers[id]
		var bounds := get_explorer_bounds(id)
		var above := bounds.get_center() + Vector3.UP * (bounds.size.y * .5 + .5)
		marker.visible = camera != null and bounds.size != Vector3.ZERO and not camera.is_position_behind(above)
		if marker.visible: marker.position = camera.unproject_position(above) - marker.size * .5


func save_section_key() -> String:
	return "surface_details"


func save_restore_priority() -> int:
	return 16 # Mined terrain/trees first, then furniture/items and dwarf reconstruction.


func serialize_state() -> Dictionary:
	var entries: Array = []
	var planted: Array = []
	for id: String in _records:
		if not bool(_records[id].get("player_created", false)): continue
		planted.append({"id": id, "definition": _records[id].definition,
			"origin": SaveManager.pack_v3i(_records[id].generated_origin), "yaw": int(_records[id].yaw)})
	planted.sort_custom(func(a: Dictionary, b: Dictionary): return a.id < b.id)
	var ids: Array = _changes.keys()
	ids.sort()
	for id: String in ids:
		var state: Dictionary = _changes[id]
		entries.append({"id": id, "removed": bool(state.removed), "designated": bool(state.designated),
			"work_seconds": float(state.work_seconds), "reason": String(state.get("reason", ""))})
		if _is_shrub(id): entries.back().merge(Shrub.restore(state, SurfaceDetailRegistry.get_definition(_records[id].definition)), true)
		elif _is_transplantable(id): entries.back().merge(_restore_flower_work(state, SurfaceDetailRegistry.get_definition(_records[id].definition)), true)
		for field: String in ["origin", "yaw", "packed", "planted_at", "growth_credit"]:
			if state.has(field): entries.back()[field] = state[field]
	return {"changes": entries, "planted": planted, "next_plant_id": _next_plant_id, "woodland": woodland.serialize()}


func restore_state(saved: Dictionary) -> void:
	_seasonal_refresh.clear()
	_forage_claims.clear()
	work.retire_all(true)
	_growing.clear()
	_regrowing.clear()
	for id: String in _records.keys():
		if not bool(_records[id].get("player_created", false)) and not bool(_records[id].get("wild_crop", false)): continue
		var record: Dictionary = _records[id]
		if is_instance_valid(record.node): record.node.queue_free()
		if _markers.has(id):
			_markers[id].queue_free()
			_markers.erase(id)
		var col := Vector2i(record.origin.x, record.origin.z)
		if _columns.has(col): _columns[col].erase(id)
		_records.erase(id)
	var planted: Dictionary = {}
	_next_plant_id = maxi(1, int(saved.get("next_plant_id", 1)))
	for raw in saved.get("planted", []):
		if not raw is Dictionary: continue
		var id := String(raw.get("id", ""))
		var key := String(raw.get("definition", ""))
		if not id.begins_with("planted:%d:" % WorldGenerator.world_seed) or SurfaceDetailRegistry.get_definition(key).get("kind") != "shrub": continue
		planted[id] = {"id": id, "definition": key, "origin": SaveManager.unpack_v3i(raw.origin),
			"yaw": int(raw.get("yaw", 0)), "variant": 0, "player_created": true}
		_next_plant_id = maxi(_next_plant_id, int(id.get_slice(":", 2)) + 1)
	_changes.clear()
	for raw in saved.get("changes", []):
		if not raw is Dictionary: continue
		var id := String(raw.get("id", ""))
		# Stable IDs include the world seed. Reject cross-world/unknown categories.
		var definition: Dictionary = {}
		if planted.has(id): definition = SurfaceDetailRegistry.get_definition(planted[id].definition)
		for value: Dictionary in SurfaceDetailRegistry.definitions.values():
			if id.begins_with("%s:%d:" % [value.category, WorldGenerator.world_seed]):
				definition = value
				break
		if definition.is_empty(): continue
		var duration := float(definition.clearing.work_seconds)
		_changes[id] = {"removed": bool(raw.get("removed", false)),
			"designated": bool(raw.get("designated", false)) and not bool(raw.get("removed", false)),
			"work_seconds": clampf(float(raw.get("work_seconds", 0)), 0, duration), "reason": String(raw.get("reason", ""))}
		if String(definition.get("kind", "")) == "shrub": _changes[id].merge(Shrub.restore(raw, definition), true)
		elif definition.get("kind") == "flower": _changes[id].merge(_restore_flower_work(raw, definition), true)
		for field: String in ["origin", "yaw", "packed", "planted_at", "growth_credit"]:
			if raw.has(field): _changes[id][field] = raw[field]
	initialize_layout()
	for record: Dictionary in planted.values(): register_record(record)
	woodland.restore(saved.get("woodland", {}))
	for id: String in _records:
		var state: Dictionary = _changes.get(id, {})
		var origin: Vector3i = SaveManager.unpack_v3i(state.origin) if state.has("origin") else _records[id].generated_origin
		_relocate_record(id, origin, int(state.get("yaw", _records[id].yaw)))
		if bool(state.get("removed", false)): _remove(id, String(state.get("reason", "restored")))
		elif not _supported(_records[id]) or _occupied(_records[id]): _remove(id, "terrain_or_structure")
		else:
			var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
			if int(_records[id].occupancy) < 0 and bool(definition.get("blocking", true)):
				_install_occupancy(_records[id], definition)
			_visual_queue.append(id)
			if bool(state.get("designated", false)): _ensure_source(id)
		_sync_marker(id)
	# Restore occurs before WorldClock. Keep every planted candidate until the
	# clock's final signals reconcile age; never infer maturity from the old clock.
	for id: String in planted:
		if not bool(_changes.get(id, {}).get("removed", false)): _growing[id] = true
	for id: String in _changes:
		if _is_shrub(id) and not bool(_changes[id].get("removed",false)) and float(_changes[id].get("regrow_started_at",-1.0)) >= 0.0:
			_regrowing[id] = true


func _exit_tree() -> void:
	_initializing = true
	work.retire_all(true)
	for record: Dictionary in _records.values():
		if int(record.occupancy) >= 0: PlacedEntityRegistry.unregister(int(record.occupancy))


func can_uproot(id: String) -> bool:
	return _is_transplantable(id) and not Shrub.is_young(SurfaceDetailRegistry.get_definition(_records[id].definition), _changes.get(id, {})) and not bool(_changes.get(id, {}).get("removed", false)) and not bool(_changes.get(id, {}).get("designated", false))


func designate_uproot(id: String) -> bool:
	if not can_uproot(id): return false
	var state := _state(id)
	state[String(state.get("action", "clear")) + "_work_seconds"] = state.work_seconds
	state.action = "uproot"
	state.work_seconds = float(state.get("uproot_work_seconds", 0))
	state.designated = true
	_ensure_source(id)
	_sync_marker(id)
	return true


## Cultivated plants ignore wild altitude/noise but retain soil and space rules.
## Both planted and queued 3x3 areas protect visual overhang without collision.
func planting_reason(key: String, origin: Vector3i, ignore_id := "", ignore_ghost := -1) -> String:
	var definition := SurfaceDetailRegistry.get_definition(key)
	if not definition.has("transplant"): return "plant_soil"
	if origin.y <= 0 or origin.y + int(definition.height) >= WorldData.WORLD_SIZE_Y: return "plant_soil"
	for x in range(origin.x - 1, origin.x + 2):
		for z in range(origin.z - 1, origin.z + 2):
			if x < 1 or z < 1 or x >= WorldData.WORLD_SIZE_X - 1 or z >= WorldData.WORLD_SIZE_Z - 1: return "plant_soil"
			if not BlockRegistry.is_solid(_block(Vector3i(x, origin.y, z))): return "plant_soil"
			for y in range(origin.y + 1, origin.y + maxi(3, int(definition.height)) + 1):
				if _block(Vector3i(x,y,z)) != BlockRegistry.AIR_ID or PlacedEntityRegistry.occupies(Vector3i(x,y,z)): return "plant_clearance"

	var area := Placement.planting_area(definition, origin)
	# Roots two cells away still overlap this plant's outer planting ring.
	for x in range(origin.x - 2, origin.x + 3):
		for z in range(origin.z - 2, origin.z + 3):
			for id: String in _columns.get(Vector2i(x,z), []):
				if id == ignore_id or bool(_changes.get(id, {}).get("removed", false)): continue
				var other := SurfaceDetailRegistry.get_definition(_records[id].definition)
				if area.intersects(Placement.planting_area(other, _records[id].origin)):
					return "plant_spacing" if other.has("planting_radius") else "plant_clearance"
	var placer := get_tree().get_first_node_in_group("furniture_controller")
	if placer != null and placer.plant_area_reserved(area, ignore_ghost): return "plant_spacing"
	var flora := get_tree().get_first_node_in_group("surface_flora")
	if flora != null and flora.trunk_reserved(area): return "plant_spacing" # A planted tree's grown trunk (doc 284).
	var ground := _block(origin)
	var ground_key := String(BlockRegistry.get_key(ground))
	if String(BlockRegistry.get_def(ground_key).get("kind", "")) not in definition.transplant.ground_kinds: return "plant_soil"
	for y in range(origin.y + 1, WorldData.WORLD_SIZE_Y):
		if _block(Vector3i(origin.x,y,origin.z)) != BlockRegistry.AIR_ID: return "plant_sky"
	return ""


## Whether a standing detail's planting area or footprint meets `box`. A seed keeps its
## grown trunk's ground clear of plants and stones (doc 284).
func detail_in(box: AABB) -> bool:
	for x in range(floori(box.position.x) - 2, ceili(box.end.x) + 2):
		for z in range(floori(box.position.z) - 2, ceili(box.end.z) + 2):
			for id: String in _columns.get(Vector2i(x, z), []):
				var state: Dictionary = _changes.get(id, {})
				if bool(state.get("removed", false)) or bool(state.get("packed", false)): continue
				if box.intersects(Placement.planting_area(SurfaceDetailRegistry.get_definition(_records[id].definition), _records[id].origin)): return true
	return false


func can_plant(id: String, key: String, origin: Vector3i, ignore_ghost := -1) -> bool:
	return _is_transplantable(id) and _records[id].definition == key and bool(_changes.get(id, {}).get("packed", false)) and planting_reason(key, origin, "", ignore_ghost).is_empty()


func plant_cutting(key: String, origin: Vector3i, yaw: int) -> String:
	assert(planting_reason(key, origin).is_empty())
	var id := "planted:%d:%d" % [WorldGenerator.world_seed, _next_plant_id]
	_next_plant_id += 1
	_changes[id] = {"removed": false, "designated": false, "work_seconds": 0.0,
		"planted_at": WorldClock.elapsed_days(), "reason": "planted_cutting"}
	register_record({"id": id, "definition": key, "origin": origin, "yaw": yaw,
		"variant": 0, "player_created": true})
	_growing[id] = true
	return id


func _on_growth_tick(_hour: int) -> void:
	for id: String in _regrowing.keys():
		if not _records.has(id) or bool(_changes.get(id, {}).get("removed", false)):
			_regrowing.erase(id)
			continue
		var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
		if Shrub.available(definition,_changes[id]):
			_regrowing.erase(id)
			if not id in _visual_queue: _visual_queue.append(id)
	for id: String in _growing.keys():
		if not _records.has(id) or bool(_changes.get(id, {}).get("removed", false)):
			_growing.erase(id)
			continue
		var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
		if not Shrub.is_young(definition, _changes[id]):
			_growing.erase(id)
			if not id in _visual_queue: _visual_queue.append(id)


## DEV items need the same persistent plant identity as an uprooted bush.
## Record it as packed before registration so no planted mesh/occupancy appears.
func dev_spawn_packed_shrub(key: String, cell: Vector3i) -> String:
	var definition := SurfaceDetailRegistry.get_definition(key)
	if definition.get("kind") != "shrub" or not definition.has("transplant"): return ""
	if not NavGrid.is_walkable(cell) or WaterManager.has_standing_water(cell+Vector3i.UP): return ""
	var drops := ItemDropManager.find(get_tree())
	if drops == null or drops.get_item_def(SurfaceDetailRegistry.packed_item(key,0)).is_empty(): return ""
	var id := "planted:%d:%d" % [WorldGenerator.world_seed, _next_plant_id]
	_next_plant_id += 1
	_changes[id] = {"removed": true, "packed": true, "designated": false,
		"work_seconds": 0.0, "reason": "dev_packed_shrub"}
	register_record({"id": id, "definition": key, "origin": cell, "yaw": 0,
		"variant": 0, "player_created": true})
	drops.restore_loose_item(SurfaceDetailRegistry.packed_item(key,0),Vector3(cell)+Vector3(.5,1,.5),0,1,id)
	return id


## DEV Remove: a standing stone or plant goes at once, without a yield; saves keep it gone.
func dev_remove(id: String) -> bool:
	if get_explorer_bounds(id).size == Vector3.ZERO: return false
	_remove(id, "dev_removed")
	return true


func dev_mature_shrub(id: String) -> void:
	if not _is_shrub(id) or bool(_changes.get(id, {}).get("removed", false)): return
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	if not Shrub.is_young(definition, _changes.get(id, {})): return
	_changes[id]["growth_credit"] = float(definition.growth_days)
	_on_growth_tick(0)
	_spawn_visual(id)


func plant_shrub(id: String, key: String, origin: Vector3i, yaw: int) -> void:
	assert(can_plant(id, key, origin))
	var state := _state(id)
	if _is_shrub(id) and float(state.get("regrow_started_at",-1.0)) >= 0.0:
		state.regrow_started_at = WorldClock.elapsed_days()
		_regrowing[id] = true
	state.removed = false
	state.packed = false
	state.designated = false
	state.work_seconds = 0.0
	state.action = "clear"
	state.reason = "transplanted"
	state["origin"] = SaveManager.pack_v3i(origin)
	state["yaw"] = yaw
	_relocate_record(id, origin, yaw)
	_visual_queue.append(id)


func _relocate_record(id: String, origin: Vector3i, yaw: int) -> void:
	var record: Dictionary = _records[id]
	if record.origin == origin and int(record.yaw) == yaw: return
	var old_col := Vector2i(record.origin.x, record.origin.z)
	if _columns.has(old_col): _columns[old_col].erase(id)
	var col := Vector2i(origin.x, origin.z)
	if not _columns.has(col): _columns[col] = []
	_columns[col].append(id)
	record.origin = origin
	record.yaw = yaw
	if is_instance_valid(record.node):
		record.node.visible = false
		record.node.queue_free()
		record.node = null


func packed_model(id: String) -> String:
	if not _is_transplantable(id): return ""
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	if definition.get("kind") == "flower":
		return String(definition.transplant.models[WorldClock.season][int(_records[id].variant)])
	var state: Dictionary = _changes.get(id, {}).duplicate()
	state.removed = false # Packing does not change ripe/picked state.
	var season := WorldClock.season
	var variant := season + "_picked" if not Shrub.available(definition, state) and definition.picked_models.has(season) else season
	return String(definition.transplant.models[variant])


func _restore_flower_work(raw: Dictionary, definition: Dictionary) -> Dictionary:
	var action := "uproot" if raw.get("action") == "uproot" else "clear"
	var duration := float(definition.transplant.uproot_seconds if action == "uproot" else definition.clearing.work_seconds)
	return {"action": action, "work_seconds": clampf(float(raw.get("work_seconds", 0)), 0, duration),
		"uproot_work_seconds": clampf(float(raw.get("uproot_work_seconds", 0)), 0, float(definition.transplant.uproot_seconds)),
		"clear_work_seconds": clampf(float(raw.get("clear_work_seconds", 0)), 0, float(definition.clearing.work_seconds))}


func _flower_explorer(id: String, definition: Dictionary, state: Dictionary) -> Dictionary:
	var marked := bool(state.get("designated", false))
	var uproot: bool = state.get("action") == "uproot"
	var actions: Array = [{"id":"cancel", "text":"Cancel uprooting / move" if uproot else "Cancel clearing"}] if marked else [
		{"id":"move", "text":"Move"}, {"id":"uproot", "text":"Uproot"}, {"id":"clear", "text":definition.clear_label}]
	var status := "Not marked"
	if marked:
		var duration := float(definition.transplant.uproot_seconds if uproot else definition.clearing.work_seconds)
		status = ("Uprooting" if uproot else "Clearing") + " · %d%%" % floori(float(state.get("work_seconds", 0)) / duration * 100)
	return _compact({"title": definition.transplant.variants[int(_records[id].variant)].display_name,
		"rows":[["Appearance", definition.seasonal_labels[WorldClock.season]], ["Bloom", "Blooming" if flower_blooming(id) else "Out of bloom"], ["Order", status]],
		"details": definition.description, "actions": actions}, id, status if marked else "Blooming" if flower_blooming(id) else "Out of bloom", "fine")


## Future hive forage reads living, planted clumps at their current locations.
## No timers are reset by transplanting and packed/storage plants never qualify.
func flower_blooming(id: String) -> bool:
	if not _records.has(id): return false
	var definition := SurfaceDetailRegistry.get_definition(_records[id].definition)
	var state: Dictionary = _changes.get(id, {})
	return definition.has("bloom") and not bool(state.get("removed", false)) and not bool(state.get("packed", false)) and WorldClock.season in definition.bloom.seasons


func flowering_clumps(center: Vector3, radius: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _records:
		if not flower_blooming(id): continue
		var flower_position := Vector3(_records[id].origin) + Vector3(.5,1,.5)
		if flower_position.distance_squared_to(center) <= radius * radius:
			result.append({"id":id, "position":flower_position, "definition":_records[id].definition, "variant":int(_records[id].variant)})
	return result
