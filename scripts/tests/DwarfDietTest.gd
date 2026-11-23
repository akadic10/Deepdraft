extends "res://scripts/tests/DwarfFoodTest.gd"

## A balanced diet (doc 41): every food has a kind the diet knows; a kind is remembered for three
## days; one kind alone wears on a dwarf only after three days of it, three kinds lift it and
## four lift it more, in mood and in work; the thought reads from its id and has its lines; a
## hungry dwarf counts a kind nearer the longer it has gone without it, so it takes the kinds in
## turn; a fish to grill does not come first straight after fish; the sheet shows the kinds;
## and the memory is saved with the dwarf.
const TROUT := "base:item:trout"
const CARROT := "base:item:carrot"
const MOREL := "base:item:morel"
const NEAR := Vector3i(40, 20, 44)   # the zone's nearest cell to the worker
const FAR := Vector3i(43, 20, 44)    # and its farthest, three blocks further
var _diet_script
var _config: Dictionary


func _run() -> void:
	create_timer(120).timeout.connect(func(): push_error("Diet test timed out"); quit(1))
	await _setup_crafting_fixture()
	for node in drops._loose.keys(): drops.take(node); node.free()
	_diet_script = load("res://scripts/components/DwarfDiet.gd")
	_config = tasks.get_config_section("food").diet
	_data()
	_memory_and_steps()
	_mood_and_work()
	_lean()
	await _meals()
	await _turns()
	_grill_turn()
	_saving()
	await _sheet()
	for failure in failures: push_error(failure)
	print("DWARF_DIET_OK: kinds, memory, steps, mood, work, the lean, a wanted kind, nine meals in turn, grilling's turn, saving and the sheet" if failures.is_empty() else "DWARF_DIET_FAIL")
	quit(0 if failures.is_empty() else 1)


func _food(key: String) -> Dictionary:
	return drops.food_definition(key)


func _data() -> void:
	var ids: Array = _config.kinds.map(func(kind: Dictionary) -> String: return String(kind.id))
	_expect(ids == ["fruit", "vegetables", "fish", "mushrooms"], "the diet has four kinds of food: %s" % [ids])
	var counts := {}
	for key: String in drops.edible_keys():
		var kinds: Array = _diet_script.kinds_of(_food(key))
		_expect(kinds.size() == 1 and kinds[0] in ids, "every food is of a kind the diet knows: " + key)
		for kind: String in kinds: counts[kind] = int(counts.get(kind, 0)) + 1
	_expect(counts == {"fruit": 5, "vegetables": 8, "fish": 5, "mushrooms": 3}, "five fruits, eight vegetables with wild garlic, five fish and three mushrooms: %s" % [counts])
	_expect(_diet_script.kinds_of({"kinds": ["fish", "vegetables"]}) == ["fish", "vegetables"] and _diet_script.kinds_of({}).is_empty(),
		"a dish of several kinds names them all, and a good with none counts for none")
	for kind: Dictionary in _config.kinds:
		_expect(String(kind.icon).begins_with("res://assets/ui/icons/food_") and ResourceLoader.exists(String(kind.icon)), "a kind has its Hearthblock tile: " + String(kind.id))
	var mood = load("res://scripts/components/DwarfMood.gd")
	var journal: Dictionary = root.get_node("ColonyJournal").config.lines
	var step_ids: Array = _config.steps.map(func(step: Dictionary) -> String: return String(step.id))
	_expect(step_ids == ["same_food", "well_fed", "rich_table"], "the diet's steps: %s" % [step_ids])
	for step: Dictionary in _config.steps:
		_expect(mood.thought_text(String(step.id)) == String(step.words) and not String(step.words).is_empty(), "a step's thought reads from its id: " + String(step.id))
		_expect(not (journal.get(String(step.id), []) as Array).is_empty(), "a step's thought has its journal lines: " + String(step.id))
	_expect(root.get_node("DwarfAssets").get_social_data().complaint_pictures.has("same_food"), "the same food is a grumble with its picture in a chat")


func _memory_and_steps() -> void:
	var diet = _diet_script.new()
	_expect(diet.eaten().is_empty() and diet.step().is_empty() and is_equal_approx(diet.work_multiplier(), 1.0), "no meal, no step")
	diet.ate(_food(BLUEBERRY))
	_expect(diet.eaten() == ["fruit"] and diet.step().is_empty(), "one kind is no hardship at first")
	diet.clock_tick(71.0)
	diet.ate(_food(APPLE))
	_expect(diet.eaten() == ["fruit"] and diet.step().is_empty(), "nor before three days of it")
	diet.clock_tick(1.5)
	_expect(String(diet.step().get("id", "")) == "same_food" and is_equal_approx(diet.happiness(), -0.05) and is_equal_approx(diet.work_multiplier(), 0.95),
		"three days of one kind: the same food every day, 5 happiness and 5% of working speed")
	diet.ate(_food(TROUT))
	_expect(diet.eaten() == ["fruit", "fish"] and diet.step().is_empty() and is_zero_approx(diet.happiness()), "two kinds give and take nothing")
	diet.ate(_food(CARROT))
	_expect(String(diet.step().get("id", "")) == "well_fed" and is_equal_approx(diet.happiness(), 0.05) and is_equal_approx(diet.work_multiplier(), 1.05),
		"three kinds: well fed, 5 happiness and 5% faster")
	diet.ate(_food(MOREL))
	_expect(diet.eaten() == ["fruit", "vegetables", "fish", "mushrooms"] and String(diet.step().get("id", "")) == "rich_table"
		and is_equal_approx(diet.happiness(), 0.08) and is_equal_approx(diet.work_multiplier(), 1.05), "four kinds: a rich table, 8 happiness and 5% faster")
	# The fruit was eaten 1.5 hours before the rest: it is forgotten first, and the others together.
	diet.clock_tick(70.0)
	_expect(diet.eaten().size() == 4, "a kind is remembered for three days")
	diet.clock_tick(1.0)
	_expect(diet.eaten() == ["vegetables", "fish", "mushrooms"] and String(diet.step().get("id", "")) == "well_fed", "and forgotten after them: %s" % [diet.eaten()])
	diet.clock_tick(1.5)
	_expect(diet.eaten().is_empty() and diet.step().is_empty(), "with nothing remembered no step holds")
	# One kind left after others fall away is three days of one kind already.
	diet = _diet_script.new()
	diet.ate(_food(BLUEBERRY))
	diet.clock_tick(24.0)
	diet.ate(_food(TROUT))
	_expect(diet.step().is_empty(), "two kinds, one a day older")
	diet.clock_tick(47.0)
	diet.ate(_food(TROUT))
	diet.clock_tick(2.0)
	_expect(diet.eaten() == ["fish"] and String(diet.step().get("id", "")) == "same_food", "fish alone since the fruit was forgotten is the same food every day")


func _mood_and_work() -> void:
	var food = worker._food
	var mood = worker.get_mood()
	food.value = 1.0
	food.diet.since = {}
	food.diet.eating_hours = 72.0
	var plain: float = mood.value()
	_expect(mood.thoughts().all(func(thought: Dictionary) -> bool: return thought.id not in ["same_food", "well_fed", "rich_table"]), "no diet thought without a step")
	food.diet.since = {"fruit": 2.0}
	var thought: Dictionary = _thought(mood, "same_food")
	_expect(is_equal_approx(mood.value(), plain - 0.05) and is_equal_approx(food.work_multiplier(), 0.95), "one kind for three days takes 5 happiness and 5% of working speed")
	_expect(thought.get("text") == "The same food every day" and int(thought.get("points", 0)) == -5 and float(thought.get("hours", 0.0)) < 0.0
		and thought.get("effect") == "Work speed −5% until they eat another kind of food" and String(thought.get("help", "")).contains("second kind"),
		"its thought says what it costs and what helps: %s" % [thought])
	_expect(mood.strongest_negative_thought().get("reason") == "The same food every day", "and it is what weighs on a dwarf with no other trouble")
	# Hunger and the diet multiply; the hunger thought still names hunger's own share.
	food.value = 0.3
	_expect(is_equal_approx(food.work_multiplier(), 0.9 * 0.95) and is_equal_approx(food.hunger_work_multiplier(), 0.9)
		and _thought(mood, "hungry").get("effect") == "Work speed −10% until fed" and food.describe().effects == "Work speed −10% · Happiness −5",
		"hunger and the diet both slow the work, each named by its own share")
	food.value = 1.0
	food.diet.since = {"fruit": 2.0, "fish": 30.0, "mushrooms": 60.0}
	thought = _thought(mood, "well_fed")
	_expect(is_equal_approx(mood.value(), plain + 0.05) and is_equal_approx(food.work_multiplier(), 1.05) and int(thought.get("points", 0)) == 5
		and thought.get("effect") == "Work speed +5% while their meals stay this varied", "three kinds give 5 happiness and 5%% more working speed: %s" % [thought])
	food.diet.since["vegetables"] = 5.0
	thought = _thought(mood, "rich_table")
	_expect(is_equal_approx(mood.value(), plain + 0.08) and thought.get("text") == "A rich table" and int(thought.get("points", 0)) == 8, "four kinds give 8: %s" % [thought])
	food.diet.since = {}


func _thought(mood, id: String) -> Dictionary:
	for thought: Dictionary in mood.thoughts():
		if thought.id == id: return thought
	return {}


## A food counts nearer the longer the dwarf has gone without its kind, up to lean_blocks.
func _lean() -> void:
	var diet = _diet_script.new()
	_expect(is_equal_approx(diet.lean(_food(TROUT)), 16.0) and is_zero_approx(diet.lean({})), "a kind never eaten counts 16 blocks nearer")
	diet.ate(_food(BLUEBERRY))
	_expect(is_zero_approx(diet.lean(_food(BLUEBERRY))) and is_zero_approx(diet.lean(_food(APPLE))) and is_equal_approx(diet.lean(_food(TROUT)), 16.0),
		"a kind just eaten counts no nearer, whichever food of it")
	diet.clock_tick(36.0)
	_expect(is_equal_approx(diet.lean(_food(BLUEBERRY)), 8.0), "and half way through the memory, half the lean")
	_expect(is_equal_approx(diet.lean({"kinds": ["fruit", "fish"]}), 16.0), "a dish counts by the kind gone without longest")
	# Loose food: a trout ten blocks further than the blueberries is taken when fish is wanted, and
	# one twenty blocks further is not.
	var from := Vector3i(60, 20, 60)
	var keys: Array[String] = [BLUEBERRY, TROUT]
	var margins := {BLUEBERRY: 0.0, TROUT: 16.0}
	drops.spawn_drop(BLUEBERRY, 1, Vector3i(64, 21, 60))
	drops.spawn_drop(TROUT, 1, Vector3i(74, 21, 60))
	_expect(_loose_pick(keys, from, {}) == BLUEBERRY and _loose_pick(keys, from, margins) == TROUT, "a kind gone without is taken ten blocks further")
	for node in drops._loose.keys(): drops.take(node); node.free()
	drops.spawn_drop(BLUEBERRY, 1, Vector3i(64, 21, 60))
	drops.spawn_drop(TROUT, 1, Vector3i(84, 21, 60))
	_expect(_loose_pick(keys, from, margins) == BLUEBERRY, "but not twenty blocks further")
	for node in drops._loose.keys(): drops.take(node); node.free()
	# Stored food goes by the same margins.
	_store_at(BLUEBERRY, 6, NEAR)
	_store_at(TROUT, 6, FAR)
	var query := {}
	stockpiles.advance_material_quote(keys, worker.current_cell(), query, Time.get_ticks_usec() + 1000000, {}, -1, "", "", 0.0, 0.0, {})
	var plain := String(query.best.get("key", ""))
	query = {}
	stockpiles.advance_material_quote(keys, worker.current_cell(), query, Time.get_ticks_usec() + 1000000, {}, -1, "", "", 0.0, 0.0, margins)
	_expect(plain == BLUEBERRY and String(query.best.get("key", "")) == TROUT, "stored food too: the nearer without margins, the wanted kind with them")
	_clear_food()


func _loose_pick(keys: Array[String], from: Vector3i, margins: Dictionary) -> String:
	var query := {}
	drops.advance_material_quote(keys, from, query, Time.get_ticks_usec() + 1000000, {}, -1, "", "", false, 0.0, 0.0, margins)
	return String(query.best.get("key", ""))


func _store_at(key: String, count: int, cell: Vector3i) -> void:
	zone.cell_stacks[cell] = {"item": key, "count": count}
	drops.restore_stored_item(key, cell, count)
	stockpiles._totals[key] = count


## Through a real dwarf: fruit near and fish three blocks further. After fruit it takes the fish,
## the meal is remembered, and with both fresh in mind it takes the nearer again.
func _meals() -> void:
	_clear_food()
	_store_at(BLUEBERRY, 6, NEAR)
	_store_at(TROUT, 6, FAR)
	worker._food.diet.since = {"fruit": 0.0}
	worker._food.diet.eating_hours = 0.0
	worker._food.last_meal = BLUEBERRY
	_hungry(worker)
	_expect(await _food_phase("walking") and worker._food._quote.key == TROUT, "after fruit a hungry dwarf walks past the blueberries for the trout: %s" % [worker._food._quote.get("key", "")])
	_expect(await _food_phase("eating"), "it collects the trout")
	await _finish_food()
	_expect(worker._food.last_meal == TROUT and worker._food.diet.eaten() == ["fruit", "fish"] and float(worker._food.diet.since.fish) < 0.5,
		"the meal's kind is remembered: %s" % [worker._food.diet.since])
	# Back where it started, where the blueberries are the nearer again.
	worker._idle_behavior.cancel()
	worker.stop_walking()
	worker.position = Vector3(40.5, 21, 39.5)
	_hungry(worker)
	_expect(await _food_phase("walking") and worker._food._quote.key == BLUEBERRY, "with both kinds fresh in mind it takes the nearer food: %s" % [worker._food._quote.get("key", "")])
	worker._food.cancel()
	_clear_food()


## Three kinds side by side in the stores, and a meal every eight hours: the dwarf takes them in
## turn (the nearer a little more often, never the same twice running), so all three stay in mind
## and it is well fed from its third meal on.
func _turns() -> void:
	_clear_food()
	_store_at(BLUEBERRY, 9, NEAR)
	_store_at(CARROT, 9, Vector3i(41, 20, 44))
	_store_at(TROUT, 9, Vector3i(42, 20, 44))
	var food = worker._food
	food.diet.since = {}
	food.diet.eating_hours = 0.0
	food.last_meal = ""
	var meals: Array[String] = []
	var fewest := 9
	for meal in range(9):
		worker._idle_behavior.cancel()
		worker.stop_walking()
		worker.position = Vector3(40.5, 21, 39.5)
		_hungry(worker)
		if not await _food_phase("eating"): break
		await _finish_food()
		meals.append(String(food.last_meal))
		food.clock_tick(8.0)
		if meal >= 2: fewest = mini(fewest, food.diet.eaten().size())
	var twice_running := false
	for i in range(1, meals.size()):
		if meals[i] == meals[i - 1]: twice_running = true
	_expect(meals.size() == 9 and meals.slice(0, 3) == [BLUEBERRY, CARROT, TROUT] and not twice_running
		and [BLUEBERRY, CARROT, TROUT].all(func(key: String) -> bool: return meals.count(key) >= 2),
		"three kinds side by side are taken in turn: the nearest first, each at least twice in nine meals, none twice running: %s" % [meals])
	_expect(fewest == 3 and food.diet.step().get("id") == "well_fed", "so all three stay in mind, and the dwarf is well fed from its third meal on")
	_clear_food()
	food.diet.since = {}


## A fish to grill comes first, but not straight after a meal of fish (CampfireGrillTest has the fire).
func _grill_turn() -> void:
	var grill: Array[String] = drops.grill_keys()
	worker._food.last_meal = ""
	_expect(not worker._food._same_kind_again(grill), "before any meal a fish to grill comes first")
	worker._food.last_meal = BLUEBERRY
	_expect(not worker._food._same_kind_again(grill), "and after fruit")
	for key: String in [TROUT, "base:item:dried_fish"]:
		worker._food.last_meal = key
		_expect(worker._food._same_kind_again(grill), "but not straight after fish: " + key)
	worker._food.last_meal = ""


func _saving() -> void:
	worker._food.diet.since = {"fruit": 3.5, "fish": 40.0}
	worker._food.diet.eating_hours = 55.0
	var saved: Dictionary = JSON.parse_string(JSON.stringify(worker.serialize_state()))
	_expect(saved.food.diet == {"eating_hours": 55.0, "kinds": {"fruit": 3.5, "fish": 40.0}}, "a dwarf's save holds its diet: %s" % [saved.food.diet])
	worker._food.diet.since = {}
	worker._food.diet.eating_hours = 0.0
	worker.restore_saved_runtime(saved)
	_expect(worker._food.diet.eaten() == ["fruit", "fish"] and is_equal_approx(float(worker._food.diet.since.fish), 40.0) and is_equal_approx(worker._food.diet.eating_hours, 55.0),
		"and a load brings it back: %s" % [worker._food.diet.serialize()])
	var diet = _diet_script.new()
	diet.restore({"eating_hours": 500.0, "kinds": {"fruit": 80.0, "fish": 10.0}})
	_expect(diet.eaten() == ["fish"] and is_equal_approx(diet.eating_hours, 72.0), "a kind older than the memory is not kept")


func _sheet() -> void:
	worker._food.diet.since = {"fruit": 3.0, "fish": 40.0, "mushrooms": 0.4}
	worker._food.diet.eating_hours = 72.0
	var diet: Dictionary = worker._food.describe().diet
	var lit: Array = diet.kinds.filter(func(kind: Dictionary) -> bool: return kind.eaten).map(func(kind: Dictionary) -> String: return String(kind.id))
	_expect(diet.count == 3 and diet.step == "well_fed" and diet.line == "Well fed" and diet.tone == "good" and lit == ["fruit", "fish", "mushrooms"],
		"the sheet's diet: three kinds, well fed: %s" % [diet])
	_expect(diet.kinds[0].words == "Fruit · eaten 3 hours ago" and diet.kinds[1].words == "Vegetables · not eaten in the last 3 days"
		and diet.kinds[3].words == "Mushrooms · eaten within the hour" and String(diet.about).contains("3 days"), "each kind says when it was eaten: %s" % [diet.kinds.map(func(kind: Dictionary) -> String: return String(kind.words))])
	var inspector = load("res://scripts/ui/DwarfInspectorPanel.gd").new()
	var layer := CanvasLayer.new()
	scene.add_child(layer)
	layer.add_child(inspector)
	inspector.position = Vector2(20, 20)
	inspector.show_data(load("res://scripts/components/DwarfInspection.gd").describe(worker), false)
	await _frames(3)
	var tiles: Array = inspector._diet_tiles.get_children()
	_expect(tiles.size() == 4 and tiles.map(func(tile: Control) -> bool: return is_equal_approx(tile.modulate.a, 1.0)) == [true, false, true, true]
		and tiles[1].tooltip_text == "Vegetables · not eaten in the last 3 days" and inspector._diet_line.text == "Well fed",
		"the character sheet shows a tile for each kind, lit once eaten, and the diet's line")
	worker._food.diet.since = {"fruit": 3.0}
	worker._food.diet.eating_hours = 10.0
	inspector.show_data(load("res://scripts/components/DwarfInspection.gd").describe(worker), false)
	await _frames(2)
	_expect(inspector._diet_line.text == "1 kind of food in the last 3 days" and worker._food.describe().diet.tone == "plain", "before a step holds it counts the kinds: " + inspector._diet_line.text)
	worker._food.diet.since = {}
	inspector.show_data(load("res://scripts/components/DwarfInspection.gd").describe(worker), false)
	await _frames(2)
	_expect(inspector._diet_line.text == "No kind of food eaten in the last 3 days", "and says so when none is remembered: " + inspector._diet_line.text)
	if "--capture" in OS.get_cmdline_user_args():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tmp/diet_20261122"))
		for shot: Array in [["diet_sheet", {"fruit": 3.0, "fish": 40.0, "mushrooms": 0.4}, 0], ["diet_same_food", {"fruit": 3.0}, 0], ["diet_mood", {"fruit": 3.0}, 1]]:
			worker._food.diet.since = shot[1]
			worker._food.diet.eating_hours = 72.0
			inspector._show_tab(int(shot[2]))
			inspector.show_data(load("res://scripts/components/DwarfInspection.gd").describe(worker), false)
			await _frames(3)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://tmp/diet_20261122/%s.png" % shot[0])
	layer.queue_free()
