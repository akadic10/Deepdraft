extends VBoxContainer

## Colony dwarves' Pets section (doc 322): every pet the colony has as its dwarves are listed, a row each, with
## the Details card for the selected one at the left (PetDetailsCard).
## - A row carries what is live: the pet's own picture, its name over what kind it is, how hungry it is as a tag
##   (moss Fed, hay Hungry, rust Famished), what it is doing, its person with how well they know each other
##   (before it has one, who it is getting to know), and Locate.
## - A pet the slice hides says so, and can be neither selected nor located until the slice shows it.
## The words are the pet's own (WildlifeManager.pet_summary). ObjectExplorer keeps the selection and hosts the
## selected pet on the card while this section shows (DwarfRosterPanel.show_section). The colony has one pet
## today; every other one WildlifeManager.pets() comes to hold gets its row.
const Parts = preload("res://scripts/ui/RosterParts.gd")
const Card = preload("res://scripts/ui/PetDetailsCard.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const MEDIUM := UITheme.TYPE_MEDIUM
const FOOTER := {"one": "{count} pet · Select a row for details · Locate moves the camera",
	"other": "{count} pets · Select a row for details · Locate moves the camera"}

var explorer: Node            # ObjectExplorerController, while the window is open
var body: HBoxContainer       # the card and the table: Colony dwarves gives it the window's height
var card: VBoxContainer       # the Details card the explorer hosts the selected pet on
var _wildlife: Node
var _size: Dictionary = {}
var _compact := false
var _rows := {}               # pet -> its row's parts
var _detail_frame: PanelContainer
var _detail_empty: Label
var _heading_picture: Control
var _heading_pet: Label
var _heading_appetite: Label
var _heading_activity: Label
var _heading_person: Label
var _heading_action: Control
var _scroll: ScrollContainer
var _list: VBoxContainer
var _empty: Label
var _footer: Label
var _body_margin: MarginContainer
var _footer_margin: MarginContainer
var _textures := {}


func _ready() -> void:
	add_theme_constant_override("separation", 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	body = HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	_body_margin = Parts.margin(body, 12, 10, 0)
	add_child(_body_margin)
	_detail_frame = PanelContainer.new()
	_detail_frame.add_theme_stylebox_override("panel", UITheme.hearth_panel(true))
	body.add_child(_detail_frame)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_frame.add_child(details)
	_detail_empty = Parts.label("Select a pet\n\nIts picture, what kind it is and who it knows appear here.", MEDIUM.lead, UITheme.HEARTH_MUTED)
	_detail_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.add_child(_detail_empty)
	card = Card.new()
	card.hide()
	details.add_child(card)
	var table := VBoxContainer.new()
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_theme_constant_override("separation", 6)
	body.add_child(table)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	table.add_child(Parts.margin(heading, 8, 4))
	_heading_picture = Control.new()
	heading.add_child(_heading_picture)
	_heading_pet = Parts.label("PET", MEDIUM.small, UITheme.HEARTH_MUTED)
	heading.add_child(_heading_pet)
	_heading_appetite = Parts.label("APPETITE", MEDIUM.small, UITheme.HEARTH_MUTED)
	heading.add_child(_heading_appetite)
	_heading_activity = Parts.label("ACTIVITY", MEDIUM.small, UITheme.HEARTH_MUTED)
	_heading_activity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_heading_activity)
	_heading_person = Parts.label("ITS PERSON", MEDIUM.small, UITheme.HEARTH_MUTED)
	heading.add_child(_heading_person)
	_heading_action = Control.new()
	heading.add_child(_heading_action)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_scroll.mouse_force_pass_scroll_events = false
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = 100
	table.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 3)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_empty = Parts.label("No pets yet.\nA cat comes with the settlement flag.", MEDIUM.lead)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.custom_minimum_size.y = 70
	_list.add_child(_empty)
	_footer = Parts.label("", MEDIUM.small, UITheme.HEARTH_MUTED)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer_margin = Parts.margin(_footer, 12, 10)
	add_child(_footer_margin)


## The colony's pets, in the order they came. The section's tab counts them.
func pets() -> Array:
	if not is_instance_valid(_wildlife): _wildlife = get_tree().get_first_node_in_group("wildlife")
	return _wildlife.pets() if is_instance_valid(_wildlife) else []


## The first pet that can be selected becomes the selection, unless a pet already is: the section opens with its
## card filled, as the dwarves' does.
func select_first() -> void:
	if not is_instance_valid(explorer): return
	var listed := pets()
	for pet: Node3D in listed:
		if explorer.is_object_selected(_wildlife, pet): return
	for pet: Node3D in listed:
		if _wildlife.can_inspect(pet) and explorer.select_object(_wildlife, pet): return


func refresh() -> void:
	var listed := pets()
	for pet in _rows.keys():
		if not is_instance_valid(pet) or not pet in listed:
			var gone: Button = _rows[pet].button
			_list.remove_child(gone)
			gone.queue_free()
			_rows.erase(pet)
	for pet: Node3D in listed:
		if not _rows.has(pet): _build_row(pet)
		var row: Dictionary = _rows[pet]
		var data: Dictionary = _wildlife.pet_summary(pet)
		var inspectable: bool = _wildlife.can_inspect(pet)
		row.picture.texture = _texture(String(data.icon))
		row.name.text = data.title
		row.kind.text = data.kind
		Parts.set_tag(row.appetite, data.appetite, data.appetite_tone, int(_size.get("note", MEDIUM.small)))
		row.activity.text = data.activity
		row.note.visible = not inspectable
		row.person.text = data.person
		row.person_note.text = data.person_note
		row.person_note.visible = not String(data.person_note).is_empty()
		row.button.disabled = not inspectable
		row.locate.disabled = not inspectable
		row.button.set_pressed_no_signal(is_instance_valid(explorer) and explorer.is_object_selected(_wildlife, pet))
		row.button.tooltip_text = "%s · %s\n%s · %s\n%s" % [data.title, data.kind, data.activity, data.appetite, data.line]
		if not inspectable: row.button.tooltip_text += "\nChange slice level to select or locate this pet."
	_empty.visible = listed.is_empty()
	_detail_empty.visible = not card.visible
	_footer.text = Wording.fill(FOOTER, {"count": listed.size()})


func _build_row(pet: Node3D) -> void:
	var button := Parts.row()
	_list.add_child(button)
	var line := Parts.line(button)
	var picture := Parts.picture()
	line.add_child(UITheme.framed_picture(picture))   # its own picture, on the people tile
	var identity := VBoxContainer.new()
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	identity.add_theme_constant_override("separation", 1)
	line.add_child(identity)
	var name_label := Parts.label("", MEDIUM.lead)
	UITheme.apply_heading(name_label, MEDIUM.lead)
	identity.add_child(name_label)
	var kind := Parts.label("", MEDIUM.small, UITheme.HEARTH_MUTED)
	identity.add_child(kind)
	# The tag keeps to its words' width at the left of its column.
	var hunger := HBoxContainer.new()
	hunger.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(hunger)
	var appetite := Parts.tag("", "fine", MEDIUM.small)
	hunger.add_child(appetite)
	var work := VBoxContainer.new()
	work.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	work.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(work)
	var activity := Parts.label("", MEDIUM.body)
	work.add_child(activity)
	var note := Parts.label("On another slice", MEDIUM.small, UITheme.HEARTH_MUTED)
	work.add_child(note)
	var bond := VBoxContainer.new()
	bond.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bond.add_theme_constant_override("separation", 1)
	line.add_child(bond)
	var person := Parts.label("", MEDIUM.body)
	bond.add_child(person)
	var person_note := Parts.label("", MEDIUM.small, UITheme.HEARTH_MUTED)
	bond.add_child(person_note)
	var locate := UITheme.make_button("Locate", "Center the camera on this pet", Vector2(60, 30))
	locate.focus_mode = Control.FOCUS_ALL
	locate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	locate.pressed.connect(func():
		if is_instance_valid(pet) and is_instance_valid(_wildlife): _wildlife.perform_explorer_action(pet, "locate"))
	line.add_child(locate)
	Parts.ignore_mouse(line)
	button.pressed.connect(func():
		if is_instance_valid(pet) and is_instance_valid(explorer): explorer.select_object(_wildlife, pet)
		refresh())
	_rows[pet] = {"button": button, "picture": picture, "identity": identity, "name": name_label, "kind": kind,
		"hunger": hunger, "appetite": appetite, "activity": activity, "note": note, "bond": bond, "person": person,
		"person_note": person_note, "locate": locate}
	if not _size.is_empty():
		_size_row(_rows[pet])
		_fit_heading()


## The roster's sizes (DwarfRosterPanel.SIZES), and whether the screen is a narrow one, which trims the card and
## the name, appetite and person columns so the section is no wider than the dwarves'.
func apply_size(s: Dictionary, compact: bool) -> void:
	_size = s
	_compact = compact
	_detail_frame.custom_minimum_size.x = float(s.card) - (32.0 if compact else 0.0)
	_body_margin.add_theme_constant_override("margin_top", int(s.pad))
	Parts.pad(_footer_margin, int(s.pad))
	for heading: Label in [_heading_pet, _heading_appetite, _heading_activity, _heading_person]:
		heading.add_theme_font_size_override("font_size", s.heading)
	_heading_picture.custom_minimum_size.x = float(s.portrait) + (4.0 if compact else 8.0)   # the picture's tile with its margin
	_heading_pet.custom_minimum_size.x = _identity_width()
	_heading_appetite.custom_minimum_size.x = _appetite_width()
	_heading_person.custom_minimum_size.x = _person_width()
	_footer.add_theme_font_size_override("font_size", s.footer)
	_footer.custom_minimum_size.y = float(s.footer) + 6.0
	for words: Label in [_empty, _detail_empty]: words.add_theme_font_size_override("font_size", s.empty)
	card.apply_size(s)
	for row: Dictionary in _rows.values(): _size_row(row)
	_fit_heading()


func _size_row(row: Dictionary) -> void:
	var s := _size
	row.picture.custom_minimum_size.x = float(s.portrait) - (4.0 if _compact else 0.0)
	row.identity.custom_minimum_size.x = _identity_width()
	row.button.custom_minimum_size.y = float(s.row) - (2.0 if _compact else 0.0)
	row.name.add_theme_font_size_override("font_size", int(s.name))
	row.kind.add_theme_font_size_override("font_size", s.sub)
	row.hunger.custom_minimum_size.x = _appetite_width()
	row.activity.add_theme_font_size_override("font_size", s.activity)
	row.note.add_theme_font_size_override("font_size", s.note)
	row.bond.custom_minimum_size.x = _person_width()
	row.person.add_theme_font_size_override("font_size", s.activity)
	row.person_note.add_theme_font_size_override("font_size", s.note)
	row.locate.custom_minimum_size = s.locate
	row.locate.add_theme_font_size_override("font_size", s.button_font)


## The heading's last cell is as wide as a row's Locate, which its word can make wider than its size, and the
## scrollbar's gutter beside the rows: each column then sits under its heading.
func _fit_heading() -> void:
	var locate := float(_size.locate.x)
	for row: Dictionary in _rows.values(): locate = maxf(locate, row.locate.get_combined_minimum_size().x)
	_heading_action.custom_minimum_size.x = locate + _scroll.get_v_scroll_bar().get_combined_minimum_size().x


func _identity_width() -> float:
	return float(_size.identity) - (48.0 if _compact else 0.0)


func _appetite_width() -> float:
	return float(_size.mood) - (24.0 if _compact else 0.0)


func _person_width() -> float:
	return float(_size.person) - (40.0 if _compact else 0.0)


func _texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path): return null
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]
