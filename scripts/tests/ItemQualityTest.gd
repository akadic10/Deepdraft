extends "res://scripts/tests/BasicSmelterTest.gd"

## Item quality on tools (doc 318, step 2; the owner, 2026-11-22: "the Copper Mining Pick an
## inexpirienced blacksmith makes is of poor quality at first, then if a more experienced
## Blacksmith makes it and that Dwarf is an excellent fit for a Blacksmith, the quality could be
## several tiers higher such as legendary"). Five tiers, Poor to Legendary. A crafter's level
## and its fit for the trade add up to the tier, with no dice. A good keeps its tier in its make,
## the value its `material_id` holds, so the tier goes wherever the wood goes: the drop at the
## anvil stone, a stockpile's slot, a hauler's hands, a Miner's hands and the save. Each tier is
## 5% of the time of the work a tool is for. A good that carries quality is made by the best of
## its trade, and Events tells when a crafter's work gets better. Step 3: a promotion takes the
## best free tool of its kind, and a dwarf holding a tool swaps up to a better one that lies
## free, when it has nothing to do or as its next job arrives.
const MINER := "base:profession:miner"
const CARPENTER := "base:profession:carpenter"
const STONEMASON := "base:profession:stonemason"
const FARMER := "base:profession:farmer"
const SAW := "base:item:copper_saw"
const CHISEL := "base:item:copper_chisel"
const HOE := "base:item:copper_hoe"
const OAK_WOOD := "base:material:oak"
## The tier a crafter's work has, by fit (Poor to Excellent, the rows) and level (1 to 5).
const TABLE := [
	["poor", "poor", "poor", "standard", "standard"],
	["poor", "poor", "standard", "standard", "fine"],
	["poor", "standard", "standard", "fine", "fine"],
	["standard", "standard", "fine", "fine", "masterwork"],
	["standard", "fine", "fine", "masterwork", "legendary"]]
## What each tier does to the share of its work's time a tool leaves.
const SHIFTS := {"poor": .05, "standard": 0.0, "fine": -.05, "masterwork": -.1, "legendary": -.15}
var quality
var materials
var assets


func _run() -> void:
	create_timer(150).timeout.connect(func(): push_error("Item quality test timed out"); quit(1))
	await _setup_crafting_fixture()
	worker.sleep = 1.0
	quality = root.get_node("ItemQuality")
	materials = root.get_node("CraftMaterials")
	assets = root.get_node("DwarfAssets")
	_check_rule()
	_check_makes()
	_check_tools()
	await _check_crafting()
	await _check_best_crafter()
	await _check_travel()
	await _check_swap()
	await _check_swap_between_jobs()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("ITEM_QUALITY_OK: level and fit pick one of five tiers, a make keeps it beside the wood, each tier is 5% of a tool's work, the anvil stone stamps it, the best crafter makes it, Events tells a better tier, a tier holds through a stockpile, a promotion and a save, a promotion takes the best tool, and a dwarf swaps up when idle and between jobs")
	quit(0 if failures.is_empty() else 1)


## The rule: the table, cell by cell, and what the Profession tab says of it.
func _check_rule() -> void:
	_expect(quality.tiers() == ["poor", "standard", "fine", "masterwork", "legendary"] and quality.standard() == "standard",
		"five tiers, lowest first, with Standard the one a good has when none is recorded")
	var wrong: Array = []
	for fit in range(1, 6):
		for level in range(1, 6):
			var tier: String = quality.tier_for(level, fit)
			if tier != TABLE[fit - 1][level - 1]: wrong.append("level %d, fit %d: %s" % [level, fit, tier])
	_expect(wrong.is_empty(), "a crafter's level and fit add up to the tier, cell by cell: %s" % [wrong])
	var average := _stats(3)
	_expect(quality.tier_in(BLACKSMITH, average, {BLACKSMITH: 0}) == "poor" and quality.tier_in(BLACKSMITH, _stats(5), {BLACKSMITH: 400}) == "legendary"
		and quality.tier_in(BLACKSMITH, _stats(4), {BLACKSMITH: 0}) == "standard",
		"the owner's example: a new Blacksmith of Average fit makes Poor work, a level-5 one of Excellent fit Legendary, and one chosen for a Good fit Standard from the first day")
	_expect(quality.work_line(BLACKSMITH, average, {BLACKSMITH: 0}) == "Makes Poor tools · Standard at level 2"
		and quality.work_line(BLACKSMITH, average, {BLACKSMITH: 400}) == "Makes Fine tools" and quality.work_line(MINER, average, {}).is_empty()
		and quality.work_line(BLACKSMITH, average, {}, false) == "Would make Poor tools · Standard at level 2",
		"the Profession tab says what a crafter makes and when that changes, the career map what a dwarf would make, and neither anything for a trade whose work has no tier: %s" % quality.work_line(BLACKSMITH, average, {BLACKSMITH: 0}))


## A make holds the wood and the tier in one value, and a name leads with the tier's word.
func _check_makes() -> void:
	var fine: String = quality.make(OAK_WOOD, "fine")
	_expect(fine == OAK_WOOD + "#fine" and quality.make(OAK_WOOD, "standard") == OAK_WOOD and quality.make("", "poor") == "#poor",
		"a make is the wood, and the tier after it when the good is not Standard: %s" % fine)
	_expect(quality.tier_of(fine) == "fine" and quality.tier_of(OAK_WOOD) == "standard" and quality.tier_of("") == "standard"
		and materials.material_of(fine) == OAK_WOOD and materials.material_of("#poor").is_empty() and materials.material_name(fine) == "Oak",
		"a make gives back its tier and its wood, and a good with no tier recorded is Standard")
	_expect(materials.product_name("Copper pick", fine) == "Fine oak copper pick" and materials.product_name("Copper pick", OAK_WOOD) == "Oak copper pick"
		and materials.product_name("Copper pick", "#legendary") == "Legendary copper pick" and materials.product_name("Copper pick", "") == "Copper pick",
		"the tier's word leads the name, before the wood, and Standard has no word: %s" % materials.product_name("Copper pick", fine))
	for name: String in TOOLS: _expect(quality.carries("base:item:" + name), "the %s carries quality" % name.replace("_", " "))
	for key: String in [BAR, HAMMER, "base:item:ranger_kit", "base:item:copper_nail", "base:item:pine_plank", OAK, STONE, BENCH_ITEM]:
		_expect(not quality.carries(key), "no material, Worker's good or work station carries quality: %s" % key)
	for tier: String in quality.tiers():
		_expect((quality.tile(tier).a > 0.0) == (tier != "standard"), "every tier but Standard has a tile colour of its own: %s" % tier)
	# The save check: a tier the game knows, on a good that carries quality, and nowhere else.
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var catalogs: Dictionary = root.get_node("SaveManager")._capture_catalogs()
	_expect(validator._validate(fine, "make", "make", catalogs).is_empty() and validator._validate(OAK_WOOD, "make", "make", catalogs).is_empty()
		and validator._validate("", "make", "make", catalogs).is_empty(), "a save may name a good's wood, with a tier or without")
	_expect(not validator._validate(OAK_WOOD + "#flawless", "make", "make", catalogs).is_empty() and not validator._validate(OAK_WOOD + "#standard", "make", "make", catalogs).is_empty()
		and not validator._validate("base:material:made_up#fine", "make", "make", catalogs).is_empty() and not validator._validate(fine, "material", "wood", catalogs).is_empty(),
		"a tier the game lacks, Standard written out, an unknown wood and a tier where only a wood belongs are all rejected")
	_expect(validator._carries(PICK, fine, catalogs) and validator._carries(BAR, OAK_WOOD, catalogs) and not validator._carries(BAR, "#fine", catalogs),
		"a save that gives a tier to a good that carries none is rejected")


## Each tier is 5% of the time of the work a tool is for, on the career whose tool it is.
func _check_tools() -> void:
	var wrong: Array = []
	for tier: String in SHIFTS:
		var make: String = quality.make(OAK_WOOD, tier)
		var shift: float = SHIFTS[tier]
		if not is_equal_approx(assets.mining_duration_multiplier(MINER, {MINER: 0}, PICK, make), .8 + shift): wrong.append("pick " + tier)
		if not is_equal_approx(assets.craft_duration_multiplier(CARPENTER, {CARPENTER: 0}, SAW, make), 1.0 + shift): wrong.append("saw " + tier)
		if not is_equal_approx(assets.craft_duration_multiplier(STONEMASON, {STONEMASON: 0}, CHISEL, make), 1.0 + shift): wrong.append("chisel " + tier)
		if not is_equal_approx(assets.field_duration_multiplier(FARMER, HOE, make), 1.0 + shift): wrong.append("hoe " + tier)
	_expect(wrong.is_empty(), "a tier is 5%% of its work's time for the pick, the saw, the chisel and the hoe: %s" % [wrong])
	var legendary: String = quality.make(OAK_WOOD, "legendary")
	_expect(is_equal_approx(assets.mining_duration_multiplier(MINER, {MINER: 1000000}, PICK, legendary), .65 * .8)
		and is_equal_approx(assets.craft_duration_multiplier(CARPENTER, {CARPENTER: 400}, SAW, legendary), .85 * .8),
		"a tool's share multiplies with its holder's levels")
	_expect(is_equal_approx(assets.craft_duration_multiplier(CARPENTER, {CARPENTER: 0}, PICK, legendary), 1.0)
		and is_equal_approx(assets.mining_duration_multiplier(MINER, {MINER: 0}, SAW, legendary), 1.0)
		and is_equal_approx(assets.craft_duration_multiplier(BLACKSMITH, {BLACKSMITH: 0}, HAMMER, "#legendary"), 1.0)
		and is_equal_approx(assets.field_duration_multiplier(CARPENTER, SAW, legendary), 1.0)
		and is_equal_approx(assets.mining_duration_multiplier(MINER, {MINER: 0}, PICK), .8) and is_equal_approx(assets.craft_duration_multiplier(CARPENTER, {CARPENTER: 0}), 1.0),
		"another career's tool, a tool that names no work and work the tool is not for stay as they are, and a tool with no tier is Standard")
	_expect(quality.tool_effect(PICK, quality.make(OAK_WOOD, "fine")) == "25% less digging time" and quality.tool_effect(PICK, OAK_WOOD) == "20% less digging time"
		and quality.tool_effect(PICK, quality.make(OAK_WOOD, "poor")) == "15% less digging time" and quality.tool_effect(SAW, OAK_WOOD) == "No work-speed bonus"
		and quality.tool_effect(CHISEL, quality.make(OAK_WOOD, "poor")) == "5% more work time crafting"
		and quality.tool_effect(HOE, quality.make(OAK_WOOD, "masterwork")) == "10% less work time in the fields" and quality.tool_effect(HAMMER, "").is_empty(),
		"what a tool gives is worked out from its make: %s" % quality.tool_effect(PICK, quality.make(OAK_WOOD, "fine")))


## The anvil stone stamps the tier of its Blacksmith's work, and Events tells a better tier.
func _check_crafting() -> void:
	worker.stats = _stats(3)
	drops.spawn_drop(HAMMER, 1, Vector3i(41, 21, 44))
	_expect(worker.change_profession(BLACKSMITH), "with a stone hammer in the colony, the promotion starts")
	for i in range(1500):
		await _tick()
		if worker.profession == BLACKSMITH and not worker.promotion_pending(): break
	_expect(worker.profession == BLACKSMITH, "the Worker is a Blacksmith")
	furniture._install(ANVIL, furniture.get_defs()[ANVIL], Vector3i(38, 20, 48), 0, "")
	# The pick that makes the tenth batch is still level-one work; the level it brings is told.
	worker.profession_experience[BLACKSMITH] = 9
	_expect(await _hammered() and _count(PICK) == 1, "a level-one Blacksmith of Average fit hammers a pick")
	var poor: Node3D = drops.nearest_loose_of_key(PICK, worker.current_cell())
	_expect(poor != null and materials.of_item(poor) == OAK_WOOD + "#poor" and quality.of_item(poor) == "poor",
		"and it is a Poor pick of its haft's wood: %s" % (materials.of_item(poor) if poor != null else "none"))
	if poor != null: _expect(String(drops.get_explorer_data(poor).title) == "Poor oak copper pick", "its panel names it Poor: %s" % drops.get_explorer_data(poor).title)
	var told: Array = root.get_node("EventLog").entries().filter(func(entry: Dictionary) -> bool: return String(entry.get("line", "")) == "work_better")
	_expect(told.size() == 1 and String(told[0].text) == "%s's work is now Standard." % worker.dwarf_name,
		"Events tells that the Blacksmith's work is now Standard, once: %s" % [told.map(func(entry: Dictionary) -> String: return String(entry.text))])
	_expect(String(load("res://scripts/components/DwarfInspection.gd").experience(worker).quality) == "Makes Standard tools · Fine at level 4",
		"the Blacksmith's sheet says what it makes now: %s" % load("res://scripts/components/DwarfInspection.gd").experience(worker).quality)
	# A practised Blacksmith's pick is Fine, and never joins the Poor one in a stack.
	worker.profession_experience[BLACKSMITH] = 150
	_expect(await _hammered() and _count(PICK) == 2, "a level-four Blacksmith hammers a second pick")
	var fine: Node3D = drops.nearest_loose_of_key(PICK, worker.current_cell(), {}, "", -1, OAK_WOOD + "#fine")
	_expect(fine != null and fine != poor and drops.quantity_of(fine) == 1, "and it is a Fine pick, a good of its own beside the Poor one")
	var row: Dictionary = inventory_script.snapshot(drops, furniture).get(PICK, {})
	_expect(row.get("materials", {}) == {OAK_WOOD + "#poor": 1, OAK_WOOD + "#fine": 1}, "the colony counts one pick of each make: %s" % [row.get("materials", {})])
	_expect(root.get_node("EventLog").entries().filter(func(entry: Dictionary) -> bool: return String(entry.get("line", "")) == "work_better").size() == 1,
		"a batch that brings no level tells nothing")
	# A Keep order counts every pick, whatever its tier and its haft's wood.
	var keep: int = crafting.queue_order(PICK_RECIPE, 2, true)
	var kept: String = crafting.status(crafting.get_order(keep), inventory_script.snapshot(drops, furniture))
	_expect(kept == "Stock target met", "a Keep order for two picks is met by a Poor and a Fine one: %s" % kept)
	crafting.remove_order(keep)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(drops.serialize_state()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	_expect(saved.loose.any(func(entry: Dictionary) -> bool: return String(entry.get("material_id", "")) == OAK_WOOD + "#fine")
		and validator._validate(saved, validator.SCENE.items, "items", root.get_node("SaveManager")._capture_catalogs()).is_empty(),
		"a loose Fine pick saves with its make, and the save check takes it")
	# How a tier shows, the owner's pick: the good's tile takes the tier's colour (doc 318, "The mark").
	if poor != null and fine != null:
		_expect(drops.get_explorer_data(fine).get("tile") == quality.tile("fine") and drops.get_explorer_data(poor).get("tile") == quality.tile("poor"),
			"the selected pick's panel takes its tier's tile colour")
	dock._open_inventory()
	await _frames(4)
	var board = dock._inventory_panel
	board._select(PICK)
	await _frames(4)
	_expect(board._quality_heading.visible and board._qualities.get_tile("poor") != null and board._qualities.get_tile("fine") != null
		and board._qualities.get_tile("standard") == null, "the pick's board in Inventory shows the tiers the colony has, each on its own tile")
	manager.close("inventory")
	await _frames(2)


## A good that carries quality goes to the best of its trade; anything else to any of them.
func _check_best_crafter() -> void:
	var factory = load("res://scripts/entities/DwarfFactory.gd").new()
	extra_worker = factory.spawn(factory.generate(142, {}), 142)
	scene.add_child(extra_worker)
	extra_worker.position = Vector3(43.5, 21, 42.5)
	extra_worker.set_process(false)
	extra_worker.sleep = 1.0
	tasks.register_dwarf(extra_worker)
	# The master: level 4 and Average fit, Fine work. The fixture's worker goes back to level 1.
	extra_worker.stats = _stats(3)
	extra_worker.profession = BLACKSMITH
	extra_worker.profession_experience[BLACKSMITH] = 150
	worker.profession_experience[BLACKSMITH] = 0
	tasks.work_policy_changed()
	var pick_recipe: Dictionary = crafting.recipes[PICK_RECIPE]
	var bar_recipe: Dictionary = crafting.recipes[BAR_RECIPE]
	_expect(crafting.makers(pick_recipe) == [extra_worker] and not crafting.makes_best(pick_recipe, worker) and crafting.makes_best(pick_recipe, extra_worker),
		"a pick is made by the best Blacksmith alone")
	_expect(crafting.makers(bar_recipe).size() == 2 and crafting.makes_best(bar_recipe, worker), "a bar, which carries no quality, by either")
	# While the master sleeps the order waits for them by name, and the apprentice leaves it be.
	extra_worker.dev_make_tired()
	extra_worker._process(.01)
	drops.spawn_drop(BAR, 1, Vector3i(42, 21, 46))
	drops.spawn_drop(OAK, 1, Vector3i(43, 21, 46))
	var bar: Node3D = drops.nearest_loose_of_key(BAR, worker.current_cell())
	_expect(bar != null and not drops.get_explorer_data(bar).has("tile"), "a good that carries no quality keeps its window's own tile")
	var id: int = crafting.queue_order(PICK_RECIPE, 1)
	for i in range(120): await _tick()
	var order = crafting.get_order(id)
	var status: String = crafting.status(order, inventory_script.snapshot(drops, furniture)) if order != null else "made"
	_expect(order != null and order.worker_id < 0 and status == "Waiting for " + extra_worker.dwarf_name,
		"with the master asleep the pick's order waits for them by name, and the apprentice does not take it: %s" % status)
	# A master with Craft unticked is passed over: the apprentice is then the best there is.
	extra_worker.set_work_permission("craft", false)
	_expect(crafting.makers(pick_recipe) == [worker], "a master with Craft unticked is passed over")
	for i in range(300):
		if order.worker_id == worker.dwarf_id: break
		await _tick()
	_expect(order.worker_id == worker.dwarf_id, "and the apprentice, now the best there is, takes the order it had left alone")
	extra_worker.set_work_permission("craft", true)
	crafting.remove_order(id)
	for i in range(4): await _tick()
	for key: String in [BAR, OAK]:
		var left: Node3D = drops.nearest_loose_of_key(key, worker.current_cell())
		if left != null:
			drops.take(left)
			left.free()


## A tier holds through a stockpile's slots, a promotion's withdrawal, a Miner's hands and its
## save. A promotion takes the best free tool of its kind, not the nearest.
func _check_travel() -> void:
	zone.carry_capacity = 4
	for trip in range(4):
		if zone.stored_count() == 2: break
		var haul: Dictionary = zone.reserve_haul(888, Vector3i(43, 20, 40), {})
		_expect(not haul.is_empty(), "a haul of picks is reserved %d" % trip)
		if haul.is_empty(): break
		var cargo: Array = []
		for index in range(haul.items.size()):
			var item: Node3D = zone.take_item(888, index)
			if item != null:
				scene.add_child(item)
				cargo.append([item, PICK])
		_expect(zone.commit_haul(888, cargo), "the haul of picks commits")
	var stored: Array = zone.cell_stacks.values().map(func(stack: Dictionary) -> String: return String(stack.get("material_id", "")))
	stored.sort()
	_expect(stored == [OAK_WOOD + "#fine", OAK_WOOD + "#poor"], "a Poor and a Fine pick never share a slot: %s" % [stored])
	stockpiles.rebuild_totals()
	# A Standard pick lies at the dwarf's feet, nearer than either: the best one is still the one taken.
	var feet: Vector3i = worker.current_cell()
	drops.restore_loose_item(PICK, Vector3(feet.x + 1.5, feet.y + 1, feet.z + .5), 0, 1)
	_expect(worker.change_profession(MINER), "with picks in the colony, the promotion starts")
	for i in range(1500):
		await _tick()
		if worker.profession == MINER and not worker.promotion_pending(): break
	var held: String = worker.get_equipment().tool_make()
	_expect(worker.profession == MINER and held == OAK_WOOD + "#fine" and zone.cell_stacks.size() == 1
		and String(zone.cell_stacks.values()[0].get("material_id", "")) == OAK_WOOD + "#poor" and drops.nearest_loose_of_key(PICK, feet) != null,
		"a promotion takes the best free pick, the Fine one from the stockpile, past the Standard one at its feet: %s" % held)
	var tier: String = quality.tier_of(held)
	_expect(is_equal_approx(assets.mining_duration_multiplier(MINER, worker.profession_experience, PICK, held), .8 + float(SHIFTS[tier])),
		"and digs by the tier in its hands: %s" % tier)
	var details: Dictionary = load("res://scripts/components/DwarfInspection.gd").equipment_details(worker)
	_expect(String(details.name) == materials.product_name("Copper pick", held) and String(details.effect) == quality.tool_effect(PICK, held)
		and String(details.quality) == tier and String(details.tier) == "Copper" and String(details.materials).ends_with("· Oak") and String(details.pending).is_empty(),
		"the Equipment tab names the pick's tier and works out what it gives: %s · %s" % [details.name, details.effect])
	_expect(String(worker.get_equipment().serialize().material_id) == held, "and the Miner's save keeps the make of the pick in hand")


## A dwarf with nothing to do swaps the tool in hand for a better one of its kind when one lies
## free, and sets the old one down as a spare (doc 318, "Tools find better hands").
func _check_swap() -> void:
	var gear = worker.get_equipment()
	var inspection = load("res://scripts/components/DwarfInspection.gd")
	var promotions: int = _news("promoted")
	# Nothing better lies free: the Poor pick in the stockpile and the Standard one are worse.
	gear._swap_wait = 0.0
	_expect(gear.better_free().is_empty() and not gear.begin_swap_if_due() and not worker.promotion_pending(),
		"a Miner with the best pick in the colony keeps it")
	# A Masterwork pick is put down: the Equipment tab says so. Forbidden, it is not free.
	var masterwork: String = quality.make(OAK_WOOD, "masterwork")
	drops.spawn_drop(PICK, 1, Vector3i(44, 21, 44), masterwork)
	var better: Node3D = drops.nearest_loose_of_key(PICK, worker.current_cell(), {}, "", -1, masterwork)
	_expect(better != null and String(gear.better_free().get("make", "")) == masterwork
		and String(inspection.equipment_details(worker).pending) == quality.better_free_line("Masterwork oak copper pick"),
		"the Equipment tab says a better pick is free: %s" % inspection.equipment_details(worker).pending)
	drops.set_disallowed(better, true)
	_expect(gear.better_free().is_empty(), "a forbidden tool is not free: it is left where it lies")
	drops.set_disallowed(better, false)
	# The idle Miner fetches it, and sets the Fine one down where it took the better one up.
	var total := _count(PICK)
	var seen := {}
	gear._swap_wait = 0.0
	for i in range(1500):
		await _tick()
		if gear.swapping() and seen.is_empty():
			seen = {"role": String(gear.serialize().pending_role), "summary": String(inspection.roster_state(worker).summary)}
		if gear.tool_make() == masterwork and not worker.promotion_pending(): break
	_expect(not seen.is_empty() and String(seen.role) == MINER and String(seen.summary) == "Fetching a better tool",
		"the Miner sets out for it, as a swap of its own trade's tool that a save would keep: %s" % [seen])
	_expect(gear.tool_make() == masterwork and worker.profession == MINER and not worker.promotion_pending(), "and holds the Masterwork pick")
	var spare: Node3D = drops.nearest_loose_of_key(PICK, worker.current_cell(), {}, "", -1, OAK_WOOD + "#fine")
	_expect(spare != null and not drops._reserved.has(spare) and _count(PICK) == total,
		"the Fine pick it held lies free as a spare, and no pick is lost")
	_expect(_news("promoted") == promotions and String(gear.message).is_empty() and gear.better_free().is_empty(),
		"a swap is no promotion: it is not news, and nothing better is left to fetch")


## A dwarf with work queued is never idle, so it looks for a better tool as its next job arrives:
## it gives the job back, fetches the tool, and takes the job up again.
func _check_swap_between_jobs() -> void:
	var gear = worker.get_equipment()
	_carpenter_bench_at(Vector3i(45, 20, 42))
	gear.return_tool()
	gear.restore({"tool": SAW, "material_id": quality.make(OAK_WOOD, "poor")})
	var fine_saw: String = quality.make(OAK_WOOD, "fine")
	_expect(worker.profession == CARPENTER and gear.tool_make() == quality.make(OAK_WOOD, "poor")
		and is_equal_approx(assets.craft_duration_multiplier(CARPENTER, worker.profession_experience, SAW, gear.tool_make()), 1.05),
		"a Carpenter with a Poor saw crafts 5% slower")
	drops.spawn_drop(SAW, 1, Vector3i(44, 21, 40), fine_saw)
	drops.spawn_drop(PINE, 1, Vector3i(43, 21, 41))
	var id: int = crafting.queue_order("base:recipe:pine_plank", 1)
	var order = crafting.get_order(id)
	# Only the scheduler runs here, so the dwarf's own idle look cannot come first.
	gear._swap_wait = 0.0
	for i in range(600):
		crafting._refresh()
		tasks._run_scheduler()
		await process_frame
		if gear.swapping(): break
	var lease = tasks.get_task(order.lease_id) if order != null else null
	_expect(gear.swapping() and order != null and order.worker_id < 0 and lease != null and String(lease.wait_reason) == "Worker attending to needs",
		"as the plank order reaches the Carpenter it sets out for the Fine saw and gives the order back: %s" % (String(lease.wait_reason) if lease != null else "no lease"))
	_expect(await _completed(id) and gear.tool_make() == fine_saw and _count("base:item:pine_plank") == 2,
		"then it saws the planks with the Fine saw in hand: %s" % gear.tool_make())
	_expect(is_equal_approx(assets.craft_duration_multiplier(CARPENTER, worker.profession_experience, SAW, gear.tool_make()), .95)
		and drops.nearest_loose_of_key(SAW, worker.current_cell(), {}, "", -1, quality.make(OAK_WOOD, "poor")) != null,
		"5% faster than a Standard saw, with the Poor saw set down as a spare")


## How many entries of a line Events holds.
func _news(line: String) -> int:
	return root.get_node("EventLog").entries().filter(func(entry: Dictionary) -> bool: return String(entry.get("line", "")) == line).size()


## Hammers one pick from a bar and an oak log; true once its order is done.
func _hammered() -> bool:
	drops.spawn_drop(BAR, 1, Vector3i(42, 21, 46))
	drops.spawn_drop(OAK, 1, Vector3i(43, 21, 46))
	return await _completed(crafting.queue_order(PICK_RECIPE, 1))


## Every stat at one step, so a dwarf's fit for any trade is that step.
func _stats(step: int) -> Dictionary:
	var stats := {}
	for id: String in assets.stat_ids(): stats[id] = step
	return stats
