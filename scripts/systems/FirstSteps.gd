extends Node

## First steps (doc 319): a short list of what a new colony does first, ticked off by what the colony
## has, and a ring on the dock round the next button to press, so a player who has never seen the
## game knows what to do and where to click, and is left alone once they do.
##
## - The steps are data (`data/guide/first_steps.json`): each is done when the colony has what its
##   `done_when` names (FirstStepRules, answered by GuideFacts), never when a button is pressed, so
##   a step done early ticks itself and nothing can lock. A tick is kept for the colony in
##   `user://first_steps.cfg`, under its name, founding day and world seed, so a colony loaded
##   again does not start over and another colony never inherits it. Saves hold nothing.
## - It shows only in a new colony: for `max_age_days` after the founding, until the steps are done,
##   and while the Interface setting "First steps" is on. Finishing the last step, or hiding the
##   card, turns the setting off for later colonies; Settings turns it on again.
## - A new world starts the flag tool by itself, so the first click is the flag.
## - A step done is a line in the colony's events, said by one of the dwarves.
## - The card (FirstStepsCard) and the ring (GuideRing) live on a layer of their own (21).
## The scene gives it the dock, the camera and the two systems Show me looks in.

const STEPS_GROUP := "first_steps"
const DATA_PATH := "res://data/guide/first_steps.json"
const PROGRESS_PATH := "user://first_steps.cfg"
const LAYER := 21            # above the dock (20), under the windows (22): the layer plan in doc 24
const AIM_SECONDS := 0.1
const QUIET_TICKS := 3       # a world has been still this many ticks before the flag tool starts
const NOWHERE := Vector3i(-1, -1, -1)
const Rules = preload("res://scripts/components/FirstStepRules.gd")
const Facts = preload("res://scripts/components/GuideFacts.gd")
const Point = preload("res://scripts/components/GuidePoint.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const JsonData = preload("res://scripts/registries/JsonData.gd")
const Card = preload("res://scripts/ui/FirstStepsCard.gd")
const Ring = preload("res://scripts/ui/GuideRing.gd")

@export var dock_ui_path: NodePath
@export var camera_path: NodePath
@export var flora_path: NodePath
@export var details_path: NodePath

var _steps: Array = []
var _words := {}
var _settings := {}
var _done := {}               # step id -> true: what this colony has done
var _colony := ""             # whose progress it is: the settlement's name and founding day
var _primed := false          # the first reading of a colony is its past, not news
var _active := false
var _folded := false
var _closing := -1            # ticks left before a finished card goes away; -1 until the last step
var _quiet := 0
var _flag_offered := false
var _point := {}
var _view := {}
var _aim_left := 0.0
var _facts: Facts
var _dock: DockUI
var _card: Card
var _ring: Ring


func _ready() -> void:
	add_to_group(STEPS_GROUP)
	var data := JsonData.read_dict(DATA_PATH)
	_steps = data.get("steps", [])
	_words = data.get("words", {})
	_settings = data.get("settings", {})
	for problem in Rules.problems(_steps): push_error("FirstSteps: " + problem)
	_facts = Facts.new(get_tree())
	_dock = get_node_or_null(dock_ui_path) as DockUI
	var layer := CanvasLayer.new()
	layer.name = "FirstStepsLayer"
	layer.layer = LAYER
	add_child(layer)
	_card = Card.new()
	layer.add_child(_card)
	_ring = Ring.new()
	layer.add_child(_ring)
	_card.show_me_requested.connect(show_me)
	_card.fold_requested.connect(_fold)
	_card.hide_requested.connect(hide_steps)
	VideoSettings.preferences_changed.connect(_tick)
	var timer := Timer.new()
	timer.wait_time = float(_settings.check_seconds)
	timer.timeout.connect(_tick)
	add_child(timer)
	timer.start()
	_tick.call_deferred()


func _process(delta: float) -> void:
	_aim_left -= delta
	if _aim_left > 0.0: return
	_aim_left = AIM_SECONDS
	_aim_ring()


## The first steps of the scene, or null (a tip is quiet while they show).
static func find(tree: SceneTree) -> Node:
	return tree.get_first_node_in_group(STEPS_GROUP)


## Whether the card is on show.
func is_active() -> bool:
	return _active


## The view the card was last given: its words, its steps and what the first not done asks.
func view() -> Dictionary:
	return _view


## The ids of the steps this colony has done.
func done_ids() -> Array:
	return _done.keys()


## The card's ✕: the steps are hidden for this and later colonies, and Settings brings them back.
func hide_steps() -> void:
	VideoSettings.set_value("first_steps", "off")
	if _dock != null: _dock.show_persistence_status(String(_words.hidden))


## Show me: the camera goes to what the step asks for (a tree, a boulder, the camp).
func show_me() -> void:
	var current := Rules.current_index(_steps, _done)
	if current < 0: return
	var cell := _where(String(_steps[current].get("show", "")))
	var rig := get_node_or_null(camera_path) as Camera
	if cell != NOWHERE and rig != null: rig.locate_position(Vector3(cell) + Vector3(0.5, 0.0, 0.5))


func _fold() -> void:
	_folded = not _folded
	_tick()


## One look at the colony, once a second and whenever a setting changes.
func _tick() -> void:
	var flag := get_tree().get_first_node_in_group("settlement") as FlagPlacementController
	if flag == null or SaveManager.is_loading(): return
	var founded := flag.is_founded()
	var age := WorldClock.elapsed_days() - float(flag.founded_day) if founded else 0.0
	_active = VideoSettings.value("first_steps") == "on" and age < float(_settings.max_age_days)
	if founded and _colony.is_empty():
		_colony = "%s@%d@%d" % [flag.settlement_name, flag.founded_day, WorldGenerator.world_seed]
		_load_progress()
	if founded and _flag_offered and flag.is_active(): flag.deactivate()
	if not _active:
		_publish({})
		return
	if not founded: _offer_flag(flag)
	_facts.begin_tick()
	var news: Array[String] = []
	for step: Dictionary in _steps:
		var id := String(step.id)
		if not _done.has(id) and Rules.is_done(step, _facts.value):
			_done[id] = true
			news.append(id)
	if not news.is_empty(): _save_progress()
	if _primed:
		for id in news: _praise(id)
	var current := Rules.current_index(_steps, _done)
	if current < 0 and _closing < 0:
		if not (_primed and not news.is_empty()):
			_active = false   # already done when first seen: nothing to show
			_publish({})
			return
		_closing = int(_settings.finished_ticks)
		_speak("first_steps_done", "")
	elif _closing == 0:
		_closing = -1
		VideoSettings.set_value("first_steps", "off")   # the tick this calls publishes the empty card
		return
	elif _closing > 0:
		_closing -= 1
	_primed = true
	_point = Rules.point(_steps[current], _facts.value) if current >= 0 else {}
	_publish(_build_view(current))


func _publish(view: Dictionary) -> void:
	if view != _view:
		_view = view
		_card.show_view(view)
	_aim_ring()


## The ring goes round the button the current step points at, unless it is already pressed.
func _aim_ring() -> void:
	_ring.aim(_dock, _point if _active else {})


func _build_view(current: int) -> Dictionary:
	var rows: Array = []
	var done := 0
	for index in _steps.size():
		var step: Dictionary = _steps[index]
		var finished := _done.has(String(step.id))
		if finished: done += 1
		var row := {"id": String(step.id), "line": String(step.line), "done": finished, "current": index == current}
		if index == current:
			row.how = String(step.hows[_point.how]) if _point.has("how") else String(step.how)
			row.pictures = Point.pictures(_point)
			row.can_show = not String(step.get("show", "")).is_empty()
		rows.append(row)
	return {"visible": true, "title": _words.title, "count": Wording.fill(_words.count, {"done": done, "total": _steps.size()}),
		"folded": _folded, "finished": _closing >= 0, "finished_line": _words.finished, "steps": rows,
		"show_me": _words.show_me, "show_me_tip": _words.show_me_tip, "hide_tip": _words.hide_tip,
		"fold_tip": _words.unfold_tip if _folded else _words.fold_tip}


# ── The colony's own words ────────────────────────────────────────────────────

## A step just done: one of the dwarves says so, as a line in the colony's events.
func _praise(id: String) -> void:
	var step := _step(id)
	if step.is_empty() or not bool(step.get("praise", true)): return
	var picture := ""
	for point: Dictionary in step.get("points", []):
		if point.has("dock"): picture = Point.picture(point)
	_speak("first_step_" + id, picture)


## A dwarf says the event line `line`; the same dwarf says the same line in every colony.
func _speak(line: String, picture: String) -> void:
	var agents := TaskManager.get_agents()
	if agents.is_empty(): return
	var agent: DwarfAgent = agents[absi(hash(line)) % agents.size()]
	EventLog.post("colony", line, {"name": agent.dwarf_name}, {"picture": picture, "dwarves": [agent.dwarf_id]})


func _step(id: String) -> Dictionary:
	for step: Dictionary in _steps:
		if String(step.id) == id: return step
	return {}


# ── The flag, at the very start ───────────────────────────────────────────────

## A world that is new and still starts the flag tool, so the first click plants the flag. Not in a
## world that is loading, and not without a screen.
func _offer_flag(flag: FlagPlacementController) -> void:
	if _flag_offered or DisplayServer.get_name() == "headless": return
	if flag.is_active() or not bool(WorldGenerator.get_streaming_stats().get("maps_ready", false)):
		_quiet = 0
		_flag_offered = flag.is_active()
		return
	_quiet += 1
	if _quiet < QUIET_TICKS: return
	_flag_offered = true
	flag.activate()


# ── Show me ───────────────────────────────────────────────────────────────────

## Where the guide takes the camera for `code`: the nearest tree or boulder to the flag, or the flag.
func _where(code: String) -> Vector3i:
	var flag := get_tree().get_first_node_in_group("settlement") as FlagPlacementController
	var camp := flag.flag_cell() if flag != null else NOWHERE
	if camp == NOWHERE: return NOWHERE
	match code:
		"camp": return camp
		"tree": return _nearest_tree(camp)
		"stone":
			var details := get_node_or_null(details_path)
			return details.nearest_for_tool("clear_stones", Vector2i(camp.x, camp.z), 48) if details != null else NOWHERE
	return NOWHERE


func _nearest_tree(camp: Vector3i) -> Vector3i:
	var flora := get_node_or_null(flora_path)
	if flora == null: return NOWHERE
	var best := NOWHERE
	var best_distance := INF
	var trees: Dictionary = flora.get_trees()
	for id: Vector2i in trees:
		var cell: Vector3i = trees[id].cell
		var distance := Vector2(cell.x - camp.x, cell.z - camp.z).length_squared()
		if distance < best_distance:
			best_distance = distance
			best = cell
	return best


# ── What this colony has done, kept between visits ────────────────────────────

func _load_progress() -> void:
	var file := ConfigFile.new()
	file.load(PROGRESS_PATH)
	_done.clear()
	for id: String in file.get_value("colonies", _colony, []):
		_done[id] = true


func _save_progress() -> void:
	if _colony.is_empty(): return
	var file := ConfigFile.new()
	file.load(PROGRESS_PATH)
	file.set_value("colonies", _colony, _done.keys())
	var error := file.save(PROGRESS_PATH)
	if error != OK: push_warning("FirstSteps: could not keep the steps done: " + error_string(error))
