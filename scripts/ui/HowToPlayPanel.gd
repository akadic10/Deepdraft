extends VBoxContainer

## The game menu's How to play page (doc 23, "How to play"; doc 319, step 3). The topics are tabs
## across the top, as Settings' sections are, in rows when there are too many for one; the open
## topic shows its intro and, in the inset, its rows: each a picture on its family tile, a title,
## a line or two and, for some, the keys that do it, on keycaps from the input map.
## - The words, the pictures and the keys are data (data/ui/how_to_play.json, through UIRegistry).
##   This script lays them out and decides nothing from the words.
## - The inset is as tall as the tallest topic, so switching tabs never resizes the window. It
##   scrolls when the screen leaves less room than that, which short screens do.
## - Sizes go by the screen's height, as the menu's; GameMenu passes the size's name and the room.
## GameMenu builds it, sizes it and handles Esc.
signal back_requested

# Text sizes come from the type scale (doc 23, "Type").
const LARGE := UITheme.TYPE_LARGE
const MEDIUM := UITheme.TYPE_MEDIUM
const SMALL := UITheme.TYPE_SMALL
## Sizes by the screen's height, as Settings': the page's width, a tab, the picture's side, the
## gaps, and the text sizes. The key's size and cell are the keycaps'.
const SIZES := {
	"large": {"page": 1056, "gap": 18, "tab": Vector2(200, 64), "tab_font": LARGE.lead, "tab_gap": 12, "intro": LARGE.body, "pad": 16,
		"picture": 72, "row_gap": 24, "line_gap": 4, "title": LARGE.heading, "body": LARGE.body, "rule": 3,
		"key": LARGE.body, "key_cell": 3, "key_gap": 8, "back": Vector2(220, 70), "back_font": LARGE.heading, "hint": LARGE.body},
	"medium": {"page": 720, "gap": 12, "tab": Vector2(136, 44), "tab_font": MEDIUM.lead, "tab_gap": 8, "intro": MEDIUM.body, "pad": 10,
		"picture": 56, "row_gap": 16, "line_gap": 3, "title": MEDIUM.heading, "body": MEDIUM.body, "rule": 2,
		"key": MEDIUM.body, "key_cell": 2, "key_gap": 5, "back": Vector2(150, 48), "back_font": MEDIUM.heading, "hint": MEDIUM.body},
	"small": {"page": 600, "gap": 8, "tab": Vector2(100, 32), "tab_font": SMALL.lead, "tab_gap": 6, "intro": SMALL.body, "pad": 6,
		"picture": 44, "row_gap": 10, "line_gap": 2, "title": SMALL.heading, "body": SMALL.body, "rule": 2,
		"key": SMALL.body, "key_cell": 2, "key_gap": 4, "back": Vector2(110, 36), "back_font": SMALL.heading, "hint": SMALL.body},
}
const Pictures = preload("res://scripts/components/Pictures.gd")
const DockIcon = preload("res://scripts/ui/DockIconButton.gd")   # names an input action's key
const INSET_SIDES := 24.0   # the inset's own margins, left and right
const INSET_ENDS := 20.0    # and top and bottom
const SCROLLBAR := 14.0     # always left free, so the words wrap the same whether or not it shows
const TILE_MARGIN := 8.0    # the picture tile's own margins, both sides together
const LEAST_INSET := 120.0

## The open topic's id; it stays open between visits.
var topic := ""
## Each topic's tab, by the topic's id.
var tabs := {}
var back_button: Button
var _topics: Array = []
var _tab_box: VBoxContainer
var _intro: Label
var _scroll: ScrollContainer
var _pad: MarginContainer
var _rows: VBoxContainer
var _hint: Label
var _size_key := "medium"
var _size: Dictionary = SIZES.medium
var _cap_heights := {}   # the height of a keycap, by size


func _init() -> void:
	_topics = UIRegistry.get_how_to_play().get("topics", [])
	_tab_box = VBoxContainer.new()
	add_child(_tab_box)
	for entry: Dictionary in _topics:
		var id := String(entry.id)
		var tab := Button.new()
		tab.name = id.to_pascal_case() + "Tab"
		tab.text = String(entry.title)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.apply_hearth_button(tab)
		tab.pressed.connect(show_topic.bind(id))
		tabs[id] = tab
	_intro = Label.new()
	UITheme.format_label(_intro, false, MEDIUM.body, UITheme.HEARTH_MUTED)
	_intro.add_theme_constant_override("line_spacing", 0)
	_intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_intro)
	var inset := PanelContainer.new()
	inset.add_theme_stylebox_override("panel", UITheme.hearth_panel(true))
	add_child(inset)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inset.add_child(_scroll)
	_pad = MarginContainer.new()
	_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_pad)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 0)
	_pad.add_child(_rows)
	var foot := HBoxContainer.new()
	add_child(foot)
	back_button = Button.new()
	back_button.text = "Back"
	UITheme.apply_hearth_button(back_button)
	back_button.pressed.connect(func() -> void: back_requested.emit())
	foot.add_child(back_button)
	_hint = Label.new()
	UITheme.format_label(_hint, false, MEDIUM.body, UITheme.HEARTH_MUTED)
	_hint.text = "Esc goes back to the menu"
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_hint)
	_arrange_tabs()
	if not _topics.is_empty(): show_topic(String(_topics[0].id))


## Opens a topic: its tab becomes the family block, and its intro and rows replace the last's.
func show_topic(id: String) -> void:
	if not tabs.has(id): return
	topic = id
	for key: String in tabs: UITheme.show_tab(tabs[key], key == id)
	var data := _data(id)
	_intro.text = String(data.get("intro", ""))
	_show_rows(data)
	_scroll.scroll_vertical = 0


## Where keyboard focus lands: the open topic's tab.
func first_focus() -> Control:
	return tabs.get(topic, back_button) as Control


## Sizes the page for the screen; `height` is the room the menu's frame leaves it. The inset takes
## the tallest topic, so switching never resizes the window, and scrolls when that is more than the
## room.
func apply_size(key: String, height: float) -> void:
	_size_key = key
	_size = SIZES[key]
	var s := _size
	custom_minimum_size.x = s.page
	add_theme_constant_override("separation", s.gap)
	for tab: Button in tabs.values():
		tab.custom_minimum_size = s.tab
		tab.add_theme_font_size_override("font_size", s.tab_font)
	_intro.add_theme_font_size_override("font_size", s.intro)
	for side: String in ["left", "right", "top", "bottom"]:
		_pad.add_theme_constant_override("margin_" + side, s.pad)
	(back_button.get_parent() as HBoxContainer).add_theme_constant_override("separation", s.gap)
	back_button.custom_minimum_size = s.back
	back_button.add_theme_font_size_override("font_size", s.back_font)
	_hint.add_theme_font_size_override("font_size", s.hint)
	var tab_rows := _arrange_tabs()
	var tabs_height := tab_rows * float(s.tab.y) + (tab_rows - 1) * float(s.tab_gap)
	var intro_height := 0.0
	var tallest := 0.0
	for entry: Dictionary in _topics:
		intro_height = maxf(intro_height, _text_height(String(entry.get("intro", "")), UITheme.body_font(), int(s.intro), float(s.page)))
		tallest = maxf(tallest, _topic_height(entry))
	_intro.custom_minimum_size = Vector2(s.page, intro_height)
	var room: float = height - tabs_height - intro_height - float(s.back.y) - 3.0 * float(s.gap) - INSET_ENDS
	_scroll.custom_minimum_size.y = minf(tallest + 2.0 * float(s.pad), maxf(room, LEAST_INSET))
	_show_rows(_data(topic))


# ── Tabs ──────────────────────────────────────────────────────────────────────

## The tabs in rows that fit the page, as evenly as they can: eight topics at 720 px are two rows of
## four. Returns how many rows there are.
func _arrange_tabs() -> int:
	var s := _size
	var rows_needed := 1
	var across := 0.0
	for tab: Button in tabs.values():
		var wide := maxf(float(s.tab.x), tab.get_minimum_size().x)
		if across > 0.0 and across + float(s.tab_gap) + wide > float(s.page):
			rows_needed += 1
			across = 0.0
		across += (float(s.tab_gap) if across > 0.0 else 0.0) + wide
	for tab: Button in tabs.values():
		if tab.get_parent() != null: tab.get_parent().remove_child(tab)
	for row: Node in _tab_box.get_children():
		_tab_box.remove_child(row)
		row.queue_free()
	_tab_box.add_theme_constant_override("separation", s.tab_gap)
	var per_row := ceili(float(tabs.size()) / float(rows_needed))
	var row: HBoxContainer = null
	var index := 0
	for tab: Button in tabs.values():
		if index % per_row == 0:
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", s.tab_gap)
			_tab_box.add_child(row)
		row.add_child(tab)
		index += 1
	return rows_needed


# ── Rows ──────────────────────────────────────────────────────────────────────

func _data(id: String) -> Dictionary:
	for entry: Dictionary in _topics:
		if String(entry.id) == id: return entry
	return {}


func _show_rows(data: Dictionary) -> void:
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var rows: Array = data.get("rows", [])
	for index in rows.size():
		if index > 0: _rows.add_child(_rule())
		_rows.add_child(_row(rows[index]))


## A thin line between two rows, with the row gap around it.
func _rule() -> HSeparator:
	var rule := HSeparator.new()
	var line := StyleBoxLine.new()
	line.color = UITheme.RULE
	line.thickness = int(_size.rule)
	rule.add_theme_stylebox_override("separator", line)
	rule.add_theme_constant_override("separation", int(_size.row_gap))
	return rule


## One row: its picture on the left, then the title, the line and the keys.
func _row(row: Dictionary) -> Control:
	var s := _size
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", s.gap)
	line.add_child(_tile(row.get("picture", {})))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", s.line_gap)
	line.add_child(words)
	words.add_child(_title(String(row.title)))
	words.add_child(_text(String(row.text)))
	if row.has("keys"): words.add_child(_keys(row.keys))
	return line


func _title(text: String) -> Label:
	var label := Label.new()
	UITheme.format_label(label, true, int(_size.title), UITheme.CARD_TITLE)
	label.text = text
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## The row's line, broken to fit the room beside the picture: its height is worked out first, so the
## page knows how tall it is before it is laid out.
func _text(text: String) -> Label:
	var label := Label.new()
	UITheme.format_label(label, false, int(_size.body), UITheme.CARD_TEXT)
	label.add_theme_constant_override("line_spacing", 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(_words_width(), _text_height(text, UITheme.body_font(), int(_size.body), _words_width()))
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## A row's keys, one line each: what they do, and their keycaps at the right.
func _keys(entries: Array) -> Control:
	var s := _size
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", s.key_gap)
	for entry: Dictionary in entries:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", s.gap)
		var words := Label.new()
		UITheme.format_label(words, false, int(s.body), UITheme.HEARTH_MUTED)
		words.text = String(entry.label)
		words.clip_text = true
		words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(words)
		var caps := HBoxContainer.new()
		caps.add_theme_constant_override("separation", roundi(float(s.gap) * 0.5))
		caps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var chords := _chords(entry)
		for i in chords.size():
			if i > 0:
				var joined := Label.new()
				UITheme.format_label(joined, false, int(s.body), UITheme.HEARTH_MUTED)
				joined.text = String(entry.get("joined", "or"))
				caps.add_child(joined)
			for key: String in (chords[i] if chords[i] is Array else [chords[i]]):
				UITheme.add_keycaps(caps, key, int(s.key), int(s.key_cell))
		line.add_child(caps)
		box.add_child(line)
	return box


## An entry's keys as the key list builds them: an input action shows its key from the input map, a
## list of actions shows theirs side by side, and the mouse and fixed keys are the entry's own words.
func _chords(entry: Dictionary) -> Array:
	var chords: Array = []
	for named: Variant in entry.get("actions", []):
		if named is Array: chords.append((named as Array).map(func(action: String) -> String: return DockIcon.key_text(action)))
		elif not DockIcon.key_text(String(named)).is_empty(): chords.append(DockIcon.key_text(String(named)))
	chords.append_array(entry.get("keys", []))
	return chords


## The picture on its family tile.
func _tile(spec: Dictionary) -> Control:
	var found := _picture(spec)
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", UITheme.icon_tile_style(UIRegistry.get_icon_family_color(String(found.family))))
	tile.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := TextureRect.new()
	art.texture = found.texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2.ONE * float(_size.picture)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(art)
	return tile


## A row's picture and its family, from the one way its spec names it: a dock button, an entry of its
## menu, a time or view button, a good, a piece of furniture, or a picture by its path. The texture is
## null when there is none.
func _picture(spec: Dictionary) -> Dictionary:
	var family := String(spec.get("family", "settlement"))
	var entry := {}
	if spec.has("dock"): entry = _entry_of(UIRegistry.get_dock_items(), String(spec.dock))
	elif spec.has("entry"): entry = _entry_of(UIRegistry.get_menu(String(spec.entry[0])).get("items", []), String(spec.entry[1]))
	elif spec.has("time"): entry = UIRegistry.get_time_slice().get("buttons", {}).get(String(spec.time), {})
	elif spec.has("icon"): entry = {"icon": String(spec.icon)}
	var path := ""
	if spec.has("item"): path = Pictures.item(String(spec.item))
	elif spec.has("furniture"): path = Pictures.furniture(String(spec.furniture))
	var texture: Texture2D = null
	if not entry.is_empty(): texture = UIRegistry.get_dock_icon(entry)
	elif ResourceLoader.exists(path): texture = load(path) as Texture2D
	return {"texture": texture, "family": String(entry.get("family", family))}


func _entry_of(entries: Array, id: String) -> Dictionary:
	for entry: Dictionary in entries:
		if String(entry.id) == id: return entry
	return {}


# ── Measures ──────────────────────────────────────────────────────────────────

## The room a row's words have beside its picture.
func _words_width() -> float:
	var s := _size
	return float(s.page) - INSET_SIDES - 2.0 * float(s.pad) - SCROLLBAR - float(s.picture) - TILE_MARGIN - float(s.gap)


## How tall `text` is once broken into lines of at most `width` pixels, as a label with no extra line
## spacing sets it.
func _text_height(text: String, font: Font, font_size: int, width: float) -> float:
	return font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size).y


## A topic's rows with the rules between them.
func _topic_height(data: Dictionary) -> float:
	var rows: Array = data.get("rows", [])
	var total := 0.0
	for row: Dictionary in rows: total += _row_height(row)
	return total + maxf(rows.size() - 1, 0.0) * float(_size.row_gap)


func _row_height(row: Dictionary) -> float:
	var s := _size
	var words := UITheme.display_font().get_height(int(s.title)) + float(s.line_gap)
	words += _text_height(String(row.text), UITheme.body_font(), int(s.body), _words_width())
	var keys: Array = row.get("keys", [])
	if not keys.is_empty():
		words += float(s.line_gap) + keys.size() * _cap_height() + (keys.size() - 1) * float(s.key_gap)
	return maxf(words, float(s.picture) + TILE_MARGIN)


## A keycap's height at this size, from one built to be measured.
func _cap_height() -> float:
	if not _cap_heights.has(_size_key):
		var probe := HBoxContainer.new()
		UITheme.add_keycaps(probe, "W", int(_size.key), int(_size.key_cell))
		_cap_heights[_size_key] = probe.get_combined_minimum_size().y
		probe.free()
	return float(_cap_heights[_size_key])
