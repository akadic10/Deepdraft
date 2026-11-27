extends Node3D

## Fractionally filled voxel water, painted by depth, banks, current and falls (doc 33,
## "Voxel presentation") and see-through where it is shallow ("Clear water"). One mesh per
## 32×32 tile, with a second for the skirts under its borders; no nodes per cell. Geometry
## builds from private snapshots on workers; only bounded snapshot/mesh uploads run
## here. The terrain mesh renders the bed underneath, which clear water shows.
var terrain: Node3D
var material: ShaderMaterial
var _tiles: Dictionary = {}
var _revision := -1
var _slice := -1
var motion := preload("res://scripts/components/WaterSurfaceMotion.gd").new()
var _motion_time := -1.0
var _motion_flow: RefCounted
## Tile -> the falls it draws: {"point" where it lands, "key" the water it leaves,
## "normal" and "side" of its face, "height" in blocks}. WaterSound reads it too.
var fall_sites: Dictionary = {}
var _mist: MultiMeshInstance3D
## The water clock the eye sees, kept small enough for the shader's arithmetic.
var _shown_time := 0.0
var _sound: Node3D
## Whether the water is drawn solid as the solid world is. A view's dim repaints the screen
## from what the solid pass drew; clear water is no part of that and would stay bright over a
## greyed world, so the water is painted for as long as a dim is in the tree.
var painted := false
const MeshBuilder := preload("res://scripts/components/WaterMeshBuilder.gd")
const Flow := preload("res://scripts/components/WaterFlow.gd")
const Palette := preload("res://scripts/components/WaterPalette.gd")
const PAINTED := preload("res://scripts/shaders/water_surface.gdshader")
const CLEAR := preload("res://scripts/shaders/water_clear.gdshader")
const WorldDim := preload("res://scripts/components/WorldDim.gd")
## Clear water is the first see-through thing drawn after a view's dim (WorldDim): before rain,
## zones, plans and ghosts (0 and up). It writes its depth, so each of those lies over the
## water or hides under it as it did while water was solid.
const CLEAR_PRIORITY := -50
## A tile's skirts sort this many blocks nearer than they are, so they are drawn after every
## tile's surface: a skirt shows only through a crack, never through the water over it.
const SKIRTS_AFTER := 4096.0
const AROUND: Array[Vector2i] = [Vector2i(-1,0),Vector2i(1,0),Vector2i(0,-1),Vector2i(0,1),
	Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(1,1)]
const MIST_CUBES := 2048
## Water that pours off a ledge runs shallow over its lip. Deeper water is a lake's or a
## pool's, and is not asked whether it wets a ledge (`_washes`).
const POURING_DEPTH := 1.5
## How many ledges in a row falling water wets on its way down.
const WASH_LEDGES := 3
## The shader's time wraps here. One frame an hour of running water its marks jump.
const CLOCK_WRAP := 3600.0
var _pending: Dictionary = {} # Tile -> first dirty wall-clock time; repeated edits coalesce.
var _jobs: Array[Dictionary] = []
var _last_inputs: Dictionary = {}
var _epoch := 0
var _view_dirty := true
var _dispatch_count := 0
var _built := 0
var _unchanged := 0
var _stale := 0
var last_mesh_work_usec := 0
var last_snapshot_usec := 0
var last_upload_usec := 0
var last_worker_usec := 0
var profile_updates := false
var last_update_ms: Dictionary = {}

func _ready() -> void:
	terrain.visible_volume_changed.connect(func(): _view_dirty = true)
	WaterManager.surface_changed.connect(_on_surface_changed)
	WorldData.block_changed.connect(_on_block_changed)
	# A film of water shows the ground under it in that ground's colour of the season.
	WorldClock.season_changed.connect(func(_season: String): _view_dirty = true)
	var base := StandardMaterial3D.new()
	base.vertex_color_use_as_albedo = true
	material = terrain.underground_lighting.make_material(base,false,CLEAR)
	material.render_priority = CLEAR_PRIORITY
	material.set_shader_parameter("water_reach",Vector3(MeshBuilder.BANK_REACH,MeshBuilder.FOOT_REACH,MeshBuilder.LIP_REACH))
	material.set_shader_parameter("water_film_depth",MeshBuilder.FILM_DEPTH)
	material.set_shader_parameter("water_motion",motion.upload())
	_mist = MultiMeshInstance3D.new()
	_mist.multimesh = MultiMesh.new()
	_mist.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_mist.multimesh.mesh = BoxMesh.new()
	_mist.multimesh.instance_count = MIST_CUBES
	_mist.multimesh.visible_instance_count = 0
	_mist.material_override = terrain.underground_lighting.make_material(StandardMaterial3D.new())
	_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mist)
	var stones := preload("res://scripts/components/WaterStones.gd").new()
	stones.name = "Stones"
	stones.terrain = terrain
	add_child(stones)

func is_loading_complete() -> bool:
	return WaterManager.initialized and not _view_dirty and _pending.is_empty() and _jobs.is_empty() and _revision==WaterManager.revision and _slice==terrain.slice_y

func _process(_delta: float) -> void:
	if profile_updates: last_update_ms.clear()
	var started := Time.get_ticks_usec() if profile_updates else 0
	visible = WaterManager.initialized
	if not WaterManager.initialized: return
	if _sound == null:
		# The world's water file is read by now: give the water and its mist their colours.
		var look: Dictionary = WorldGenerator.water_profile.rendering
		Palette.apply(material,look)
		(_mist.material_override as ShaderMaterial).set_shader_parameter("tint",Color(String(look.colors.foam)))
		_sound = preload("res://scripts/components/WaterSound.gd").new()
		_sound.water_view = self
		add_child(_sound)
	if _motion_flow != WaterManager.flow or WaterManager.elapsed < _motion_time or _revision != WaterManager.revision:
		_motion_flow = WaterManager.flow
		_motion_flow.track_surface_motion = true
		_motion_flow.surface_flux.clear()
		_motion_time = WaterManager.elapsed
		motion.reset()
	_follow_dim()
	_shown_time = fposmod(WaterManager.smooth_elapsed,CLOCK_WRAP)
	material.set_shader_parameter("water_time",_shown_time)
	var stage := Time.get_ticks_usec() if profile_updates else 0
	var motion_started := Time.get_ticks_usec()
	var motion_budget := maxi(1,roundi(float(WorldGenerator.water_profile.rendering.get("motion_budget_ms",1.0))*1000.0))
	var motion_delta: float = WaterManager.elapsed-_motion_time
	if motion_delta >= 0.2 and not motion.is_updating():
		motion.gain = float(WorldGenerator.water_profile.rendering.surface_speed)*2.0
		motion.begin_update(WaterManager.flow,motion_delta)
		_motion_time = WaterManager.elapsed
	# Snapshot capture counts against the same soft budget. Current samples may
	# finish while paused, then remain frozen until simulation time advances.
	motion.advance(maxi(1,motion_budget-(Time.get_ticks_usec()-motion_started)))
	if profile_updates: last_update_ms.motion = (Time.get_ticks_usec()-stage)/1000.0
	stage = Time.get_ticks_usec() if profile_updates else 0
	if _revision != WaterManager.revision or _slice != terrain.slice_y or _view_dirty:
		_invalidate_view()
	if profile_updates: last_update_ms.view = (Time.get_ticks_usec()-stage)/1000.0
	_drain_mesh_work()
	if profile_updates: last_update_ms.mesh = last_mesh_work_usec/1000.0
	stage = Time.get_ticks_usec() if profile_updates else 0
	material.set_shader_parameter("water_motion",motion.upload())
	if profile_updates: last_update_ms.texture = (Time.get_ticks_usec()-stage)/1000.0
	stage = Time.get_ticks_usec() if profile_updates else 0
	_animate_mist()
	if profile_updates:
		last_update_ms.mist = (Time.get_ticks_usec()-stage)/1000.0
		last_update_ms.total = (Time.get_ticks_usec()-started)/1000.0

## Paints the water for as long as a view dims the world, and clears it again after.
func _follow_dim() -> void:
	if painted == WorldDim.is_on(get_tree()): return
	painted = not painted
	material.shader = PAINTED if painted else CLEAR

## Small white cubes that lift off a fall's foot, swell, drift out over the pool and
## fade. One batch for every fall in view; they stand above the water, so a steep
## camera sees them where it cannot see the fall's face.
func _animate_mist() -> void:
	var index := 0
	var camera := get_viewport().get_camera_3d()
	for sites: Array in fall_sites.values():
		for site: Dictionary in sites:
			var foot: Vector3 = site.point
			# In view by its foot or by where its cubes drift to, so none pops at the screen's edge.
			if camera != null and (camera.global_position.distance_squared_to(foot) > 14400.0
					or not (camera.is_position_in_frustum(foot) or camera.is_position_in_frustum(foot+(site.normal as Vector3)*2.0+Vector3.UP))): continue
			var strength := clampf(motion.current(site.key).length()/0.3,0.0,1.0)
			if strength < 0.1: continue
			var high: float = minf(site.height,8.0)
			var count := clampi(int((4.0+float(site.height)*1.5)*(0.5+0.5*strength)),5,18)
			var seed_value := fposmod(foot.x*0.754877+foot.z*0.56984+foot.y*0.31,1.0)
			for j in count:
				if index >= MIST_CUBES: break
				var h := fposmod(seed_value*37.0+j*0.6180339,1.0)
				var phase := fposmod(_shown_time*(0.35+h*0.25)+h*5.0+j*0.37,1.0)
				var across := (fposmod(h*7.3+j*0.41,1.0)-0.5)*0.95
				var out := 0.1+phase*(0.8+0.1*high)*(0.6+h*0.8)
				var up := sin(phase*PI)*(0.3+0.1*high)+phase*0.2
				var pos: Vector3 = foot+(site.side as Vector3)*across+(site.normal as Vector3)*out+Vector3.UP*up
				var size := (0.1+0.09*h)*sin(phase*PI)
				_mist.multimesh.set_instance_transform(index,Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),pos))
				index += 1
	_mist.multimesh.visible_instance_count = index

func _invalidate_view() -> void:
	_epoch += 1
	_view_dirty = false
	_revision = WaterManager.revision
	_slice = terrain.slice_y
	_last_inputs.clear()
	# An old slice must never linger while workers finish (including cave discovery):
	# every tile hides now and shows again once its replacement is built.
	for tile: Vector2i in _tiles:
		_tiles[tile].visible = false
		_queue_tile(tile)
	fall_sites.clear()
	for key: Vector3i in WaterManager.flow.mass:
		_queue_tile(Vector2i(int(key.x/32.0),int(key.z/32.0)))

## A tile keeps its last build until its water moved visibly: by
## rendering.redraw_level_step since that build, or across standing depth. In a
## steady river 73% of tile changes per tick are under 1/1024 block (2026-10-22
## probe); redrawing each one kept the mesh queue seconds behind. A level that moved
## also counts for the tile it borders. Water that comes or goes moves banks, falls
## and their foam, so it counts for every tile whose halo holds it; so does water that
## redraws in another tone, which moves the bands of the deeper water round it.
func _on_surface_changed(cells: Array) -> void:
	var flow = WaterManager.flow
	var standing := roundi(WaterManager.standing_depth*Flow.UNITS)
	var look: Dictionary = WorldGenerator.water_profile.rendering
	var step := roundi(float(look.redraw_level_step)*Flow.UNITS)
	var depths: Array = look.tone_depths
	for cell: Vector3i in cells:
		var units := int(flow.mass.get(cell,0))
		var home := Vector2i(cell.x>>5,cell.z>>5)
		var stands := units >= standing
		# Whether the change reaches every tile whose halo holds the cell.
		var wide := stands
		if _last_inputs.has(home):
			var built: Dictionary = _last_inputs[home]
			# A tile drawn empty keeps no mass, only which of its water stood unseen.
			var before := int(built.mass.get(cell,0))
			wide = (before >= standing or built.hidden.has(cell)) != stands
			var moved := _draws(built) and absi(units-before) >= step
			if not _pending.has(home) and (wide or moved): _queue_tile(home)
			if moved and Palette.tone_index(depths,float(units)/Flow.UNITS) != Palette.tone_index(depths,float(before)/Flow.UNITS): wide = true
		elif not _pending.has(home): _queue_tile(home)
		var reach := MeshBuilder.HALO+1 if wide else 1
		var local := Vector2i(cell.x&31,cell.z&31)
		if local.x >= reach and local.x < 32-reach and local.y >= reach and local.y < 32-reach: continue
		for offset: Vector2i in AROUND:
			var tile := Vector2i((cell.x+offset.x*reach)>>5,(cell.z+offset.y*reach)>>5)
			if tile == home or _pending.has(tile): continue
			if wide or not _last_inputs.has(tile): _queue_tile(tile)
			else:
				var built: Dictionary = _last_inputs[tile]
				if _draws(built) and absi(units-int(built.mass.get(cell,0))) >= step: _queue_tile(tile)

## Falling water is drawn down to the ground it lands on, and wets ledges that hold no water
## (`_washes`). So ground that changes beside drawn water redraws it, though no water moved.
func _on_block_changed(cell: Vector3i, _old: int, _new: int) -> void:
	var home := Vector2i(cell.x>>5,cell.z>>5)
	if _last_inputs.has(home) and _draws(_last_inputs[home]): _queue_tile(home)
	var reach := MeshBuilder.HALO+1
	var local := Vector2i(cell.x&31,cell.z&31)
	if local.x >= reach and local.x < 32-reach and local.y >= reach and local.y < 32-reach: return
	for offset: Vector2i in AROUND:
		var tile := Vector2i((cell.x+offset.x*reach)>>5,(cell.z+offset.y*reach)>>5)
		if tile != home and _last_inputs.has(tile) and _draws(_last_inputs[tile]): _queue_tile(tile)

func _draws(built: Dictionary) -> bool:
	return not (built.visible.is_empty() and built.cut.is_empty())

func _queue_tile(tile: Vector2i) -> void:
	if tile.x < 0 or tile.y < 0 or tile.x >= 32 or tile.y >= 32: return
	if not _pending.has(tile): _pending[tile] = Time.get_ticks_usec()

func _drain_mesh_work() -> void:
	var started := Time.get_ticks_usec()
	var settings: Dictionary = WorldGenerator.water_profile.rendering
	var budget_usec := maxi(1,roundi(float(settings.mesh_budget_ms)*1000.0))
	last_snapshot_usec = 0
	last_upload_usec = 0
	for tile: Vector2i in WaterManager.dirty_tiles: _queue_tile(tile)
	WaterManager.dirty_tiles.clear()
	# Poll first. Never wait for an unfinished task during a frame.
	for i in range(_jobs.size()-1,-1,-1):
		var job := _jobs[i]
		if not WorkerThreadPool.is_task_completed(job.task): continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_jobs.remove_at(i)
		if job.epoch == _epoch:
			var upload_started := Time.get_ticks_usec()
			_assign_mesh(job.tile,job.builder.result)
			last_upload_usec += Time.get_ticks_usec()-upload_started
			last_worker_usec = job.builder.result.build_usec
			_last_inputs[job.tile] = job.builder.snapshot
			_built += 1
		else:
			_stale += 1
		# Changes made during a build are still in _pending, so they cannot be lost.
		if Time.get_ticks_usec()-started >= budget_usec: break
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	while _jobs.size() < int(settings.mesh_jobs) and Time.get_ticks_usec()-started < budget_usec:
		var tile := _next_tile(camera)
		if tile.x < 0: break
		var queued_usec: int = _pending[tile]
		_pending.erase(tile)
		var capture_started := Time.get_ticks_usec()
		var snapshot := _capture(tile)
		last_snapshot_usec += Time.get_ticks_usec()-capture_started
		# Compare exact render inputs. Never quantize away small shore/step faces.
		if _last_inputs.has(tile) and snapshot == _last_inputs[tile]:
			_unchanged += 1
			continue
		var builder := MeshBuilder.new()
		builder.snapshot = snapshot
		var task := WorkerThreadPool.add_task(builder.build,false,"water_tile")
		_jobs.append({"task":task,"builder":builder,"tile":tile,"epoch":_epoch,"queued_usec":queued_usec})
	last_mesh_work_usec = Time.get_ticks_usec()-started

func _next_tile(camera: Camera3D) -> Vector2i:
	var oldest_turn := _dispatch_count % 8 == 7 or camera == null
	var best := Vector2i(-1,-1)
	var best_score := INF
	for tile: Vector2i in _pending:
		var busy := false
		for job: Dictionary in _jobs:
			if job.tile == tile: busy = true; break
		if busy: continue
		var score := float(_pending[tile])
		if not oldest_turn:
			var x := tile.x*32+16
			var z := tile.y*32+16
			var center := Vector3(x,mini(terrain.slice_y,WorldGenerator.get_surface_y(x,z))+1,z)
			score = camera.global_position.distance_squared_to(center)
			if not camera.is_position_in_frustum(center): score += 1048576.0
		if score < best_score: best = tile; best_score = score
	if best.x >= 0: _dispatch_count += 1
	return best

func _capture(tile: Vector2i) -> Dictionary:
	var flow = WaterManager.flow
	var slice: int = terrain.slice_y
	var standing: float = WaterManager.standing_depth
	var snapshot := {"tile":tile,"slice":slice,"standing_depth":standing,
		"epsilon":flow.epsilon,"palette":WorldGenerator.water_profile.rendering.duplicate(true),
		"spans":{},"mass":{},"washes":{},"visible":{},"around":{},"cut":{},"beds":{},"hidden":{}}
	# Copy one compact tile plus its halo in a single pass. Every mutable container
	# is private; side faces and falls can read neighboring columns safely.
	# The halo is what banks, falls and their foam are measured over, and one ring
	# more so a fall at its rim can be told from a step.
	var x0 := tile.x*32
	var z0 := tile.y*32
	var reach := MeshBuilder.HALO+1
	var wet: Dictionary = WaterManager.water_columns
	var tall: Array[Vector3i] = []
	var pouring: Array[Vector3i] = []
	for x in range(x0-reach,x0+32+reach):
		for z in range(z0-reach,z0+32+reach):
			var col := Vector2i(x,z)
			var ring := maxi(maxi(x0-x,x-x0-31),maxi(z0-z,z-z0-31))
			# Past the first ring only water matters, and asking the solver about ground
			# that never held any is costly.
			if ring > 1 and not wet.has(col): continue
			var spans: Array = flow.spans(col)
			snapshot.spans[col] = spans.duplicate()
			for span: Vector2i in spans:
				var key := Vector3i(x,span.x,z)
				var units: int = flow.mass.get(key,0)
				if units <= 0: continue
				snapshot.mass[key] = units
				var amount := float(units)/Flow.UNITS
				if amount < standing: continue
				if amount < POURING_DEPTH: pouring.append(key)
				if ring <= MeshBuilder.HALO: _file(snapshot,key,ring,amount,false,tall)
	for key: Vector3i in _washes(snapshot,pouring,standing):
		var ring := maxi(maxi(x0-key.x,key.x-x0-31),maxi(z0-key.z,key.z-z0-31))
		if ring <= MeshBuilder.HALO: _file(snapshot,key,ring,MeshBuilder.WASH_DEPTH,true,tall)
	# Water above the cut shows only where it falls into view: the fall's body under the
	# cut is drawn, with its foot. Most water above a cut stands over ground above it too.
	for key: Vector3i in tall:
		var wash: bool = snapshot.washes.has(key)
		var level: float = flow.level(key)
		# A wash was asked this before it was laid.
		if not wash and key.y <= WorldGenerator.get_surface_y(key.x,key.z) and not terrain.is_revealed_air(Vector3i(key.x,ceili(level)-1,key.z)): continue
		for dir: Vector2i in Flow.DIRECTIONS:
			var lands := false
			for span: Vector2i in snapshot.spans.get(Vector2i(key.x,key.z)+dir,[]):
				if span.x <= slice and span.x < key.y and span.y > key.y: lands = true
			if not lands: continue
			snapshot.cut[key] = 0 if wash else motion.slot(key)
			break
	# Changes to invisible pools/films must not keep rebuilding an empty mesh.
	if not _draws(snapshot):
		snapshot.spans.clear()
		snapshot.mass.clear()
		snapshot.washes.clear()
		snapshot.around.clear()
	return snapshot

## Files one water of a tile's capture by how it is seen: above the cut (`tall`), in a cave
## not yet found, around the tile or in it. A wash is filed as the water it is drawn as, with
## no current of its own: slot zero is still water.
func _file(snapshot: Dictionary, key: Vector3i, ring: int, amount: float, wash: bool, tall: Array[Vector3i]) -> void:
	var slice: int = snapshot.slice
	if key.y > slice:
		tall.append(key)
		if ring <= 0 and not wash: snapshot.hidden[key] = true
		return
	var top := minf(key.y+amount,slice+1.0)
	if key.y <= WorldGenerator.get_surface_y(key.x,key.z) and not terrain.is_revealed_air(Vector3i(key.x,mini(ceili(top)-1,slice),key.z)):
		if ring <= 0 and not wash: snapshot.hidden[key] = true
		return
	if ring > 0:
		snapshot.around[key] = 0 if wash else motion.slot(key)
		return
	snapshot.visible[key] = 0 if wash else motion.slot(key)
	if amount < MeshBuilder.FILM_DEPTH: snapshot.beds[key] = terrain.ground_color(key+Vector3i.DOWN)

## The ledges falling water wets. The solver pours a water down its lowest side only
## (WaterFlow.run_cells), so a river three wide leaves a cliff as strands, with bare rock
## between them and dry ledges under them. The picture covers the whole drop: MeshBuilder
## draws a fall down every open side of a water, and where one lands on ground that holds no
## standing water a wash is laid there, drawn as a sheet of water that falls on in its turn,
## `WASH_LEDGES` deep. A wash is no water: nothing but the picture knows of it. Each is filed
## under the water that feeds it, and its column's spaces are handed to the builder. Water in
## a cave not yet found is not drawn, so it lays no wash, and no wash is laid in such a cave.
func _washes(snapshot: Dictionary, pouring: Array[Vector3i], standing: float) -> Dictionary:
	var flow = WaterManager.flow
	var washes: Dictionary = snapshot.washes
	var reach := MeshBuilder.HALO+1
	var low := Vector2i(snapshot.tile)*32-Vector2i(reach,reach)
	var high := low+Vector2i(32+2*reach,32+2*reach)
	var front := pouring
	for _ledge in WASH_LEDGES:
		var next: Array[Vector3i] = []
		for key: Vector3i in front:
			var top: float = key.y+(MeshBuilder.WASH_DEPTH if washes.has(key) else flow.volume(key))
			for dir: Vector2i in Flow.DIRECTIONS:
				var col := Vector2i(key.x,key.z)+dir
				if col.x < low.x or col.y < low.y or col.x >= high.x or col.y >= high.y: continue
				for span: Vector2i in flow.spans(col):
					# The space this water opens into on that side, as MeshBuilder._side finds it.
					if span.x >= top or span.y <= key.y: continue
					var landing := Vector3i(col.x,span.x,col.y)
					if span.x < key.y and not washes.has(landing) and flow.volume(landing) < standing \
							and _known(landing,span.x+MeshBuilder.WASH_DEPTH) and _known(key,top):
						washes[landing] = washes.get(key,key)
						if not snapshot.spans.has(col): snapshot.spans[col] = flow.spans(col).duplicate()
						next.append(landing)
					break
		if next.is_empty(): break
		front = next
	return washes

## Whether the colony knows the air a water's surface lies in, `top` over the floor `key`:
## under the open sky, or in a cave that has been found. Nothing is drawn in a cave not yet
## found (Hard Rule 11).
func _known(key: Vector3i, top: float) -> bool:
	return key.y > WorldGenerator.get_surface_y(key.x,key.z) or terrain.is_revealed_air(Vector3i(key.x,ceili(top)-1,key.z))

func _assign_mesh(tile: Vector2i, result: Dictionary) -> void:
	fall_sites[tile] = result.falls
	if not _tiles.has(tile):
		var node := MeshInstance3D.new()
		node.name = "Water_%d_%d" % [tile.x,tile.y]
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var skirts := MeshInstance3D.new()
		skirts.name = "Skirts"
		skirts.material_override = material
		skirts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		skirts.sorting_offset = SKIRTS_AFTER
		node.add_child(skirts)
		add_child(node)
		_tiles[tile] = node
	_tiles[tile].visible = true
	_tiles[tile].mesh = _mesh(result.arrays)
	(_tiles[tile].get_child(0) as MeshInstance3D).mesh = _mesh(result.skirts)

func _mesh(arrays: Array) -> ArrayMesh:
	if arrays[Mesh.ARRAY_VERTEX].is_empty(): return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},MeshBuilder.FORMAT)
	return mesh

## Synchronous entry for geometry fixtures only; live frames always use the queue.
func _build(tile: Vector2i) -> void:
	var builder := MeshBuilder.new()
	builder.snapshot = _capture(tile)
	builder.build()
	_assign_mesh(tile,builder.result)

func get_mesh_stats() -> Dictionary:
	var oldest := Time.get_ticks_usec()
	for stamp: int in _pending.values(): oldest = mini(oldest,stamp)
	for job: Dictionary in _jobs: oldest = mini(oldest,job.queued_usec)
	return {"pending":_pending.size(),"in_flight":_jobs.size(),"built":_built,
		"unchanged":_unchanged,"stale":_stale,"oldest_ms":(Time.get_ticks_usec()-oldest)/1000.0,
		"main_ms":last_mesh_work_usec/1000.0,"snapshot_ms":last_snapshot_usec/1000.0,
		"upload_ms":last_upload_usec/1000.0,"worker_ms":last_worker_usec/1000.0}

func _exit_tree() -> void:
	# Jobs only own copied data, but must be joined before releasing their owners.
	for job: Dictionary in _jobs: WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
