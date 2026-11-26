extends PanelContainer

## The first steps card (doc 23, "First steps"; doc 319): a slab on the left edge with the list a
## new colony works through, each step ticked as the colony does it. The step to do now is
## open: what to do in a line, how in a few words, the pictures of the buttons to press, and Show
## me. It draws what FirstSteps hands it as a view and says nothing of its own: the words come in
## the view, and the card asks FirstSteps through its signals. DockUI's toasts and the dock lie
## under it (layer 21), and the windows over it.
## Used as: const Card = preload("res://scripts/ui/FirstStepsCard.gd")

signal show_me_requested
signal hide_requested
signal fold_requested

# Text sizes come from the type scale (doc 23, "Type").
const LARGE := UITheme.TYPE_LARGE
const MEDIUM := UITheme.TYPE_MEDIUM
const SMALL := UITheme.TYPE_SMALL
## By screen height, as the toasts' and windows' sizes: large from 1300 px, small below 650.
const SIZES := {
	"large": {"width": 400.0, "mark": 24.0, "picture": 40.0, "key": 36.0, "gap": 10, "left": 24.0, "type": LARGE},
	"medium": {"width": 330.0, "mark": 19.0, "picture": 32.0, "key": 36.0, "gap": 8, "left": 16.0, "type": MEDIUM},
	"small": {"width": 270.0, "mark": 16.0, "picture": 24.0, "key": 28.0, "gap": 5, "left": 12.0, "type": SMALL},
}
## The toast slab's content margins (UITheme.toast_frame), left and right, which the text wraps inside.
const SIDES := 33.0
const DOCK_GAP := 8.0   # between the card's foot and the dock's top, as the windows keep

var _view := {}
var _dock_top := INF   # the dock's top, as DockUI says it (fit_above_dock); the screen's foot until it does
var _size_key := ""
var _column: VBoxContainer
var _pictures := {}


## A step's mark: a box with cut corners, ticked once done and lit while it is the step to do.
class Mark extends Control:
	var state := "pending"

	func _draw() -> void:
		var box := Rect2(Vector2.ZERO, size).grow(-1.5)
		var cut := maxf(2.0, box.size.x * 0.2)
		var a := box.position
		var b := box.end
		var points := PackedVector2Array([
			Vector2(a.x + cut, a.y), Vector2(b.x - cut, a.y), Vector2(b.x, a.y + cut), Vector2(b.x, b.y - cut),
			Vector2(b.x - cut, b.y), Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut), Vector2(a.x, a.y + cut)])
		var edge := UITheme.HEARTH_EDGE
		var fill := Color.TRANSPARENT
		if state == "done":
			edge = UITheme.MOSS
			fill = Color(UITheme.MOSS, 0.28)
		elif state == "current":
			edge = UITheme.HAY
			fill = Color(UITheme.HAY, 0.22)
		draw_colored_polygon(points, fill)
		draw_polyline(points + PackedVector2Array([points[0]]), edge, 2.0, true)
		if state == "done":
			draw_polyline(PackedVector2Array([Vector2(size.x * 0.26, size.y * 0.54), Vector2(size.x * 0.44, size.y * 0.72),
				Vector2(size.x * 0.76, size.y * 0.30)]), UITheme.MOSS, 2.5, true)
		elif state == "current":
			draw_circle(size * 0.5, size.x * 0.16, UITheme.HAY)


func _init() -> void:
	name = "FirstStepsCard"
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	theme = UITheme.family_theme(UIRegistry.get_icon_family_color("settlement"))
	add_theme_stylebox_override("panel", UITheme.toast_frame(UIRegistry.get_icon_family_color("settlement")))
	_column = VBoxContainer.new()
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_column)
	hide()


func _ready() -> void:
	get_viewport().size_changed.connect(_resized)
	# The dock names its buttons while the card shows, and says where its top is (doc 23, "First steps").
	var dock := DockUI.find(get_tree())
	if dock != null: dock.name_buttons_for(self)


## DockUI says where its top is, as it does to the windows: the card keeps clear of it.
func fit_above_dock(top: float) -> void:
	if is_equal_approx(top, _dock_top): return
	_dock_top = top
	if is_visible_in_tree(): _fit()


## Draws `view`: its words, its steps (each with `line`, `done` and `current`, and the current one's
## `how`, `pictures` and `can_show`), whether it is `folded` or `finished`. Not visible draws nothing.
func show_view(view: Dictionary) -> void:
	var key := _size_for(get_viewport().get_visible_rect().size.y)
	if view == _view and key == _size_key: return
	_view = view
	_size_key = key
	visible = bool(view.get("visible", false))
	if visible: _rebuild()


func _size_for(height: float) -> String:
	return "large" if height >= 1300.0 else ("small" if height < 650.0 else "medium")


func _resized() -> void:
	if visible: _rebuild()


func _rebuild() -> void:
	_size_key = _size_for(get_viewport().get_visible_rect().size.y)
	var s: Dictionary = SIZES[_size_key]
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	custom_minimum_size.x = s.width
	_column.add_theme_constant_override("separation", s.gap)
	_column.add_child(_header(s))
	if bool(_view.get("finished", false)):
		_column.add_child(_label(String(_view.finished_line), s.type.body, UITheme.SUCCESS, s.width - SIDES))
	else:
		for step: Dictionary in _view.steps:
			if bool(_view.folded) and not step.current: continue
			_column.add_child(_row(step, s))
	reset_size()
	_fit.call_deferred()


## Keeps the card on the left edge, a third of the way down the room the dock leaves over itself, so it rises as
## the dock grows and stands clear of it, and of the Orders shelf and the tool bar where the screen has the room.
## It is never nearer the top than its side margin.
func _fit() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var s: Dictionary = SIZES[_size_key]
	var foot := minf(_dock_top, viewport.y) - DOCK_GAP
	position = Vector2(s.left, maxf(s.left, (foot - size.y) * 0.34)).round()


func _header(s: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", s.gap)
	var tag_style := UITheme.cell_style("tag_waiting", 3)
	var count := PanelContainer.new()
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.add_theme_stylebox_override("panel", tag_style)
	count.add_child(_label(String(_view.count), s.type.small, UITheme.tag_ink("waiting"), 0.0))
	# A chapter's title may be long ("Room for a newcomer"): it wraps in what the count and the two keys leave, so the card
	# keeps its width. The count's width is measured from its words and its frame: a control not yet in the tree has no theme.
	var title := Label.new()
	title.text = String(_view.title)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var count_width := UITheme.body_font().get_string_size(String(_view.count), HORIZONTAL_ALIGNMENT_LEFT, -1, s.type.small).x \
		+ tag_style.get_margin(SIDE_LEFT) + tag_style.get_margin(SIDE_RIGHT)
	title.custom_minimum_size.x = maxf(60.0, float(s.width) - SIDES - count_width - 2.0 * float(s.key) - 3.0 * float(s.gap) - 6.0)
	UITheme.apply_heading(title, s.type.heading)
	row.add_child(title)
	row.add_child(count)
	row.add_child(_key("–", String(_view.fold_tip), fold_requested, float(s.key)))
	row.add_child(_key("✕", String(_view.hide_tip), hide_requested, float(s.key)))
	return row


## A small keycap button; `symbol` is its glyph, `side` its size.
func _key(symbol: String, tip: String, pressed_signal: Signal, side: float) -> Button:
	var button := Button.new()
	UITheme.apply_close_button(button)
	button.custom_minimum_size = Vector2.ONE * side
	button.text = symbol
	button.tooltip_text = tip
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(func() -> void: pressed_signal.emit())
	return button


func _row(step: Dictionary, s: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", s.gap)
	var mark := Mark.new()
	mark.state = "done" if step.done else ("current" if step.current else "pending")
	mark.custom_minimum_size = Vector2.ONE * float(s.mark)
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mark)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", s.gap / 2)
	row.add_child(words)
	var wrap: float = s.width - SIDES - float(s.mark) - float(s.gap)
	if not step.current:
		words.add_child(_label(String(step.line), s.type.lead, UITheme.MUTED if step.done else UITheme.TEXT_DISABLED, wrap))
		return row
	words.add_child(_label(String(step.line), s.type.lead, UITheme.CARD_TITLE, wrap))
	if not bool(_view.folded):
		words.add_child(_label(String(step.how), s.type.body, UITheme.HEARTH_MUTED, wrap))
		if not step.pictures.is_empty() or step.can_show: words.add_child(_pointers(step, s))
	return row


## The pictures of the buttons to press, in order with a pointer between them, and Show me beside them.
func _pointers(step: Dictionary, s: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", s.gap)
	var paths: Array = step.pictures
	for index in paths.size():
		var texture := _picture(String(paths[index]))
		if texture == null: continue
		if index > 0: row.add_child(_label("›", s.type.heading, UITheme.HAY, 0.0))
		var art := TextureRect.new()
		art.texture = texture
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size = Vector2.ONE * float(s.picture)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(UITheme.framed_picture(art))
	if step.can_show:
		var button := UITheme.make_button(String(_view.show_me), String(_view.show_me_tip), Vector2(96, 30))
		UITheme.apply_hearth_button(button, true)
		button.add_theme_font_size_override("font_size", s.type.body)
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(func() -> void: show_me_requested.emit())
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(spacer)
		row.add_child(button)
	return row


## A label that wraps inside `wrap` pixels (0 leaves it on one line).
func _label(text: String, font_size: int, color: Color, wrap: float) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", UITheme.body_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if wrap > 0.0:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = wrap
	return label


func _picture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path): return null
	if not _pictures.has(path): _pictures[path] = load(path)
	return _pictures[path]
