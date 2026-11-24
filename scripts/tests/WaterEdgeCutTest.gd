extends SceneTree

## A lake that reaches the world's edge is drawn in section there (doc 33, "The edge of the world"):
## a wall from its surface to its floor, and no bank or foam along the edge. Without it the sheet
## ended over the ground's grey face and the lake had no depth where the world ended (2026-11-22).
## A lake of three by three columns stands against each of the four edges, floor 12, surface 19.
class Terrain:
	extends Node3D
	var slice_y := 127
	func is_revealed_air(_cell: Vector3i) -> bool: return true
	func ground_color(_cell: Vector3i) -> Color: return Color(0.2,0.4,0.1)

const Builder := preload("res://scripts/components/WaterMeshBuilder.gd")
const WorldSize := preload("res://scripts/systems/WorldSize.gd")
var failures: Array[String] = []
var renderer

func _init() -> void: _run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

## The quads of a built tile: {"kind", "value", "points", "normal", "facing" (the way its winding
## faces, as Godot reads it), "alpha", "bank" (four bytes)}.
func quads(tile: Vector2i) -> Array:
	var mesh: ArrayMesh = renderer._tiles[tile].mesh
	if mesh == null: return []
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var found: Array = []
	for i in range(0,vertices.size(),4):
		# Godot draws the clockwise side of a triangle, and the quads wind as (0, 2, 1).
		var facing := (vertices[i+1]-vertices[i]).cross(vertices[i+2]-vertices[i]).normalized()
		# A corner's number is its bank's byte plus 256 times its shallows' (WaterShallowsTest).
		var bank := PackedByteArray()
		for n in 4: bank.append(roundi(arrays[Mesh.ARRAY_CUSTOM1][i*4+n])&255)
		found.append({"kind":roundi(arrays[Mesh.ARRAY_TEX_UV2][i].x),"value":arrays[Mesh.ARRAY_TEX_UV2][i].y,
			"points":[vertices[i],vertices[i+1],vertices[i+2],vertices[i+3]],"normal":arrays[Mesh.ARRAY_NORMAL][i],"facing":facing,
			"alpha":arrays[Mesh.ARRAY_COLOR][i].a,"bank":bank})
	return found

func of_kind(list: Array, kind: int) -> Array:
	return list.filter(func(quad: Dictionary) -> bool: return quad.kind == kind)

func _run() -> void:
	var gen = root.get_node("WorldGenerator")
	gen.water_profile = gen.load_water_profile()
	var owner = root.get_node("WaterManager")
	var flow = preload("res://scripts/components/WaterFlow.gd").new()
	var east := WorldSize.WORLD_SIZE_X
	var south := WorldSize.WORLD_SIZE_Z
	# Each edge: the lake's columns, the tile that draws them, the way out of the world, and the
	# plane the wall stands on (on the x axis, or on the z axis).
	var lakes := [
		{"name":"east","x":east-3,"z":7,"tile":Vector2i(east/32-1,0),"out":Vector3.RIGHT,"plane":Vector2(east,0)},
		{"name":"west","x":0,"z":7,"tile":Vector2i(0,0),"out":Vector3.LEFT,"plane":Vector2(0,0)},
		{"name":"north","x":40,"z":0,"tile":Vector2i(1,0),"out":Vector3.FORWARD,"plane":Vector2(0,0)},
		{"name":"south","x":40,"z":south-3,"tile":Vector2i(1,south/32-1),"out":Vector3.BACK,"plane":Vector2(0,south)},
	]
	var cells := {}
	for lake: Dictionary in lakes:
		for dx in 3:
			for dz in 3: cells[Vector2i(lake.x+dx,lake.z+dz)] = 12
	flow.spans_at = func(p: Vector2i) -> Array: return [Vector2i(cells[p],128)] if cells.has(p) else []
	for cell: Vector2i in cells: flow.seed_column(Vector3i(cell.x,12,cell.y),7.0)
	owner.flow = flow
	var original: Dictionary = flow.serialize()
	renderer = load("res://scripts/components/WaterRenderer.gd").new()
	renderer.terrain = Terrain.new()
	for lake: Dictionary in lakes:
		var name: String = lake.name
		renderer._build(lake.tile)
		var drawn: Array = quads(lake.tile)
		var out: Vector3 = lake.out
		# One section for each column against the edge, standing on it, facing out of the world, wound
		# to face out, from the surface to the floor.
		var cuts: Array = of_kind(drawn,Builder.CUT)
		check(cuts.size() == 3,"%s: three columns reach the world's edge, %d sections were drawn" % [name,cuts.size()])
		for cut: Dictionary in cuts:
			check(cut.normal.dot(out) > 0.999,"%s: a section does not face out of the world" % name)
			check(cut.facing.dot(out) > 0.999,"%s: a section is wound to face into the world" % name)
			var plane: Vector2 = lake.plane
			var on_edge: bool = absf(cut.points[0].x-plane.x) < 0.00001 and absf(cut.points[1].x-plane.x) < 0.00001 if out.x != 0.0 \
				else absf(cut.points[0].z-plane.y) < 0.00001 and absf(cut.points[1].z-plane.y) < 0.00001
			check(on_edge,"%s: a section does not start at the edge of the world" % name)
			check(absf(cut.points[0].y-19.0) < 0.00001 and absf(cut.points[2].y-12.0) < 0.00001,"%s: a section does not run from the surface to the floor" % name)
			check(absf(float(cut.value)-7.0) < 0.00001,"%s: a section does not carry its height" % name)
			var foot: Vector3 = cut.points[2]
			var stands_out := (foot.x-plane.x)*out.x > 0.0 and (foot.x-plane.x)*out.x < 0.1 if out.x != 0.0 else (foot.z-plane.y)*out.z > 0.0 and (foot.z-plane.y)*out.z < 0.1
			check(stands_out,"%s: a section does not stand clear of the ground's own face" % name)
		# The surface is wound to face up, so the sign of a section's winding means what it should.
		for top: Dictionary in of_kind(drawn,Builder.SURFACE):
			check(top.facing.dot(Vector3.UP) > 0.999,"%s: a surface is wound to face down" % name)
		# Nothing else is drawn at the edge: no step, no skirt, no fall.
		check(drawn.size() == of_kind(drawn,Builder.SURFACE).size()+3,"%s: %d quads were drawn where nine surfaces and three sections were due" % [name,drawn.size()])
		# The edge is not a shore: the middle column of the edge has no bank on any side, and its
		# corners on the edge are not banks.
		var middle: Array = of_kind(drawn,Builder.SURFACE).filter(func(quad: Dictionary) -> bool:
			var cell := Vector2i(floori(quad.points[0].x),floori(quad.points[0].z))
			return cell == (Vector2i(lake.x+2,lake.z+1) if out == Vector3.RIGHT else (Vector2i(lake.x,lake.z+1) if out == Vector3.LEFT \
				else (Vector2i(lake.x+1,lake.z) if out == Vector3.FORWARD else Vector2i(lake.x+1,lake.z+2)))))
		check(middle.size() == 1,"%s: the column in the middle of the edge was not drawn once" % name)
		if middle.size() == 1:
			check(absf(middle[0].alpha) < 0.0001,"%s: the edge of the world is drawn as a bank (sides %d)" % [name,roundi(middle[0].alpha*255.0)])
			check(middle[0].bank.count(0) == 0,"%s: a corner on the edge of the world stands on a bank" % name)
	# Under a cut that hides the top, the section runs from the cut down.
	renderer.terrain.slice_y = 15
	renderer._build(lakes[0].tile)
	var under: Array = of_kind(quads(lakes[0].tile),Builder.CUT)
	check(under.size() == 3 and absf(under[0].points[0].y-16.0) < 0.00001 and absf(float(under[0].value)-4.0) < 0.00001,
		"A section under a slice does not run from the cut down")
	check(flow.serialize() == original,"Drawing changed the water")
	print("WaterEdgeCutTest: ","PASS" if failures.is_empty() else str(failures))
	renderer.terrain.free()
	renderer.free()
	quit(0 if failures.is_empty() else 1)
