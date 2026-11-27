extends MeshInstance3D

## The dim a view lays over the world while it is on (doc 23, "The Appeal view"): a full-screen
## pass, first of the see-through ones, that greys and darkens what the solid pass drew, so the
## view's own tints stand out. The Appeal view and the Temperature view each add one.
##
## It repaints the screen from the solid pass alone, so nothing see-through drawn before it
## survives it. That is why the water is painted, not clear, while a dim is on (WaterRenderer).
const SHADER := preload("res://scripts/shaders/appeal_dim.gdshader")
## First of the see-through passes.
const PRIORITY := -100


## `config` is the view's own data: how much of the world's colour and of its brightness stays.
func _init(config: Dictionary = {}) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	mesh = quad
	var dim := ShaderMaterial.new()
	dim.shader = SHADER
	dim.render_priority = PRIORITY
	dim.set_shader_parameter("keep_colour", float(config.get("dim_keep_colour", 0.35)))
	dim.set_shader_parameter("brightness", float(config.get("dim_brightness", 0.62)))
	material_override = dim
	extra_cull_margin = 16384.0   # it covers the screen wherever the camera looks
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_to_group("world_dim")


## Whether a view is dimming the world just now.
static func is_on(tree: SceneTree) -> bool:
	return tree.has_group("world_dim")
