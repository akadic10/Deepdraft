extends "res://scripts/tests/DwarfRosterTest.gd"

## Colony dwarves' sections (doc 322; doc 23, "Colony Dwarves"): a tab each along the window's top, Dwarves, Pets and a
## planned Livestock that is dimmed under a Planned tag and opens nothing. Pets lists every pet the colony has as the
## dwarves are listed: its own picture, its name over what kind it is, how hungry it is as a tag in its tone, what it is
## doing, its person with how well they know each other, and Locate, with the Details card for the selected one at the
## left (a still of it, who it likes best, the dwarves it knows as tags, Follow and Rename). The explorer hosts the
## selected pet on that card while the section shows and a dwarf on the dwarves' card while theirs does; anything else
## shows in the compact panel. The band names the section, the window keeps one size from section to section and fits
## above the dock at 960, 1280 and 2560, it opens on Dwarves, and Labor shows the dwarves' Work view from either.
## Real window manager, dock, camera, director, explorer and wildlife owner, with real cats and dwarves.
const HOME := Vector3i(44, 21, 44)
var wildlife
var cat
var page


func _run() -> void:
	create_timer(80).timeout.connect(func(): push_error("PetRosterTest timed out"); quit(1))
	await _setup_roster()
	var generator := root.get_node("WorldGenerator")
	generator.world_seed = 1234
	generator._build_noise_instances()
	wildlife = load("res://scripts/systems/WildlifeManager.gd").new()
	wildlife.name = "Wildlife"
	wildlife.camera_path = NodePath("../Camera")
	scene.add_child(wildlife)
	wildlife.set_process(false)
	for flag: String in ["initialized", "deer_initialized", "wolf_initialized", "duck_initialized"]: wildlife.set(flag, true)
	page = roster._pets
	_adopt_worker()
	idle_worker = _add_dwarf(510)
	await _test_tabs()
	await _test_no_pets()
	cat = wildlife.add_cat("cat:1", HOME, 7, "Biscuit", "ginger")
	await _test_the_pets_section()
	await _test_appetite_and_bonds()
	await _test_card_actions()
	await _test_a_second_pet()
	await _test_slice_and_world_picks()
	await _test_sections_and_the_window()
	await _test_sizes()
	if failures.is_empty(): print("PET_ROSTER_OK: the tabs with a planned Livestock, the Pets list and its Details card, appetite and bond words, Locate, Follow and Rename, a second pet, slice and world picks, the dwarves' card again, Labor, one window size and 960/1280/2560 layouts")
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)


func _title() -> String:
	return director._roster_window.get_title_label().text


## The explorer's own refresh and the page's, at once instead of on their timers.
func _refresh() -> void:
	explorer._refresh_selected()
	roster.refresh()
	await _settle()


func _test_tabs() -> void:
	dock._toggle_window("dwarves")
	await _settle()
	var tabs: Dictionary = roster._sections
	_expect(tabs.keys() == ["dwarves", "pets", "livestock"] and roster.section_ids() == ["dwarves", "pets"], "three tabs in the data's order, two of them sections today: %s" % [tabs.keys()])
	_expect(roster.section == "dwarves" and roster._dwarves_page.visible and not page.visible and _title() == "Colony dwarves", "the window opens on Dwarves, and the band says so")
	_expect(tabs.dwarves.button.text == "Dwarves  2" and tabs.dwarves.button.theme_type_variation == &"FamilyBlock" and tabs.pets.button.theme_type_variation == &"",
		"Dwarves counts the roster and is the shown tab: %s" % tabs.dwarves.button.text)
	var planned: Button = tabs.livestock.button
	_expect(planned.disabled and planned.text == "Livestock" and tabs.livestock.tag.get_child(0).text == "Planned" and planned.tooltip_text == "Livestock is planned. Animal keeping is not available yet.",
		"Livestock is dimmed under a Planned tag, and its hover says it is not available yet")
	_expect(planned.get_global_rect().encloses(tabs.livestock.tag.get_global_rect()) and tabs.livestock.tag.get_global_rect().position.x > planned.get_global_rect().position.x + planned.size.x * 0.5,
		"the Planned tag sits inside its tab, at the right")
	_click(planned.get_global_rect().get_center())
	await _settle()
	_expect(roster.section == "dwarves" and _title() == "Colony dwarves", "a click on the planned tab opens nothing")
	roster.show_section("livestock")
	_expect(roster.section == "dwarves", "nor does asking for it by name")


func _test_no_pets() -> void:
	var tab: Button = roster._sections.pets.button
	_expect(tab.text == "Pets" and tab.icon.resource_path == "res://assets/ui/icons/cat_tabby.png", "with no pet the tab counts none and wears the data's picture")
	_click(tab.get_global_rect().get_center())
	await _settle()
	_expect(roster.section == "pets" and page.visible and not roster._dwarves_page.visible and _title() == "Colony pets", "a click on Pets shows its section, and the band says Colony pets")
	_expect(page._rows.is_empty() and page._empty.visible and page._empty.text.begins_with("No pets yet.") and page._detail_empty.visible and not page.card.visible
		and page._footer.text.begins_with("0 pets"), "an empty section says a cat comes with the flag, and its card asks for a pick")
	_expect(not explorer.is_object_selected(director, worker) and explorer.selected_dwarf(director) == null and not explorer.get_compact_panel().visible,
		"the dwarf the dwarves' card showed is let go when the section changes")


func _test_the_pets_section() -> void:
	roster.show_section("dwarves")
	await _settle()
	var dwarves_rect: Rect2 = director._roster_window.get_global_rect()
	_expect(explorer.selected_dwarf(director) != null and roster._card.visible, "back on Dwarves the first dwarf is selected again")
	_click(roster._sections.pets.button.get_global_rect().get_center())
	await _settle()
	var tab: Button = roster._sections.pets.button
	_expect(tab.text == "Pets  1" and tab.icon.resource_path == cat.icon() and tab.theme_type_variation == &"FamilyBlock" and roster._sections.dwarves.button.theme_type_variation == &"",
		"the tab counts the cat, wears its own picture and is the shown one: %s %s" % [tab.text, tab.icon.resource_path])
	_expect(director._roster_window.get_global_rect() == dwarves_rect, "the window is the same size and place on either section: %s | %s" % [director._roster_window.get_global_rect(), dwarves_rect])
	var row: Dictionary = page._rows[cat]
	_expect(page._rows.size() == 1 and not page._empty.visible and row.name.text == "Biscuit" and row.kind.text == "Ginger cat" and row.picture.texture.resource_path == cat.icon(),
		"its row: its own picture, its name and what kind it is")
	_expect(row.appetite.get_child(0).text == "Fed" and row.appetite.get_theme_stylebox("panel") == UITheme.cell_style("tag_fine", 3) and row.activity.text == wildlife.words_of("activity", String(cat.activity))
		and row.person.text == "None yet" and not row.person_note.visible and not row.note.visible, "a fed cat with no person: a moss Fed tag, what it is doing, and None yet")
	_expect(page._footer.text == "1 pet · Select a row for details · Locate moves the camera", "the footer counts one pet: %s" % page._footer.text)
	_expect(explorer.is_object_selected(wildlife, cat) and row.button.button_pressed and page.card.visible and not page._detail_empty.visible and not explorer.get_compact_panel().visible,
		"the first pet is selected, and its card shows in the window instead of the compact panel")
	var card = page.card
	_expect(card._agent == cat and card._name_label.text == "Biscuit" and card._profession.text == "Ginger cat" and card._role_icon.texture.resource_path == cat.icon()
		and card._experience.text == "Knows nobody yet" and not card._experience_bar.visible and not card._tags.visible,
		"the card: its name, Ginger cat with its picture, and that it knows nobody yet; no bar, no tags")
	_expect(card._buttons.keys() == ["follow", "rename"] and card._buttons.follow.theme_type_variation == &"FamilyBlock" and card._buttons.rename.text == "Rename…",
		"its buttons are Follow, the main action, and Rename")
	_expect(is_instance_valid(card._portrait_model) and card._portrait_model.get_child_count() >= 3 and card._portrait.get_parent().texture == card._portrait.get_texture(),
		"its portrait is a still of the cat's own parts")
	_expect(row.button.get_global_rect().end.x <= page._scroll.get_global_rect().end.x and is_equal_approx(page._heading_person.get_global_rect().position.x, row.bond.get_global_rect().position.x),
		"the person's column sits under its heading (%.0f, %.0f)" % [page._heading_person.get_global_rect().position.x, row.bond.get_global_rect().position.x])


func _test_appetite_and_bonds() -> void:
	var row: Dictionary = page._rows[cat]
	var feeding: Dictionary = cat.definition.feeding
	cat.hunger = float(feeding.hungry_at) + 0.01
	await _refresh()
	_expect(row.appetite.get_child(0).text == "Hungry" and row.appetite.get_theme_stylebox("panel") == UITheme.cell_style("tag_waiting", 3), "a hungry cat wears a hay tag")
	cat.hunger = float(feeding.famished_at) + 0.01
	await _refresh()
	_expect(row.appetite.get_child(0).text == "Famished" and row.appetite.get_theme_stylebox("panel") == UITheme.cell_style("tag_blocked", 3)
		and row.button.tooltip_text.contains("Famished"), "a famished one a rust tag, and the row's hover says so")
	cat.hunger = 0.0
	cat.activity = "napping"
	cat.bonds.add(worker.dwarf_id, 12)
	await _refresh()
	var card = page.card
	_expect(row.activity.text == "Napping" and row.person.text == "None yet" and row.person_note.visible and row.person_note.text == "Getting to know %s" % worker.dwarf_name,
		"an acquaintance is not its person yet: None yet, getting to know them (%s | %s)" % [row.person.text, row.person_note.text])
	_expect(card._experience.text == "Getting to know %s" % worker.dwarf_name and card._tags.get_child_count() == 1
		and card._tags.get_child(0).get_child(0).text == "%s · Acquaintance" % worker.dwarf_name and card._tags.get_child(0).get_theme_stylebox("panel") == UITheme.cell_style("tag_waiting", 3),
		"the card says so, with the dwarf on a hay tag")
	cat.bonds.add(worker.dwarf_id, 60)
	cat.bonds.add(idle_worker.dwarf_id, 25)
	await _refresh()
	_expect(row.person.text == worker.dwarf_name and row.person_note.text == "Best friend", "its person is named with how well they know each other: %s · %s" % [row.person.text, row.person_note.text])
	_expect(card._experience.text == "Likes %s best" % worker.dwarf_name and card._tags.get_child_count() == 2
		and card._tags.get_child(0).get_child(0).text == "%s · Best friend" % worker.dwarf_name and card._tags.get_child(0).get_theme_stylebox("panel") == UITheme.cell_style("tag_fine", 3)
		and card._tags.get_child(1).get_child(0).text == "%s · Friend" % idle_worker.dwarf_name, "the card says who it likes best, its person first among the tags")
	# The card has room for four: the rest are counted on a last tag, named on its hover.
	var more: Array = []
	for id in [520, 521, 522, 523]:
		var dwarf = _add_dwarf(id)
		cat.bonds.add(dwarf.dwarf_id, 3)
		more.append(dwarf)
	await _refresh()
	var last: Control = card._tags.get_child(card._tags.get_child_count() - 1)
	_expect(card._tags.get_child_count() == 5 and last.get_child(0).text == "and 2 more" and last.tooltip_text.count("Acquaintance") == 2,
		"six known: four tags and \"and 2 more\", whose hover names them (%d tags, %s)" % [card._tags.get_child_count(), last.get_child(0).text])
	_expect(roster._sections.dwarves.button.text == "Dwarves  6", "the Dwarves tab counts on while Pets shows: %s" % roster._sections.dwarves.button.text)


func _test_card_actions() -> void:
	var row: Dictionary = page._rows[cat]
	var card = page.card
	var zoom: float = rig._target_zoom
	rig._target_pos = Vector3.ZERO
	_click(row.locate.get_global_rect().get_center())
	_expect(rig._target_pos == cat.global_position + Vector3(0, 1.5, 0) and rig._target_zoom == zoom, "Locate moves the camera to the cat and keeps the zoom")
	_click(card._buttons.follow.get_global_rect().get_center())
	await _refresh()
	_expect(rig.is_following(cat) and card._follow.text == "Stop following", "Follow follows the cat and says it is on")
	_click(card._buttons.follow.get_global_rect().get_center())
	await _refresh()
	_expect(not rig.is_following(cat) and card._follow.text == "Follow", "and pressed again it stops")
	_click(card._buttons.rename.get_global_rect().get_center())
	await _settle()
	var body = explorer._name_body
	_expect(manager.is_open("rename") and body != null and body._field.text == "Biscuit", "Rename opens the small window on its name")
	body._field.text = "Marmalade"
	body._field.text_changed.emit("Marmalade")
	body._submit()
	await _refresh()
	_expect(not manager.is_open("rename") and cat.pet_name == "Marmalade" and row.name.text == "Marmalade" and card._name_label.text == "Marmalade" and manager.is_open("dwarves"),
		"Done names the cat, on its row and on its card")


func _test_a_second_pet() -> void:
	var soot: Node3D = wildlife.add_cat("cat:2", HOME + Vector3i(3, 0, 1), 9, "Soot", "black")
	await _refresh()
	var tab: Button = roster._sections.pets.button
	_expect(page._rows.size() == 2 and tab.text == "Pets  2" and tab.icon.resource_path == cat.icon() and page._footer.text.begins_with("2 pets ·"),
		"a second pet gets its row: the tab and the footer count two, and the tab keeps the first one's picture")
	var row: Dictionary = page._rows[soot]
	_expect(row.name.text == "Soot" and row.kind.text == "Black cat" and row.picture.texture.resource_path == soot.icon() and soot.icon() != cat.icon() and row.person.text == "None yet",
		"its row is its own: Soot, a black cat with its own picture and no person yet")
	_expect(page._list.get_child(page._rows[cat].button.get_index() + 1) == row.button, "it is listed after the cat that came first")
	_click(row.button.get_global_rect().position + Vector2(100, 20))
	await _settle()
	_expect(explorer.is_object_selected(wildlife, soot) and row.button.button_pressed and not page._rows[cat].button.button_pressed
		and page.card._agent == soot and page.card._name_label.text == "Soot" and page.card._profession.text == "Black cat" and not page.card._tags.visible,
		"a click on its row selects it, and the card is its")
	wildlife.animals.erase(soot)
	soot.queue_free()
	await _refresh()
	_expect(page._rows.size() == 1 and not page.card.visible and page._detail_empty.visible and roster._sections.pets.button.text == "Pets  1", "a pet that is gone leaves the list and the card")


func _test_slice_and_world_picks() -> void:
	var row: Dictionary = page._rows[cat]
	_click(row.button.get_global_rect().position + Vector2(100, 20))
	await _settle()
	_expect(explorer.is_object_selected(wildlife, cat) and page.card.visible, "the cat is picked again")
	# The slice hides the cat: it stays listed, and can be neither selected nor located.
	wildlife.apply_slice(19)
	await _refresh()
	_expect(not explorer.is_object_selected(wildlife, cat) and not page.card.visible and page._detail_empty.visible, "a cat the slice hides is let go")
	_expect(row.button.disabled and row.locate.disabled and row.note.visible and row.note.text == "On another slice" and row.button.tooltip_text.contains("Change slice level"),
		"its row says it is on another slice, with the row and Locate off")
	wildlife.apply_slice(127)
	await _refresh()
	_expect(not row.button.disabled and not row.locate.disabled and not row.note.visible, "and they come back with the slice")
	# A dwarf picked in the world while Pets shows is not this section's: the compact panel has it.
	director.inspect_dwarf(worker)
	await _refresh()
	_expect(explorer.is_object_selected(director, worker) and explorer.get_compact_panel().visible and not page.card.visible and page._detail_empty.visible
		and not row.button.button_pressed and not roster._card.visible, "a dwarf picked while Pets shows goes to the compact panel")
	# And the cat picked in the world comes onto the card.
	explorer.select_object(wildlife, cat)
	await _refresh()
	_expect(page.card.visible and page.card._agent == cat and not explorer.get_compact_panel().visible and row.button.button_pressed, "the cat picked in the world shows on the section's card")


func _test_sections_and_the_window() -> void:
	# Back to Dwarves: the pet is let go, the first dwarf is picked and the dwarves' card has it.
	_click(roster._sections.dwarves.button.get_global_rect().get_center())
	await _settle()
	_expect(roster.section == "dwarves" and _title() == "Colony dwarves" and roster._dwarves_page.visible and not page.visible, "a click on Dwarves shows the dwarves again")
	_expect(not explorer.is_object_selected(wildlife, cat) and explorer.selected_dwarf(director) != null and roster._card.visible and roster._card._agent == explorer.selected_dwarf(director)
		and not explorer.get_compact_panel().visible and not page.card.visible, "the cat is let go, and the first dwarf shows on the dwarves' card")
	# While Dwarves shows, the cat picked in the world is the compact panel's, as before.
	explorer.select_object(wildlife, cat)
	await _refresh()
	_expect(explorer.get_compact_panel().visible and not roster._card.visible and roster._detail_empty.visible, "the cat picked while Dwarves shows goes to the compact panel")
	# Labor asks for the dwarves' Work view from Pets.
	roster.show_section("pets")
	await _settle()
	director.open_work_view()
	await _settle()
	_expect(roster.section == "dwarves" and roster._work_view and roster._work_heading.visible and _title() == "Colony dwarves", "Labor shows the dwarves' Work view from the Pets section")
	roster.set_work_view(false)
	# Closing on Pets lets the pet go, and the window opens on Dwarves again.
	roster.show_section("pets")
	await _settle()
	_expect(explorer.is_object_selected(wildlife, cat), "Pets picks the cat again")
	_key(KEY_ESCAPE)
	_expect(not manager.is_open("dwarves") and not explorer.is_object_selected(wildlife, cat) and not roster.is_processing(), "Escape closes the window and lets the pet go")
	dock._toggle_window("dwarves")
	await _settle()
	_expect(roster.section == "dwarves" and _title() == "Colony dwarves" and roster._sections.dwarves.button.theme_type_variation == &"FamilyBlock", "it opens on Dwarves, whatever it showed last")


func _test_sizes() -> void:
	cat.bonds.add(worker.dwarf_id, 0)
	for resolution in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(2560, 1440)]:
		root.size = resolution
		director._roster_window.position = Vector2(24, 76)
		roster.show_section("dwarves")
		await _settle()
		var dwarves_rect: Rect2 = director._roster_window.get_global_rect()
		roster.show_section("pets")
		await _settle()
		var bounds := Rect2(Vector2.ZERO, Vector2(resolution))
		var rect: Rect2 = director._roster_window.get_global_rect()
		_expect(bounds.encloses(rect) and rect.end.y <= dock._dock_panel.position.y - 8, "Pets fits above the dock at %s" % resolution)
		_expect(rect == dwarves_rect, "and is the dwarves' size there (%s | %s)" % [rect, dwarves_rect])
		var strip: Rect2 = roster._sections.dwarves.button.get_global_rect().merge(roster._sections.livestock.button.get_global_rect())
		_expect(rect.encloses(strip) and roster._sections.livestock.button.get_global_rect().encloses(roster._sections.livestock.tag.get_global_rect()), "the tabs and the Planned tag stay in the window at %s" % resolution)
		var row: Dictionary = page._rows[cat]
		_expect(rect.encloses(page.card.get_global_rect()) and page.card._buttons.rename.get_global_rect().end.y <= page._detail_frame.get_global_rect().end.y
			and not page._detail_frame.get_global_rect().intersects(page._scroll.get_global_rect()), "the card and its buttons stay inside it at %s" % resolution)
		_expect(rect.encloses(row.locate.get_global_rect()) and row.button.size.y <= float(roster._size.row) and row.bond.get_global_rect().end.x <= row.locate.get_global_rect().position.x,
			"the row keeps its size, its person and Locate at %s" % resolution)
		_expect(page.card._heading.visible == (resolution.y >= 650), "the card's DETAILS heading shows from 650 px tall (%s)" % resolution)
	root.size = Vector2i(1280, 720)
	_key(KEY_ESCAPE)
