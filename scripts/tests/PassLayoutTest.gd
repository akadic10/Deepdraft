extends SceneTree

## Cliff passes (doc 43): the same seed cuts the same clefts; each has the shape the rules give and
## stands clear of water, the world's edge and the summit; a dwarf walks every one; nothing grows
## in one; and over many seeds the passes join every walking area, the summit aside.
## `-- --count=N` looks at N seeds (40 without it).
const SIZE := 1024
const SUMMIT := 115
## Seeds whose clefts are walked and whose plants are looked at. The second is Torvik's world.
const WALKED := [1234, 2750874779]
const FIRST_SEEDS := [1234, 2750874779, 3576916120, 7, 42, 65535, 20261007, 3381051336, 4294967295, 314159265, 2147483647]
var _failures: Array[String] = []
var _generator: Node
var _world: Node
var _nav: Node
var _profile: Dictionary


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_generator = root.get_node("WorldGenerator")
	_world = root.get_node("WorldData")
	_nav = root.get_node("NavGrid")
	root.get_node("SaveManager").set_process(false)
	root.get_node("WorldClock").set_paused(true)
	root.get_node("TaskManager").set_process(false)
	var scene := Node3D.new()
	root.add_child(scene)
	current_scene = scene
	_profile = _generator.load_pass_profile()
	var count := 40
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--count="): count = maxi(2, int(arg.trim_prefix("--count=")))
	var report: Array = []
	var apart_seeds := 0
	var fewest := 1 << 30
	var most := 0
	var slowest := 0
	for i in range(count):
		var world_seed := int(FIRST_SEEDS[i]) if i < FIRST_SEEDS.size() else ((i + 1000) * 2654435761) & 0xffffffff
		var before := _layout(world_seed)
		var layout: Dictionary = _generator.pass_layout
		var passes: Array = layout.passes
		var took := _phase_ms("passes")
		slowest = maxi(slowest, took)
		fewest = mini(fewest, passes.size())
		most = maxi(most, passes.size())
		if int(layout.apart) > 0:
			apart_seeds += 1
			for area: Dictionary in layout.left:
				print("PassLayoutTest: seed %d leaves %d columns apart, from %s at height %d" % [world_seed, area.columns, area.at, _top(area.at)])
		_expect(not passes.is_empty(), "Seed %d has no cliff pass." % world_seed)
		for cleft: Dictionary in passes: _check_shape(world_seed, cleft)
		if i < FIRST_SEEDS.size():
			var after := _areas_after()
			_expect(after == 1 + int(layout.apart), "Seed %d: the cut ground holds %d walking areas, and the layout says %d." % [world_seed, after, 1 + int(layout.apart)])
		if world_seed in WALKED:
			_check_only_passes_changed(world_seed, before)
			var first := JSON.stringify([passes, hash(_generator.heightmap)])
			_layout(world_seed)
			_expect(first == JSON.stringify([_generator.pass_layout.passes, hash(_generator.heightmap)]), "Seed %d cut different passes the second time." % world_seed)
			_generator._build_cave_maps()
			_generator._maps_ready = true
			# Locate pass asks for the nearest, then the nearest it has not been to.
			var here: Dictionary = passes[0]
			_expect(_generator.nearest_pass(Vector3(here.foot)).base == here.base, "Seed %d: the nearest pass to a pass's foot is another." % world_seed)
			_expect(_generator.nearest_pass(Vector3(here.foot), {here.base: true}).get("base") not in [null, here.base], "Seed %d: a skipped pass is found again." % world_seed)
			_check_walks(world_seed)
			_check_blocks(world_seed)
			_check_plants(world_seed, scene)
		report.append({"seed": world_seed, "passes": passes.size(), "places": layout.places, "areas": layout.areas, "apart": layout.apart, "ms": took})
		print("PassLayoutTest: seed %d; %d passes from %d places; %d walking areas, %d apart; %d ms" % [
			world_seed, passes.size(), layout.places, layout.areas, layout.apart, took])
		await process_frame
	# A seed whose areas cannot all be joined is kept (doc 43); this says how often it happens.
	print("PassLayoutTest: %d of %d seeds leave a walking area apart; %d to %d passes a world; slowest cut %d ms" % [
		apart_seeds, count, fewest, most, slowest])
	_expect(apart_seeds * 10 <= count, "More than one seed in ten leaves a walking area apart: %d of %d." % [apart_seeds, count])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tmp/pass_layout"))
	var file := FileAccess.open("res://tmp/pass_layout/report.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed": _failures.is_empty(), "failures": _failures, "apart_seeds": apart_seeds, "seeds": report}, "\t"))
	file.close()
	for failure in _failures: printerr(failure)
	print("PassLayoutTest: %s (%d seeds)" % ["PASS" if _failures.is_empty() else "FAIL", count])
	quit(0 if _failures.is_empty() else 1)


## Builds a world's ground as far as its passes and returns the heights from before the cut.
func _layout(world_seed: int) -> PackedInt32Array:
	_world.clear_world()
	_nav.clear_runtime_state()
	_generator._reset_generation_state()
	_generator.world_seed = world_seed
	_generator._cache_block_ids()
	_generator._layout_profile = _generator.load_macro_layout_profile()
	_generator.water_profile = _generator.load_water_profile()
	_generator.pass_profile = _profile
	_generator._build_noise_instances()
	_generator._build_seeded_maps()
	_generator._apply_edge_detail()
	_generator._build_river()
	var before: PackedInt32Array = _generator.heightmap.duplicate()
	_generator._run_timed_map_phase("passes", Callable(_generator, "_build_passes"))
	return before


func _phase_ms(label: String) -> int:
	var took := 0
	for phase: Dictionary in _generator.get_streaming_stats().map_phase_timings:
		if phase.name == label: took = int(phase.ms)
	return took


func _column(cleft: Dictionary, a: int, d: int) -> Vector2i:
	return cleft.base + cleft.along * a + cleft.out * (d - 1)


func _top(col: Vector2i) -> int:
	return _generator.heightmap[col.x * SIZE + col.y]


## The rules of doc 43: the floor, the leaning walls, the mouth, and the ground kept clear.
func _check_shape(world_seed: int, cleft: Dictionary) -> void:
	var low: int = cleft.low
	var up: int = cleft.up
	var tag := "Seed %d, pass at %s: " % [world_seed, cleft.base]
	_expect(up < SUMMIT and up - low in [8, 12], tag + "it climbs %d to %d." % [low, up])
	var half_mouth := int(_profile.mouth_width) / 2
	var half_floor := int(_profile.floor_width) / 2
	for a in range(-half_mouth, half_mouth + 1):
		for d in range(1, int(_profile.mouth_depth) + 1):
			var col := _column(cleft, a, d)
			_expect(_top(col) == low and _generator.is_pass_column(col.x, col.y), tag + "its mouth is not level and kept.")
	for rise in range(1, up - low):
		for a in range(-half_floor, half_floor + 1):
			_expect(_top(_column(cleft, a, 1 - rise)) == low + rise, tag + "its floor does not rise one block a column.")
		for side: int in [-half_floor - 1, half_floor + 1]:
			var wall := _top(_column(cleft, side, 1 - rise))
			_expect(wall == up or (wall >= low + rise + int(_profile.wall_rise_min)
				and wall < low + rise + int(_profile.wall_rise_min) + int(_profile.wall_rise_spread)), tag + "a wall stands %d beside a floor at %d." % [wall, low + rise])
			_expect(_top(_column(cleft, side + signi(side), 1 - rise)) == up, tag + "the shelf past its wall is cut.")
	# The landing at its head: whole shelf, kept as part of the pass so nothing grows across the way out.
	for a in range(-half_floor - 1, half_floor + 2):
		for d in range(2 - (up - low) - int(_profile.landing_depth), 2 - (up - low)):
			var col := _column(cleft, a, d)
			_expect(_top(col) == up and _generator.is_pass_column(col.x, col.y), tag + "its landing is not kept on the upper shelf.")
	# Clear of water and the edge: nothing wet or banked within the keep-away distance of its ground.
	var ground := Rect2i(_column(cleft, -half_mouth, 2 - (up - low)), Vector2i.ONE).merge(Rect2i(_column(cleft, half_mouth, int(_profile.mouth_depth)), Vector2i.ONE))
	var edge := int(_profile.edge_distance)
	_expect(Rect2i(edge, edge, SIZE - edge * 2, SIZE - edge * 2).encloses(ground), tag + "it lies within %d columns of the world's edge." % edge)
	var kept := ground.grow(int(_profile.water_distance))
	var wet := false
	for x in range(kept.position.x, kept.end.x):
		for z in range(kept.position.y, kept.end.y):
			if _generator.waterline_map[x * SIZE + z] >= 0 or _generator.water_bank_columns.has(Vector2i(x, z)): wet = true
	_expect(not wet, tag + "water or a bank lies within %d columns." % int(_profile.water_distance))
	if not _generator.river_layout.is_empty():
		var spring: Rect2i = load("res://scripts/components/SpringCaveLayout.gd").reach(_generator.river_layout, _generator.water_profile.spring_cave)
		_expect(not kept.intersects(spring), tag + "it comes near the spring cave.")


## Walking areas of the least size or more after the cut, the summit aside, by a plain flood
## over the cut ground: its own count, to hold against the layout's.
func _areas_after() -> int:
	var heights: PackedInt32Array = _generator.heightmap
	var water: PackedInt32Array = _generator.waterline_map
	var seen := PackedByteArray()
	seen.resize(SIZE * SIZE)
	var areas := 0
	var stack := PackedInt32Array()
	for start in range(SIZE * SIZE):
		if seen[start] != 0 or water[start] >= 0: continue
		seen[start] = 1
		stack.clear()
		stack.append(start)
		var size := 0
		while not stack.is_empty():
			var index := stack[stack.size() - 1]
			stack.remove_at(stack.size() - 1)
			size += 1
			var height := heights[index]
			var z := index % SIZE
			for next: int in [index - 1 if z > 0 else -1, index + 1 if z < SIZE - 1 else -1, index - SIZE, index + SIZE]:
				if next < 0 or next >= SIZE * SIZE or seen[next] != 0 or water[next] >= 0: continue
				if absi(heights[next] - height) > 1: continue
				seen[next] = 1
				stack.append(next)
		if size >= int(_profile.min_area_columns) and heights[start] < SUMMIT: areas += 1
	return areas


func _check_only_passes_changed(world_seed: int, before: PackedInt32Array) -> void:
	var strays := 0
	for index in range(SIZE * SIZE):
		if before[index] != _generator.heightmap[index] and not _generator.pass_columns.has(index): strays += 1
	_expect(strays == 0, "Seed %d: %d columns changed outside the passes." % [world_seed, strays])


## A dwarf climbs every cleft, up and down, by the short way through it.
func _check_walks(world_seed: int) -> void:
	for cleft: Dictionary in _generator.pass_layout.passes:
		var foot: Vector3i = cleft.foot
		var head: Vector3i = cleft.head
		var longest := (int(cleft.up) - int(cleft.low)) + int(_profile.mouth_depth) + 6
		for ends: Array in [[foot, head], [head, foot]]:
			var path: Array = _nav.find_path(ends[0], ends[1], 4000)
			_expect(not path.is_empty() and path.size() <= longest, "Seed %d: no short walk through the pass at %s (%d steps)." % [world_seed, cleft.base, path.size()])


## Earth clefts keep the shelf's grass on their treads; rock clefts are the rock of their height,
## and no cut wall shows ore.
func _check_blocks(world_seed: int) -> void:
	var blocks := root.get_node("BlockRegistry")
	var grass: int = blocks.get_id(&"base:terrain:surface:grass")
	for cleft: Dictionary in _generator.pass_layout.passes:
		var earth: bool = int(cleft.up) <= 43
		for rise in range(1, int(cleft.up) - int(cleft.low)):
			for a in range(-2, 3):
				var col := _column(cleft, a, 1 - rise)
				if not _generator.is_pass_column(col.x, col.y): continue
				var top := _top(col)
				var block: int = _generator.get_generated_block_id(col.x, top, col.y)
				if earth: _expect(block == grass, "Seed %d: a tread of the earth pass at %s is not grass." % [world_seed, cleft.base])
				else: _expect(String(blocks.get_def(blocks.get_key(block)).get("kind", "")) == "rock", "Seed %d: a tread of the rock pass at %s is not rock." % [world_seed, cleft.base])
				_expect(_generator.get_generated_block_id(col.x, top + 1, col.y) == blocks.AIR_ID, "Seed %d: a pass column at %s is not open to the sky." % [world_seed, cleft.base])
		# The walls a cut lays open show their layers, never a seam (doc 43).
		for rise in range(1, int(cleft.up) - int(cleft.low)):
			for side: int in [-3, -2, 2, 3]:
				var col := _column(cleft, side, 1 - rise)
				for y in range(int(cleft.low) + rise, _top(col) + 1):
					var kind := String(blocks.get_def(blocks.get_key(_generator.get_generated_block_id(col.x, y, col.y))).get("kind", ""))
					_expect(kind in ["rock", "dirt", "grass"], "Seed %d: the wall of the pass at %s shows %s." % [world_seed, cleft.base, kind])


## No tree, stone, bush or flower of the world's own stands in a pass.
func _check_plants(world_seed: int, scene: Node) -> void:
	var flora: Node = load("res://scripts/systems/SurfaceFloraSpawner.gd").new()
	scene.add_child(flora)
	flora.set_process(false)
	var size := int(flora.get("scatter_cell_size"))
	var cells: Dictionary = {}
	for index: int in _generator.pass_columns:
		for dx in range(-1, 2):
			for dz in range(-1, 2): cells[Vector2i(floori(float(index / SIZE) / size) + dx, floori(float(index % SIZE) / size) + dz)] = true
	var trees := 0
	for cell: Vector2i in cells:
		var tree: Dictionary = flora.generated_tree_candidate(cell.x, cell.y, size)
		if tree.is_empty(): continue
		trees += 1
		for x in range(tree.origin.x, tree.origin.x + int(tree.footprint)):
			for z in range(tree.origin.z, tree.origin.z + int(tree.footprint)):
				_expect(not _generator.is_pass_column(x, z), "Seed %d: a tree stands in a pass at %d, %d." % [world_seed, x, z])
	var details: Node = load("res://scripts/systems/SurfaceDetailManager.gd").new()
	scene.add_child(details)
	details.set_process(false)
	details.initialize_layout()
	var registry := root.get_node("SurfaceDetailRegistry")
	for record: Dictionary in details._records.values():
		var width := int(registry.get_definition(record.definition).footprint)
		for x in range(record.origin.x, record.origin.x + width):
			for z in range(record.origin.z, record.origin.z + width):
				_expect(not _generator.is_pass_column(x, z), "Seed %d: %s stands in a pass at %d, %d." % [world_seed, record.definition, x, z])
	print("PassLayoutTest: seed %d; %d trees near the passes and %d stones and plants looked at" % [world_seed, trees, details._records.size()])
	details.free()
	flora.free()


func _expect(condition: bool, message: String) -> void:
	if not condition and message not in _failures: _failures.append(message)
