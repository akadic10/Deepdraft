extends MarginContainer

## A small window that asks for a name (doc 23; doc 321, Rename on the cat's card): a field holding the current
## name, the rules under it, and Cancel and Done. A name keeps the settlement's rules (SettlementName: 3 to 24
## letters, spaces, hyphens and apostrophes, with the spaces at the ends gone); Done waits for a name in them and the
## rules turn red while it is not. Enter is Done, and Esc or Cancel leaves the name as it was. ObjectExplorerController
## registers and places the window (`ask_name`); this only asks, and says what was chosen through `chosen`.
signal chosen(new_name: String)
signal cancelled

const SettlementName = preload("res://scripts/components/SettlementName.gd")
const MUTED := UITheme.MUTED
# Text sizes come from the type scale (doc 23, "Type"), by the screen's height as the founding card's are.
const LARGE := UITheme.TYPE_LARGE
const MEDIUM := UITheme.TYPE_MEDIUM
const SMALL := UITheme.TYPE_SMALL
const SIZES := {
	"large": {"width": 620, "margin": 24, "gap": 16, "field": LARGE.name, "button": 64, "verb": LARGE.lead, "note": LARGE.body},
	"medium": {"width": 440, "margin": 16, "gap": 12, "field": MEDIUM.name, "button": 48, "verb": MEDIUM.lead, "note": MEDIUM.body},
	"small": {"width": 340, "margin": 12, "gap": 8, "field": SMALL.name, "button": 38, "verb": SMALL.lead, "note": SMALL.body},
}

var _size: Dictionary = SIZES.medium
var _column: VBoxContainer
var _field: LineEdit
var _note: Label
var _buttons: HBoxContainer
var _cancel: Button
var _done: Button


func _ready() -> void:
	UITheme.apply_surface(self)
	_column = VBoxContainer.new()
	add_child(_column)
	_field = UITheme.name_field()
	_field.name = "NameField"
	_field.max_length = SettlementName.MAX_LENGTH
	_field.text_changed.connect(func(_text: String): _check())
	_field.text_submitted.connect(func(_text: String): _submit())
	_field.gui_input.connect(_on_field_input)
	_column.add_child(_field)
	_note = Label.new()
	_note.text = SettlementName.RULE
	_note.add_theme_font_override("font", UITheme.body_font())
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_note)
	_buttons = HBoxContainer.new()
	_column.add_child(_buttons)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons.add_child(spacer)
	_cancel = _button("Cancel", false, "Keep the name as it was")
	_cancel.pressed.connect(func(): cancelled.emit())
	_buttons.add_child(_cancel)
	_done = _button("Done", true, "Keep this name")
	_done.name = "Done"
	_done.pressed.connect(_submit)
	_buttons.add_child(_done)
	_apply_size()


## A new question: the field holds `current`, selected so that typing replaces it.
func begin(current: String) -> void:
	_field.text = current
	var height := get_viewport_rect().size.y
	_size = SIZES.large if height >= 1300.0 else (SIZES.small if height < 650.0 else SIZES.medium)
	_apply_size()
	_check()
	_field.grab_focus.call_deferred()
	_field.select_all.call_deferred()


## Done waits for a name in the rules, and the line under the field says what they are, in red while it is not one.
func _check() -> void:
	var valid := SettlementName.is_valid(_field.text)
	_done.disabled = not valid
	_note.add_theme_color_override("font_color", MUTED if valid else UITheme.TAG_TONES.blocked[1])
	_field.add_theme_color_override("font_color", UITheme.CARD_TITLE if valid else UITheme.TAG_TONES.blocked[1])


func _submit() -> void:
	if SettlementName.is_valid(_field.text): chosen.emit(SettlementName.clean(_field.text))


func _on_field_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_field.accept_event()
		cancelled.emit()


func _apply_size() -> void:
	if _column == null: return
	custom_minimum_size.x = float(_size.width) - 8.0   # the window's frame brings 4 px a side
	for side: String in ["left", "right", "top", "bottom"]: add_theme_constant_override("margin_" + side, _size.margin)
	for box: BoxContainer in [_column, _buttons]: box.add_theme_constant_override("separation", _size.gap)
	_field.add_theme_font_size_override("font_size", _size.field)
	_field.custom_minimum_size.y = float(_size.button) + 8.0
	_note.add_theme_font_size_override("font_size", _size.note)
	for button: Button in [_cancel, _done]:
		button.custom_minimum_size = Vector2(float(_size.button) * (2.6 if button == _cancel else 3.2), float(_size.button))
		button.add_theme_font_size_override("font_size", _size.verb)


func _button(text: String, main: bool, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	UITheme.apply_hearth_button(button, main)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return button
