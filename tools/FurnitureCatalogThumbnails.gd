extends SceneTree

## Offline transparent thumbnails from the actual placed-form models. The
## registry owns JSON reading; generated PNGs are the only assets written.
const Pictures = preload("res://scripts/components/Pictures.gd")
const FedFire = preload("res://scripts/components/FedFire.gd")

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	root.get_node("SaveManager").set_process(false)
	root.get_node("WorldClock").set_paused(true)
	root.get_node("RoomManager").set_process(false)
	var registry = load("res://scripts/systems/FurniturePlacementController.gd").new()
	var only := ""
	var output_directory := Pictures.FURNITURE
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="): only = arg.trim_prefix("--only=")
		if arg.begins_with("--out="): output_directory = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory))
	var count := 0
	for definition: Dictionary in registry.get_defs().values():
		if not only.is_empty() and not Pictures.last_part(String(definition.furniture_key)) in only.split(","): continue
		count += 1
		var viewport := SubViewport.new()
		viewport.size = Vector2i(216, 180)
		viewport.transparent_bg = true
		viewport.own_world_3d = true
		viewport.msaa_3d = Viewport.MSAA_4X
		root.add_child(viewport)
		var scene := Node3D.new()
		viewport.add_child(scene)
		var environment := WorldEnvironment.new()
		environment.environment = Environment.new()
		environment.environment.background_mode = Environment.BG_COLOR
		environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.environment.ambient_light_color = Color("d9e4da")
		environment.environment.ambient_light_energy = .65
		scene.add_child(environment)
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-52, -32, 0)
		light.light_color = Color("ffe4bb")
		light.light_energy = 1.2
		scene.add_child(light)
		var model: Node3D = load(String(definition.model)).instantiate()
		# A fed fire holds no wood of its own (docs 279, 34): its picture burns a pine log, as when
		# lit, and a kept fire's also shows the logs that wait beside it.
		var fire: Dictionary = FedFire.of(definition)
		if not fire.is_empty():
			var at: Array = fire.log_position
			var logs: Array = [[at[0], at[1], at[2], fire.log_yaw_degrees, fire.log_scale]]
			for spot: Array in fire.get("waiting", []): logs.append([spot[0], spot[1], spot[2], spot[3], fire.get("waiting_scale", 1.0)])
			var log_scene: PackedScene = load(String(root.get_node("ContentRegistry").items["base:item:pine_log"].model))
			for spot: Array in logs:
				var wood: Node3D = log_scene.instantiate()
				wood.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(spot[3]))).scaled(Vector3.ONE * float(spot[4])), Vector3(spot[0], spot[1], spot[2]))
				model.add_child(wood)
		preload("res://scripts/components/VoxelShadowSetup.gd").set_casting(model, false)
		scene.add_child(model)
		var bounds := AABB()
		var first := true
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 1
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		for mesh: MeshInstance3D in preload("res://scripts/components/VoxelShadowSetup.gd").visual_meshes(model):
			mesh.material_override = material
			var box: AABB = model.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
		model.position = -bounds.get_center()
		var camera := Camera3D.new()
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		scene.add_child(camera)
		camera.position = Vector3(10, 8, 12)
		camera.look_at(Vector3.ZERO)
		var projected := Vector2.ZERO
		for corner in range(8):
			var local: Vector3 = camera.basis.inverse() * (bounds.get_endpoint(corner) - bounds.get_center())
			projected.x = maxf(projected.x, absf(local.x) * 2)
			projected.y = maxf(projected.y, absf(local.y) * 2)
		camera.size = maxf(projected.y, projected.x / 1.2) * 1.18
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for frame in range(4): await process_frame
		await RenderingServer.frame_post_draw
		var output := output_directory.path_join(Pictures.file_name(String(definition.furniture_key)))
		var result := viewport.get_texture().get_image().save_png(ProjectSettings.globalize_path(output))
		if result != OK: push_error("Could not save " + output); quit(1); return
		viewport.queue_free()
	registry.free()
	print("FURNITURE_THUMBNAILS_OK: %d placed-form models" % count)
	quit()
