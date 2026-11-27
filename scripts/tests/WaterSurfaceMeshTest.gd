extends SceneTree

## The shape of drawn water: one surface that slopes between columns of the same water,
## tiles that meet without a crack, falls that stand out from their cliff as a body with a
## lip and a foot, and nothing drawn against solid ground. Two columns of one water lie
## across a tile border at x = 32, and the second drops three blocks into a pool. In another
## tile a water steps down 0.7 block to the next. In a third a water has two open sides: a pool
## ten blocks down, where the solver pours it, and a dry ledge four blocks down with dry ground
## six blocks under that. The picture covers both drops and wets the ledge and the ground.
class Terrain:
	extends Node3D
	var slice_y := 127
	var unknown: Dictionary = {}   # air in a cave the colony has not found
	func is_revealed_air(cell: Vector3i) -> bool: return not unknown.has(cell)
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
	var cells := {Vector2i(31,8):120,Vector2i(32,8):120,Vector2i(33,8):117,Vector2i(10,40):120,Vector2i(11,40):119,
		Vector2i(40,40):120,Vector2i(41,40):110,Vector2i(40,41):116,Vector2i(40,42):110}
	flow.spans_at = func(p: Vector2i) -> Array: return [Vector2i(cells[p],128)] if cells.has(p) else []
	flow.seed_column(Vector3i(31,120,8),0.75)
	flow.seed_column(Vector3i(32,120,8),0.7499)
	flow.seed_column(Vector3i(33,117,8),0.75)
	flow.seed_column(Vector3i(10,120,40),0.5)
	flow.seed_column(Vector3i(11,119,40),0.8)
	flow.seed_column(Vector3i(40,120,40),0.5)
	flow.seed_column(Vector3i(41,110,40),0.75)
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
	_check_whole_drop(flow)
	check(flow.serialize() == original,"Drawing changed the water")
	print("WaterSurfaceMeshTest: ","PASS" if failures.is_empty() else str(failures))
	renderer.terrain.free()
	renderer.free()
	quit(0 if failures.is_empty() else 1)

## The surface quad that lies over the column at `x`, `z`, or nothing.
func top_at(list: Array, x: int, z: int) -> Dictionary:
	for quad: Dictionary in of_kind(list,Builder.SURFACE):
		if quad.points[0].x == x and quad.points[0].z == z: return quad
	return {}

## The faces of the bodies of falling water among `list` that look out along `normal`. A face
## is as wide as its lip, a block here; the end of a body beside it is only as wide as the body
## stands out.
func faces(list: Array, normal: Vector3) -> Array:
	var across := Vector3(-normal.z,0,normal.x)
	return of_kind(list,Builder.FALL).filter(func(quad: Dictionary) -> bool:
		var places: Array = quad.points.map(func(point: Vector3) -> float: return point.dot(across))
		return (quad.normal as Vector3).dot(normal) > 0.9 and facing(quad).dot(normal) > 0.9 and float(places.max())-float(places.min()) > 0.9)

## A fall covers its whole drop. The solver pours the water at (40, 40) east only, into the pool
## ten blocks down: the lowest of its sides. Its south side is open too, onto a dry ledge four
## blocks down, and the ledge's own south side onto dry ground six blocks under it. Drawn by the
## solver's choice that side is bare rock and the ledge dry. The picture draws a fall down both
## sides, lays a wash on the ledge, which falls on, and another on the ground under it. A wash
## is no water: the solver never hears of it.
func _check_whole_drop(flow: RefCounted) -> void:
	var tile := Vector2i(1,1)
	var lip := Vector3i(40,120,40)
	var ledge := Vector3i(40,116,41)
	var ground := Vector3i(40,110,42)
	var wash: float = Builder.WASH_DEPTH
	check(absf(flow.lowest_receiving_level(lip)-110.75) < 0.0001,"The fixture's water has no lower side to pour down than the pool")
	renderer.terrain.slice_y = 127
	renderer._build(tile)
	var drawn: Array = quads(tile)
	check(of_kind(drawn,Builder.SURFACE).size() == 4,"The lip, its pool and two washes were due, found %d surfaces" % of_kind(drawn,Builder.SURFACE).size())
	var on_ledge: Dictionary = top_at(drawn,40,41)
	var on_ground: Dictionary = top_at(drawn,40,42)
	check(not on_ledge.is_empty() and not on_ground.is_empty(),"A ledge under falling water, and the ground under the ledge, are left dry")
	if not on_ledge.is_empty():
		check(on_ledge.points.all(func(point: Vector3) -> bool: return absf(point.y-(116+wash)) < 0.00001),"A wash does not lie on its ledge as a sheet of water")
		check(wash >= 0.0625 and wash < float(root.get_node("WorldGenerator").water_profile.rendering.small_step_height),
			"A wash must show as water and end in a rim, not in white water of its own")
		check(on_ledge.foot == PackedByteArray([0,0,0,0]),"A wash does not know the foot of the fall that lands on it: %s" % [on_ledge.foot])
	# Three bodies: down to the pool, down to the ledge, and from the ledge to the ground.
	check(of_kind(drawn,Builder.FALL).size() == 12,"Three falls' bodies were due (twelve parts), found %d parts" % of_kind(drawn,Builder.FALL).size())
	var east: Array = faces(drawn,Vector3.RIGHT)
	var south: Array = faces(drawn,Vector3.BACK)
	check(east.size() == 1 and south.size() == 2,"A fall was due down every open side: one looking east and two south, found %d and %d" % [east.size(),south.size()])
	if south.size() == 2:
		south.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.points[0].y > b.points[0].y)
		check(south[0].points[0].y > 120.0 and south[0].points[2].y < 116+wash and south[0].points[2].y > 115.5,"The fall down the side the solver does not pour does not run from the lip to the ledge")
		check(south[1].points[0].y < 116+wash and south[1].points[0].y > 115.5 and south[1].points[2].y < 110+wash and south[1].points[2].y > 109.5,
			"The ledge's wash does not fall on to the ground under it")
	# Mist and voice follow a current, and a wash has none: its fall is listed under the water that feeds it.
	var sites: Array = renderer.fall_sites[tile]
	check(sites.size() == 3 and sites.all(func(site: Dictionary) -> bool: return site.key == lip),"Each fall was not listed under the water that feeds it: %s" % [sites.map(func(site: Dictionary) -> Vector3i: return site.key)])
	check(not flow.mass.has(ledge) and not flow.mass.has(ground),"A wash was given to the solver as water")
	var captured: Dictionary = renderer._capture(tile)
	check(not captured.mass.has(ledge) and captured.washes.get(ledge) == lip and captured.washes.get(ground) == lip,"A tile's capture does not keep its washes apart from its water")
	# Water that stands on the ledge is the ledge's own: no wash is laid over it.
	flow.mass[ledge] = 200000
	check(not renderer._capture(tile).washes.has(ledge),"A wash was laid over standing water")
	flow.mass.erase(ledge)
	# Ground that changes beside drawn water redraws it, though no water moved.
	renderer._last_inputs[tile] = captured
	renderer._last_inputs[Vector2i(2,2)] = renderer._capture(Vector2i(2,2))
	renderer._pending.clear()
	renderer._on_block_changed(Vector3i(40,115,41),1,0)
	renderer._on_block_changed(Vector3i(80,115,80),1,0)
	check(renderer._pending.has(tile) and not renderer._pending.has(Vector2i(2,2)),"Digging beside drawn water did not ask for its tile again, or asked for a tile with no water")
	renderer._pending.clear()
	renderer._last_inputs.clear()
	# A cut between the lip and the ledge: both of the lip's falls show from the cut down, one
	# onto the wash, and the wash falls on whole.
	renderer.terrain.slice_y = 118
	renderer._build(tile)
	var cut: Array = quads(tile)
	check(of_kind(cut,Builder.SURFACE).size() == 3 and top_at(cut,40,40).is_empty(),"Under a cut over the ledge the pool and two washes were due, found %d surfaces" % of_kind(cut,Builder.SURFACE).size())
	var cut_south: Array = faces(cut,Vector3.BACK)
	check(faces(cut,Vector3.RIGHT).size() == 1 and cut_south.size() == 2,"Under a cut the lip's falls do not show on both its open sides")
	if cut_south.size() == 2:
		cut_south.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.points[0].y > b.points[0].y)
		check(absf(cut_south[0].points[0].y-119.0) < 0.00001 and cut_south[0].points[2].y < 116+wash,"The fall onto a wash does not run from the cut to the ledge")
	# A cut between the ledge and the ground: the wash above it is hidden, and its fall shows from the cut down.
	renderer.terrain.slice_y = 112
	renderer._build(tile)
	cut = quads(tile)
	check(of_kind(cut,Builder.SURFACE).size() == 2 and top_at(cut,40,41).is_empty() and not top_at(cut,40,42).is_empty(),"A wash above the cut was drawn, or the one under it was not")
	cut_south = faces(cut,Vector3.BACK)
	check(faces(cut,Vector3.RIGHT).size() == 1 and cut_south.size() == 1,"A wash above the cut does not fall into view: %d bodies look south" % cut_south.size())
	if cut_south.size() == 1:
		check(absf(cut_south[0].points[0].y-113.0) < 0.00001 and cut_south[0].points[2].y < 110+wash,"The fall of a wash above the cut does not run from the cut to the ground")
	# Under ground only air the colony has found is drawn in (Hard Rule 11): no wash is laid in a
	# cave not yet found, and water in one, which is not drawn, lays none.
	var gen = root.get_node("WorldGenerator")
	gen.heightmap.resize(1024*1024)
	gen.heightmap.fill(127)
	gen._maps_ready = true
	renderer.terrain.slice_y = 127
	check(renderer._capture(tile).washes.size() == 2,"Washes in a cave the colony has found were not laid")
	renderer.terrain.unknown = {ledge:true}
	check(renderer._capture(tile).washes.is_empty(),"A wash was laid in a cave not yet found, or beyond one")
	renderer.terrain.unknown = {lip:true}
	check(renderer._capture(tile).washes.is_empty(),"Water in a cave not yet found laid a wash")
	renderer.terrain.unknown = {}
	gen._maps_ready = false
	renderer.terrain.slice_y = 119
