extends Node

## First steps (doc 319): a short list of what a new colony does first, ticked off by what the colony
## has, and a ring on the dock round the next button to press, so a player who has never seen the
## game knows what to do and where to click, and is left alone once they do.
##
## - The steps are data (`data/guide/first_steps.json`): each is done when the colony has what its
##   `done_when` names (FirstStepRules, answered by GuideFacts), never when a button is pressed, so
##   a step done early ticks itself and nothing can lock.
## - What a colony has ticked, and whether its card was closed, is saved with the colony (the save's
##   `first_steps` section), so a colony loaded again does not start over and a new world starts the
##   card from its first chapter. Nothing of it is kept in the player's own files.
## - The steps come in chapters (doc 320): First steps, then Room for a newcomer. Each has its title, its
##   finish and a window, `max_age_days` after the founding; a step names its chapter. The card shows the
##   first chapter not finished whose window is open, so the second comes once the first is finished or
##   its window has closed.
## - It shows only in a new colony: while a chapter's window is open and its steps are not all done,
##   unless the card's ✕ hid it for this colony. The Interface setting "First steps" only means never:
##   set to Hide, no colony shows the card, and nothing but the player sets it (owner, 2026-11-26).
## - A new world starts the flag tool by itself, so the first click is the flag.
## - A step done is a line in the colony's events, said by one of the dwarves.
## - The card (FirstStepsCard) and the ring (GuideRing) live on a layer of their own (21).
## The scene gives it the dock, the camera and the two systems Show me looks in.

const STEPS_GROUP := "first_steps"
const DATA_PATH := "res://data/guide/first_steps.json"
const LAYER := 21            # above the dock (20), under the windows (22): the layer plan in doc 24
const AIM_SECONDS := 0.1
const QUIET_TICKS := 3       # a world has been still this many ticks before the flag tool starts
const NOWHERE := Vector3i(-1, -1, -1)
const Rules = preload("res://scripts/components/FirstStepRules.gd")
const Facts = preload("res://scripts/components/GuideFacts.gd")
const Point = preload("res://scripts/components/GuidePoint.gd")
const Vitals = preload("res://scripts/components/ColonyVitals.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const JsonData = preload("res://scripts/registries/JsonData.gd")
const Card = preload("res://scripts/ui/FirstStepsCard.gd")
const Ring = preload("res://scripts/ui/GuideRing.gd")

@export var dock_ui_path: NodePath
@export var camera_path: NodePath
@export var flora_path: NodePath
@export var details_path: NodePath

var _steps: Array = []
var _chapters: Array = []
var _words := {}
var _settings := {}
var _done := {}               # step id -> true: what this colony has done
var _closed := false          # the card's ✕ hid the steps in this colony
var _primed_chapter := -1     # the chapter whose first reading was taken: a chapter's first reading is its past, not news
var _chapter := -1            # the chapter on show; -1 when none is
var _active := false
var _folded := false
var _closing := -1            # ticks left before a finished chapter's finish goes away; -1 until one is finished
var _closing_chapter := -1    # the chapter whose finish is on show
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
	add_to_group(SaveManager.OWNER_GROUP)
	var data := JsonData.read_dict(DATA_PATH)
	_steps = data.get("steps", [])
	_chapters = data.get("chapters", [])
	_words = data.get("words", {})
	_settings = data.get("settings", {})
	for problem in Rules.problems(_steps, _chapters): push_error("FirstSteps: " + problem)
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


## Whether the card on show says what the tip `tip_id` says: a chapter lists the tips its steps repeat
## (`tips` in first_steps.json), and a tip is quiet while it is told on the card (GuideTips).
func says_tip(tip_id: String) -> bool:
	return _active and _chapter >= 0 and (_chapters[_chapter].get("tips", []) as Array).has(tip_id)


## The view the card was last given: its words, its steps and what the first not done asks.
func view() -> Dictionary:
	return _view


## The ids of the steps this colony has done.
func done_ids() -> Array:
	return _done.keys()


## The card's ✕: the steps are hidden for this colony. The setting is left alone, so another colony
## starts with them again.
func hide_steps() -> void:
	_closed = true
	_tick()
	if _dock != null: _dock.show_persistence_status(String(_words.hidden))


## Show me: the camera goes to what the step asks for (a tree, a boulder, the camp).
func show_me() -> void:
	var chapter_steps := _chapter_steps(_chapter)
	var current := Rules.current_index(chapter_steps, _done)
	if current < 0: return
	var cell := _where(String(chapter_steps[current].get("show", "")))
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
	if founded and _flag_offered and flag.is_active(): flag.deactivate()
	# Whether the card shows is decided here: the setting says never, the colony says where it stands.
	_chapter = _look(age) if VideoSettings.value("first_steps") == "on" and not _closed else -1
	_active = _chapter >= 0
	if not _active:
		_publish({})
		return
	if not founded: _offer_flag(flag)
	var chapter_steps := _chapter_steps(_chapter)
	var current := Rules.current_index(chapter_steps, _done)
	_point = Rules.point(chapter_steps[current], _facts.value) if current >= 0 else {}
	_publish(_build_view(_chapter))


## One look at the colony: the chapter to show (FirstStepRules.chapter), its steps now done, a dwarf's word for
## each, and the chapter's finish when its last step is done in front of the player. A chapter's first look is
## its past, not news: what the colony had done is ticked in silence, and a chapter all done at that look is
## passed over for the next. A finish stays on show `finished_ticks` ticks; then the next chapter comes, or,
## after the last, the card goes: a colony with every step done has no chapter. The chapter to show, or -1 for none.
func _look(age: float) -> int:
	_facts.begin_tick()
	for attempt in _chapters.size() + 1:
		var chapter := _closing_chapter if _closing >= 0 else Rules.chapter(_chapters, _steps, _done, age)
		if chapter < 0: return -1
		var chapter_steps := _chapter_steps(chapter)
		var news: Array[String] = []
		for step: Dictionary in chapter_steps:
			var id := String(step.id)
			if not _done.has(id) and Rules.is_done(step, _facts.value):
				_done[id] = true
				news.append(id)
		var primed := _primed_chapter == chapter
		_primed_chapter = chapter
		if primed:
			for id in news: _praise(id)
		if not Rules.all_done(chapter_steps, _done): return chapter
		if _closing < 0:
			if not (primed and not news.is_empty()): continue   # done when first seen: nothing of it to show
			_closing = int(_settings.finished_ticks)
			_closing_chapter = chapter
			_speak(String(_chapters[chapter].done_line), "")
			return chapter
		if _closing > 0:
			_closing -= 1
			return chapter
		_closing = -1
		_closing_chapter = -1
	return -1


func _publish(view: Dictionary) -> void:
	if view != _view:
		_view = view
		_card.show_view(view)
	_aim_ring()


## The ring goes round the button the current step points at, unless it is already pressed.
func _aim_ring() -> void:
	_ring.aim(_dock, _point if _active else {})


## The steps of a chapter, in order ([] for none).
func _chapter_steps(chapter: int) -> Array:
	if chapter < 0 or chapter >= _chapters.size(): return []
	return Rules.steps_of(_steps, _chapters, String(_chapters[chapter].id))


## The card's view of a chapter: its title, its steps and what the first not done asks. The words of a step may
## name the days of food a newcomer wants ({days}), which ColonyVitals says.
func _build_view(chapter: int) -> Dictionary:
	var chapter_steps := _chapter_steps(chapter)
	var current := Rules.current_index(chapter_steps, _done)
	var fields := {"days": roundi(Vitals.short_days())}
	var rows: Array = []
	var done := 0
	for index in chapter_steps.size():
		var step: Dictionary = chapter_steps[index]
		var finished := _done.has(String(step.id))
		if finished: done += 1
		var row := {"id": String(step.id), "line": String(step.line), "done": finished, "current": index == current}
		if index == current:
			row.how = Wording.fill(String(step.hows[_point.how]) if _point.has("how") else String(step.how), fields)
			row.pictures = Point.pictures(_point)
			row.can_show = not String(step.get("show", "")).is_empty()
		rows.append(row)
	return {"visible": true, "title": _chapters[chapter].title, "count": Wording.fill(_words.count, {"done": done, "total": chapter_steps.size()}),
		"folded": _folded, "finished": _closing >= 0, "finished_line": _chapters[chapter].finished, "steps": rows,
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


# ── Saved with the colony (doc 13, the save_state_owner contract) ─────────────

func save_section_key() -> String:
	return "first_steps"


## Last: the card names no other section's state.
func save_restore_priority() -> int:
	return 90


func serialize_state() -> Dictionary:
	return {"done": _done.keys(), "closed": _closed}


## A save from before the section was kept has none, and its colony's card starts from what the
## colony shows. A step the game no longer has is passed over.
func restore_state(state: Dictionary) -> void:
	_done.clear()
	for id: String in state.done:
		if not _step(id).is_empty(): _done[id] = true
	_closed = bool(state.closed)
