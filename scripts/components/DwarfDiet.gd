extends RefCounted

## A dwarf's diet (doc 41, "A balanced diet"): which kinds of food it has eaten lately, and what
## that does to its mood and its work.
## - Every food is of one kind (items.json, food.kind); a dish of several would name them all in
##   food.kinds. task_config.json's food.diet names the kinds, how long one is remembered, the
##   steps by how many are remembered, and how far a hungry dwarf leans towards a kind it has
##   gone without.
## - DwarfFoodBehavior owns one, ticks it with the clock, tells it of each meal and saves it with
##   the food. DwarfMood reads its thought.
## A step is named by its id (same_food, well_fed, rich_table): the journal, the chats and the
## tests go by the id, and the words are the data's (doc 13, "Codes and words").
const Wording = preload("res://scripts/components/Wording.gd")

var config: Dictionary
var since := {}            # kind -> game hours since it was last eaten, while it is remembered
var eating_hours := 0.0    # game hours since the first meal, up to the memory's length


func _init() -> void:
	config = settings()


static func settings() -> Dictionary:
	return TaskManager.get_config_section("food").diet


## The kinds a food counts as: its own, or every kind a dish names.
static func kinds_of(food: Dictionary) -> Array:
	if food.has("kinds"): return food.kinds
	return [food.kind] if food.has("kind") else []


## A step's words by its id, or "" when no step has that id. A thought can be kept as its id.
static func words_of(id: String) -> String:
	for entry: Dictionary in settings().steps:
		if String(entry.id) == id: return String(entry.words)
	return ""


func memory_hours() -> float:
	return float(config.memory_days) * 24.0


func clock_tick(hours: float) -> void:
	if since.is_empty(): return
	eating_hours = minf(memory_hours(), eating_hours + hours)
	for kind: String in since.keys():
		since[kind] = float(since[kind]) + hours
		if float(since[kind]) >= memory_hours(): since.erase(kind)


## A meal of `food` (its items.json entry): each of its kinds is fresh in mind again.
func ate(food: Dictionary) -> void:
	for kind: String in kinds_of(food): since[kind] = 0.0


## The kinds remembered, in the data's order.
func eaten() -> Array[String]:
	var kinds: Array[String] = []
	for kind: Dictionary in config.kinds:
		if since.has(String(kind.id)): kinds.append(String(kind.id))
	return kinds


## The step the diet stands on, or {} when none holds: the last whose bounds take the number of
## kinds remembered. A step that costs happiness waits until the dwarf has been eating for the
## whole memory, so one kind is no hardship in a colony's first days.
func step() -> Dictionary:
	var count := eaten().size()
	var held := {}
	for entry: Dictionary in config.steps:
		if count < int(entry.least) or count > int(entry.get("most", count)): continue
		if float(entry.happiness) < 0.0 and eating_hours < memory_hours(): continue
		held = entry
	return held


func happiness() -> float:
	return float(step().get("happiness", 0.0))


func work_multiplier() -> float:
	return float(step().get("work", 1.0))


## The diet's thought, for DwarfMood: {id, happiness, effect, help}, or {} when no step holds.
func thought() -> Dictionary:
	var held := step()
	if held.is_empty(): return {}
	return {"id": String(held.id), "happiness": float(held.happiness), "help": String(held.help),
		"effect": Wording.fill(held.effect, {"percent": roundi(absf(1.0 - float(held.work)) * 100.0)})}


## How many blocks nearer a food counts to a hungry dwarf: lean_blocks for a kind it has gone
## without for the whole memory, and less the more lately it ate it, so the kinds are taken in
## turn. A dish of several kinds counts by the one gone without longest.
func lean(food: Dictionary) -> float:
	var share := 0.0
	for kind: String in kinds_of(food):
		share = maxf(share, float(since.get(kind, memory_hours())) / memory_hours())
	return float(config.lean_blocks) * clampf(share, 0.0, 1.0)


## For the sheet: every kind with its name, its icon, whether it is remembered and its line;
## the number remembered, the step's id ("" when none holds), the line that sums the diet up,
## its tone (good, bad or plain) and what the row is about.
func describe() -> Dictionary:
	var days := int(config.memory_days)
	var kinds: Array[Dictionary] = []
	for kind: Dictionary in config.kinds:
		var id := String(kind.id)
		var hours := floori(float(since.get(id, 0.0)))
		var words: Variant = config.words.kind_missing if not since.has(id) else config.words.kind_now if hours < 1 else config.words.kind_eaten
		kinds.append({"id": id, "name": String(kind.name), "icon": String(kind.icon), "eaten": since.has(id),
			"words": Wording.fill(words, {"name": String(kind.name), "days": days, "count": hours})})
	var held := step()
	var count := eaten().size()
	var line := String(held.words) if not held.is_empty() else Wording.fill(config.words.none if count == 0 else config.words.eaten, {"count": count, "days": days})
	var gives := float(held.get("happiness", 0.0))
	return {"kinds": kinds, "count": count, "step": String(held.get("id", "")), "line": line,
		"tone": "good" if gives > 0.0 else "bad" if gives < 0.0 else "plain", "about": Wording.fill(config.words.about, {"days": days})}


func serialize() -> Dictionary:
	return {"eating_hours": eating_hours, "kinds": since.duplicate()}


func restore(data: Dictionary) -> void:
	eating_hours = clampf(float(data.eating_hours), 0.0, memory_hours())
	since.clear()
	for kind: String in data.kinds:
		var hours := float(data.kinds[kind])
		if hours >= 0.0 and hours < memory_hours(): since[kind] = hours
