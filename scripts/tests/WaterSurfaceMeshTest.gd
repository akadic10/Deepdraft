extends SceneTree

## The shape of drawn water: one surface that slopes between columns of the same water,
## tiles that meet without a crack, falls with a lip and a foot, and nothing drawn
## against solid ground. Two columns of one water lie across a tile border at x = 32,
## and the second drops three blocks into a pool.
class Terrain:
	extends Node3D
	var slice_y := 127
	func is_revealed_air(_cell: Vector3i) -> bool: return true
	func ground_color(_cell: Vector3i) -> Color: return Color(0.2,0.4,0.1)

const Builder := preload("res://scripts/components/WaterMeshBuilder.gd")
var failures: Array[String] = []
var renderer

func _init() -> void: _run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

## The quads of a built tile: {"kind", "value", "points" (four vertices), "normal",
## "down" (UV x of each vertex), "alpha", "bank", "foot", "lip" (four bytes each)}.
func quads(tile: Vector2i) -> Array:
	var mesh: ArrayMesh = renderer._tiles[tile].mesh
	if mesh == null: return []
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var found: Array = []
	for i in range(0,vertices.size(),4):
		var down: Array = []
		var bank := PackedByteArray()
		for n in 4:
			down.append(arrays[Mesh.ARRAY_TEX_UV][i+n].x)
			# A corner's number is its bank's byte plus 256 times its shallows' (WaterShallowsTest).
			bank.append(roundi(arrays[Mesh.ARRAY_CUSTOM1][i*4+n])&255)
		found.append({"kind":roundi(arrays[Mesh.ARRAY_TEX_UV2][i].x),"value":arrays[Mesh.ARRAY_TEX_UV2][i].y,
			"points":[vertices[i],vertices[i+1],vertices[i+2],vertices[i+3]],"normal":arrays[Mesh.ARRAY_NORMAL][i],"down":down,
			"alpha":arrays[Mesh.ARRAY_COLOR][i].a,"bank":bank,
			"foot":arrays[Mesh.ARRAY_CUSTOM2].slice(i*4,i*4+4),"lip":arrays[Mesh.ARRAY_CUSTOM3].slice(i*4,i*4+4)})
	return found

func of_kind(list: Array, kind: int) -> Array:
	return list.filter(func(quad: Dictionary) -> bool: return quad.kind == kind)

func _run() -> void:
	var gen = root.get_node("WorldGenerator")
	gen.water_profile = gen.load_water_profile()
	var owner = root.get_node("WaterManager")
	var flow = preload("res://scripts/components/WaterFlow.gd").new()
	var cells := {Vector2i(31,8):120,Vector2i(32,8):120,Vector2i(33,8):117}
	flow.spans_at = func(p: Vector2i) -> Array: return [Vector2i(cells[p],128)] if cells.has(p) else []
	flow.seed_column(Vector3i(31,120,8),0.75)
	flow.seed_column(Vector3i(32,120,8),0.7499)
	flow.seed_column(Vector3i(33,117,8),0.75)
	owner.flow = flow
	var original: Dictionary = flow.serialize()
	renderer = load("res://scripts/components/WaterRenderer.gd").new()
	renderer.terrain = Terrain.new()
	var step: float = float(gen.water_profile.rendering.redraw_level_step)
	for tile in [Vector2i(0,0),Vector2i(1,0)]: renderer._build(tile)
	var west: Array = quads(Vector2i(0,0))
	var east: Array = quads(Vector2i(1,0))
	# The two columns are one water: they share the height of the edge between them.
	var shared := (120.75+120.7499)/2.0
	var west_top: Dictionary = of_kind(west,Builder.SURFACE)[0]
	var east_tops: Array = of_kind(east,Builder.SURFACE)
	east_tops.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.points[0].x < b.points[0].x)
	check(absf(west_top.points[0].y-120.75) < 0.00001 and absf(west_top.points[2].y-shared) < 0.00001 and absf(west_top.points[3].y-shared) < 0.00001,
		"A column's surface does not slope to the level it shares with its neighbour")
	check(absf(east_tops[0].points[0].y-shared) < 0.00001 and absf(east_tops[0].points[1].y-shared) < 0.00001,
		"Two tiles draw the edge they share at different heights")
	# Each tile hangs a skirt one redraw step under the shared edge, lit as surface, so a
	# neighbour that has not redrawn yet shows no crack.
	for side: Array in [west,east]:
		var skirts: Array = of_kind(side,Builder.EDGE)
		check(skirts.size() == 1,"A tile border needs one skirt, found %d" % skirts.size())
		if skirts.size() != 1: continue
		var skirt: Dictionary = skirts[0]
		check(skirt.points[0].x == 32 and skirt.points[2].x == 32 and absf(skirt.points[0].y-shared) < 0.00001
			and absf(skirt.points[2].y-(shared-step)) < 0.00001,"The skirt on a tile border does not reach one redraw step under the edge")
		check(skirt.normal.dot(Vector3.UP) > 0.9999,"A tiny step is lit as a wall")
	# Solid ground stands against every other side of the first column: only its surface and its skirt.
	check(west.size() == 2,"Water drew %d quads where a surface and a skirt were due" % west.size())
	# The fall leaves the lip at the surface's own edge, hangs off the cliff and dips under its pool.
	var falls: Array = of_kind(east,Builder.FALL)
	check(falls.size() == 1,"One fall was due, found %d" % falls.size())
	if falls.size() == 1:
		var fall: Dictionary = falls[0]
		check(fall.points[0].x == 33 and absf(fall.points[0].y-120.7499) < 0.00001,"The fall does not start at the lip")
		check(fall.points[2].x > 33 and fall.points[2].x < 33.1 and fall.points[2].y < 117.75,"The fall's foot does not hang off the cliff and under the pool")
		check(fall.normal.x > 0.9 and absf(fall.value-(120.7499-117.75)) < 0.0001,"The fall does not carry its height")
		check(absf(fall.down[0]) < 0.0001 and fall.down[2] > 1.0,"The fall does not count down from the water's top")
	# The pool knows the fall's foot is in it, the water above knows its lip, and each knows its banks.
	var pool: Dictionary = east_tops[1]
	check(pool.foot == PackedByteArray([0,0,0,0]),"The pool under a fall does not know its foot: %s" % [pool.foot])
	check(east_tops[0].lip == PackedByteArray([0,0,0,0]) and pool.lip == PackedByteArray([255,255,255,255]),"The water above a fall does not know its lip")
	check(absf(pool.alpha-1.0) < 0.001 and absf(east_tops[0].alpha*255.0-(255-1)) < 0.01,"A column does not know which sides are banks")
	check(pool.bank == PackedByteArray([0,0,0,0]),"A pool one column wide is all bank")
	check(renderer.fall_sites[Vector2i(1,0)].size() == 1 and renderer.fall_sites[Vector2i(0,0)].is_empty(),"The fall was not listed once, by its own tile")
	# Under a cut that hides the top of the fall, the sheet still shows from the cut down, with its foot.
	renderer.terrain.slice_y = 119
	for tile in [Vector2i(0,0),Vector2i(1,0)]: renderer._build(tile)
	check(quads(Vector2i(0,0)).is_empty(),"Water above the cut was drawn")
	var cut: Array = quads(Vector2i(1,0))
	var cut_falls: Array = of_kind(cut,Builder.FALL)
	check(of_kind(cut,Builder.SURFACE).size() == 1 and cut_falls.size() == 1,"A fall from above the cut is not drawn down to its pool")
	if cut_falls.size() == 1:
		var fall: Dictionary = cut_falls[0]
		check(absf(fall.points[0].y-120.0) < 0.00001 and fall.points[2].y < 117.75,"The fall under a cut does not run from the cut to its pool")
		check(absf(fall.down[0]-0.7499/(120.7499-117.75)) < 0.0001,"The fall under a cut does not start part of the way down")
		check(of_kind(cut,Builder.SURFACE)[0].foot == PackedByteArray([0,0,0,0]),"The pool under a cut fall does not know its foot")
		var sites: Array = renderer.fall_sites[Vector2i(1,0)]
		check(sites.size() == 1 and absf(float(sites[0].height)-(120.0-117.75)) < 0.0001,"The fall under a cut is not listed with the height that shows")
	check(flow.serialize() == original,"Drawing changed the water")
	print("WaterSurfaceMeshTest: ","PASS" if failures.is_empty() else str(failures))
	renderer.terrain.free()
	renderer.free()
	quit(0 if failures.is_empty() else 1)
