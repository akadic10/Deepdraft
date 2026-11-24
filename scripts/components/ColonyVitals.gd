extends RefCounted

## The colony's vital numbers, read in one place for everyone who looks at them (doc 320): the Colony
## page's rows, and the welcome a newcomer looks for before they come. What the page shows is what the
## welcome counts, so the two cannot disagree.
##
## The welcome is a bed waiting, a bite in store and a good mood, counted with the newcomers at the
## table. Its rules are the newcomers event's `welcome` in data/world_events/arrivals.json, which only
## WorldEventDirector loads; callers pass that block in. The food it asks for is the least the Colony
## page does not call Short (settlement_page.json), so the page's rust and the welcome never disagree.

const Inventory = preload("res://scripts/components/ColonyInventory.gd")

## The needs a visit looks for, in the order the player is told about them.
const NEEDS: Array[String] = ["beds", "food", "mood"]


## The colony now, for the welcome: its dwarves, the beds they could sleep in, the nutrition in store
## and what one dwarf eats in a day, and the average happiness with its step.
static func read(tree: SceneTree) -> Dictionary:
	var agents := TaskManager.get_agents()
	var points := 0
	for agent: DwarfAgent in agents: points += int(agent.get_mood().points())
	var average := roundi(float(points) / maxi(1, agents.size()))
	return {"dwarves": agents.size(), "beds": beds(tree), "nutrition": nutrition(tree), "daily": daily_appetite(),
		"points": average, "step": mood_step(average)}


## The beds a dwarf could sleep in: standing, and not being packed away.
static func beds(tree: SceneTree) -> int:
	var controller := tree.get_first_node_in_group("furniture_controller")
	if controller == null: return 0
	var count := 0
	for piece: InstalledFurnitureComponent in controller.get_installed_pieces():
		if piece.def.has("sleep_surface") and not piece.flagged_uninstall: count += 1
	return count


## The edible goods' nutrition, in store and loose (Inventory's totals).
static func nutrition(tree: SceneTree) -> float:
	var items := ItemDropManager.find(tree)
	if items == null: return 0.0
	var total := 0.0
	var stock := Inventory.snapshot(items, null)   # the furniture matters only to packed pieces, never to food
	for key: String in stock:
		var food := items.food_definition(key)
		if not food.is_empty(): total += int(stock[key].total) * float(food.nutrition)
	return total


## The days of food under which the Colony page calls the camp Short, and a newcomer will not come (settlement_page.json).
static func short_days() -> float:
	return float(UIRegistry.get_settlement_page().rows.food.short_days)


## What one dwarf eats in a game day, in nutrition.
static func daily_appetite() -> float:
	return float(TaskManager.get_config_section("food").drain_per_hour) * WorldClock.hours_per_day()


## Days of food for `dwarves` at the table: the nutrition against what they eat in a day.
static func food_days(nutrition_in_store: float, dwarves: int) -> float:
	return nutrition_in_store / (daily_appetite() * maxi(1, dwarves))


## Whether the colony holds fewer days of food than the Colony page calls Short, counted as the page counts it.
## The colony's cat leaves the stores to the dwarves while this holds, and says so (doc 321).
static func is_short(tree: SceneTree) -> bool:
	return food_days(nutrition(tree), TaskManager.get_agents().size()) < short_days()


## The mood step for `points` (0 Miserable to 4 Joyful): its place on the scale, as DwarfMood.step() reads a dwarf's.
static func mood_step(points: int) -> int:
	var steps: Array = TaskManager.get_config_section("mood").steps
	for index in range(steps.size()):
		if index == steps.size() - 1 or points <= int(steps[index].most): return index
	return 0


## What a visit asks of the colony for `newcomers` more dwarves, by `rules` (the event's welcome): a spare bed
## each, days of food for the table with them at it (short_days()), and a mood step. {"ok", "missing": [codes in NEEDS order],
## "checks": {code: {"have", "need", "ok"}}}.
static func welcome(vitals: Dictionary, rules: Dictionary, newcomers: int) -> Dictionary:
	var dwarves := int(vitals.dwarves)
	var spare := int(vitals.beds) - dwarves
	var beds_needed := newcomers * int(rules.beds_each)
	var days := food_days(float(vitals.nutrition), dwarves + newcomers)
	var checks := {
		"beds": {"have": spare, "need": beds_needed, "ok": spare >= beds_needed},
		"food": {"have": days, "need": short_days(), "ok": days >= short_days()},
		"mood": {"have": int(vitals.step), "need": int(rules.mood_step), "ok": int(vitals.step) >= int(rules.mood_step)},
	}
	var missing: Array[String] = []
	for code: String in NEEDS:
		if not checks[code].ok: missing.append(code)
	return {"ok": missing.is_empty(), "missing": missing, "checks": checks}


## The most newcomers, up to `wanted`, the colony can welcome now: 0 when it cannot welcome even one.
static func largest_group(vitals: Dictionary, rules: Dictionary, wanted: int) -> int:
	for group in range(wanted, 0, -1):
		if welcome(vitals, rules, group).ok: return group
	return 0


## The most newcomers one visit may bring to a colony of `dwarves` (the event's group_by_population: [from, most]).
static func group_limit(by_population: Array, dwarves: int) -> int:
	var limit := 1
	for step: Array in by_population:
		if dwarves >= int(step[0]): limit = int(step[1])
	return limit
