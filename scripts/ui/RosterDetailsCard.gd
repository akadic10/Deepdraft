extends VBoxContainer

## A Details card in Colony dwarves (doc 261, after Stonehearth's Citizens; one for each section since doc 322):
## who the selected one is, and the ways into more.
## - The portrait on the window's tile, the name, what it is with that thing's own picture on a tile, a bar where
##   there is something to measure, a line under it, and tags.
## - Its buttons, the first of them the main action.
## Everything live is on the section's rows. A section's card extends this and says four things: what it shows
## (`hosts`), its buttons (`_actions`), how its portrait is drawn (`_make_viewport`, `_make_model`) and how its
## subject's data reads (`show_data`, which fills the card through `_show`).
## While the window is open, ObjectExplorerController hosts the selection here instead of the compact panel:
## hosts(), show_data(), clear_subject() and action_requested. Read-only: the portrait copies the subject's visual
## parts into its own viewport.
const Parts = preload("res://scripts/ui/RosterParts.gd")
const HAY := UITheme.HAY
const MUTED := UITheme.MUTED
# Text sizes come from the type scale (doc 23, "Type").
const MEDIUM := UITheme.TYPE_MEDIUM
signal action_requested(action: String)

var _agent: Node3D
var _portrait: SubViewport
var _portrait_model: Node3D
var _heading: Label
var _top: BoxContainer
var _portrait_frame: PanelContainer
var _identity: VBoxContainer
var _name_label: Label
var _role: HBoxContainer
var _role_frame: PanelContainer
var _role_icon: TextureRect
var _profession: Label
var _experience_bar: ProgressBar
var _experience: Label
var _tags: HFlowContainer
var _gap: Control
var _shown_tags := []
var _tag_size := 13
var _buttons := {}   # action id -> Button
var _main := ""      # the main action's id: the first of _actions()
var _follow: Button
var _textures := {}


## Whether this card shows what `data` describes (a provider's get_explorer_data). The explorer asks.
func hosts(_data: Dictionary) -> bool:
	return false


## The explorer's data for the selection, shown through `_show`.
func show_data(_data: Dictionary, _following: bool) -> void:
	pass


## The card's buttons, each [action id, words, hover], the main action first. "follow" says whether it is on.
func _actions() -> Array:
	return []


## The portrait's own viewport, drawing into `picture`.
func _make_viewport(_picture: TextureRect) -> SubViewport:
	return null


## The subject's copy in the portrait (`_agent` in `_portrait`).
func _make_model() -> Node3D:
	return null


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_heading = _text(self, "DETAILS", MEDIUM.small, HAY)
	_top = BoxContainer.new()
	add_child(_top)
	var picture := TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_frame = UITheme.framed_picture(picture)   # on the people tile
	_top.add_child(_portrait_frame)
	_portrait = _make_viewport(picture)
	_identity = VBoxContainer.new()
	_identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_identity.add_theme_constant_override("separation", 4)
	_top.add_child(_identity)
	_name_label = _text(_identity, "", MEDIUM.title, UITheme.CARD_TITLE, true)
	_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.mouse_filter = Control.MOUSE_FILTER_PASS   # the whole name on hover
	_role = HBoxContainer.new()
	_role.add_theme_constant_override("separation", 8)
	_identity.add_child(_role)
	_role_icon = TextureRect.new()
	_role_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_role_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_role_frame = UITheme.framed_picture(_role_icon)
	_role.add_child(_role_frame)
	_profession = _text(_role, "", MEDIUM.lead, UITheme.CARD_TITLE, true)
	_profession.autowrap_mode = TextServer.AUTOWRAP_OFF
	_profession.size_flags_horizontal = Control.SIZE_FILL
	_profession.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_experience_bar = ProgressBar.new()
	UITheme.hearth_progress(_experience_bar)
	_experience_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_identity.add_child(_experience_bar)
	_experience = _text(_identity, "", MEDIUM.small, MUTED)
	_tags = HFlowContainer.new()
	_tags.add_theme_constant_override("h_separation", 8)
	_tags.add_theme_constant_override("v_separation", 6)
	add_child(_tags)
	_gap = Control.new()   # the buttons follow the tags, near the portrait
	add_child(_gap)
	for entry: Array in _actions():
		var action := String(entry[0])
		var button := Button.new()
		button.text = entry[1]
		button.tooltip_text = entry[2]
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(func(): action_requested.emit(action))
		add_child(button)
		_buttons[action] = button
		if _main.is_empty(): _main = action
	_follow = _buttons.get("follow")
	UITheme.apply_hearth_button(_buttons[_main], true)   # the card's main action


## The roster's sizes. `vertical` stacks the portrait over the name, centred, as
## Stonehearth's card; short screens set them side by side to save height, and the smallest
## leave out the DETAILS heading (`card_titled`).
func apply_size(s: Dictionary) -> void:
	var vertical := bool(s.vertical)
	add_theme_constant_override("separation", int(s.gap))
	_heading.visible = bool(s.card_titled)   # the smallest screens have no room for it
	_heading.add_theme_font_size_override("font_size", s.card_heading)
	_top.vertical = vertical
	_top.add_theme_constant_override("separation", int(s.gap) if vertical else int(s.gap) + 4)
	_portrait_frame.custom_minimum_size = Vector2.ONE * float(s.card_portrait)
	_portrait_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if vertical else Control.SIZE_FILL
	var align := HORIZONTAL_ALIGNMENT_CENTER if vertical else HORIZONTAL_ALIGNMENT_LEFT
	UITheme.format_label(_name_label, true, int(s.card_name), UITheme.CARD_TITLE, 5)
	_name_label.add_theme_color_override("font_outline_color", UITheme.CARD_TITLE_OUTLINE)
	_name_label.horizontal_alignment = align
	_experience.horizontal_alignment = align
	_experience.add_theme_font_size_override("font_size", s.card_line)
	_role.alignment = BoxContainer.ALIGNMENT_CENTER if vertical else BoxContainer.ALIGNMENT_BEGIN
	_role_frame.custom_minimum_size = Vector2.ONE * float(s.card_role_tile)
	_profession.add_theme_font_size_override("font_size", s.card_role)
	_experience_bar.custom_minimum_size = s.card_bar
	_experience_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if vertical else Control.SIZE_EXPAND_FILL
	_tags.alignment = FlowContainer.ALIGNMENT_CENTER if vertical else FlowContainer.ALIGNMENT_BEGIN
	_tag_size = int(s.card_tag)
	_shown_tags = [null]   # rebuild the tags at the new size on the next show
	_gap.custom_minimum_size.y = float(s.gap) * 2.0
	for action: String in _buttons:
		var button: Button = _buttons[action]
		button.custom_minimum_size.y = float(s.card_main if action == _main else s.card_button)
		button.add_theme_font_size_override("font_size", s.card_button_font)


## Fills the card. `agent` is who it shows, and `card` gives the "title", the "role" (what it is) with its
## "role_icon", the "bar" (0 to 1; the card shows none when it is left out), the "line" under it, the "tags" (each
## a "name", the "description" its hover gives and its "tone": fine, waiting or blocked) and the "hidden" buttons,
## by their action.
func _show(agent: Node3D, card: Dictionary, following: bool) -> void:
	if agent != _agent:
		_agent = agent
		_refresh_portrait()
	_name_label.text = String(card.title)
	_name_label.tooltip_text = String(card.title)
	_role_icon.texture = _texture(String(card.get("role_icon", "")))
	_profession.text = String(card.role)
	_experience_bar.visible = card.has("bar")
	_experience_bar.value = float(card.get("bar", 0.0)) * 100.0
	_experience.text = String(card.get("line", ""))
	_show_tags(card.get("tags", []))
	var hidden: Array = card.get("hidden", [])
	for action: String in _buttons: _buttons[action].visible = not action in hidden
	if _follow == null: return
	# Follow says whether it is on.
	var follow_text := "Stop following" if following else "Follow"
	if _follow.text != follow_text:
		_follow.text = follow_text


func _show_tags(entries: Array) -> void:
	# What a tag says seldom changes: keep the tags during live refreshes.
	if entries == _shown_tags: return
	_shown_tags = entries.duplicate(true)
	for child in _tags.get_children():
		_tags.remove_child(child)
		child.queue_free()
	_tags.visible = not entries.is_empty()
	for entry: Dictionary in entries:
		var tag := Parts.tag(String(entry.name), String(entry.tone), _tag_size)
		tag.tooltip_text = String(entry.description)
		_tags.add_child(tag)


func clear_subject() -> void:
	_agent = null
	if is_instance_valid(_portrait_model):
		_portrait_model.free()
	_portrait_model = null
	_portrait.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _refresh_portrait() -> void:
	if is_instance_valid(_portrait_model):
		_portrait_model.free()
	_portrait_model = _make_model()


func _texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path): return null
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]


func _text(parent: Control, value: String, font_size: int, color := UITheme.CARD_TEXT, display := false) -> Label:
	var label := Label.new()
	label.text = value
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.format_label(label, display, font_size, color)
	parent.add_child(label)
	return label
