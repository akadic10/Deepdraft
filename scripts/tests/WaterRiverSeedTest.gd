extends SceneTree

## A river channel cut below the lake's surface starts full to the lake's level, so the lake does
## not flood it from the mouth upstream while the whole reach runs the wrong way (2026-11-22, the
## owner's seed: the reach's water rose 0.1 to 0.2 block in its first 20 seconds). Reaches above
## the lake keep their downhill gradient.
const River := preload("res://scripts/components/RiverLayout.gd")
const Flow := preload("res://scripts/components/WaterFlow.gd")
const OWNERS_SEED := 2637052590
var failures: Array[String] = []

func _init() -> void: _run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func _run() -> void:
	create_timer(300).timeout.connect(func(): push_error("River seed timeout"); quit(1))
	root.get_node("WorldClock").paused = true
	root.get_node("SaveManager").set_process(false)
	var gen = root.get_node("WorldGenerator")
	var world = root.get_node("WorldData")
	var water = root.get_node("WaterManager")
	var drowned_seen := 0
	for seed_value in [OWNERS_SEED,1234,42]:
		gen.generate(seed_value)
		while not gen._maps_ready: await process_frame
		water.initialize()
		var layout: Dictionary = gen.river_layout
		var size: int = gen.WORLD_SIZE_Z
		var drowned := 0
		var above := 0
		for col: Vector2i in layout.columns:
			var bottom: int = gen.heightmap[col.x*size+col.y]+1
			var level: float = bottom+float(layout.initial_units[col])/Flow.UNITS
			if bottom < River.LAKE_LEVEL:
				drowned += 1
				check(level >= River.LAKE_LEVEL-0.000001,"Seed %d: a channel below the lake starts at %.3f, under its surface" % [seed_value,level])
			else:
				above += 1
				var depth: float = level-bottom
				check(depth >= 0.35-0.000001 and depth <= 0.95+0.000001,"Seed %d: a reach above the lake lost its gradient (%.3f deep)" % [seed_value,depth])
		drowned_seen += drowned
		print("River seed ",seed_value,": ",drowned," columns below the lake, ",above," above it")
		if seed_value == OWNERS_SEED:
			# Thirty seconds of water: the lake no longer climbs the channel.
			var line: Array = layout.route
			var mouth := line.size()-1
			for i in line.size():
				if gen.lake_columns.has(line[i]):
					mouth = i
					break
			var keys: Array[Vector3i] = []
			for i in range(mouth-40,mouth-1):
				var cell: Vector2i = line[i]
				keys.append(water.flow.space_at(Vector3i(cell.x,gen.heightmap[cell.x*size+cell.y]+1,cell.y)))
			var before := _mean_level(water,keys)
			for i in 300: water.step(0.1)
			var after := _mean_level(water,keys)
			check(after-before < 0.03,"The lake climbs the river's last reach: it rose %.3f block in 30 seconds" % (after-before))
			print("Last reach of the owner's seed: level ",snappedf(before,0.001)," then ",snappedf(after,0.001))
		gen.prepare_for_world_reload()
		world.clear_world()
		root.get_node("InteriorTracker").clear_runtime_state()
		root.get_node("NavGrid").clear_runtime_state()
		for i in 3: await process_frame
	check(drowned_seen > 0,"No seed had a channel below the lake, so nothing was checked")
	print("WaterRiverSeedTest: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

func _mean_level(water: Node, keys: Array[Vector3i]) -> float:
	var sum := 0.0
	for key: Vector3i in keys: sum += water.flow.level(key)
	return sum/maxf(1.0,float(keys.size()))
