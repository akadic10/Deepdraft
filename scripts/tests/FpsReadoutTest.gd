extends SceneTree

## The DEV frame rate (doc 23, "The frame rate"), on the real dock with DEV tools on:
## - it stands on the toast layer, over the windows, in the bottom right corner: in the strip under
##   the dock, at the Sky Dial's right edge, inside the screen and clear of the dock at four sizes;
## - it shows the frames the engine counts, as "60 fps", and is as wide as its words, from the right;
## - a click on it reaches the world.
## The world with DEV tools off has none: DevToolsSwitchTest.
const SIZES: Array[Vector2i] = [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440)]
var failures: Array[String] = []


class WorldInputProbe extends Node:
	var clicks := 0
	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT: clicks += 1


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(60).timeout.connect(func(): push_error("FpsReadoutTest timed out"); quit(1))
	await process_frame
	root.get_node("SaveManager").set_process(false)
	root.get_node("TaskManager").set_process(false)
	_expect(root.get_node("UIRegistry").dev_tools_enabled, "DEV tools are on in the project")
	root.size = SIZES[1]
	var scene := Node3D.new()
	root.add_child(scene)
	current_scene = scene
	var manager: Node = load("res://scripts/ui/UIWindowManager.gd").new()
	manager.name = "Windows"
	scene.add_child(manager)
	manager._layout_loaded = false
	manager._layout.clear()
	scene.add_child(load("res://scripts/systems/ItemDropManager.gd").new())
	var dock: Node = load("res://scripts/ui/DockUI.gd").new()
	dock.name = "Dock"
	dock.window_manager_path = NodePath("../Windows")
	scene.add_child(dock)
	var world := WorldInputProbe.new()
	scene.add_child(world)
	await _settle()

	var readout: Label = dock.find_child("FpsReadout", true, false)
	_expect(readout != null, "the dock has the frame rate readout")
	if readout != null:
		_expect(readout.get_parent().get_parent() == dock._toast_layer and dock._toast_layer.layer > manager.layer,
			"it is on the toast layer, over the windows")
		await _check_place(dock, readout)
		await _check_words(readout)
		await _check_click(readout, world)
	root.remove_child(scene)
	scene.free()
	for failure in failures: push_error(failure)
	print("FPS_READOUT_OK" if failures.is_empty() else "FPS_READOUT_FAIL")
	quit(0 if failures.is_empty() else 1)


## The strip under the dock, at the Sky Dial's right edge, at each screen size.
func _check_place(dock: Node, readout: Label) -> void:
	for size: Vector2i in SIZES:
		root.size = size
		await _settle()
		var screen := Rect2(Vector2.ZERO, root.get_visible_rect().size)
		var rect := readout.get_global_rect()
		var dock_rect: Rect2 = dock._dock_panel.get_global_rect()
		var at := "%d x %d: readout %s, dock %s" % [size.x, size.y, rect, dock_rect]
		_expect(Vector2i(screen.size) == size and screen.encloses(rect), "inside the screen at " + at)
		_expect(rect.position.y >= dock_rect.end.y and not rect.intersects(dock_rect), "in the strip under the dock at " + at)
		_expect(is_equal_approx(rect.end.x, dock._sky_dial.get_global_rect().end.x), "at the Sky Dial's right edge at " + at)
		_expect(rect.size.y >= readout.get_minimum_size().y, "the strip is tall enough for its words at " + at)


## The engine's count, and a width that follows the words from the right.
func _check_words(readout: Label) -> void:
	readout._process(0.0)
	_expect(readout.text == "%d fps" % roundi(Engine.get_frames_per_second()), "it shows the engine's count: '%s'" % readout.text)
	readout.set_process(false)
	var right := readout.get_global_rect().end.x
	var widths := {}
	for rate: int in [7, 60, 144]:
		readout.show_rate(rate)
		await _settle()
		widths[rate] = readout.size.x
		_expect(readout.text == "%d fps" % rate and is_equal_approx(readout.get_global_rect().end.x, right)
			and is_equal_approx(readout.size.x, readout.get_minimum_size().x), "%d: '%s', as wide as its words, from the right" % [rate, readout.text])
	_expect(widths[7] < widths[60] and widths[60] < widths[144], "more figures make it wider: %s" % [widths])
	readout.show_rate(8)
	await _settle()
	_expect(is_equal_approx(readout.size.x, widths[7]), "figures share one width, so 7 and 8 take the same room")
	readout.set_process(true)


func _check_click(readout: Label, world: WorldInputProbe) -> void:
	_expect(readout.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the mouse passes through it")
	var at := readout.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = at
	root.push_input(move, true)
	for pressed in [true, false]:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = pressed
		press.position = at
		root.push_input(press, true)
	await _settle()
	_expect(world.clicks == 1, "a click on it reaches the world: %d" % world.clicks)


func _settle() -> void:
	for i in range(4): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
