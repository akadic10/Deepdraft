extends SceneTree

## The right drag's two settings (doc 21, "Controls"; Settings' Controls tab): which way it
## turns and tilts the view, and how fast, are the player's choices.
## - Invert right drag, Off, is the game's own way: dragging right turns the view clockwise,
##   and dragging down lowers the camera toward the horizon. Turn, Tilt and Both send that
##   part of the drag the other way, and only that part.
## - Right drag speed is a share of the game's own speed: the same drag turns and tilts that
##   share as far, whichever way it goes. It moves in steps of 5% from 10% to 200%.
## - The camera reads both on every drag, so they change a drag already in hand.
## - Both are kept for the next run, fall back to Off and 100% when malformed, and Restore
##   defaults on Controls puts those back without touching Video's settings.
## The right button and the drag go through real input. The choices go to a test file.
const PREFS := "user://camera_right_drag_test.cfg"
const PITCH := -40.0             # a tilt with room to move both ways
const DRAG := Vector2(20, 10)    # right and down, past the dead zone

var failures: Array[String] = []
var video
var rig


func _init() -> void: _run.call_deferred()


func _run() -> void:
	create_timer(60).timeout.connect(func(): push_error("Camera right drag timed out"); quit(1))
	for id: String in ["SaveManager", "WorldClock", "RoomManager", "TaskManager", "StockpileManager", "WaterManager", "AmbientAudio"]:
		root.get_node(id).set_process(false)
	video = root.get_node("VideoSettings")
	video._preferences_path = PREFS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFS))
	video.reload_preferences()
	_flat_ground()
	root.size = Vector2i(1280, 720)
	var scene := Node3D.new()
	root.add_child(scene)
	current_scene = scene
	rig = load("res://scripts/systems/Camera.gd").new()
	scene.add_child(rig)
	await process_frame
	rig.focus_world_position(Vector3(100.5, 21, 100.5), 40.0)
	await create_timer(.5).timeout
	_point_at(root.get_visible_rect().size * .5)

	_expect(video.value("invert_orbit") == "off" and video.section_of("invert_orbit") == "controls",
		"Invert right drag starts Off, on the Controls tab (got %s)" % [video.value("invert_orbit")])
	var step: Vector2 = DRAG * float(rig._rot_speed)
	var expected := {"off": Vector2(-step.x, step.y), "turn": Vector2(step.x, step.y), "tilt": Vector2(-step.x, -step.y),
		"both": Vector2(step.x, -step.y)}
	for choice: String in expected:
		video.set_value("invert_orbit", choice)
		var moved := _drag([DRAG])
		_expect(video.value("invert_orbit") == choice and moved.is_equal_approx(expected[choice]),
			"%s turns the view %.1f° and tilts it %.1f° for a drag right and down (got %s)" % [choice, expected[choice].x, expected[choice].y, moved])
	# The camera reads the choice on every drag: changed mid-drag, the same motion goes back.
	video.set_value("invert_orbit", "off")
	var undone := _drag([DRAG, "both", DRAG])
	_expect(undone.is_zero_approx(), "a choice changed mid-drag applies to the drag in hand (got %s)" % undone)

	# Right drag speed: the same drag goes that share as far, whichever way it goes.
	_expect(video.value("orbit_speed") is float and is_equal_approx(video.value("orbit_speed"), 1.0) and video.section_of("orbit_speed") == "controls",
		"Right drag speed starts at 100%%, on the Controls tab (got %s)" % [video.value("orbit_speed")])
	for entry: Array in [["off", 0.5], ["off", 2.0], ["off", 0.1], ["both", 0.5], ["turn", 1.5]]:
		video.set_value("invert_orbit", entry[0])
		video.set_value("orbit_speed", entry[1])
		var moved := _drag([DRAG])
		var wanted: Vector2 = expected[entry[0]] * float(entry[1])
		_expect(moved.is_equal_approx(wanted), "at %d%% with Invert %s, the drag turns %.1f° and tilts %.1f° (got %s)" % [roundi(entry[1] * 100.0), entry[0], wanted.x, wanted.y, moved])
	video.set_value("invert_orbit", "off")
	video.set_value("orbit_speed", 1.0)
	var slowed := _drag([DRAG, 0.5, DRAG])
	_expect(slowed.is_equal_approx(expected.off * 1.5), "a speed changed mid-drag applies to the drag in hand (got %s)" % slowed)
	for entry: Array in [[0.52, 0.5], [0.58, 0.6], [0.01, 0.1], [5.0, 2.0], [-1.0, 0.1]]:
		video.set_value("orbit_speed", entry[0])
		_expect(is_equal_approx(video.value("orbit_speed"), entry[1]), "a speed of %s is kept as %d%%: steps of 5%% from 10%% to 200%% (got %s)" % [entry[0], roundi(entry[1] * 100.0), video.value("orbit_speed")])

	# Kept for the next run; Restore defaults on Controls puts Off and 100% back and leaves Video's.
	video.set_value("shadows", "low")
	video.set_value("invert_orbit", "tilt")
	video.set_value("orbit_speed", 0.5)
	video.save_preferences()
	video.restore_defaults("controls")
	_expect(video.value("invert_orbit") == "off" and is_equal_approx(video.value("orbit_speed"), 1.0) and video.value("shadows") == "low",
		"Restore defaults on Controls puts Off and 100% back and leaves the video settings")
	video.set_value("invert_orbit", "turn")
	video.set_value("orbit_speed", 1.5)
	video.restore_defaults("video")
	_expect(video.value("invert_orbit") == "turn" and is_equal_approx(video.value("orbit_speed"), 1.5) and video.value("shadows") == "high",
		"Restore defaults on Video leaves the right drag's settings")
	video.reload_preferences()
	_expect(video.value("invert_orbit") == "tilt" and is_equal_approx(video.value("orbit_speed"), 0.5),
		"both are kept for the next run (got %s, %s)" % [video.value("invert_orbit"), video.value("orbit_speed")])
	for bad: Variant in ["sideways", true, 3]:
		var prefs := ConfigFile.new()
		prefs.set_value("video", "invert_orbit", bad)
		prefs.save(PREFS)
		video.reload_preferences()
		_expect(video.value("invert_orbit") is String and video.value("invert_orbit") == "off", "a malformed choice (%s) falls back to Off" % [bad])
		video.set_value("invert_orbit", bad)
		_expect(video.value("invert_orbit") is String and video.value("invert_orbit") == "off", "a choice that is not offered (%s) is refused" % [bad])
	for bad: Variant in ["fast", true, NAN]:
		var prefs := ConfigFile.new()
		prefs.set_value("video", "orbit_speed", bad)
		prefs.save(PREFS)
		video.reload_preferences()
		_expect(video.value("orbit_speed") is float and is_equal_approx(video.value("orbit_speed"), 1.0), "a malformed speed (%s) falls back to 100%%" % [bad])

	video.restore_defaults()
	video.save_preferences()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFS))
	for failure: String in failures: push_error(failure)
	print("CAMERA_RIGHT_DRAG_OK" if failures.is_empty() else "CAMERA_RIGHT_DRAG_FAIL")
	quit(0 if failures.is_empty() else 1)


## Open, level ground for the orbit to pivot on.
func _flat_ground() -> void:
	var world = root.get_node("WorldData")
	var generator = root.get_node("WorldGenerator")
	generator.heightmap.resize(world.WORLD_SIZE_X * world.WORLD_SIZE_Z)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(world.WORLD_SIZE_X * world.WORLD_SIZE_Z)
	generator.waterline_map.fill(-1)
	generator._maps_ready = true
	generator._cache_block_ids()
	generator._build_noise_instances()


## Holds the right button and drags through `steps` from a level start: a Vector2 is a motion
## of the mouse; a String is an Invert choice and a float a speed, made with the button still
## down. Returns how far the view turned and tilted, in degrees.
func _drag(steps: Array) -> Vector2:
	rig._orbit_y = 0.0
	rig._pitch = PITCH
	_button(MOUSE_BUTTON_RIGHT, true)
	for step: Variant in steps:
		if step is String or step is float:
			video.set_value("invert_orbit" if step is String else "orbit_speed", step)
			continue
		var motion := InputEventMouseMotion.new()
		motion.position = root.get_mouse_position()
		motion.relative = step
		root.push_input(motion, true)
	_expect(rig._orbit_active, "the right drag turns the view once past the dead zone")
	_button(MOUSE_BUTTON_RIGHT, false)
	return Vector2(rig._orbit_y, rig._pitch - PITCH)


## Moves the pointer the way the OS does: a headless run reads the viewport's mouse
## position from Input.
func _point_at(screen: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = screen
	motion.global_position = screen
	Input.parse_input_event(motion)
	Input.flush_buffered_events()


func _button(index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.position = root.get_mouse_position()
	event.global_position = event.position
	root.push_input(event, true)


func _expect(ok: bool, message: String) -> void:
	if not ok: failures.append(message)
