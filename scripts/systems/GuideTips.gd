extends Node

## Tips (doc 319): a short word at the moment a player needs it, once in each colony, so a new player
## is helped where they are stuck and no colony is told twice. A tip is data
## (`data/guide/tips.json`): the facts that make its moment (FirstStepRules, answered by GuideFacts),
## its words, and the dock button it names. When it is due it comes as a toast in the hay band and a
## ring breathes round the button for a while, which is its Show me.
##
## - Due means every `when` fact holds and no `unless` fact does, without a break, for `hold_seconds`.
## - A tip that says `ring` is false only shows its toast (a click that made a one-tile zone has the
##   storage tool in hand already).
## - One tip at a time: not before `start_after_seconds` of the colony's life, and `min_gap_seconds`
##   between two. An `urgent` tip (a click that made a one-tile zone) skips both.
## - Quiet while the card on show says the same thing (a chapter of the first steps lists the tips it
##   repeats: FirstSteps.says_tip), unless the tip says `quiet_while_steps` is false. The second chapter
##   repeats only two, so the card's weeks do not silence the rest.
## - A tip seen is saved with the colony (the save's `tips` section), so a new world tells every tip
##   again and a colony loaded again is not told twice. Nothing of it is kept in the player's own
##   files. Settings → Interface → Tips only means never: set to Hide, no colony is told a tip
##   (owner, 2026-11-26).
## - It looks at the colony every `check_seconds`, and every `slow_check_seconds` once the colony is
##   `fast_days` old, since the tips left are the rare ones; with every tip seen it stops looking.
## Times count this node's own looks, so a test sets them without waiting.

const TIPS_GROUP := "guide_tips"
const DATA_PATH := "res://data/guide/tips.json"
const LAYER := 21            # beside the first steps card: above the dock (20), under the windows (22)
const AIM_SECONDS := 0.1
const Rules = preload("res://scripts/components/FirstStepRules.gd")
const Facts = preload("res://scripts/components/GuideFacts.gd")
const Point = preload("res://scripts/components/GuidePoint.gd")
const Steps = preload("res://scripts/systems/FirstSteps.gd")
const JsonData = preload("res://scripts/registries/JsonData.gd")
const Ring = preload("res://scripts/ui/GuideRing.gd")

@export var dock_ui_path: NodePath

var _tips: Array = []
var _settings := {}
var _seen := {}             # tip id -> true: what this colony has been told
var _held := {}             # tip id -> seconds its moment has lasted without a break
var _life := 0.0            # seconds of the colony's life this node has watched
var _gap := 0.0             # seconds left before another tip may come
var _point := {}            # the button the ring is on, while it is
var _ring_left := 0.0
var _ring_shown := false
var _aim_left := 0.0
var _interval := 1.0        # seconds between two looks: what each look counts for
var _timer: Timer
var _facts: Facts
var _dock: DockUI
var _ring: Ring


func _ready() -> void:
	add_to_group(TIPS_GROUP)
	add_to_group(SaveManager.OWNER_GROUP)
	var data := JsonData.read_dict(DATA_PATH)
	_tips = data.get("tips", [])
	_settings = data.get("settings", {})
	for problem in Rules.tip_problems(_tips): push_error("GuideTips: " + problem)
	_facts = Facts.new(get_tree())
	_dock = get_node_or_null(dock_ui_path) as DockUI
	var layer := CanvasLayer.new()
	layer.name = "GuideTipsLayer"
	layer.layer = LAYER
	add_child(layer)
	_ring = Ring.new()
	layer.add_child(_ring)
	_interval = float(_settings.check_seconds)
	_timer = Timer.new()
	_timer.wait_time = _interval
	_timer.timeout.connect(_tick)
	add_child(_timer)
	if _seen.size() < _tips.size(): _timer.start()


func _process(delta: float) -> void:
	if _ring_left <= 0.0: return
	_aim_left -= delta
	if _aim_left > 0.0: return
	_aim_left = AIM_SECONDS
	_aim_ring(AIM_SECONDS)


## Whether this colony has been told the tip.
func has_seen(id: String) -> bool:
	return _seen.has(id)


## One look at the colony.
func _tick() -> void:
	var flag := get_tree().get_first_node_in_group("settlement") as FlagPlacementController
	if flag == null or SaveManager.is_loading(): return
	# Whether a tip shows is decided here: the setting says never, the colony says which it has been told.
	if not flag.is_founded() or VideoSettings.value("tips") != "on":
		_held.clear()
		return
	_set_interval(WorldClock.elapsed_days() - float(flag.founded_day))
	var step := _interval
	_life += step
	_gap = maxf(0.0, _gap - step)
	_facts.begin_tick()
	var steps := Steps.find(get_tree())
	var due: Dictionary = {}
	for tip: Dictionary in _tips:
		var id := String(tip.id)
		if _seen.has(id): continue
		var now := Rules.all_hold(tip.when, _facts.value) and not Rules.holds(tip.get("unless", []), _facts.value)
		_held[id] = float(_held.get(id, 0.0)) + step if now else 0.0
		var guided: bool = steps != null and steps.says_tip(id)
		# The moment must be here: a tip with no hold (hold_seconds 0) is no more due when its moment is not.
		var long_enough: bool = now and float(_held[id]) >= float(tip.get("hold_seconds", 0.0)) and not (guided and bool(tip.get("quiet_while_steps", true)))
		var allowed: bool = bool(tip.get("urgent", false)) or (_life >= float(_settings.start_after_seconds) and _gap <= 0.0)
		if long_enough and allowed and due.is_empty(): due = tip
	if not due.is_empty(): _show(due)


## Looks less often at a colony past its first days.
func _set_interval(age_days: float) -> void:
	var wanted := float(_settings.check_seconds) if age_days < float(_settings.fast_days) else float(_settings.slow_check_seconds)
	if is_equal_approx(wanted, _interval): return
	_interval = wanted
	_timer.wait_time = wanted


func _show(tip: Dictionary) -> void:
	_seen[String(tip.id)] = true
	if _seen.size() >= _tips.size(): _timer.stop()
	_gap = float(_settings.min_gap_seconds)
	var point: Dictionary = tip.points[0] if not tip.get("points", []).is_empty() else {}
	if _dock != null: _dock.show_tip(String(tip.text), Point.picture(point), float(_settings.tip_seconds))
	_point = point
	_ring_left = float(_settings.ring_seconds) if bool(tip.get("ring", true)) else 0.0
	_ring_shown = false
	_aim_ring(0.0)


## The ring goes round the button the tip names for `ring_seconds`, and is put away once the player
## has pressed it, or the time is up.
func _aim_ring(passed: float) -> void:
	_ring_left -= passed
	_ring.aim(_dock, _point)
	_ring_shown = _ring_shown or _ring.visible
	if _ring_left <= 0.0 or (_ring_shown and not _ring.visible):
		_ring_left = 0.0
		_point = {}
		_ring.point_at(null)


# ── Saved with the colony (doc 13, the save_state_owner contract) ─────────────

func save_section_key() -> String:
	return "tips"


## Last: the tips name no other section's state.
func save_restore_priority() -> int:
	return 90


func serialize_state() -> Dictionary:
	return {"seen": _seen.keys()}


## A save from before the section was kept has none, and its colony is told every tip once more.
## A tip the game no longer has is passed over, and the looking goes on while one is left to tell.
func restore_state(state: Dictionary) -> void:
	var known := _tips.map(func(tip: Dictionary) -> String: return String(tip.id))
	_seen.clear()
	for id: String in state.seen:
		if known.has(id): _seen[id] = true
	if _seen.size() < _tips.size(): _timer.start()
	else: _timer.stop()
