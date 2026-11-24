extends MarginContainer

## The founding card (doc 23): planting the settlement flag asks for the settlement's name.
## A window in the people family over the world, clear of the flag that waits where the
## player clicked. The field holds the world's first suggestion, Suggest another draws the
## next, and Found <name> plants the flag and brings the dwarves. Cancel, ✕ or Esc keeps
## the flag tool. A name outside SettlementName's rules keeps Found off and says why.
## A second field names the cat that comes with the flag (doc 321): it starts on the world's
## first suggestion and keeps the same rules, and an empty field takes the suggestion. Its picture is
## the cat that is coming, in the look the world's seed gives it (cat.json's looks), which `names`
## answers for; with no wildlife owner in the scene it has none and the card shows no picture.
signal found_requested(settlement_name: String, pet_name: String)
signal cancelled

const SettlementName = preload("res://scripts/components/SettlementName.gd")
const NOTE := "Suggested from the world's seed. You can rename the settlement in Colony, the cat on its card."
const PET_ASK := "Name your cat"
const MUTED := UITheme.MUTED
# Text sizes come from the type scale (doc 23, "Type").
const LARGE := UITheme.TYPE_LARGE
const MEDIUM := UITheme.TYPE_MEDIUM
const SMALL := UITheme.TYPE_SMALL
## Sizes by the screen's height, as the windows': large from 1300 px tall (the concept's,
## on the 7680×2160 screen), small below 650 px.
const SIZES := {
	"large": {"width": 900, "margin": 24, "gap": 16, "ask": LARGE.lead, "field": LARGE.name, "button": 64, "verb": LARGE.lead, "main": LARGE.lead, "note": LARGE.body, "type": LARGE},
	"medium": {"width": 640, "margin": 16, "gap": 12, "ask": MEDIUM.lead, "field": MEDIUM.name, "button": 48, "verb": MEDIUM.lead, "main": MEDIUM.lead, "note": MEDIUM.body, "type": MEDIUM},
	"small": {"width": 480, "margin": 12, "gap": 8, "ask": SMALL.lead, "field": SMALL.name, "button": 38, "verb": SMALL.lead, "main": SMALL.lead, "note": SMALL.body, "type": SMALL},
}

var window: UIWindow
## Draws the suggestions and the coming cat's picture: FlagPlacementController, or a stand-in with
## suggestion(index), pet_suggestion(index) and pet_picture().
var names: Object
var _size: Dictionary = SIZES.medium
var _index := 0
var _suggested_pet := ""
var _column: VBoxContainer
var _line: HBoxContainer
var _choices: HBoxContainer
var _ask: Label
var _field: LineEdit
var _pet_ask: Label
var _pet_line: HBoxContainer
var _stacks: Array = []   # the settlement's column and the cat's, each a label over its field
var _pet_icon: TextureRect
var _pet_field: LineEdit
var _suggest: Button
var _note: Label
var _cancel: Button
var _found: Button


func _ready() -> void:
	UITheme.apply_surface(self)
	_column = VBoxContainer.new()
	add_child(_column)
	# The two names share a row, so the card is no taller for the cat: the settlement's under
	# its ask, the cat's beside it with its picture.
	_line = HBoxContainer.new()
	_column.add_child(_line)
	_stacks = [_stack(3.0), _stack(2.0)]
	_ask = _label("Name your settlement")
	_stacks[0].add_child(_ask)
	_field = _name_field("Name")
	_stacks[0].add_child(_field)
	_pet_ask = _label(PET_ASK)
	_stacks[1].add_child(_pet_ask)
	_pet_line = HBoxContainer.new()
	_stacks[1].add_child(_pet_line)
	_pet_icon = TextureRect.new()
	_pet_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pet_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pet_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pet_line.add_child(_pet_icon)
	_pet_field = _name_field("PetName")
	_pet_field.tooltip_text = "The cat comes with the flag. Leave it empty to keep the suggestion."
	_pet_line.add_child(_pet_field)
	_note = _label(NOTE)
	_column.add_child(_note)
	_choices = HBoxContainer.new()
	_column.add_child(_choices)
	_suggest = _button("Suggest another", false, "Draw the next name the world's seed suggests for the settlement")
	_suggest.pressed.connect(_next_suggestion)
	_choices.add_child(_suggest)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choices.add_child(spacer)
	_cancel = _button("Cancel", false, "Keep the flag tool and choose another place")
	_cancel.pressed.connect(func(): cancelled.emit())
	_choices.add_child(_cancel)
	_found = _button("Found the settlement", true, "Plant the flag here. Your dwarves arrive with it.")
	_found.name = "Found"
	_found.pressed.connect(_submit)
	_choices.add_child(_found)
	_apply_size()


## A new founding: the world's first suggestion, ready to keep or to type over.
func begin() -> void:
	_index = 0
	_field.text = String(names.suggestion(0)) if names != null else ""
	_suggested_pet = String(names.pet_suggestion(0)) if names != null else ""
	_pet_field.text = _suggested_pet
	_pet_field.placeholder_text = _suggested_pet
	# The picture is the cat that is coming, asked at the founding, when the wildlife owner is surely there.
	var icon := String(names.pet_picture()) if names != null else ""
	_pet_icon.texture = load(icon) if not icon.is_empty() else null
	_pet_icon.visible = _pet_icon.texture != null
	_check()
	var height := get_viewport_rect().size.y
	_size = SIZES.large if height >= 1300.0 else (SIZES.small if height < 650.0 else SIZES.medium)
	_apply_size()
	_field.grab_focus.call_deferred()
	_field.select_all.call_deferred()


## Over the world near the top, clear of the waiting flag at `spot` (its point on the screen)
## and of the dock.
func place_clear_of(spot: Vector2, dock_top: float) -> void:
	if window == null: return
	window.reset_size()
	var at := Vector2(roundf((get_viewport_rect().size.x - window.size.x) / 2.0), 76.0)
	if Rect2(at, window.size).grow(48.0).has_point(spot):
		at.y = spot.y + 72.0
		if at.y + window.size.y > dock_top - 8.0: at.y = spot.y - 120.0 - window.size.y
	window.position = at
	window.clamp_to_viewport()


func _next_suggestion() -> void:
	_index += 1
	var suggestion := String(names.suggestion(_index))
	if suggestion == SettlementName.clean(_field.text):
		_index += 1
		suggestion = String(names.suggestion(_index))
	_field.text = suggestion
	_field.caret_column = suggestion.length()
	_check()


## Found waits for a name in the rules, says the name it will found, and the note says why
## while it waits.
func _check() -> void:
	var valid := SettlementName.is_valid(_field.text)
	var pet_valid := _pet_valid()
	_found.disabled = not (valid and pet_valid)
	_found.text = "Found " + SettlementName.clean(_field.text) if valid else "Found the settlement"
	_note.text = NOTE if valid and pet_valid else SettlementName.RULE
	_note.add_theme_color_override("font_color", MUTED if valid and pet_valid else UITheme.TAG_TONES.blocked[1])
	# A cat's name outside the rules shows in the blocked colour, and the note says the rules.
	_pet_field.add_theme_color_override("font_color", UITheme.CARD_TITLE if pet_valid else UITheme.TAG_TONES.blocked[1])


## The cat's name keeps the settlement's rules, or is empty and takes the suggestion.
func _pet_valid() -> bool:
	return _pet_field.text.strip_edges().is_empty() or SettlementName.is_valid(_pet_field.text)


## An empty cat field keeps the suggestion; a name in the rules is kept as typed.
func _submit() -> void:
	if not SettlementName.is_valid(_field.text) or not _pet_valid(): return
	var pet := SettlementName.clean(_pet_field.text)
	found_requested.emit(SettlementName.clean(_field.text), pet if not pet.is_empty() else _suggested_pet)


func _on_field_input(event: InputEvent, field: LineEdit) -> void:
	if event.is_action_pressed("ui_cancel"):
		field.accept_event()
		cancelled.emit()


func _apply_size() -> void:
	var s := _size
	custom_minimum_size.x = float(s.width) - 8.0   # the window's frame brings 4 px a side
	for side: String in ["left", "right", "top", "bottom"]: add_theme_constant_override("margin_" + side, s.margin)
	for box: BoxContainer in [_column, _line, _pet_line, _choices, _stacks[0], _stacks[1]]: box.add_theme_constant_override("separation", s.gap)
	_ask.add_theme_font_size_override("font_size", s.ask)
	_pet_ask.add_theme_font_size_override("font_size", s.ask)
	_note.add_theme_font_size_override("font_size", s.note)
	_field.add_theme_font_size_override("font_size", s.field)
	_field.custom_minimum_size.y = float(s.button) + 8.0
	_pet_field.add_theme_font_size_override("font_size", s.field)
	_pet_field.custom_minimum_size.y = float(s.button) + 8.0
	_pet_icon.custom_minimum_size = Vector2(float(s.button), float(s.button))
	for button: Button in [_suggest, _cancel, _found]:
		button.custom_minimum_size.y = float(s.button)
		button.add_theme_font_size_override("font_size", s.main if button == _found else s.verb)
	_cancel.custom_minimum_size.x = float(s.button) * 2.6
	_found.custom_minimum_size.x = float(s.button) * 5.2
	if window != null and window.visible: window.reset_size()


## A column of the name row: a label over its field, taking `share` of the row.
func _stack(share: float) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_stretch_ratio = share
	_line.add_child(stack)
	return stack


## A name field in the card's look: Esc cancels the card, Enter founds, and each change is checked.
func _name_field(node_name: String) -> LineEdit:
	var field := LineEdit.new()
	field.name = node_name
	field.max_length = SettlementName.MAX_LENGTH
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_font_override("font", UITheme.display_font())
	field.add_theme_color_override("font_color", UITheme.CARD_TITLE)
	field.add_theme_color_override("caret_color", UITheme.TAG_TONES.waiting[0])
	field.add_theme_color_override("font_placeholder_color", MUTED)
	for state: String in ["normal", "focus"]: field.add_theme_stylebox_override(state, UITheme.cell_style("inset", 3))
	field.text_changed.connect(func(_text: String): _check())
	field.text_submitted.connect(func(_text: String): _submit())
	field.gui_input.connect(_on_field_input.bind(field))
	return field


func _button(text: String, main: bool, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	UITheme.apply_hearth_button(button, main)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return button


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", UITheme.body_font())
	label.add_theme_color_override("font_color", MUTED)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
