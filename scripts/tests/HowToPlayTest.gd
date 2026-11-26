extends SceneTree

## The How to play page (doc 23, "How to play"; doc 319 step 3). The data names only what exists:
## every row has a picture that resolves (a dock button, a menu entry, a time or view button, a good, a
## piece of furniture or a picture's path), every key is an input action or one of the mouse's words
## the Controls tab uses, no tab is too long for its row and no row too long to read. The page opens
## from the game menu (How to play… beside Settings…) and from the title screen (beside Settings…,
## under Load game…), shows a tab for each topic with the first open, swaps the rows when another tab is
## chosen, keeps the window one size whatever the topic, takes its keys from the input map, fits at
## 960×540, 1280×720 and 2560×1440 with no row wider than the inset, and Back and Esc go back.
## SaveManager is a stand-in, so nothing is loaded or saved.
const Pictures = preload("res://scripts/components/Pictures.gd")
var failures: Array[String] = []
var menu
var title
var registry
var content


class FakeSaves extends Node:
	signal save_finished(success: bool)
	signal autosave_finished(success: bool)
	func is_saving() -> bool: return false
	func is_loading() -> bool: return false
	func colony_saved_unix() -> int: return 0
	func save_slots() -> Array:
		return [{"id": "quick", "name": "Quick save", "exists": true, "saved_unix": int(Time.get_unix_time_from_system()) - 7200,
			"colony": "Brunhald", "season": "autumn", "day": 7, "year": 1, "hour": 20.5}, {"id": "auto", "name": "Autosave", "exists": false}]


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(90).timeout.connect(func(): push_error("HowToPlayTest timed out"); quit(1))
	await process_frame
	root.get_node("SaveManager").set_process(false)
	root.get_node("WorldClock").set_paused(true)
	registry = root.get_node("UIRegistry")
	content = root.get_node("ContentRegistry")
	menu = root.get_node("GameMenu")
	var saves := FakeSaves.new()
	root.add_child(saves)
	menu.saves = saves
	root.size = Vector2i(1280, 720)
	await _settle()
	_test_data()
	await _test_menu()
	await _test_sizes()
	await _test_title(saves)
	menu.saves = root.get_node("SaveManager")
	for failure in failures: push_error(failure)
	print("HOW_TO_PLAY_OK: the data, the page from the menu and the title, its tabs and rows, its keys, three sizes" if failures.is_empty()
		else "HOW_TO_PLAY_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── The data ─────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var topics: Array = registry.get_how_to_play().get("topics", [])
	_expect(topics.size() >= 5, "the page has its topics: %d" % topics.size())
	var panel = load("res://scripts/ui/HowToPlayPanel.gd").new()
	var mouse_words := {}
	for column: Array in registry.get_controls().columns:
		for group: Dictionary in column:
			for entry: Dictionary in group.get("entries", []):   # a group may be a setting instead
				for word: String in entry.get("keys", []): mouse_words[word] = true
	var seen := {}
	for topic: Dictionary in topics:
		var id := String(topic.id)
		_expect(not seen.has(id) and id == id.to_lower() and not id.contains(" "), "topic ids are used once and are codes: " + id)
		seen[id] = true
		_expect(String(topic.title).length() in range(3, 15), "a tab's title fits its tab: " + String(topic.title))
		_expect(String(topic.get("intro", "")).length() in range(20, 200), "topic %s has an intro to read in a breath" % id)
		_expect((topic.rows as Array).size() >= 2, "topic %s has rows" % id)
		for row: Dictionary in topic.rows:
			var where := "%s / %s" % [id, row.get("title", "?")]
			_expect(String(row.get("title", "")).length() in range(3, 30), "a row's title is short: " + where)
			_expect(String(row.get("text", "")).length() in range(20, 281), "a row's line is short, and there is one: " + where)
			_expect(panel._picture(row.get("picture", {})).texture != null, "its picture resolves: " + where)
			var spec: Dictionary = row.get("picture", {})
			if spec.has("furniture"): _expect(content.furniture.has(String(spec.furniture)), "its furniture is real: " + where)
			if spec.has("item"): _expect(content.items.has(String(spec.item)), "its good is real: " + where)
			for entry: Dictionary in row.get("keys", []):
				_expect(not String(entry.get("label", "")).is_empty(), "a key line says what it does: " + where)
				for named: Variant in entry.get("actions", []):
					for action: String in (named if named is Array else [named]):
						_expect(InputMap.has_action(action), "a key is an input action, not a typed key: %s in %s" % [action, where])
				for word: String in entry.get("keys", []):
					_expect(mouse_words.has(word), "a fixed key is a word the Controls tab uses: %s in %s" % [word, where])
	panel.free()


# ── From the game menu ───────────────────────────────────────────────────────

func _test_menu() -> void:
	var topics: Array = registry.get_how_to_play().topics
	menu.open()
	await _settle()
	var how = menu._buttons.how_to_play
	_expect(how.get_parent() == menu._buttons.settings.get_parent() and how.get_index() == 0 and menu._buttons.settings.get_index() == 1,
		"How to play… sits beside Settings…, before it")
	_expect(how.get_parent().get_parent() == menu._menu and how.get_parent().get_index() == menu._buttons.load.get_index() + 2,
		"and their row follows Load game… and New game…")
	_click(how.get_global_rect().get_center())
	await _settle()
	var page = menu._how_to_play
	_expect(menu.is_open() and page.visible and not menu._menu.visible and menu._title.text == "How to play",
		"How to play… opens its page inside the menu")
	_expect(page.tabs.size() == topics.size() and page.topic == String(topics[0].id), "a tab for each topic, the first open")
	_expect(page.tabs[page.topic].theme_type_variation == &"FamilyBlock", "the open topic's tab is the family block")
	_expect(_row_count(page) == (topics[0].rows as Array).size(), "the open topic's rows are shown: %d" % _row_count(page))
	_expect(menu.get_viewport().gui_get_focus_owner() == page.tabs[page.topic], "keyboard focus is on the open tab")
	for tile: TextureRect in _pictures(page):
		_expect(tile.texture != null, "every row has its picture")
	# Another tab replaces the rows.
	var second := String(topics[1].id)
	_click(page.tabs[second].get_global_rect().get_center())
	await _settle()
	_expect(page.topic == second and page.tabs[second].theme_type_variation == &"FamilyBlock"
		and page.tabs[String(topics[0].id)].theme_type_variation == &"", "choosing a tab opens its topic")
	_expect(_row_count(page) == (topics[1].rows as Array).size(), "and shows that topic's rows: %d" % _row_count(page))
	# The keys come from the input map.
	page.show_topic("getting_about")
	await _settle()
	var shown := _texts(page)
	_expect(shown.has(_key_text("time_pause")) and shown.has(_key_text("slice_toggle")) and shown.has("Right drag"),
		"Getting about shows the input map's keys, and the mouse in words: %s" % [_key_text("time_pause")])
	# Esc goes back to the menu, and Back does too.
	_key_escape()
	await _settle()
	_expect(menu.is_open() and menu._menu.visible and not page.visible, "Esc on the page goes back to the menu")
	menu._choose("how_to_play")
	await _settle()
	_expect(page.visible and page.topic == "getting_about", "the page opens on the topic last open")
	_click(page.back_button.get_global_rect().get_center())
	await _settle()
	_expect(menu.is_open() and menu._menu.visible and not page.visible, "Back goes back to the menu")
	menu.close()
	await _settle()


# ── Three screens ────────────────────────────────────────────────────────────

func _test_sizes() -> void:
	var topics: Array = registry.get_how_to_play().topics
	for viewport_size in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(2560, 1440)]:
		root.size = viewport_size
		await _settle()
		menu.open()
		await _settle()
		menu._show_page("menu")
		await _settle()
		var bounds := Rect2(Vector2.ZERO, Vector2(viewport_size))
		_expect(bounds.encloses(menu._frame.get_global_rect()), "the menu page still fits " + str(viewport_size))
		menu._show_page("how_to_play")
		var page = menu._how_to_play
		var first_size := Vector2.ZERO
		for topic: Dictionary in topics:
			page.show_topic(String(topic.id))
			await _settle()
			var frame: Rect2 = menu._frame.get_global_rect()
			_expect(bounds.encloses(frame), "the page fits with %s open at %s: %s" % [topic.id, viewport_size, frame])
			if first_size == Vector2.ZERO: first_size = frame.size
			_expect(frame.size.is_equal_approx(first_size), "the window keeps one size whatever the topic at %s: %s then %s" % [viewport_size, first_size, frame.size])
			var inset: Rect2 = page._scroll.get_global_rect()
			for node: Control in _everything(page._rows):
				if node.get_global_rect().end.x > inset.end.x + 1.0:
					_expect(false, "nothing is wider than the inset: %s in %s at %s (%s past %s)" % [node.get_class(), topic.id, viewport_size, node.get_global_rect().end.x, inset.end.x])
					break
			_expect(page._scroll.get_h_scroll_bar().max_value <= page._scroll.size.x + 1.0, "no sideways scrolling in %s at %s" % [topic.id, viewport_size])
		_expect(page.tabs.size() == topics.size() and page._tab_box.get_child_count() in range(1, 4), "the tabs stand in at most three rows: %d" % page._tab_box.get_child_count())
		menu.close()
		await _settle()
	root.size = Vector2i(1280, 720)
	await _settle()


# ── From the title screen ────────────────────────────────────────────────────

func _test_title(saves: Node) -> void:
	for viewport_size in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(2560, 1440)]:
		root.size = viewport_size
		title = load("res://scripts/ui/TitleScreen.gd").new()
		title.saves = saves
		title.menu = menu
		title.quit_game = func() -> void: pass
		root.add_child(title)
		await _settle()
		var order: Array = title._column.get_children()
		var load_at: int = order.find(title.buttons.load)
		var row: Node = title.buttons.how_to_play.get_parent()
		_expect(load_at >= 0 and order.find(row) == load_at + 1 and title.buttons.settings.get_parent() == row
			and title.buttons.how_to_play.get_index() == 0 and title.buttons.settings.get_index() == 1,
			"How to play… stands beside Settings…, under Load game…, on the title")
		var bounds := Rect2(Vector2.ZERO, Vector2(viewport_size))
		_expect(bounds.encloses(title._column.get_global_rect()) and bounds.encloses(title.buttons.exit.get_global_rect()),
			"the title's column and Exit game fit %s: %s" % [viewport_size, title._column.get_global_rect()])
		if viewport_size == Vector2i(1280, 720):
			title.buttons.how_to_play.pressed.emit()
			await _settle()
			_expect(menu.is_open() and menu._how_to_play.visible and menu._title.text == "How to play" and not menu._menu.visible,
				"How to play… opens the page on its own")
			_expect(menu._page == "how_to_play" and menu._title_page == "how_to_play", "the title's page leaves the menu page's own way back alone")
			_click(menu._how_to_play.back_button.get_global_rect().get_center())
			await _settle()
			_expect(not menu.is_open(), "Back closes it again, back to the title")
			menu.open_page("how_to_play")
			await _settle()
			_key_escape()
			await _settle()
			_expect(not menu.is_open(), "Esc closes it too")
		title.queue_free()
		await _settle()


# ── Helpers ──────────────────────────────────────────────────────────────────

## The rows the open topic shows: a row is an HBoxContainer; a rule between two is a separator.
func _row_count(page) -> int:
	return page._rows.get_children().filter(func(node: Node) -> bool: return node is HBoxContainer).size()


func _pictures(page) -> Array:
	return _everything(page._rows).filter(func(node: Node) -> bool: return node is TextureRect)


## Every label's text under the page's rows, for the words and keys to be looked for.
func _texts(page) -> Array:
	return _everything(page._rows).filter(func(node: Node) -> bool: return node is Label).map(func(label: Label) -> String: return label.text)


func _everything(node: Node) -> Array:
	var found: Array = []
	for child: Node in node.get_children():
		found.append(child)
		found.append_array(_everything(child))
	return found


func _key_text(action: String) -> String:
	return load("res://scripts/ui/DockIconButton.gd").key_text(action)


func _key_escape() -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = pressed
		root.push_input(event)


func _click(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		root.push_input(event, true)


func _settle() -> void:
	for frame in range(6): await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition and not message.is_empty(): failures.append(message)
