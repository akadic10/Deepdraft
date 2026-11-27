extends RefCounted

## The water's look, as `rendering` in data/world_gen/water.json names it, handed to
## whatever draws water. Its colours are written as the eye sees them.
const TONES: Array[String] = ["shallow","mid","deep","abyss"]

## Gives a water material its colours and the numbers of its look.
static func apply(material: ShaderMaterial, look: Dictionary) -> void:
	var colors: Dictionary = look.colors
	material.set_shader_parameter("water_shallow",Color(String(colors.shallow)))
	material.set_shader_parameter("water_mid",Color(String(colors.mid)))
	material.set_shader_parameter("water_deep",Color(String(colors.deep)))
	material.set_shader_parameter("water_abyss",Color(String(colors.abyss)))
	material.set_shader_parameter("water_foam",Color(String(colors.foam)))
	material.set_shader_parameter("water_streak",Color(String(colors.streak)))
	material.set_shader_parameter("water_fall",Color(String(colors.fall)))
	var depths: Array = look.tone_depths
	material.set_shader_parameter("water_tone_depths",Vector3(depths[0],depths[1],depths[2]))
	var bands: Array = look.shore_bands
	material.set_shader_parameter("water_shore_bands",Vector2(bands[0],bands[1]))
	material.set_shader_parameter("water_streak_density",float(look.streak_density))
	material.set_shader_parameter("water_shade_keep",float(look.shade_keep))
	# Clear water's numbers; painted water has no use for them.
	var clear: Dictionary = look.clear
	material.set_shader_parameter("water_film_solid",float(clear.film_solid))
	material.set_shader_parameter("water_solid_depth",float(clear.solid_depth))
	material.set_shader_parameter("water_mark_solid",float(clear.mark_solid))

## Which of the tones water of a depth is, from 0 (shallow) to the deepest, by the look's
## `tone_depths`. The water shader reads a depth the same way.
static func tone_index(depths: Array, depth: float) -> int:
	var index := 0
	while index < depths.size() and depth >= float(depths[index]): index += 1
	return index

## The colour of still water of a depth, for a mesh that paints its own vertices. It
## is linear, as the colours such meshes carry are (BlockRegistry.get_terrain_color).
static func tone(look: Dictionary, depth: float) -> Color:
	return Color(String(look.colors[TONES[tone_index(look.tone_depths,depth)]])).srgb_to_linear()
