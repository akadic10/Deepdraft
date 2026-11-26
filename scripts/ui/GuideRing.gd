extends Control

## The ring that shows where to press next (doc 319): a hay outline with cut corners, as the dock's
## own outline has them, round the button it points at, breathing in and out. It follows the
## button, so a dock that moves or a shelf that opens cannot leave it behind, and it never takes
## the mouse. FirstSteps hands it the button; DockUI.guide_button says which one.
## Used as: const Ring = preload("res://scripts/ui/GuideRing.gd")

const BREATH_SECONDS := 1.3
const WIDTH := 3.0
const REACH := 4.0     # how far the ring's breath carries it off the button, in pixels
const STAND_OFF := 2.0

var _target: Control = null


func _init() -> void:
	name = "GuideRing"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	hide()
	set_process(false)


## Circles the button a point names (`dock`, and `entry` in its menu) unless it is already pressed;
## a point with no dock puts the ring away. DockUI.guide_button says which button.
func aim(dock: DockUI, point: Dictionary) -> void:
	var target: Control = null
	if dock != null and point.has("dock"):
		target = dock.guide_button(String(point.dock), String(point.get("entry", "")))
	if target is BaseButton and (target as BaseButton).button_pressed: target = null
	point_at(target)


## The button to circle; null puts the ring away.
func point_at(target: Control) -> void:
	_target = target
	visible = is_instance_valid(target) and target.is_visible_in_tree()
	set_process(visible)
	queue_redraw()


func _process(_delta: float) -> void:
	if not is_instance_valid(_target) or not _target.is_visible_in_tree():
		point_at(null)
		return
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(_target): return
	var breath := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 1000.0 * TAU / BREATH_SECONDS)
	# A dock button named under its picture is circled with its name (DockIconButton.ring_rect).
	var rect: Rect2 = _target.ring_rect() if _target.has_method("ring_rect") else _target.get_global_rect()
	for pass_index in 2:
		var grow := STAND_OFF + REACH * breath + 5.0 * pass_index
		var color := Color(UITheme.HAY, (0.55 + 0.45 * breath) / float(pass_index + 1))
		_outline(rect.grow(grow), color, WIDTH - float(pass_index))


## The cut-corner outline of the dock's buttons, round `rect`.
func _outline(rect: Rect2, color: Color, width: float) -> void:
	var cut := rect.size.x * 0.08
	var a := rect.position
	var b := rect.end
	draw_polyline(PackedVector2Array([
		Vector2(a.x + cut, a.y), Vector2(b.x - cut, a.y), Vector2(b.x, a.y + cut), Vector2(b.x, b.y - cut),
		Vector2(b.x - cut, b.y), Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut), Vector2(a.x, a.y + cut),
		Vector2(a.x + cut, a.y)]), color, width, true)
