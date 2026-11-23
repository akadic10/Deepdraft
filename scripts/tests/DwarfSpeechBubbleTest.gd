extends "res://scripts/tests/HaulingAnimationTest.gd"

## The speech bubble over a dwarf's head (DwarfIndicators; doc 41, "Company"). It shows for a dwarf
## with something to say, with its picture and in its tone; swells at each new thing said and at
## no other time; fades when the dwarf falls silent; shows its dots when it has no picture; stands
## clear of a need badge; has a picture for every weather; and goes with a dwarf that is hidden or
## has left.
## godot --headless --path . --script res://scripts/tests/DwarfSpeechBubbleTest.gd
const PICK := "res://assets/ui/icons/mine.png"
const RAIN := "res://assets/ui/icons/weather_rain.png"
const STEP := 0.05

## Stands in for the DwarfDirector: the layer asks it only for the roster. (Untyped: a test's
## main script compiles before the autoloads exist, so it never names the dwarf's class.)
class Roster extends Node:
	var agents: Array = []
	func get_roster() -> Array: return agents

var layer: CanvasLayer
var roster: Roster
var theme   # UITheme, loaded at run time: a test's main script compiles before the autoloads exist
var config: Dictionary
var said := {}   # dwarf id -> what the test has it saying


func _run() -> void:
	create_timer(60).timeout.connect(func(): push_error("Speech bubble test timed out"); quit(1))
	await _setup_fixture()
	theme = load("res://scripts/ui/UITheme.gd")
	config = root.get_node("UIRegistry").get_dwarf_indicators()
	root.size = Vector2i(1920, 1080)   # the screen's scale is 1 here
	camera = Camera3D.new()
	scene.add_child(camera)
	camera.current = true
	camera.position = worker.position + Vector3(0, 9, 12)
	camera.look_at(worker.position + Vector3.UP * 2)
	roster = Roster.new()
	scene.add_child(roster)
	roster.agents.assign([worker])
	layer = load("res://scripts/ui/DwarfIndicators.gd").new()
	scene.add_child(layer)
	layer.set_process(false)   # the test steps it
	layer._director = roster
	layer.speech_source = func(agent: Node) -> Dictionary: return said.get(agent.dwarf_id, {})
	await process_frame

	_step(4)
	_expect(layer._entries.is_empty() and layer.get_child_count() == 0, "a silent dwarf with no concern has no marks")

	# Something to say: the bubble, its picture, its place over the head.
	said[worker.dwarf_id] = {"turn": 1, "picture": PICK, "tone": "plain"}
	_step(1)
	var entry: Dictionary = layer._entries.get(worker.get_instance_id(), {})
	_expect(not entry.is_empty(), "a dwarf with something to say gets a bubble")
	if entry.is_empty():
		_finish()
		return
	var bubble: Control = entry.bubble
	_expect(bubble.visible and bubble.scale.x > 1.0 and bubble.modulate.a < 1.0, "the bubble fades in and swells as it appears")
	_step(8)
	_expect(bubble.visible and is_equal_approx(bubble.scale.x, 1.0) and is_equal_approx(bubble.modulate.a, 1.0), "it settles at its own size, fully shown")
	_expect(_shows(entry, PICK), "the bubble holds the picture it was given")
	var shown: AtlasTexture = entry.said_picture.texture
	var whole: Vector2 = load(PICK).get_size()
	_expect(shown.region.size.x < whole.x and shown.region.size.y < whole.y and Rect2(Vector2.ZERO, whole).encloses(shown.region),
		"cut down to what is drawn in it, so a small good fills the bubble")
	_expect(entry.body.get_theme_stylebox("panel") == theme.bubble_style("plain", 2) and entry.tail.texture == theme.bubble_tail("plain", 2),
		"a plain bubble wears the plain slab and tail, two pixels a cell at 1080 lines")
	var side := float(config.bubble.picture_pixels)
	_expect(is_equal_approx(entry.said_picture.size.x, side) and is_equal_approx(entry.said_picture.size.y, side), "the picture has its side from the data")
	var head := _head_top()
	var gap := float(config.gap_pixels)
	_expect(absf(_foot(bubble).x - head.x) <= 1.0 and absf(_foot(bubble).y - (head.y - gap)) <= 1.0, "the tail's point stands over the middle of the head, a gap above it")
	_expect(Rect2(Vector2.ZERO, Vector2(root.size)).encloses(Rect2(bubble.position, bubble.size)), "the bubble is on the screen")
	_expect(entry.tail.position.y + entry.tail.size.y == bubble.size.y and entry.tail.position.y == entry.body.size.y - 2.0,
		"the tail hangs from the body's bottom edge, one cell over it")
	for control: Control in [bubble, entry.body, entry.said_picture, entry.tail, entry.icon]:
		_expect(control.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the marks let the mouse through: " + control.get_class())

	# The same thing said again is no news; a new thing pops, with its picture and tone.
	_step(10)
	_expect(is_equal_approx(bubble.scale.x, 1.0), "a bubble does not swell again while the same thing is said")
	said[worker.dwarf_id] = {"turn": 2, "picture": RAIN, "tone": "glad"}
	_step(2)
	_expect(bubble.scale.x > 1.0 and _shows(entry, RAIN), "a new thing said swells the bubble and changes its picture")
	_expect(entry.body.get_theme_stylebox("panel") == theme.bubble_style("glad", 2) and entry.tail.texture == theme.bubble_tail("glad", 2), "and it takes the new tone")
	_step(8)
	_expect(is_equal_approx(bubble.scale.x, 1.0), "the swell ends")
	said[worker.dwarf_id] = {"turn": 3, "picture": PICK, "tone": "sour"}
	_step(1)
	_expect(entry.body.get_theme_stylebox("panel") == theme.bubble_style("sour", 2), "a sour bubble wears the sour slab")
	_expect(theme.bubble_style("sour", 2) != theme.bubble_style("plain", 2) and theme.bubble_style("glad", 2) != theme.bubble_style("plain", 2)
		and theme.bubble_style("gruff", 2) != null, "each tone has its own slab, and an unknown tone still has one")

	# No picture, or a picture that is not there: the dots, never a failure.
	said[worker.dwarf_id] = {"turn": 4, "picture": "", "tone": "plain"}
	_step(1)
	_expect(bubble.visible and entry.said_picture.texture == theme.bubble_dots(), "a bubble with no picture shows its dots")
	said[worker.dwarf_id] = {"turn": 5, "picture": "res://assets/ui/icons/no_such_picture.png", "tone": "plain"}
	_step(1)
	_expect(bubble.visible and entry.said_picture.texture == theme.bubble_dots(), "a picture that is missing shows the dots too")
	said[worker.dwarf_id] = {"turn": 6}
	_step(1)
	_expect(bubble.visible and entry.said_picture.texture == theme.bubble_dots() and entry.tone == "plain", "a bare turn is a plain bubble with its dots")

	# Silence: the bubble fades with the last picture still in it, then is gone.
	said[worker.dwarf_id] = {"turn": 7, "picture": PICK, "tone": "plain"}
	_step(8)
	said.erase(worker.dwarf_id)
	_step(2)
	_expect(bubble.visible and bubble.modulate.a < 1.0 and _shows(entry, PICK), "a dwarf that falls silent lets its bubble fade, picture and all")
	_step(6)
	_expect(not bubble.visible, "and the bubble is gone")
	said[worker.dwarf_id] = {"turn": 7, "picture": RAIN, "tone": "plain"}
	_step(1)
	_expect(bubble.visible and bubble.scale.x > 1.0 and _shows(entry, RAIN), "after a silence even the same turn number is a new thing said")
	_step(8)

	# A concern as well: the badge keeps its place and the bubble stands clear above it.
	worker.sleep = 0.05
	layer.refresh()
	_step(8)
	var icon: PanelContainer = entry.icon
	_expect(icon.visible and bubble.visible, "an exhausted dwarf with something to say shows its badge and its bubble")
	head = _head_top()
	_expect(absf(icon.position.y + icon.size.y - (head.y - gap)) <= 1.0, "the badge keeps its place over the head")
	_expect(not Rect2(bubble.position, bubble.size).intersects(icon.get_rect()) and _foot(bubble).y <= icon.position.y - gap + 1.0
		and absf(_foot(bubble).x - (icon.position.x + icon.size.x * .5)) <= 1.0, "the bubble stands a gap above the badge, over its middle")
	worker.sleep = 1.0
	layer.refresh()
	_step(8)
	_expect(not icon.visible and absf(_foot(bubble).y - (head.y - gap)) <= 1.0, "when the concern passes the bubble comes back down to the head")

	# A taller screen: the marks grow, the bubble's cells by a whole step.
	root.size = Vector2i(3840, 2160)
	await process_frame
	_step(2)
	_expect(entry.body.get_theme_stylebox("panel") == theme.bubble_style("plain", 4) and is_equal_approx(entry.said_picture.size.x, side * 2.0),
		"at 2160 lines the picture is twice the size and a cell four pixels")
	root.size = Vector2i(1920, 1080)
	await process_frame
	_step(2)

	# One picture for each weather the game has, named by the last part of its id.
	var turn := 100
	for id: String in root.get_node("WeatherManager")._ordered_ids:
		var path := "res://assets/ui/icons/weather_%s.png" % id.get_slice(":", id.get_slice_count(":") - 1)
		_expect(ResourceLoader.exists(path) and load(path) is Texture2D, "the weather %s has its picture for a bubble" % id)
		turn += 1
		said[worker.dwarf_id] = {"turn": turn, "picture": path, "tone": "plain"}
		_step(1)
		_expect(_shows(entry, path), "and a bubble shows it: " + id)
	said[worker.dwarf_id] = {"turn": 200, "picture": PICK, "tone": "plain"}
	_step(8)

	# Hidden, or behind the camera: nothing shows. Gone from the roster: nothing is kept.
	worker.visible = false
	_step(1)
	_expect(not bubble.visible, "a dwarf the slice hides shows no bubble")
	worker.visible = true
	_step(1)
	_expect(bubble.visible, "and shows it again when it is back")
	camera.look_at(camera.position + (camera.position - worker.position))
	_step(1)
	_expect(not bubble.visible, "a dwarf behind the camera shows no bubble")
	camera.look_at(worker.position + Vector3.UP * 2)
	layer.visible = false
	layer._process(STEP)
	layer.visible = true
	_step(1)
	_expect(bubble.visible, "a layer hidden and shown again draws its bubbles again")
	roster.agents.clear()
	layer.refresh()
	_expect(layer._entries.is_empty(), "a dwarf that leaves the roster keeps no marks")
	await process_frame
	_expect(layer.get_child_count() == 0, "and its badge and bubble are freed")
	_finish()


## The layer's own frames, in steps the test chooses.
func _step(count: int) -> void:
	for i in range(count): layer._process(STEP)


## Where the layer finds the top of the worker's head on the screen.
func _head_top() -> Vector2:
	var picking = load("res://scripts/components/ObjectPicking.gd")
	var bounds: AABB = picking.visible_world_bounds(worker.get_head())
	var center := bounds.get_center()
	return camera.unproject_position(Vector3(center.x, bounds.end.y, center.z))


## Whether a dwarf's bubble shows the picture at `path` (the layer cuts it down to what is drawn).
func _shows(entry: Dictionary, path: String) -> bool:
	var shown := entry.said_picture.texture as AtlasTexture
	return shown != null and shown.atlas == load(path)


## The point of a bubble's tail: the middle of its bottom edge.
func _foot(bubble: Control) -> Vector2:
	return bubble.position + Vector2(bubble.size.x * .5, bubble.size.y)


func _finish() -> void:
	for failure in failures: push_error(failure)
	print("DWARF_SPEECH_BUBBLE_OK: picture, tones, swell, fade, dots, badge, screen scale, weather pictures, hidden and departed dwarves" if failures.is_empty() else "DWARF_SPEECH_BUBBLE_FAIL")
	quit(0 if failures.is_empty() else 1)
