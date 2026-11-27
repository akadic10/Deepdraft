extends SceneTree

## The water's look as data: its colours reach the shader and the X-ray view as written,
## and the water shader parses with every value WaterPalette and WaterRenderer hand it.
## (The clock water is drawn by is checked in WaterTickSpreadTest.)
const Palette := preload("res://scripts/components/WaterPalette.gd")
const Builder := preload("res://scripts/components/WaterMeshBuilder.gd")
const WorldDim := preload("res://scripts/components/WorldDim.gd")
## The numbers only clear water reads (`clear` in the look), declared beside its depth read.
const CLEAR_ONLY: Array[String] = ["water_film_solid","water_solid_depth","water_mark_solid"]
var failures: Array[String] = []

## What a water view asks of the ground it is drawn on, and no more.
class Lighting extends RefCounted:
	func make_material(_base: Material, _glossy := false, shader: Shader = null) -> ShaderMaterial:
		var material := ShaderMaterial.new()
		material.shader = shader if shader != null else load("res://scripts/shaders/underground_lighting_closed.gdshader")
		return material
class Terrain extends Node3D:
	signal visible_volume_changed
	var underground_lighting := Lighting.new()
	var slice_y := 127
	func is_revealed_air(_cell: Vector3i) -> bool: return true

func _init() -> void: _run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func _run() -> void:
	for node in root.get_children(): node.set_process(false)
	var generator := root.get_node("WorldGenerator")
	var look: Dictionary = generator.load_water_profile().rendering
	# A parse error leaves a shader with no uniforms at all.
	var shader: Shader = load("res://scripts/shaders/water_surface.gdshader")
	var uniforms := {}
	for entry: Dictionary in shader.get_shader_uniform_list(): uniforms[entry.name] = true
	check(uniforms.has("water_time") and uniforms.has("sky_table") and uniforms.has("tint"),"The water shader does not parse with the shared lighting")
	var material := ShaderMaterial.new()
	material.shader = shader
	Palette.apply(material,look)
	for name: String in ["water_shallow","water_mid","water_deep","water_abyss","water_foam","water_streak","water_fall",
			"water_tone_depths","water_shore_bands","water_streak_density","water_shade_keep","water_reach","water_film_depth","water_motion"]:
		check(uniforms.has(name),"The water shader has no uniform %s" % name)
	check(material.get_shader_parameter("water_shallow") == Color(String(look.colors.shallow)),"A colour of the water does not reach its shader as written")
	# Clear water is the same paint and lighting with its own numbers.
	var clear := {}
	for entry: Dictionary in (load("res://scripts/shaders/water_clear.gdshader") as Shader).get_shader_uniform_list(): clear[entry.name] = true
	check(clear.has("water_time") and clear.has("sky_table") and clear.has("water_shallow"),"The clear water shader does not parse with the shared lighting")
	for name: String in CLEAR_ONLY:
		check(clear.has(name),"The clear water shader has no uniform %s" % name)
		var handed: Variant = material.get_shader_parameter(name)
		check(handed != null and is_equal_approx(float(handed),float(look.clear[name.trim_prefix("water_")])),"Clear water's %s does not reach its shader as written" % name)
	# Other materials no longer carry water's uniforms or its code.
	var plain := {}
	for entry: Dictionary in (load("res://scripts/shaders/underground_lighting_closed.gdshader") as Shader).get_shader_uniform_list(): plain[entry.name] = true
	check(plain.has("sky_table") and not plain.has("water_time"),"Ordinary materials still carry the water's uniforms")
	# A material that reads the depth the solid world drew is drawn among the see-through ones.
	# That read is declared beside clear water's numbers, so wherever one of those is, it is too:
	# neither ordinary materials nor painted water may carry them.
	for name: String in CLEAR_ONLY:
		check(not plain.has(name) and not uniforms.has(name),"%s, and the depth read with it, leaked out of clear water" % name)
	# A mesh that paints its own vertices (the X-ray view) gets linear colours, deeper water a deeper tone.
	var depths: Array = look.tone_depths
	var shallow := Palette.tone(look,float(depths[0])*0.5)
	var abyss := Palette.tone(look,float(depths[2])+1.0)
	check(shallow.is_equal_approx(Color(String(look.colors.shallow)).srgb_to_linear()),"Still water's colour is not converted as terrain colours are")
	check(abyss.is_equal_approx(Color(String(look.colors.abyss)).srgb_to_linear()) and abyss.get_luminance() < shallow.get_luminance(),"Deep water is not a deeper tone")
	check(Builder.FILM_DEPTH > float(depths[0]),"A film of water must end in the shallow tone's range")
	# Water is clear, drawn after a view's dim and before every other see-through thing. While a
	# view dims the world it is painted, since the dim repaints the screen from the solid pass.
	var view: Node3D = load("res://scripts/components/WaterRenderer.gd").new()
	view.terrain = Terrain.new()
	root.add_child(view)
	view.set_process(false)
	var water: ShaderMaterial = view.material
	check(water.shader == view.CLEAR and water.render_priority > WorldDim.PRIORITY and water.render_priority < 0,"Water is not clear, or is not drawn between a view's dim and the other see-through things")
	var dim: Node = WorldDim.new()
	root.add_child(dim)
	view._follow_dim()
	check(view.painted and water.shader == view.PAINTED,"Water stays clear while a view dims the world")
	dim.free()
	view._follow_dim()
	check(not view.painted and water.shader == view.CLEAR,"Water stays painted after the dim has gone")
	view.free()
	print("WaterLookTest: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
