extends SceneTree

## The shape of drawn water: one surface that slopes between columns of the same water,
## tiles that meet without a crack, falls that stand out from their cliff as a body with a
## lip and a foot, and nothing drawn against solid ground. Two columns of one water lie
## across a tile border at x = 32, and the second drops three blocks into a pool. In another
## tile a water steps down 0.7 block to the next.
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
## "down" and "along" (UV x and y of each vertex), "alpha", "bank", "foot", "lip" (four
## bytes each)}. With `skirts`, those of the mesh that hangs under the tile's borders instead.
func quads(tile: Vector2i, skirts := false) -> Array:
	var node: MeshInstance3D = renderer._tiles[tile]
	var mesh: ArrayMesh = (node.get_child(0) as MeshInstance3D).mesh if skirts else node.mesh
	if mesh == null: return []
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var found: Array = []
	for i in range(0,vertices.size(),4):
		var down: Array = []
		var along: Array = []
		var bank := PackedByteArray()
		for n in 4:
			down.append(arrays[Mesh.ARRAY_TEX_UV][i+n].x)
			along.append(arrays[Mesh.ARRAY_TEX_UV][i+n].y)
			# A corner's number is its bank's byte plus 256 times its shallows' (WaterShallowsTest).
			bank.append(roundi(arrays[Mesh.ARRAY_CUSTOM1][i*4+n])&255)
		found.append({"kind":roundi(arrays[Mesh.ARRAY_TEX_UV2][i].x),"value":arrays[Mesh.ARRAY_TEX_UV2][i].y,
			"points":[vertices[i],vertices[i+1],vertices[i+2],vertices[i+3]],"normal":arrays[Mesh.ARRAY_NORMAL][i],"down":down,"along":along,
			"alpha":arrays[Mesh.ARRAY_COLOR][i].a,"bank":bank,
			"foot":arrays[Mesh.ARRAY_CUSTOM2].slice(i*4,i*4+4),"lip":arrays[Mesh.ARRAY_CUSTOM3].slice(i*4,i*4+4)})
	return found

func of_kind(list: Array, kind: int) -> Array:
	return list.filter(func(quad: Dictionary) -> bool: return quad.kind == kind)

## The side a quad shows. The builder winds its triangles 0, 2, 1 and the clockwise side is
## the one drawn, so a quad wound the other way is never seen.
func facing(quad: Dictionary) -> Vector3:
	return ((quad.points[1]-quad.points[0]) as Vector3).cross(quad.points[2]-quad.points[0]).normalized()

## The one part of a body of falling water that is lit from `normal`, or nothing. The part
## lit from above is its crest.
func lit_from(list: Array, normal: Vector3) -> Dictionary:
	var found: Array = list.filter(func(quad: Dictionary) -> bool: return (quad.normal as Vector3).dot(normal) > 0.9)
	check(found.size() == 1,"A body of falling water needs one part lit from %s, found %d" % [normal,found.size()])
	return found[0] if found.size() == 1 else {}

func _run() -> void:
	var gen = root.get_node("WorldGenerator")
	gen.water_profile = gen.load_water_profile()
	var owner = root.get_node("WaterManager")
	var flow = preload("res://scripts/components/WaterFlow.gd").new()
	var cells := {Vector2i(31,8):120,Vector2i(32,8):120,Vector2i(33,8):117,Vector2i(10,40):120,Vector2i(11,40):119}
	flow.spans_at = func(p: Vector2i) -> Array: return [Vector2i(cells[p],128)] if cells.has(p) else []
	flow.seed_column(Vector3i(31,120,8),0.75)
	flow.seed_column(Vector3i(32,120,8),0.7499)
	flow.seed_column(Vector3i(33,117,8),0.75)
	flow.seed_column(Vector3i(10,120,40),0.5)
	flow.seed_column(Vector3i(11,119,40),0.8)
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
	# neighbour that has not redrawn yet shows no crack. The skirts are a mesh of their own,
	# drawn after every tile's surface: clear water would show one through the water over it.
	for tile: Vector2i in [Vector2i(0,0),Vector2i(1,0)]:
		var skirts: Array = of_kind(quads(tile,true),Builder.EDGE)
		check(skirts.size() == 1 and quads(tile,true).size() == 1,"A tile border needs one skirt, found %d" % skirts.size())
		var drawn: MeshInstance3D = renderer._tiles[tile].get_child(0)
		check(drawn.sorting_offset >= 1024.0 and drawn.material_override == renderer.material,"A tile's skirts are not drawn after the water's surfaces")
		if skirts.size() != 1: continue
		var skirt: Dictionary = skirts[0]
		check(skirt.points[0].x == 32 and skirt.points[2].x == 32 and absf(skirt.points[0].y-shared) < 0.00001
			and absf(skirt.points[2].y-(shared-step)) < 0.00001,"The skirt on a tile border does not reach one redraw step under the edge")
		check(skirt.normal.dot(Vector3.UP) > 0.9999,"A tiny step is lit as a wall")
	# Solid ground stands against every other side of the first column: only its surface.
	check(west.size() == 1 and of_kind(east,Builder.EDGE).is_empty(),"Water drew %d quads where only a surface was due" % west.size())
	# The fall is a body of water that stands out from its cliff, not a sheet on it, which a
	# camera that looks down on it or along it sees as a line: a crest from the lip out to
	# the brink, a face under the brink and two ends, all dipping under the pool.
	# It stands out a share of its drop, here three blocks, and no further than `fall_body`.
	var look: Dictionary = gen.water_profile.rendering
	var body := float(look.fall_body)
	check(body >= 0.25 and float(look.fall_body_share)*3.0 >= body,"A fall of three blocks does not stand out far enough to show from above")
	var brink := 120.7499-body*Builder.CREST_SLOPE
	var high := brink-117.75
	var falls: Array = of_kind(east,Builder.FALL)
	check(falls.size() == 4,"One fall's body was due (a crest, a face, two ends), found %d parts" % falls.size())
	if falls.size() == 4:
		var crest: Dictionary = lit_from(falls,Vector3.UP)
		check(crest.points[0].x == 33 and absf(crest.points[0].y-120.7499) < 0.00001 and absf(crest.points[1].y-120.7499) < 0.00001,"The fall's crest does not start at the lip")
		check(absf(crest.points[2].x-(33+body)) < 0.00001 and absf(crest.points[2].y-brink) < 0.00001 and absf(crest.points[3].y-brink) < 0.00001,
			"The crest does not sink to the brink, out from the cliff")
		check(facing(crest).y > 0.9,"The crest does not lie face up")
		check(absf(crest.down[2]) < 0.0001 and absf(crest.down[3]) < 0.0001 and absf(crest.down[0]*high+body) < 0.0001 and absf(crest.value-high) < 0.0001,
			"The crest does not count back from the brink")
		check(crest.along == [8.0,9.0,9.0,8.0],"The crest does not say where along the lip it lies: %s" % [crest.along])
		var face: Dictionary = lit_from(falls,Vector3.RIGHT)
		if not face.is_empty():
			check(absf(face.points[0].x-(33+body)) < 0.00001 and absf(face.points[0].y-brink) < 0.00001,"The fall's face does not start at the brink")
			check(absf(face.points[2].x-(33+body)) < 0.00001 and face.points[2].y < 117.75 and facing(face).x > 0.9,"The fall's face does not stand upright, looking out, down to under the pool")
			check(absf(face.value-high) < 0.0001,"The fall does not carry its height")
			check(absf(face.down[0]) < 0.0001 and face.down[2] > 1.0,"The fall does not count down from its brink")
		for way: Vector3 in [Vector3.FORWARD,Vector3.BACK]:
			var end: Dictionary = lit_from(falls,way)
			if end.is_empty(): continue
			var xs: Array = end.points.map(func(point: Vector3) -> float: return point.x)
			var ys: Array = end.points.map(func(point: Vector3) -> float: return point.y)
			check(facing(end).dot(way) > 0.9 and absf(float(xs.min())-33) < 0.00001 and absf(float(xs.max())-(33+body)) < 0.00001,
				"An end of the fall's body does not close it from the cliff to its face, looking out")
			check(absf(float(ys.max())-120.7499) < 0.00001 and float(ys.min()) < 117.75,"An end of the fall's body does not run from the lip to under the pool")
	# The white water of a step is a body by the same rule, a quarter of its drop of 0.7 block
	# out, so beside a fall's body it never lies flat on the cliff. It is no fall: no site.
	renderer._build(Vector2i(0,1))
	var stepped: Array = quads(Vector2i(0,1))
	var steps: Array = of_kind(stepped,Builder.STEP)
	check(steps.size() == 4 and of_kind(stepped,Builder.FALL).is_empty() and renderer.fall_sites[Vector2i(0,1)].is_empty(),
		"A step's body was due and no fall, found %d parts" % steps.size())
	if steps.size() == 4:
		var thick := 0.7*float(look.fall_body_share)
		var step_face: Dictionary = lit_from(steps,Vector3.RIGHT)
		var step_crest: Dictionary = lit_from(steps,Vector3.UP)
		if not step_face.is_empty() and not step_crest.is_empty():
			check(thick > 0.1 and absf(step_face.points[0].x-(11+thick)) < 0.0001 and step_face.points[2].y < 119.8 and facing(step_face).x > 0.9,
				"A step's body does not stand out a share of its drop, down to under the water below")
			check(absf(step_crest.points[0].y-120.5) < 0.0001 and absf(step_crest.points[2].y-(120.5-thick*Builder.CREST_SLOPE)) < 0.0001 and facing(step_crest).y > 0.9,
				"A step's crest does not sink from its lip to its brink")
	# The pool knows the fall's foot is in it, the water above knows its lip, and each knows its banks.
	var pool: Dictionary = east_tops[1]
	check(pool.foot == PackedByteArray([0,0,0,0]),"The pool under a fall does not know its foot: %s" % [pool.foot])
	check(east_tops[0].lip == PackedByteArray([0,0,0,0]) and pool.lip == PackedByteArray([255,255,255,255]),"The water above a fall does not know its lip")
	check(absf(pool.alpha-1.0) < 0.001 and absf(east_tops[0].alpha*255.0-(255-1)) < 0.01,"A column does not know which sides are banks")
	check(pool.bank == PackedByteArray([0,0,0,0]),"A pool one column wide is all bank")
	check(renderer.fall_sites[Vector2i(1,0)].size() == 1 and renderer.fall_sites[Vector2i(0,0)].is_empty(),"The fall was not listed once, by its own tile")
	if renderer.fall_sites[Vector2i(1,0)].size() == 1:
		check(renderer.fall_sites[Vector2i(1,0)][0].point.x > 33+body,"The fall's mist would lift off inside its body")
	# Under a cut that hides the top of the fall, its body still shows from the cut down, with its foot.
	renderer.terrain.slice_y = 119
	for tile in [Vector2i(0,0),Vector2i(1,0)]: renderer._build(tile)
	check(quads(Vector2i(0,0)).is_empty(),"Water above the cut was drawn")
	var cut: Array = quads(Vector2i(1,0))
	var cut_falls: Array = of_kind(cut,Builder.FALL)
	check(of_kind(cut,Builder.SURFACE).size() == 1 and cut_falls.size() == 4,"A fall from above the cut is not drawn down to its pool")
	if cut_falls.size() == 4:
		var fall: Dictionary = lit_from(cut_falls,Vector3.RIGHT)
		check(absf(fall.points[0].y-120.0) < 0.00001 and fall.points[2].y < 117.75,"The fall under a cut does not run from the cut to its pool")
		check(absf(fall.down[0]-(brink-120.0)/high) < 0.0001,"The fall under a cut does not start part of the way down")
		# The cut is its crest: level, and no part of it the brink, which is hidden above.
		var cap: Dictionary = lit_from(cut_falls,Vector3.UP)
		check(cap.points.all(func(point: Vector3) -> bool: return absf(point.y-120.0) < 0.00001) and facing(cap).y > 0.9,"A fall under a cut is not closed level with the cut")
		check(cap.down.all(func(share: float) -> bool: return absf(share-(brink-120.0)/high) < 0.0001),"The cut through a fall is drawn as its brink")
		check(of_kind(cut,Builder.SURFACE)[0].foot == PackedByteArray([0,0,0,0]),"The pool under a cut fall does not know its foot")
		var sites: Array = renderer.fall_sites[Vector2i(1,0)]
		check(sites.size() == 1 and absf(float(sites[0].height)-(120.0-117.75)) < 0.0001,"The fall under a cut is not listed with the height that shows")
	check(flow.serialize() == original,"Drawing changed the water")
	print("WaterSurfaceMeshTest: ","PASS" if failures.is_empty() else str(failures))
	renderer.terrain.free()
	renderer.free()
	quit(0 if failures.is_empty() else 1)
