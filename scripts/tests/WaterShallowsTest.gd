extends SceneTree

## Deeper water lightens toward shallower water of its own as toward a bank (doc 33, "Tones"), so
## a tone never ends along the square edge of a column. The owner's river met its lake in a
## hard-edged rectangle: a shelf one block deep, cut from the lake's dry lip, in water seven deep
## (2026-11-23). Here a lake seven deep lies across a tile border at x = 32, with such a shelf in
## it and a step three deep in its corner. A pond of one depth stands in a tile of its own.
class Terrain:
	extends Node3D
	var slice_y := 127
	func is_revealed_air(_cell: Vector3i) -> bool: return true
	func ground_color(_cell: Vector3i) -> Color: return Color(0.2,0.4,0.1)

const Builder := preload("res://scripts/components/WaterMeshBuilder.gd")
const SHELF: Array[Vector2i] = [Vector2i(34,43),Vector2i(35,43),Vector2i(34,44),Vector2i(35,44)]
const STEP: Array[Vector2i] = [Vector2i(42,40),Vector2i(43,40),Vector2i(42,41),Vector2i(43,41)]
const LAKE_TILE := Vector2i(1,1)
const WEST_TILE := Vector2i(0,1)
const POND_TILE := Vector2i(2,1)
const FAR := [255,255,255,255]
var failures: Array[String] = []
var renderer
var owner: Node

func _init() -> void: _run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func settle() -> void:
	var deadline := Time.get_ticks_msec()+10000
	while not renderer._pending.is_empty() or not renderer._jobs.is_empty() or not owner.dirty_tiles.is_empty():
		renderer._drain_mesh_work()
		if Time.get_ticks_msec() > deadline:
			check(false,"The water's mesh queue did not drain")
			break
		await process_frame

## The surface each column of a tile draws: {"bank", "shallows"}, four bytes each, at its corners
## a, b, c, d (north-west, south-west, south-east, north-east).
func surfaces(tile: Vector2i) -> Dictionary:
	var found := {}
	var mesh: ArrayMesh = renderer._tiles[tile].mesh if renderer._tiles.has(tile) else null
	if mesh == null: return found
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in range(0,vertices.size(),4):
		if roundi(arrays[Mesh.ARRAY_TEX_UV2][i].x) != Builder.SURFACE: continue
		var bank := PackedByteArray()
		var shallows := PackedByteArray()
		for n in 4:
			var pair := roundi(arrays[Mesh.ARRAY_CUSTOM1][i*4+n])
			bank.append(pair&255)
			shallows.append(pair>>8)
		found[Vector2i(floori(vertices[i].x),floori(vertices[i].z))] = {"bank":bank,"shallows":shallows}
	return found

func _run() -> void:
	for node in root.get_children(): node.set_process(false)
	var gen = root.get_node("WorldGenerator")
	gen.water_profile = gen.load_water_profile()
	# The fixture's own tones and bands, so the numbers below hold however the look is tuned.
	var look: Dictionary = gen.water_profile.rendering
	look.tone_depths = [0.3,1.1,4.0]
	look.shore_bands = [0.75,2.5]
	owner = root.get_node("WaterManager")
	owner.dirty_tiles.clear()
	var flow = preload("res://scripts/components/WaterFlow.gd").new()
	var floors := {}
	for x in range(28,44):
		for z in range(40,48): floors[Vector2i(x,z)] = 12
	for cell: Vector2i in SHELF: floors[cell] = 18
	for cell: Vector2i in STEP: floors[cell] = 16
	for x in range(72,76):
		for z in range(52,56): floors[Vector2i(x,z)] = 12
	flow.spans_at = func(p: Vector2i) -> Array: return [Vector2i(floors[p],128)] if floors.has(p) else []
	for cell: Vector2i in floors: flow.seed_column(Vector3i(cell.x,floors[cell],cell.y),19.0-float(floors[cell]))
	owner.flow = flow
	# As the manager does when it takes a world's water: a tile reads its halo only over these columns.
	owner.water_columns.clear()
	for key: Vector3i in flow.mass: owner.water_columns[Vector2i(key.x,key.z)] = true
	var original: Dictionary = flow.serialize()
	renderer = load("res://scripts/components/WaterRenderer.gd").new()
	renderer.terrain = Terrain.new()
	renderer._invalidate_view()
	await settle()
	var lake: Dictionary = surfaces(LAKE_TILE)
	var west: Dictionary = surfaces(WEST_TILE)
	check(lake.size() == 12*8 and west.size() == 4*8,"The lake was not drawn whole: %d and %d columns" % [lake.size(),west.size()])
	if lake.size() == 12*8 and west.size() == 4*8:
		# The lake's water beside the shelf starts its bands at the shelf's edge, as at a bank, and
		# still knows how far its real banks are.
		var beside: Dictionary = lake[Vector2i(36,43)]
		check(beside.shallows == PackedByteArray([0,0,64,64]),"Deep water beside a shelf does not start its bands at the shelf: %s" % [beside.shallows])
		check(beside.bank == PackedByteArray([191,255,255,191]),"Shallows changed how far the banks are: %s" % [beside.bank])
		# The shelf is no shallower than itself, and deeper water is no shore to it.
		for cell: Vector2i in SHELF:
			check(lake[cell].shallows == PackedByteArray(FAR),"A shelf reads the deeper water round it as shallows: %s" % [lake[cell].shallows])
		# Deep water is a tone from the deepest: it stands where the deepest water's deep band starts
		# (2.5 - 0.75 blocks in), and is itself far from any shallows.
		check(lake[Vector2i(41,40)].shallows == PackedByteArray([175,175,112,112]),
			"The deepest water beside deep water does not carry its deep band on: %s" % [lake[Vector2i(41,40)].shallows])
		for cell: Vector2i in STEP:
			check(lake[cell].shallows == PackedByteArray(FAR),"Deep water reads the deepest water as shallows: %s" % [lake[cell].shallows])
		# The measure crosses the tile border, and ends at its reach.
		check(west[Vector2i(31,43)].shallows == PackedByteArray([191,191,128,128]),
			"A tile does not know of shallows in the next: %s" % [west[Vector2i(31,43)].shallows])
		check(west[Vector2i(28,47)].shallows == PackedByteArray(FAR),"Water far from a shelf still counts it: %s" % [west[Vector2i(28,47)].shallows])
	# Water of one tone has no shallows at all.
	var pond: Dictionary = surfaces(POND_TILE)
	check(pond.size() == 16,"The pond was not drawn whole: %d columns" % pond.size())
	for cell: Vector2i in pond:
		check(pond[cell].shallows == PackedByteArray(FAR),"Water of one depth found shallows: %s" % [pond[cell].shallows])
	check(flow.serialize() == original,"Drawing changed the water")
	# A shelf column that moves within its tone redraws its own tile only: it is two columns in from
	# the border. Once it redraws in a deeper tone the bands round it move, in the next tile too.
	var step := roundi(float(look.redraw_level_step)*1000000)
	var column := Vector3i(34,18,43)
	flow.mass[column] += step*2
	renderer._on_surface_changed([column])
	check(renderer._pending.has(LAKE_TILE) and not renderer._pending.has(WEST_TILE),"A level that moved within its tone redrew the tile across the border")
	await settle()
	flow.mass[column] += step*2
	check(float(flow.mass[column])/1000000.0 >= 1.1,"The fixture's shelf column did not reach the deep tone")
	renderer._on_surface_changed([column])
	check(renderer._pending.has(LAKE_TILE) and renderer._pending.has(WEST_TILE),"Water that changed tone did not redraw the tile whose bands it moves")
	await settle()
	var after: Dictionary = surfaces(WEST_TILE)
	check(after.has(Vector2i(31,43)) and after[Vector2i(31,43)].shallows != PackedByteArray([191,191,128,128]),
		"The tile across the border kept its bands after the shelf changed tone")
	print("WaterShallowsTest: ","PASS" if failures.is_empty() else str(failures))
	renderer.terrain.free()
	renderer._exit_tree()
	renderer.free()
	quit(0 if failures.is_empty() else 1)
