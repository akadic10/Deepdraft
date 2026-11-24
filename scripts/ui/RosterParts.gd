extends RefCounted

## The pieces Colony dwarves' sections build their lists and cards from (doc 322): a clipped label, a margin, a
## list row and the line its cells sit on, a picture's rectangle, and a status tag. Static: each section lays its
## own cells on the line.
## Used as: const Parts = preload("res://scripts/ui/RosterParts.gd")


## A one-line label that trims what does not fit.
static func label(text: String, font_size: int, color := UITheme.HEARTH_TEXT) -> Label:
	var made := Label.new()
	made.text = text
	made.clip_text = true
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	made.add_theme_font_size_override("font_size", font_size)
	made.add_theme_color_override("font_color", color)
	return made


## `child` across the window's width, `horizontal` px in from each side, with `top` px above it and `bottom`
## below (the same as above when left out).
static func margin(child: Control, horizontal: int, top: int, bottom := -1) -> MarginContainer:
	var made := MarginContainer.new()
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right"]: made.add_theme_constant_override("margin_" + side, horizontal)
	made.add_theme_constant_override("margin_top", top)
	made.add_theme_constant_override("margin_bottom", top if bottom < 0 else bottom)
	made.add_child(child)
	return made


## Sets the room above and below a margin's child.
static func pad(made: MarginContainer, vertical: int) -> void:
	made.add_theme_constant_override("margin_top", vertical)
	made.add_theme_constant_override("margin_bottom", vertical)


## A list row: a button in the list's look (a raised block, with a hay edge while its subject is selected).
static func row() -> Button:
	var button := Button.new()
	button.toggle_mode = true
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, UITheme.catalog_item_style(state in ["hover", "pressed", "hover_pressed"]))
	return button


## The line a row's cells sit on, filling the row within its padding.
static func line(button: Button) -> HBoxContainer:
	var made := HBoxContainer.new()
	made.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	made.offset_left = 8
	made.offset_right = -8
	made.offset_top = 4
	made.offset_bottom = -4
	made.add_theme_constant_override("separation", 10)
	button.add_child(made)
	return made


## A picture's rectangle, shown whole whatever size its tile takes.
static func picture() -> TextureRect:
	var made := TextureRect.new()
	made.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	made.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return made


## A status tag, as small as its words: `tone` is fine (moss), waiting (hay) or blocked (rust).
static func tag(text: String, tone: String, font_size: int) -> PanelContainer:
	var made := PanelContainer.new()
	made.add_child(Label.new())
	set_tag(made, text, tone, font_size)
	return made


## Gives a tag its words, tone and text size.
static func set_tag(made: PanelContainer, text: String, tone: String, font_size: int) -> void:
	made.add_theme_stylebox_override("panel", UITheme.cell_style("tag_" + tone, 3))
	var words: Label = made.get_child(0)
	words.text = text
	UITheme.format_label(words, false, font_size, UITheme.tag_ink(tone))


## A click anywhere on a row's line reaches the row, except on the buttons the line holds.
static func ignore_mouse(node: Node) -> void:
	if node is Button: return
	if node is Control: node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children(): ignore_mouse(child)
