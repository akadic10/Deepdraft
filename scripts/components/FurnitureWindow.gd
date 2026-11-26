extends RefCounted

## Furniture windows and object-explorer provider for
## FurniturePlacementController (doc 258 step 8): click-select, the compact
## ghost/installed window (the stockpile zone window pattern, with the DEV
## Instant Build and DEV Remove buttons) and the explorer's picking, bounds,
## inspection rows and actions. Actions go back through the controller's public
## methods.

# Text sizes come from the type scale (doc 23, "Type").
const MEDIUM := UITheme.TYPE_MEDIUM
const WallMount = preload("res://scripts/components/WallFurnitureMount.gd")
const Pictures = preload("res://scripts/components/Pictures.gd")
const GridFence = preload("res://scripts/components/GridFence.gd")
const FedFire = preload("res://scripts/components/FedFire.gd")
const Picking = preload("res://scripts/components/ObjectPicking.gd")

var controller
var rules   # FurniturePlacementRules: the shared piece and wall tables
var ghost_id: int = -1
var installed_id: int = -1
var _picking := Picking.new()
var _layer: CanvasLayer = null
var _panel: PanelContainer = null
var _title: Label = null
var _info: Label = null
var _build_btn: Button = null
var _remove_btn: Button = null


func _init(owner_controller, placement_rules) -> void:
	controller = owner_controller
	rules = placement_rules


# ── Windows (compact — the stockpile zone window pattern) ─────────────────────

func build() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "FurnitureWindow"
	_layer.layer = 22
	_layer.visible = false
	controller.add_child(_layer)

	_panel = PanelContainer.new()
	UITheme.apply_surface(_panel)
	_panel.position = Vector2(18.0, 470.0)
	_panel.custom_minimum_size = Vector2(220.0, 0.0)
	_panel.add_theme_stylebox_override("panel", UITheme.window_style())
	_layer.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	column.add_child(header)

	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.apply_heading(_title)
	header.add_child(_title)

	var close_button := Button.new()
	UITheme.apply_close_button(close_button)
	close_button.pressed.connect(close)
	header.add_child(close_button)

	_info = Label.new()
	_info.add_theme_font_size_override("font_size", MEDIUM.body)
	column.add_child(_info)

	_build_btn = Button.new()
	_build_btn.text = "DEV: Instant Build"
	UITheme.apply_button_variant(_build_btn, "dev")
	_build_btn.focus_mode = Control.FOCUS_NONE
	_build_btn.custom_minimum_size = Vector2(186.0, 30.0)
	_build_btn.add_theme_font_size_override("font_size", MEDIUM.small)
	_build_btn.pressed.connect(_on_primary_pressed)
	column.add_child(_build_btn)

	_remove_btn = Button.new()
	_remove_btn.focus_mode = Control.FOCUS_NONE
	_remove_btn.custom_minimum_size = Vector2(186.0, 30.0)
	_remove_btn.add_theme_font_size_override("font_size", MEDIUM.small)
	_remove_btn.pressed.connect(_on_remove_pressed)
	column.add_child(_remove_btn)


## Primary button: ghost window = DEV Instant Build; installed window = the
## 📤 uninstall TOGGLE (SH parity — clicking again cancels).
func _on_primary_pressed() -> void:
	if ghost_id >= 0:
		controller.dev_instant_build(ghost_id)
		return
	if installed_id >= 0:
		var component: InstalledFurnitureComponent = controller.get_installed(installed_id)
		if component != null:
			controller.toggle_uninstall(component)
			open_installed(installed_id)   # refresh labels


func _on_remove_pressed() -> void:
	if ghost_id >= 0:
		controller.cancel_ghost(ghost_id)
	elif installed_id >= 0:
		controller.dev_remove_installed(installed_id)


func open_ghost(id: int) -> void:
	var ghost: FurnitureGhostComponent = controller.get_ghost(id)
	if ghost == null:
		return
	ghost_id = id
	installed_id = -1
	_title.text = "Ghost — %s" % ghost.display_name()
	if ghost.has_lease():
		_info.text = "Waiting for a dwarf to fetch:\n%s" % ghost.item_key
	else:
		_info.text = "Needs: %s\n(none in the colony)" % ghost.item_key
	_build_btn.text = "DEV: Instant Build"
	UITheme.apply_button_variant(_build_btn, "dev")
	_build_btn.visible = UIRegistry.dev_tools_enabled and not bool(ghost.def.get("plant", false))
	_remove_btn.text = "Cancel"
	UITheme.apply_button_variant(_remove_btn, "danger")
	_remove_btn.visible = true
	_layer.visible = true


func open_installed(id: int) -> void:
	var component: InstalledFurnitureComponent = controller.get_installed(id)
	if component == null:
		return
	installed_id = id
	ghost_id = -1
	_title.text = component.display_name()
	var status_line := "Marked for uninstall — a dwarf is coming." if component.flagged_uninstall else "Installed."
	_info.text = status_line
	_build_btn.text = "Cancel uninstall" if component.flagged_uninstall else "Uninstall"
	UITheme.apply_button_variant(_build_btn)
	_build_btn.visible = true
	_remove_btn.text = "DEV: Remove (drops item)"
	UITheme.apply_button_variant(_remove_btn, "dev")
	_remove_btn.visible = UIRegistry.dev_tools_enabled
	_layer.visible = true


func close() -> void:
	ghost_id = -1
	installed_id = -1
	_layer.visible = false


# ── Click-select (tool on or off — the A3 lesson) ─────────────────────────────

func try_select_at_screen(screen_pos: Vector2) -> bool:
	var hit: Dictionary = controller.surface_cell_for(screen_pos)
	if _try_select_wall(screen_pos, hit):
		return true
	if hit.is_empty():
		return false
	var cell := Vector3i(int(hit["x"]), int(hit["y"]), int(hit["z"]))
	if rules.cell_to_ghost.has(cell):
		open_ghost(int(rules.cell_to_ghost[cell]))
		return true
	if rules.cell_to_installed.has(cell):
		open_installed(int(rules.cell_to_installed[cell]))
		return true
	return false


func _try_select_wall(screen_pos: Vector2, terrain_hit: Dictionary) -> bool:
	var camera: Camera3D = controller.get_viewport().get_camera_3d()
	if camera == null:
		return false
	var ray_max := FurniturePlacementController.RAY_MAX
	var start := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos).normalized()
	var nearest := float(terrain_hit.get("distance", ray_max)) + .001
	var selected_id := -1
	var selected_ghost := false
	for ghost_pass: bool in [true, false]:
		var pieces: Dictionary = rules.ghosts if ghost_pass else rules.installed
		var ids: Array = rules.wall_to_ghost.values() if ghost_pass else rules.wall_to_installed.values()
		for id: int in pieces:
			if GridFence.applies(pieces[id].def): ids.append(id)
		for id: int in ids:
			var piece = pieces[id]
			if piece.node == null or not piece.node.is_visible_in_tree():
				continue
			var bounds: AABB = rules.fences.pick_bounds(piece.def,piece.origin_cell,piece.yaw_steps) if GridFence.applies(piece.def) else WallMount.bounds_for(piece.def, piece.origin_cell, piece.yaw_steps)
			var intersection: Variant = bounds.intersects_segment(start, start + direction * ray_max)
			if intersection == null:
				continue
			var distance := start.distance_to(intersection as Vector3)
			if GridFence.applies(piece.def): distance = _picking.hit_distance(piece.node,start,start+direction*ray_max)
			if distance < nearest:
				nearest = distance
				selected_id = id
				selected_ghost = ghost_pass
	if selected_id < 0:
		return false
	if selected_ghost:
		open_ghost(selected_id)
	else:
		open_installed(selected_id)
	return true


# ── Object explorer provider ──────────────────────────────────────────────────

func pick_explorer_object(start: Vector3, end: Vector3) -> Dictionary:
	var result := {}
	var nearest := start.distance_to(end)
	for ghost_pass: bool in [true, false]:
		var pieces: Array = controller.get_ghost_pieces() if ghost_pass else controller.get_installed_pieces()
		for piece in pieces:
			if not is_instance_valid(piece.node) or not piece.node.is_visible_in_tree():
				continue
			# A fence's rails reach into its neighbours' tiles, past its own bounds.
			var bounds: AABB = rules.fences.pick_bounds(piece.def, piece.origin_cell, piece.yaw_steps) if GridFence.applies(piece.def) \
				else controller.visual_bounds(piece.def, piece.origin_cell, piece.yaw_steps)
			if bounds.intersects_segment(start, end) == null:
				continue
			var distance := _picking.hit_distance(piece.node, start, end)
			if distance < nearest:
				nearest = distance
				var id: int = piece.ghost_id if ghost_pass else piece.installed_id
				result = {"id": "%s:%d" % ["ghost" if ghost_pass else "installed", id], "distance": distance}
	return result


func explorer_piece(object_id: Variant) -> Variant:
	var id := String(object_id)
	if id.begins_with("ghost:"):
		return controller.get_ghost(int(id.get_slice(":", 1)))
	if id.begins_with("installed:"):
		return controller.get_installed(int(id.get_slice(":", 1)))
	return null


func get_explorer_bounds(object_id: Variant) -> AABB:
	var piece = explorer_piece(object_id)
	if piece == null or not is_instance_valid(piece.node) or not piece.node.is_visible_in_tree():
		return AABB()
	return controller.visual_bounds(piece.def, piece.origin_cell, piece.yaw_steps)


func get_explorer_data(object_id: Variant) -> Dictionary:
	var piece = explorer_piece(object_id)
	if piece == null or not is_instance_valid(piece.node) or not piece.node.is_visible_in_tree():
		return {}
	var moves = controller.get_moves()
	var rows: Array = []
	var actions: Array = []
	var details := String(piece.def.get("description", ""))
	var in_use := {}   # the compact panel's line for an installed piece in use (doc 260)
	# The Status row's tone, settled with its words: amber while the piece waits, red with no
	# place to work from, none once it is installed and nothing is asked of it.
	var tone := ""
	if piece is FurnitureGhostComponent:
		rows.append(["Status", "Awaiting delivery" if piece.has_lease() else "Awaiting packed item"])
		tone = "waiting"
		if WallMount.is_wall(piece.def) and WallMount.work_stands(piece.def,piece.origin_cell,piece.yaw_steps).is_empty():
			rows[0][1] = "Waiting for reachable work position"
			tone = "blocked"
		rows.append(["Required item", _explorer_item_name(piece.item_key)])
		actions = [
			{"id": "cancel", "text": "Cancel placement", "variant": "danger"},
			{"id": "build", "text": "DEV: Instant Build", "variant": "dev"},
		]
	else:
		rows.append(["Status", "Marked for uninstall" if piece.flagged_uninstall else "Installed"])
		if piece.flagged_uninstall: tone = "waiting"
		# A door's or a gate's hit points (doc 62): what invaders will have to break. Nothing
		# damages one yet, so it is always intact.
		if piece.def.has("hit_points"):
			in_use = {"text": "Intact · %d hit points" % CraftMaterials.hit_points(piece.def, piece.material_id), "tone": "fine"}
		# A fed fire (FedFire): a nightly one is lit with a log at dusk, or at bedtime (doc 279); a
		# kept one burns its own fuel, and the panel's line is how long that lasts (doc 34).
		var fire: Dictionary = controller.fire_status(piece) if FedFire.applies(piece.def) else {}
		var fuel_line := bool(fire.get("panel_line", false))
		if not fire.is_empty():
			rows.append(["Fire", String(fire.text)])
			if not String(fire.get("log", "")).is_empty(): rows.append(["Burning", String(fire.log)])
			rows.append_array(fire.get("rows", []))
			in_use = {"text": String(fire.text), "tone": String(fire.tone)}
		if bool(piece.def.get("room_heater", false)):
			var lit: bool = preload("res://scripts/components/FurnitureFires.gd").burning(piece)
			var heating := RoomManager.heat_source_status(piece.origin_cell + Vector3i.UP, int(piece.def.heat_source.heat_units), lit)
			if heating.is_empty():
				rows.append(["Heating", "No enclosed room"])
				details += "\n\nNot inside an enclosed room. Walls, a roof and a door let this fire heat a room."
				if not fuel_line: in_use = {"text": "No enclosed room to heat", "tone": "blocked"}
			else:
				rows.append(["Heating room", "%s · #%d" % [heating.room_label, heating.room_id]])
				rows.append(["Temperature", "%.1f°C · %s" % [heating.temperature_c, heating.comfort]])
				rows.append(["This fire", ("+%.1f°C" if lit else "+%.1f°C while lit") % heating.contribution_c])
				if lit and not fuel_line: in_use = {"text": "Heating the %s · %.1f°C" % [String(heating.room_label).to_lower(), heating.temperature_c], "tone": "fine"}
		if piece.def.get("recreation","") == "board_game":
			var seat_count: int = controller.get_dining_seats(piece.installed_id).filter(func(slot): return not controller.get_installed(slot.chair_id).flagged_uninstall).size()
			var game = controller.get_board_games().games.get(piece.installed_id)
			rows.append(["Log stools", "%d / 2 installed" % seat_count])
			rows.append(["Game", "Playing together" if game != null and game.together else "Playing alone · partner welcome" if game != null and game.playing else "Going to play" if game != null else "Needs a stool" if seat_count==0 else "Ready for solo or shared play"])
			in_use = {"text": rows[-1][1], "tone": "waiting" if seat_count == 0 else "fine"}
			var effect: Dictionary = TaskManager.get_config_section("mood").recreation
			rows.append(["Happiness", "Solo +%d · Together +%d for %.0f game hours after a completed game" % [roundi(float(effect.solo_bonus)*100),roundi(float(effect.bonus)*100),float(effect.duration_hours)]])
		if piece.def.has("sleep_surface"):
			var assigned: DwarfAgent = TaskManager.get_agent(piece.assigned_dwarf_id)
			rows.append(["Assigned to", assigned.dwarf_name if is_instance_valid(assigned) else "Unassigned"])
			in_use = {"text": "%s's bed" % assigned.dwarf_name if is_instance_valid(assigned) else "Anyone may sleep here", "tone": "fine"}
			var sleeper: DwarfAgent = TaskManager.get_agent(piece.sleep_owner)
			rows.append(["Sleeper", sleeper.dwarf_name if is_instance_valid(sleeper) else "Available"])
		if piece.storage != null:   # a container (doc 294): how full, its rank, and its storage window
			var holding: String = controller.get_furniture_storage().holding(piece)
			rows.append(["Holds", holding])
			rows.append(["Priority", "%d · 1 is filled first" % piece.storage.priority])
			in_use = {"text": "Holding " + holding, "tone": "fine"}
		rows.append_array(CraftMaterials.inspection_rows(piece.def, piece.material_id))
		actions = [
			{"id": "uninstall", "text": "Cancel uninstall", "icon": "res://assets/ui/icons/cancel.png"} if piece.flagged_uninstall else {"id": "uninstall", "text": "Uninstall"},
			{"id": "remove", "text": "DEV: Remove (drops item)", "variant": "dev"},
		]
		if piece.def.has("sleep_surface"):
			actions.push_front(preload("res://scripts/components/BedAssignment.gd").action(controller,piece))
		if not moves.for_source(piece.installed_id).is_empty():
			rows[0][1] = "Waiting to move"
			tone = "waiting"
			actions[actions.size()-2] = {"id":"cancel_move","text":"Cancel move"}
		elif not piece.flagged_uninstall:
			actions.push_front({"id":"move","text":"Move"})
		if piece.storage != null: actions.push_front({"id": "storage", "text": "Storage"})
		# A kept fire's fuel by choice (the hearth's coal, doc 34).
		var fuel_choice: Dictionary = controller.get_fires().choice_action(piece) if FedFire.keeps_fuel(piece.def) else {}
		if not fuel_choice.is_empty(): actions.push_front(fuel_choice)
	if piece.def.has("placement_label"):
		rows.append(["Footprint", String(piece.def.placement_label)])
	if piece is FurnitureGhostComponent and moves.records.has(piece.required_instance_id):
		rows[0][1] = "Awaiting uninstall" if int(moves.records[piece.required_instance_id].installed_id)>=0 else "Worker delivery / placement" if piece.has_lease() else "Awaiting packed furniture"
		tone = "waiting"
		return _compact({"title":CraftMaterials.product_name(piece.display_name(),piece.required_material_id),"rows":rows,
			"details":"A dwarf will pack this exact piece and install it here. Cancelling before packing leaves it installed; cancelling afterward keeps the packed item.",
			"actions":[{"id":"cancel","text":"Cancel move"}]}, piece, in_use, tone)
	if WallMount.is_wall(piece.def):
		rows.append(["Mount level",str(WallMount.mount_cell(piece.def,piece.origin_cell).y)])
		if piece is InstalledFurnitureComponent and piece.flagged_uninstall and piece.wall_work_stands().is_empty():
			rows[0][1] = "Waiting for reachable work position"
			tone = "blocked"
	# A workshop is a piece some recipe is made at (doc 44, "Its window's action"): the workbench's
	# Craft items, the drying rack's Dry fish (doc 289).
	var made_here: Array = ContentRegistry.recipes_at(piece.furniture_key) if piece is InstalledFurnitureComponent and not piece.flagged_uninstall else []
	if not made_here.is_empty():
		actions.push_front({"id":"craft", "text":String(piece.def.get("crafting_action", "Craft items"))})
		# The careers of those recipes (doc 292), each once: Rangers at the rack; Workers at the
		# workbench, and the four trades that make their first station on it.
		var crafters: Array[String] = []
		for recipe: Dictionary in made_here:
			var crafter := DwarfAssets.crafter_name(recipe)
			if not crafter in crafters: crafters.append(crafter)
		var others := crafters.size() - 1
		rows.append(["Crafter", "Any " + (crafters[0] if others == 0 else ", ".join(PackedStringArray(crafters.slice(0, others))) + " or " + crafters[others])])
		# The panel's line is short: one career by name, several as the first and a count, with
		# every one named after the description, which shows on hover.
		in_use = {"text": "Any %s crafts here" % crafters[0] if others == 0 else "%ss and %d trade%s craft here" % [crafters[0], others, "" if others == 1 else "s"], "tone": "fine"}
		if others > 0: details += " %ss and %ss craft here." % ["s, ".join(PackedStringArray(crafters.slice(0, others))), crafters[others]]
		# A batch left on it to dry or melt, and when it comes down.
		var crafting: Node = controller.get_tree().get_first_node_in_group("crafting_manager")
		var hanging: Dictionary = crafting.hanging_status(piece.installed_id) if crafting != null else {}
		if not hanging.is_empty():
			rows.append([String(hanging.get("label", "Drying")), String(hanging.row)])
			in_use = {"text": String(hanging.text), "tone": String(hanging.tone)}
	if piece.def.has("water_stone"):
		return _compact({"title":piece.display_name(),"rows":rows,"details":"A dwarf will pack, carry and place this stone. Water resumes at its destination after placement.","actions":[{"id":"cancel","text":"Cancel placement"}]}, piece, in_use, tone)
	if piece.def.has("tree_species"): # A seed's plan (doc 284).
		var seed_name := String(piece.def.display_name).to_lower()
		rows[0] = ["Status", "Worker delivery / planting" if piece.has_lease() else "Awaiting " + seed_name]
		tone = "waiting"
		rows.append(["Planting", "%d%%" % floori(piece.progress / float(piece.def.planting_seconds) * 100)])
		return _compact({"title": piece.display_name(), "rows": rows,
			"details": "Uses one %s to plant a sapling that grows to an ancient tree. Cancelling before completion keeps the %s." % [seed_name, seed_name],
			"actions": [{"id": "cancel", "text": "Cancel planting"}]}, piece, in_use, tone)
	if bool(piece.def.get("plant", false)):
		var cutting := bool(piece.def.get("from_cutting", false))
		var status := "Awaiting cutting" if cutting else "Awaiting whole plant"
		var plants: Node = controller.get_tree().get_first_node_in_group("surface_details")
		if not piece.required_instance_id.is_empty() and plants != null and not bool(plants.get_change(piece.required_instance_id).get("packed", false)):
			status = "Awaiting uprooting"
		elif piece.has_lease(): status = "Worker delivery / planting"
		rows[0] = ["Status", status]
		tone = "waiting"
		rows.append(["Planting", "%d%%" % floori(piece.progress / float(piece.def.planting_seconds) * 100)])
		return _compact({"title":piece.display_name(), "rows":rows,
			"details":"Uses one cutting to grow a young shrub. Cancelling before completion keeps the cutting intact." if cutting else "The existing plant keeps its seasonal state. Cancelling after uprooting leaves the whole plant available for storage or another placement.",
			"actions":[{"id":"cancel","text":"Cancel planting"}]}, piece, in_use, tone)
	return _compact({"title": piece.display_name(), "rows": rows, "details": details, "actions": actions}, piece, in_use, tone)


## The compact panel's fields (doc 260): the piece's picture, its appeal on the badge and
## one status line. A waiting or blocked Status row (`tone`, "" when it is neither) wins over
## the in-use line.
func _compact(data: Dictionary, piece, in_use: Dictionary, tone: String) -> Dictionary:
	data.family = "settlement"
	data.picture = Pictures.furniture(String(piece.furniture_key))
	if piece.def.has("appeal"):
		var material: String = piece.material_id
		if piece is FurnitureGhostComponent and not piece.required_material_id.is_empty(): material = piece.required_material_id
		data.badge = CraftMaterials.appeal_badge(piece.def, material)
	# A piece's quality colours its picture tile, as it does everywhere (doc 23, "A tier's tile").
	var quality_tile := ItemQuality.tile(ItemQuality.tier_of(String(piece.material_id)))
	if quality_tile.a > 0.0: data.tile = quality_tile
	if not tone.is_empty(): data.status = {"text": String(data.rows[0][1]), "tone": tone}
	elif not in_use.is_empty(): data.status = in_use
	return data


func perform_explorer_action(object_id: Variant, action_id: String) -> void:
	var piece = explorer_piece(object_id)
	if piece == null:
		return
	if piece is FurnitureGhostComponent:
		if action_id == "cancel":
			controller.cancel_ghost(piece.ghost_id)
		elif action_id == "build":
			controller.dev_instant_build(piece.ghost_id)
	elif action_id == "craft" and not piece.flagged_uninstall:
		# Crafting opens at the first recipe made here, on its career's page, listing only what is
		# made here: the fish rack shows dried fish, not the page's dried mushrooms (owner, 2026-11-24).
		var made_here: Array = ContentRegistry.recipes_at(piece.furniture_key)
		var dock_ui: Node = controller.get_dock_ui()
		if dock_ui != null and not made_here.is_empty(): dock_ui.open_crafting(String(made_here[0].id), "", piece.furniture_key)
	elif action_id == "storage" and piece.storage != null:
		controller.get_furniture_storage().open_window(piece)
	elif action_id == "fire_choice":
		controller.get_fires().set_choice(piece, not piece.fire_choice)
	elif action_id.begins_with("assign_bed:"):
		controller.assign_bed(piece.installed_id,int(action_id.get_slice(":",1)))
	elif action_id == "move":
		controller.begin_furniture_move(piece.installed_id)
	elif action_id in ["uninstall","cancel_move"]:
		controller.toggle_uninstall(piece)
	elif action_id == "remove":
		controller.dev_remove_installed(piece.installed_id)


func _explorer_item_name(item_key: String) -> String:
	var drop_manager = controller.get_drop_manager()
	if is_instance_valid(drop_manager):
		var definition: Dictionary = drop_manager.get_item_def(item_key)
		if definition.has("display_name"):
			return String(definition["display_name"])
	return item_key.get_slice(":", item_key.get_slice_count(":") - 1).capitalize()
