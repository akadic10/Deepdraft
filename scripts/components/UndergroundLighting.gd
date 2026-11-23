extends Node

## Scene-owned, derived presentation data. No slice, task or save-state input.
## Recompute only air within daylight reach of edited blocks. A second reach of
## air supplies boundary conditions, including around corners and between floors.
## Sparse GPU pages cover the full 1024 x 128 x 1024 world without a dense volume.
const SHADER = preload("res://scripts/shaders/underground_lighting.gdshader")
const CLOSED_SHADER = preload("res://scripts/shaders/underground_lighting_closed.gdshader")
const VoxelShadows = preload("res://scripts/components/VoxelShadowSetup.gd")
const DIRECTIONS := [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]
const TILE := 32
const PAGE_LAYERS := 1024
const FRAME_BUDGET_USEC := 2500
## The loading cover holds simulation until this field is complete. Drain more
## work per covered frame; retain the small budget during ordinary gameplay.
const LOADING_FRAME_BUDGET_USEC := 12000
var reach := 12
var readability := 0.008
var _fog_parameters: Dictionary = {}
var _atmosphere := preload("res://scripts/components/SceneAtmosphereData.gd").new()
var _fog_elapsed := 0.0
var _sky_lights: Array[WeakRef] = []
var _pending: Dictionary = {}
var _roof: Dictionary = {}
var _samples: Dictionary = {}
var _slots: Dictionary = {}
var _images: Array = [[], [], [], []]
var _pages: Array[Texture2DArray] = []
var _table: Image
var _table_texture: ImageTexture
var _dirty_layers: Dictionary = {}
var _table_dirty := false
var _material_cache: Dictionary = {}
var _actor_meshes: Dictionary = {} # weak mesh/actor pairs; no ownership of live agents
var _phase := "idle"
var _edits: Array = []
var _columns: Dictionary = {}
var _column_keys: Array = []
var _air: Dictionary = {}
var _doors: Dictionary = {}
var _visited: Dictionary = {}
var _queue: Array[Vector3i] = []
var _light: Dictionary = {}
var _light_queue: Array[Vector3i] = []
var _affected: Array[Vector3i] = []
var _cursor := 0
var completed_updates := 0
var max_step_usec := 0
var _cleanup_task := -1


func _ready() -> void:
	add_to_group("underground_lighting")
	var tuning: Dictionary = SkyController.underground_settings()
	reach = clampi(int(tuning.get("entrance_reach_blocks", 12)), 1, 16)
	readability = clampf(float(tuning.get("readability_floor", 0.008)), 0, 0.2)
	SkyController.hearthblock_lighting_changed.connect(_on_hearthblock_lighting_changed)
	_table = Image.create(32,128,false,Image.FORMAT_RF)
	_table.fill(Color.BLACK)
	_table_texture = ImageTexture.create_from_image(_table)
	for i in range(4):
		var page := Texture2DArray.new()
		page.create_from_images([_blank_layer()])
		_pages.append(page)
	WorldData.block_changed.connect(_on_block_changed)
	InteriorTracker.caves_discovered.connect(darken_discovered_caves)
	RoomManager.door_boundaries_changed.connect(_on_doors_changed)
	_on_doors_changed(RoomManager.get_door_boundaries().keys())
	get_tree().node_added.connect(_on_node_added)
	for light in get_viewport().find_children("*", "DirectionalLight3D", true, false):
		if light.get_viewport() == get_viewport(): _sky_lights.append(weakref(light))


func _on_block_changed(pos: Vector3i, old_id: int, new_id: int) -> void:
	if BlockRegistry.is_transparent(old_id) == BlockRegistry.is_transparent(new_id): return
	# Preserve the first old value when multiple writes are coalesced.
	if not _pending.has(pos): _pending[pos] = old_id


## Newly revealed natural air starts underground-dark everywhere, including
## beyond the mining edit's local light-update radius. The queued breach edits
## then propagate real daylight into entrances by the usual bounded solver.
func darken_discovered_caves(cells: Array[Vector3i]) -> void:
	for cell: Vector3i in cells:
		if _samples.has(cell): continue
		_samples[cell] = 0.0
		_write_cell(cell, 0.0, true)
	# A generated entrance has no block_changed event to start its daylight
	# solve. Queue real open air at the mouth and chamber once when revealed.
	var cave := WorldGenerator.spring_cave
	if not cave.is_empty() and cells.has(cave.source):
		for cell: Vector3i in [cave.mouth,cave.source]:
			if not _pending.has(cell): _pending[cell] = BlockRegistry.AIR_ID


func _on_doors_changed(cells: Array) -> void:
	# Queue both sides even on removal. Snapshot boundaries at the next job so
	# install/uninstall during a time-sliced update settles to the latest state.
	for pos: Vector3i in cells:
		if not _pending.has(pos): _pending[pos] = BlockRegistry.AIR_ID


func is_updating() -> bool:
	return _phase != "idle" or not _pending.is_empty()


func sky_at(cell: Vector3i) -> float:
	return float(_samples.get(cell, 1.0))


func _process(delta: float) -> void:
	if _cleanup_task >= 0 and WorkerThreadPool.is_task_completed(_cleanup_task):
		WorkerThreadPool.wait_for_task_completion(_cleanup_task)
		_cleanup_task = -1
	_fog_elapsed += delta
	if _fog_elapsed >= 0.05:
		_fog_elapsed = 0.0
		_sync_fog()
	var start := Time.get_ticks_usec()
	var budget := LOADING_FRAME_BUDGET_USEC if WorldClock.is_loading_held() else FRAME_BUDGET_USEC
	while is_updating() and Time.get_ticks_usec() - start < budget:
		# At most one retired job may await disposal. Keep new edits coalesced
		# until it finishes instead of blocking or accumulating old buffers.
		if _phase == "idle" and _cleanup_task >= 0: break
		_step()
	_upload()
	max_step_usec = maxi(max_step_usec, Time.get_ticks_usec() - start)
	_sync_actors()


func _exit_tree() -> void:
	if _cleanup_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_cleanup_task)
		_cleanup_task = -1


func _retire_work_buffers() -> void:
	if _air.is_empty() and _visited.is_empty() and _queue.is_empty() and _light.is_empty() and _light_queue.is_empty() and _affected.is_empty(): return
	# These containers hold only coordinates, numbers and booleans. Transfer
	# exclusive ownership before the worker clears them; published sky samples,
	# world data, images, textures and scene nodes never leave this thread.
	var retired: Array = [_air, _visited, _queue, _light, _light_queue, _affected]
	_air = {}
	_visited = {}
	_queue = []
	_light = {}
	_light_queue = []
	_affected = []
	_cleanup_task = WorkerThreadPool.add_task(_clear_work_buffers.bind(retired), false, "Lighting buffer disposal")


static func _clear_work_buffers(retired: Array) -> void:
	for buffer in retired: buffer.clear()


## Actors sample one body position, not separate head/hand fragments that can
## overlap the deliberately daylight-coloured solid slice plates. Check actual
## terrain first: a clipped body inside rock must never inherit that daylight.
func actor_sky_at(position: Vector3) -> float:
	var cell := Vector3i(position.floor())
	if not _inside(cell): return 1.0
	var id: int
	if WorldData.chunk_exists(cell.x>>4,cell.y>>4,cell.z>>4):
		id = WorldData.get_block(cell.x,cell.y,cell.z)
	else:
		id = WorldGenerator.get_generated_block_id(cell.x,cell.y,cell.z)
	if not BlockRegistry.is_transparent(id): return 0.0
	var centre := sky_at(cell)
	if not _samples.has(cell) or centre == 0.0: return centre
	# Match the shader's air-only interpolation for a smooth entrance transition.
	var coord := position - Vector3.ONE * .5
	var base := Vector3i(coord.floor())
	var fraction := coord - Vector3(base)
	var total := 0.0
	var weights := 0.0
	for x in range(2):
		for y in range(2):
			for z in range(2):
				var neighbor := base + Vector3i(x,y,z)
				if not _samples.has(neighbor): continue
				var weight := (fraction.x if x else 1.0-fraction.x) * (fraction.y if y else 1.0-fraction.y) * (fraction.z if z else 1.0-fraction.z)
				total += sky_at(neighbor) * weight
				weights += weight
	return total / weights if weights > .0001 else centre


func _bind_actor(mesh: MeshInstance3D) -> void:
	var material := mesh.get_active_material(0) as ShaderMaterial
	if material == null or material.shader not in [SHADER,CLOSED_SHADER]: return
	var parent := mesh.get_parent()
	while parent != null and not parent is DwarfAgent: parent = parent.get_parent()
	if parent == null or mesh.get_viewport() != get_viewport(): return
	_actor_meshes[mesh.get_instance_id()] = {"mesh":weakref(mesh), "actor":weakref(parent), "last":-2.0}


func _sync_actors() -> void:
	var values: Dictionary = {}
	for key in _actor_meshes.keys():
		var entry: Dictionary = _actor_meshes[key]
		var mesh := entry.mesh.get_ref() as MeshInstance3D
		var actor := entry.actor.get_ref() as DwarfAgent
		if mesh == null or actor == null or not actor.is_ancestor_of(mesh) or mesh.get_viewport() != get_viewport():
			if mesh != null: mesh.set_instance_shader_parameter("actor_sky_access", -1.0)
			_actor_meshes.erase(key)
			continue
		var actor_id := actor.get_instance_id()
		if not values.has(actor_id):
			values[actor_id] = actor_sky_at(actor.global_position + Vector3.UP * DwarfAgent.LOGICAL_HEIGHT * .5)
		var amount: float = values[actor_id]
		if not is_equal_approx(float(entry.last), amount):
			mesh.set_instance_shader_parameter("actor_sky_access", amount)
			entry.last = amount


func _sync_fog() -> void:
	# Godot's automatic fog adds outdoor sky colour after lighting, even inside
	# sealed rooms. Supply the scene's fog to the shared material so its opacity
	# can follow the same physical sky access as daylight. No second render pass.
	var environment: Environment = get_viewport().find_world_3d().environment
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.environment != null: environment = camera.environment
	var values := {"scene_fog_enabled": false}
	if environment != null and environment.fog_enabled:
		values = {
			"scene_fog_enabled": true,
			"fog_density": environment.fog_density,
			"fog_depth_mode": environment.fog_mode == Environment.FOG_MODE_DEPTH,
			"fog_depth": Vector3(environment.fog_depth_begin, environment.fog_depth_end, environment.fog_depth_curve),
			"fog_height": Vector2(environment.fog_height, environment.fog_height_density),
			"fog_color": environment.fog_light_color * environment.fog_light_energy,
			"fog_aerial": 0.0,
		}
		var directions := PackedVector3Array()
		var colors := PackedVector3Array()
		for reference in _sky_lights:
			var light := reference.get_ref() as DirectionalLight3D
			if light == null or not light.is_inside_tree() or not light.is_visible_in_tree(): continue
			if directions.size() == 4: break
			directions.append(light.global_basis.z.normalized())
			var color := light.light_color.srgb_to_linear() * light.light_energy * environment.fog_sun_scatter
			colors.append(Vector3(color.r, color.g, color.b))
		values["fog_sun_count"] = directions.size()
		directions.resize(4); colors.resize(4)
		values["fog_sun_directions"] = directions
		values["fog_sun_colors"] = colors
		# Match the broad sky cubemap without painting stars onto solid surfaces.
		if environment.sky != null and environment.sky.sky_material is ShaderMaterial:
			var sky := environment.sky.sky_material as ShaderMaterial
			if sky.shader != null and sky.shader.resource_path == "res://scripts/shaders/diorama_sky.gdshader":
				var energy := environment.background_energy_multiplier
				values.merge({
					"fog_aerial": environment.fog_aerial_perspective,
					"fog_sky_top": sky.get_shader_parameter("sky_top") * energy,
					"fog_sky_horizon": sky.get_shader_parameter("sky_horizon") * energy,
					"fog_ground_bottom": sky.get_shader_parameter("sky_bottom") * energy,
					"fog_ground_horizon": sky.get_shader_parameter("sky_horizon") * energy,
					"fog_sky_curves": sky.get_shader_parameter("gradient_curves"),
					"fog_sky_rotation": Basis.from_euler(environment.sky_rotation).inverse(),
				}, true)
		# Ordinary procedural environments remain supported for isolated scenes.
		if environment.sky != null and environment.sky.sky_material is ProceduralSkyMaterial:
			var sky := environment.sky.sky_material as ProceduralSkyMaterial
			var energy := sky.energy_multiplier * environment.background_energy_multiplier
			values.merge({
				"fog_aerial": environment.fog_aerial_perspective,
				"fog_sky_top": sky.sky_top_color * sky.sky_energy_multiplier * energy,
				"fog_sky_horizon": sky.sky_horizon_color * sky.sky_energy_multiplier * energy,
				"fog_ground_bottom": sky.ground_bottom_color * sky.ground_energy_multiplier * energy,
				"fog_ground_horizon": sky.ground_horizon_color * sky.ground_energy_multiplier * energy,
				"fog_sky_curves": Vector2(0.6 / maxf(sky.sky_curve, .001), 0.6 / maxf(sky.ground_curve, .001)),
				"fog_sky_rotation": Basis.from_euler(environment.sky_rotation).inverse(),
			}, true)
	var changed := false
	for key: String in values:
		if _fog_parameters.get(key) == values[key]: continue
		_fog_parameters[key] = values[key]
		changed = true
	if changed:
		_atmosphere.update(_fog_parameters)


func _step() -> void:
	match _phase:
		"idle":
			_doors = RoomManager.get_door_boundaries()
			_edits = _pending.keys()
			_columns.clear()
			for pos: Vector3i in _edits:
				var col := Vector2i(pos.x,pos.z)
				var old_top: int = _roof.get(col, WorldGenerator.get_surface_y(pos.x,pos.z))
				if not BlockRegistry.is_transparent(int(_pending[pos])): old_top = maxi(old_top,pos.y)
				_columns[col] = maxi(int(_columns.get(col,-1)),old_top)
			_pending.clear()
			_column_keys = _columns.keys()
			_retire_work_buffers()
			_cursor = 0
			_phase = "roof"
		"roof":
			if _cursor == _column_keys.size():
				_cursor = 0
				_phase = "seed"
				return
			var col: Vector2i = _column_keys[_cursor]
			_cursor += 1
			_roof.erase(col)
			var top := roof_height(col)
			# Removing/adding a roof changes every air cell below that roof, not
			# just cells next to the edited voxel. This also handles skylights.
			for y in range(mini(top,int(_columns[col]))+1, maxi(top,int(_columns[col]))+1):
				_seed(Vector3i(col.x,y,col.y),0)
		"seed":
			if _cursor == _edits.size():
				_cursor = 0
				_phase = "expand"
				return
			var pos: Vector3i = _edits[_cursor]
			_cursor += 1
			if _doors.has(pos) and _is_air(pos):
				_samples[pos] = 0.0
				_write_cell(pos,0.0,true)
			elif _is_air(pos): _seed(pos,0)
			else:
				_samples.erase(pos)
				_write_cell(pos,1.0,false)
			for direction: Vector3i in DIRECTIONS: _seed(pos+direction,1)
		"expand":
			if _cursor == _queue.size():
				_cursor = 0
				_phase = "light"
				return
			var pos: Vector3i = _queue[_cursor]
			_cursor += 1
			var distance: int = _visited[pos]
			if distance <= reach: _affected.append(pos)
			if pos.y > roof_height(Vector2i(pos.x,pos.z)):
				_light[pos] = 0
				_light_queue.append(pos)
			if distance < reach*2:
				for direction: Vector3i in DIRECTIONS: _seed(pos+direction,distance+1)
		"light":
			if _cursor == _light_queue.size():
				_cursor = 0
				_phase = "write"
				return
			var pos: Vector3i = _light_queue[_cursor]
			_cursor += 1
			var distance: int = _light[pos]
			if distance >= reach: return
			for direction: Vector3i in DIRECTIONS:
				var next := pos+direction
				if _visited.has(next) and not _light.has(next):
					_light[next] = distance+1
					_light_queue.append(next)
		"write":
			if _cursor == _affected.size():
				completed_updates += 1
				_phase = "idle"
				return
			var pos: Vector3i = _affected[_cursor]
			_cursor += 1
			var amount := pow(maxf(0,1.0-float(_light.get(pos,reach))/reach),2)
			_samples[pos] = amount
			_write_cell(pos,amount,true)


func _seed(pos: Vector3i, distance: int) -> void:
	if (_visited.has(pos) and int(_visited[pos]) <= distance) or not _inside(pos) or _doors.has(pos) or not _is_air(pos): return
	_visited[pos] = distance
	_queue.append(pos)


func _inside(pos: Vector3i) -> bool:
	return pos.x >= 0 and pos.x < WorldData.WORLD_SIZE_X and pos.y >= 0 and pos.y < WorldData.WORLD_SIZE_Y and pos.z >= 0 and pos.z < WorldData.WORLD_SIZE_Z


func _is_air(pos: Vector3i) -> bool:
	if _air.has(pos): return bool(_air[pos])
	# Finite water occupies an otherwise open space. It must not become a
	# voxel roof, or leave black, unlit cells at a fractional cave-water top.
	# Use static terrain so lighting doesn't depend on streamed/live water.
	var id := WorldData.get_terrain_block(pos.x,pos.y,pos.z)
	var air := not BlockRegistry.is_solid(id)
	_air[pos] = air
	return air


func roof_height(col: Vector2i) -> int:
	if _roof.has(col): return int(_roof[col])
	for y in range(WorldData.MAX_Y,-1,-1):
		if not _is_air(Vector3i(col.x,y,col.y)):
			_roof[col] = y
			return y
	_roof[col] = -1
	return -1


func _blank_layer() -> Image:
	var image := Image.create(TILE,TILE*TILE,false,Image.FORMAT_RG8)
	image.fill(Color(1,0,0)) # untracked/solid; keep cut plates and outdoors unchanged
	return image


func _write_cell(pos: Vector3i, exposure: float, air: bool) -> void:
	if not _inside(pos): return
	var key := Vector3i(pos.x>>5,pos.y>>5,pos.z>>5)
	if not _slots.has(key):
		var index := _slots.size()
		_slots[key] = index
		_images[floori(float(index)/PAGE_LAYERS)].append(_blank_layer())
		_table.set_pixel(key.x,key.z*4+key.y,Color(index+1,0,0))
		_table_dirty = true
	var slot: int = _slots[key]
	var page := floori(float(slot)/PAGE_LAYERS)
	var layer := slot%PAGE_LAYERS
	var image: Image = _images[page][layer]
	image.set_pixel(pos.x%TILE,(pos.y%TILE)*TILE+pos.z%TILE,Color(exposure,1.0 if air else 0.0,0))
	_dirty_layers[slot] = true


func _upload() -> void:
	if _dirty_layers.is_empty(): return
	var rebuilt: Dictionary = {}
	for slot: int in _dirty_layers:
		var page := floori(float(slot)/PAGE_LAYERS)
		if rebuilt.has(page): continue
		if _pages[page].get_layers() != _images[page].size():
			var images: Array[Image] = []
			images.assign(_images[page])
			_pages[page].create_from_images(images)
			rebuilt[page] = true
		else:
			_pages[page].update_layer(_images[page][slot%PAGE_LAYERS],slot%PAGE_LAYERS)
	_dirty_layers.clear()
	if _table_dirty:
		_table_texture.update(_table)
		_table_dirty = false


## `shader` swaps in a shader of the caller's own built on the same lighting include
## (water); the material is lit, kept and updated like any other.
func make_material(source: BaseMaterial3D, glossy: bool = false, shader: Shader = null) -> ShaderMaterial:
	var id := "%d:%s" % [source.get_instance_id(), glossy]
	if _material_cache.has(id): return _material_cache[id]
	var material := ShaderMaterial.new()
	var closed := source.cull_mode==BaseMaterial3D.CULL_BACK
	material.shader = shader if shader != null else (CLOSED_SHADER if closed else SHADER)
	material.set_meta("underground_closed",closed)
	material.set_shader_parameter("tint",source.albedo_color)
	material.set_shader_parameter("vertex_color",source.vertex_color_use_as_albedo)
	material.set_shader_parameter("surface_roughness", source.roughness if glossy else 1.0)
	material.set_shader_parameter("surface_specular", source.metallic_specular if glossy else 0.0)
	material.set_shader_parameter("readability_floor",readability)
	_apply_hearthblock_look(material)
	material.set_shader_parameter("sky_table",_table_texture)
	for i in range(4): material.set_shader_parameter("sky_page_"+str(i),_pages[i])
	material.set_shader_parameter("atmosphere_data", _atmosphere.texture)
	# Hold the source as metadata too: its instance id cannot be recycled while
	# this cache entry exists. Materials are released with their scene owner.
	material.set_meta("underground_source_material",source)
	_material_cache[id] = material
	return material


## Hearthblock lighting: a dim cool floor for sealed air, a camera-facing fill on
## closed actor/prop materials, and darker cut caps on terrain. Off restores the
## previous values; the shader defaults are identical to the old shader.
func _apply_hearthblock_look(material: ShaderMaterial) -> void:
	var look: Dictionary = SkyController.hearthblock_settings() if SkyController.hearthblock_active() else {}
	var fill: Dictionary = look.get("underground_fill", {})
	material.set_shader_parameter("readability_floor", clampf(float(fill.get("readability_floor", readability)), 0, 0.2))
	material.set_shader_parameter("readability_tint", _look_color(fill.get("tint", []), Color.WHITE))
	material.set_shader_parameter("view_fill", float(look.get("view_fill", 0.0)) if material.get_meta("underground_closed",false) else 0.0)
	material.set_shader_parameter("slice_cap_tint", _look_color(look.get("slice_cap_tint", []), Color.WHITE))


func _on_hearthblock_lighting_changed(_active: bool) -> void:
	for material: ShaderMaterial in _material_cache.values():
		_apply_hearthblock_look(material)


static func _look_color(value: Variant, fallback: Color) -> Color:
	if value is Array and (value as Array).size() >= 3:
		return Color(float(value[0]), float(value[1]), float(value[2]))
	return fallback


static func bind_world_tree(node: Node) -> void:
	if not node.is_inside_tree():
		VoxelShadows.configure(node)
		return
	var lighting_owner := node.get_tree().get_first_node_in_group("underground_lighting")
	if lighting_owner != null: lighting_owner.bind_tree(node)
	else: VoxelShadows.configure(node)


static func bind_door_tree(node: Node3D, width: float) -> void:
	bind_world_tree(node)
	# RoomManager's seal is the installed footprint, never the animated leaf.
	# Per-instance data keeps cached materials reusable across door rotations.
	var axis := node.global_basis.z.normalized()
	var plane := Vector4(axis.x, axis.y, axis.z, axis.dot(node.global_position))
	var lateral := Vector3.UP.cross(axis)
	var span := Vector2(lateral.dot(node.global_position), maxf(0.0, width * .5 - .5))
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		mesh.set_instance_shader_parameter("doorway_light_plane", plane)
		mesh.set_instance_shader_parameter("doorway_light_span", span)


func bind_tree(node: Node) -> void:
	VoxelShadows.configure(node)
	node.set_meta("underground_lit",true)
	if node is MeshInstance3D: _bind_mesh(node)
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false): _bind_mesh(mesh)


func _bind_mesh(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null: return
	# Proxies need neither atmospheric shading nor per-actor light samples.
	if VoxelShadows.is_proxy(mesh): return
	for surface in range(mesh.mesh.get_surface_count()):
		var source := mesh.get_active_material(surface) as BaseMaterial3D
		if source == null or source.emission_enabled or source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: continue
		if mesh.material_override != null:
			mesh.material_override = make_material(source)
			break
		mesh.set_surface_override_material(surface,make_material(source))
	_bind_actor(mesh)


func _on_node_added(node: Node) -> void:
	if node is DirectionalLight3D and node.get_viewport() == get_viewport(): _sky_lights.append(weakref(node))
	if node is MeshInstance3D: _bind_added.call_deferred(weakref(node))


func _bind_added(reference: WeakRef) -> void:
	var node = reference.get_ref()
	if node == null or not node.is_inside_tree(): return
	var parent: Node = node
	while parent != null:
		if parent.has_meta("underground_lit"):
			if VoxelShadows.is_part_name(node.name,VoxelShadows.VISUAL) or VoxelShadows.is_part_name(node.name,VoxelShadows.PROXY): VoxelShadows.configure(node.get_parent())
			_bind_mesh(node)
			return
		parent = parent.get_parent()
