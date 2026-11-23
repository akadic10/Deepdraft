extends Node

## Sole owner of material identity, appeal tuning and semantic wood palettes.
## Finished goods keep a make: a material ID, with the good's quality when it is not Standard
## (ItemMake, doc 318). Every function here that takes a material ID takes a make and reads
## the material from it. Recipes and catalog entries remain generic.
const DATA_PATH := "res://data/materials/craft_materials.json"
const JsonData = preload("res://scripts/registries/JsonData.gd")
const ItemMake = preload("res://scripts/components/ItemMake.gd")
var definitions: Dictionary = {}
var palettes: Dictionary = {}
var _ingredients: Dictionary = {}
var _meshes: Dictionary = {}


func _ready() -> void:
	var data := JsonData.read_dict(DATA_PATH)
	assert(not data.is_empty(), "Invalid craft material definitions")
	definitions = data.get("materials", {})
	palettes = data.get("source_palettes", {})
	for id: String in definitions:
		for key: String in definitions[id].get("ingredients", []):
			_ingredients[key] = id


func from_ingredient(key: String) -> String:
	return String(_ingredients.get(key, ""))


## A good's make: its material, with its quality when it is not Standard.
func of_item(item: Node) -> String:
	return String(item.get_meta("material_id", "")) if is_instance_valid(item) else ""


## The material a make names, "" for none.
func material_of(make: String) -> String:
	return ItemMake.material(make)


## The definition of the material a make names; {} for a make of none the game knows.
func definition_of(make: String) -> Dictionary:
	return definitions.get(ItemMake.material(make), {})


## Whether a good of this make is what a placement or a search asks for. A plain material is met
## by any quality of it, "" by anything, and a make with its quality only by that very make (a
## piece being moved asks for itself).
func is_of(make: String, wanted: String) -> bool:
	return wanted.is_empty() or make == wanted or ItemMake.material(make) == wanted


func valid(id: String) -> bool:
	return id.is_empty() or definitions.has(id)


func material_name(make: String) -> String:
	return String(definition_of(make).get("display_name", "Unspecified"))


## A good's name as it is shown: its quality's word, then its material, then the good ("Fine
## pine copper pick"). A Standard good has no quality word, and a good of no material no wood.
func product_name(base_name: String, make: String) -> String:
	var material := definition_of(make)
	var named := base_name if material.is_empty() or base_name.is_empty() else "%s %s" % [material.adjective, base_name.to_lower()]
	return ItemQuality.named(named, ItemQuality.tier_of(make))


func appeal(definition: Dictionary, make: String) -> Dictionary:
	var id := ItemMake.material(make)
	var tuning: Dictionary = definition.get("appeal", {})
	var design := float(tuning.get("design", 0.0))
	var material := float(definitions.get(id, {}).get("appeal_bonus", 0.0)) * float(tuning.get("material_factor", 1.0))
	# Workmanship is the third part (doc 318): what the piece's quality adds or takes off.
	var quality := ItemQuality.appeal(ItemQuality.tier_of(make))
	return {"design": design, "material": material, "quality": quality, "total": design + material + quality}


## An appeal's parts in words: "2 design + 1 material", with "+ 1 workmanship" or "− 1 workmanship"
## for a piece that is not of Standard make. `number` words each figure.
func appeal_parts(score: Dictionary, number: Callable) -> String:
	var words := "%s design + %s material" % [number.call(float(score.design)), number.call(float(score.material))]
	var quality := float(score.get("quality", 0.0))
	if is_zero_approx(quality): return words
	return "%s %s %s workmanship" % [words, "+" if quality > 0.0 else "−", number.call(absf(quality))]


## The compact panel's appeal badge (doc 260): the total, with the parts on hover.
func appeal_badge(definition: Dictionary, id: String, packed: bool = false) -> Dictionary:
	var score := appeal(definition, id)
	var number := func(value: float) -> String: return ("%.1f" % value).trim_suffix(".0")
	return {"kind": "appeal", "value": number.call(score.total), "tooltip": "%s %s: %s" % [
		"Appeal when installed" if packed else "Appeal", number.call(score.total), appeal_parts(score, number)]}


## A piece's hit points (doc 62): its design's `hit_points` times its material's
## `toughness`, the way appeal is design plus material; 0 for a piece without them. Nothing
## damages a piece yet: invaders will break doors.
func hit_points(definition: Dictionary, make: String) -> int:
	if not definition.has("hit_points"): return 0
	return roundi(float(definition.hit_points) * float(definition_of(make).get("toughness", 1.0)))


func inspection_rows(definition: Dictionary, make: String, packed: bool = false) -> Array:
	var id := ItemMake.material(make)
	var rows: Array = []
	if not id.is_empty(): rows.append(["Material", material_name(id)])
	# A piece that carries quality says how well it was made, Standard too (doc 318).
	if ItemQuality.carries(String(definition.get("item_key", ""))): rows.append(["Quality", ItemQuality.word(ItemQuality.tier_of(make))])
	if definition.has("appeal"):
		var score := appeal(definition, make)
		rows.append(["Appeal when installed" if packed else "Appeal", "%s  (%s)" % [str(score.total), appeal_parts(score, func(value: float) -> String: return str(value))]])
	if definition.has("hit_points"):
		rows.append(["Hit points", "%d  (%d design × %s %s)" % [hit_points(definition, id), int(definition.hit_points),
			("%.1f" % float(definitions.get(id, {}).get("toughness", 1.0))).trim_suffix(".0"), material_name(id).to_lower() if not id.is_empty() else "any material"]])
	return rows


func apply_palette(root: Node, definition: Dictionary, make: String) -> void:
	var id := ItemMake.material(make)
	var profile := String(definition.get("material_palette", ""))
	if profile.is_empty() or not palettes.has(profile) or not definitions.has(id): return
	var target: Dictionary = definitions[id].get("colors", {})
	if target.is_empty(): return
	_apply_node(root, profile, id, target)


func _apply_node(node: Node, profile: String, id: String, target: Dictionary, source: Dictionary = {}) -> void:
	if preload("res://scripts/components/VoxelShadowSetup.gd").is_proxy(node): return
	if node is MeshInstance3D and node.mesh is ArrayMesh:
		var original: ArrayMesh = node.mesh
		var cache_key := "%d:%s:%s" % [original.get_instance_id(), profile, id]
		if not _meshes.has(cache_key): _meshes[cache_key] = _recolor(original, source if not source.is_empty() else palettes[profile], target)
		node.mesh = _meshes[cache_key]
	for child in node.get_children(): _apply_node(child, profile, id, target, source)


## The same shared, shade-aware recolour for a palette owned elsewhere (dwarf
## clothing, doc 256): `source` is {"colors": {role: hex}}, `target` {role: hex}.
func apply_colors(root: Node, source: Dictionary, tag: String, target: Dictionary) -> void:
	_apply_node(root, tag, "", target, source)


func _recolor(original: ArrayMesh, profile: Dictionary, target: Dictionary) -> ArrayMesh:
	var replacements: Array = []
	var swatches: Array = []
	for role: String in profile.colors:
		if not target.has(role): continue
		var source := Color(String(profile.colors[role])).srgb_to_linear()
		if int(profile.get("encoding", 1)) == 2: source = source.srgb_to_linear()
		replacements.append([source, Color(String(target[role])).srgb_to_linear()])
		swatches.append([source, Color(String(target[role])).srgb_to_linear()])
		# Godot packs imported colors by truncating to RGBA8. Compare the exact
		# packed swatch too, so pale cut surfaces map without tinting nearby stone.
		var packed := Color(floorf(source.r * 255) / 255, floorf(source.g * 255) / 255, floorf(source.b * 255) / 255)
		replacements.append([packed, Color(String(target[role])).srgb_to_linear()])
	var mesh := ArrayMesh.new()
	for surface in range(original.get_surface_count()):
		var arrays := original.surface_get_arrays(surface)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var shades: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2] if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		for index in range(colors.size()):
			if index < shades.size() and shades[index].x < 0.999:
				colors[index] = _shaded(colors[index], shades[index].x, swatches)
				continue
			for pair: Array in replacements:
				var delta: Color = colors[index] - pair[0]
				if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) < 0.0001:
					colors[index] = Color(pair[1], colors[index].a)
					break
		if not colors.is_empty(): arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(original.surface_get_primitive_type(surface), arrays)
		mesh.surface_set_material(surface, original.surface_get_material(surface))
		mesh.surface_set_name(surface, original.surface_get_name(surface))
	return mesh


## Baked corner occlusion (tools/art_data/voxel_occlusion.json) darkens vertex colors and
## stores each vertex's shade in UV2.x. Wood ramps collide once darkened, so match
## the unshaded swatch at that exact shade and keep the shade on the new wood.
static func _shaded(color: Color, shade: float, swatches: Array) -> Color:
	var result := color
	var best := 1.5 / 255.0   # a true match is at most one 8-bit step away
	for pair: Array in swatches:
		var source: Color = pair[0]
		var error := maxf(absf(color.r - source.r * shade), maxf(absf(color.g - source.g * shade), absf(color.b - source.b * shade)))
		if error < best:
			best = error
			var goal: Color = pair[1]
			result = Color(goal.r * shade, goal.g * shade, goal.b * shade, color.a)
	return result
