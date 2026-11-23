extends "res://scripts/tests/WorkerCraftingTest.gd"

## The mushroom rack (doc 316, step 2): the Ranger's second workbench (owner, 2026-11-21: "the
## Ranger should have a different drying rack for mushroom drying"), one tile, made by Rangers at
## the crude workbench from two logs. On an installed rack a Ranger sets four morels or four
## penny buns, one kind a batch; they dry there for a day, and a Ranger takes them down as dried
## mushrooms that keep about thirty days. Fish keep their own rack.
const RACK := "base:furniture:mushroom_rack"
const RACK_ITEM := "base:item:mushroom_rack"
const RACK_RECIPE := "base:recipe:mushroom_rack"
const DRIED_RECIPE := "base:recipe:dried_mushrooms"
const MOREL := "base:item:morel"
const BUN := "base:item:penny_bun"
const DRIED := "base:item:dried_mushrooms"
const FISH_RACK := "base:furniture:drying_rack"


func _run() -> void:
	create_timer(100).timeout.connect(func(): push_error("Mushroom rack test timed out"); quit(1))
	await _setup_crafting_fixture()
	var recipe: Dictionary = crafting.recipes[DRIED_RECIPE]
	var keys: Array = crafting.ingredient_keys(recipe)
	_expect(recipe.workshop == RACK and keys.size() == 2 and MOREL in keys and BUN in keys,
		"dried mushrooms are made at the mushroom rack from morels and penny buns, never from dried ones: %s" % [keys])
	_expect(int(drops.get_item_def(DRIED).food.keeps_days) == 30 and bool(drops.get_item_def(DRIED).food.edible)
		and String(crafting.recipes["base:recipe:dried_fish"].workshop) == FISH_RACK, "dried mushrooms keep thirty days, and fish keep their own rack")
	var rack_recipe: Dictionary = crafting.recipes[RACK_RECIPE]
	var placed: Array = root.get_node("UIRegistry").get_place_catalog().get("items", []).filter(func(entry): return entry.key == RACK)
	var piece: Dictionary = furniture.get_defs()[RACK]
	_expect(String(rack_recipe.get("section", "")) == "ranger" and String(rack_recipe.category) == "Workshops" and int(rack_recipe.ingredient_count) == 2
		and placed.size() == 1 and placed[0].category == "food" and int(piece.footprint.width) == 1 and int(piece.footprint.depth) == 1,
		"the rack is the Ranger's workbench in Craft, takes two logs, sits under Food in Place and stands on one tile")
	furniture._install(BENCH, furniture.get_defs()[BENCH], Vector3i(45, 20, 42), 0, "base:material:pine")
	furniture._install(RACK, piece, Vector3i(38, 20, 44), 0, "base:material:pine")
	var rack = furniture._installed[furniture._next_installed_id - 1]
	_expect(rack.node.get_node_or_null("Batch") == null, "an idle rack is bare: no mushrooms stand on it")
	var window: Dictionary = furniture.get_explorer_data("installed:%d" % rack.installed_id)
	_expect(window.actions.any(func(action): return action.id == "craft" and action.text == "Dry mushrooms"), "the rack's window offers Dry mushrooms")
	furniture.perform_explorer_action("installed:%d" % rack.installed_id, "craft")
	await _frames(4)
	_expect(manager.is_open("craft") and panel.section_id == "ranger" and panel.selected == DRIED_RECIPE, "the rack's Dry mushrooms opens the Ranger's page at dried mushrooms")
	# The order waits for mushrooms of one kind.
	var id: int = crafting.queue_order(DRIED_RECIPE, 1)
	await _frames(2)
	var order = crafting.get_order(id)
	var status: String = crafting.status(order, inventory_script.snapshot(drops, furniture))
	_expect(status == "Waiting for 4 matching mushrooms", "the order waits for mushrooms, not wood: %s" % status)
	drops.spawn_drop(MOREL, 2, Vector3i(41, 21, 47))
	drops.spawn_drop(BUN, 2, Vector3i(42, 21, 47))
	await _frames(2)
	status = crafting.status(order, inventory_script.snapshot(drops, furniture))
	_expect(status == "Waiting for 4 matching mushrooms" and order.lease_id < 0, "two morels and two penny buns are no batch of one kind: %s" % status)
	drops.spawn_drop(BUN, 2, Vector3i(42, 21, 47))
	for i in range(40): await _tick()
	status = crafting.status(order, inventory_script.snapshot(drops, furniture))
	_expect(status == "Needs a Ranger" and order.lease_id < 0 and order.worker_id < 0, "only Rangers dry mushrooms: with none, the order needs one: %s" % status)
	# The Worker becomes a Ranger and sets the four penny buns on the rack.
	worker.profession = "base:profession:ranger"
	tasks.work_policy_changed()
	var started := false
	var most := 0
	for i in range(800):
		most = maxi(most, order.carried.size())
		if worker._task_phase == worker.TaskPhase.FETCH_WORKING:
			started = true
			break
		await _tick()
	_expect(started and most == 4, "a Ranger brings the four penny buns to the rack in one trip (started %s, carried at most %d)" % [started, most])
	crafting._refresh()
	var batch: Node3D = rack.node.get_node_or_null("Batch")
	_expect(batch != null and batch.visible and order.work_motion() == "hands", "the mushrooms show on the rack and are set there by hand")
	_expect(await _completed(id), "the order is done once the mushrooms are on the rack")
	crafting._refresh()
	_expect(_count(DRIED) == 0 and _count(BUN) == 0 and _count(MOREL) == 2 and crafting.hanging.has(rack.installed_id),
		"the four penny buns are on the rack, not yet dried; the two morels wait")
	var line: Dictionary = crafting.hanging_status(rack.installed_id)
	_expect(String(line.text) == "Drying 4 penny buns · about 24 hours left" and line.tone == "fine", "the rack says what dries and for how long: %s" % line)
	window = furniture.get_explorer_data("installed:%d" % rack.installed_id)
	_expect(window.rows.has(["Crafter", "Any Ranger"]) and window.rows.has(["Drying", "4 penny buns · about 24 hours left"]),
		"the rack's window names its Ranger and the drying: %s" % [window.rows])
	_expect(crafting.batch_output(DRIED) == 4, "the mushrooms on the rack count as four dried mushrooms to come")
	# A save keeps the batch and its hours.
	var hung_at: float = crafting.hanging[rack.installed_id].started
	crafting.restore_state(crafting.serialize_state())
	_expect(crafting.hanging.has(rack.installed_id) and is_equal_approx(crafting.hanging[rack.installed_id].started, hung_at)
		and not crafting.bench_valid(rack.installed_id), "a save keeps the batch drying and the rack taken")
	# A second order waits for the rack by its own name.
	drops.spawn_drop(MOREL, 2, Vector3i(41, 21, 47))
	var second: int = crafting.queue_order(DRIED_RECIPE, 1)
	for i in range(30): await _tick()
	status = crafting.status(crafting.get_order(second), inventory_script.snapshot(drops, furniture))
	_expect(status == "Waiting for a free mushroom rack · about 24 hours", "the rack takes one batch at a time: %s" % status)
	# Dry: a Ranger takes them down, and the fish log is not theirs.
	crafting.hanging[rack.installed_id].started -= 1.0
	crafting._update_hanging()
	_expect(crafting.hanging_status(rack.installed_id).text == "4 dried mushrooms · waiting for a Ranger", "dry, the mushrooms wait for a Ranger: %s" % crafting.hanging_status(rack.installed_id).text)
	for i in range(800):
		if _count(DRIED) == 4: break
		await _tick()
	crafting._refresh()
	_expect(_count(DRIED) == 4 and int(worker.catch_log.get("dried", 0)) == 0, "a Ranger takes four dried mushrooms down, and the catch log, which is for fish, is untouched")
	_expect(await _completed(second) and await _dry_and_take_down() and _count(DRIED) == 8 and _count(MOREL) == 0, "the free rack then takes the four morels, and they dry too")
	# The Ranger makes the rack from two logs at the crude workbench.
	drops.spawn_drop(PINE, 2, Vector3i(42, 21, 40))
	var rack_id: int = crafting.queue_order(RACK_RECIPE, 1)
	var rack_order = crafting.get_order(rack_id)
	var maker := -1
	for i in range(800):
		if crafting.get_order(rack_id) == null: break
		if rack_order.worker_id >= 0: maker = rack_order.worker_id
		await _tick()
	_expect(crafting.get_order(rack_id) == null and maker == worker.dwarf_id and _count(RACK_ITEM) == 1 and _count(PINE) == 0,
		"the Ranger makes a mushroom rack from two logs at the workbench (made by %d)" % maker)
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("MUSHROOM_RACK_OK: the Ranger's second workbench and its window, mushroom words, a batch of four of one kind, Rangers only, one trip, hands, a day on the rack, saves, one batch a rack, the take-down, and the rack made from two logs")
	quit(0 if failures.is_empty() else 1)


## The batch on the test's rack dries at once, and a Ranger takes it down.
func _dry_and_take_down() -> bool:
	var rack_ids: Array = crafting.hanging.keys()
	if rack_ids.is_empty(): return false
	crafting.hanging[rack_ids[0]].started -= 1.0
	crafting._update_hanging()
	for i in range(800):
		if crafting.hanging.is_empty(): return true
		await _tick()
	return false
