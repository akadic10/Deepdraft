extends SceneTree

## The water's look as data: its colours reach the shader and the X-ray view as written,
## and the water shader parses with every value WaterPalette and WaterRenderer hand it.
## (The clock water is drawn by is checked in WaterTickSpreadTest.)
const Palette := preload("res://scripts/components/WaterPalette.gd")
const Builder := preload("res://scripts/components/WaterMeshBuilder.gd")
var failures: Array[String] = []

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
	# Other materials no longer carry water's uniforms or its code.
	var plain := {}
	for entry: Dictionary in (load("res://scripts/shaders/underground_lighting_closed.gdshader") as Shader).get_shader_uniform_list(): plain[entry.name] = true
	check(plain.has("sky_table") and not plain.has("water_time"),"Ordinary materials still carry the water's uniforms")
	# A mesh that paints its own vertices (the X-ray view) gets linear colours, deeper water a deeper tone.
	var depths: Array = look.tone_depths
	var shallow := Palette.tone(look,float(depths[0])*0.5)
	var abyss := Palette.tone(look,float(depths[2])+1.0)
	check(shallow.is_equal_approx(Color(String(look.colors.shallow)).srgb_to_linear()),"Still water's colour is not converted as terrain colours are")
	check(abyss.is_equal_approx(Color(String(look.colors.abyss)).srgb_to_linear()) and abyss.get_luminance() < shallow.get_luminance(),"Deep water is not a deeper tone")
	check(Builder.FILM_DEPTH > float(depths[0]),"A film of water must end in the shallow tone's range")
	print("WaterLookTest: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
