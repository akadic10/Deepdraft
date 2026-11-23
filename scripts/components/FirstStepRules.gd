extends RefCounted

## The guide's rules (doc 319): whether a first step is done, what the guide points at, and whether a
## tip's moment has come, read from facts about the colony. A fact is asked as
## `value_of.call(fact, key)` and answers a number, so the same rules run on a stand-in in a test and
## on the live colony in the game (GuideFacts). Pure: no node, no file, no words.
## Used as: const Rules = preload("res://scripts/components/FirstStepRules.gd")

## The facts the data may name; GuideFacts answers each.
const FACTS := ["flag", "tool_on", "tasks", "stock", "tagged", "installed", "planned", "crafting", "zone_cells",
	"age_days", "night", "idle", "loose", "stores", "room", "small_zones"]


## Whether a fact stands where the condition asks: at least `min` (default 1) and, when it has one,
## at most `max` (then `min` defaults to 0, so {"max": 0} asks for none).
static func meets(condition: Dictionary, value_of: Callable) -> bool:
	var value := int(value_of.call(String(condition.fact), String(condition.get("key", ""))))
	var wants_most := condition.has("max")
	return value >= int(condition.get("min", 0 if wants_most else 1)) and (not wants_most or value <= int(condition.max))


## Whether any of the conditions holds. An empty list never holds.
static func holds(conditions: Array, value_of: Callable) -> bool:
	for condition: Dictionary in conditions:
		if meets(condition, value_of): return true
	return false


## Whether every one of the conditions holds. An empty list always does.
static func all_hold(conditions: Array, value_of: Callable) -> bool:
	for condition: Dictionary in conditions:
		if not meets(condition, value_of): return false
	return true


## A step is done when any of its `done_when` conditions holds.
static func is_done(step: Dictionary, value_of: Callable) -> bool:
	return holds(step.get("done_when", []), value_of)


## What the guide points at for a step now: the first of its `points` whose `when` holds (a
## point with no `when` always does), or {} when it has none.
static func point(step: Dictionary, value_of: Callable) -> Dictionary:
	for candidate: Dictionary in step.get("points", []):
		if not candidate.has("when") or holds(candidate.when, value_of):
			return candidate
	return {}


## The first step not yet done, or -1 once every one is.
static func current_index(steps: Array, done: Dictionary) -> int:
	for index in steps.size():
		if not done.has(String(steps[index].id)): return index
	return -1


## Mistakes in the steps' data, one sentence each: a step with no id, line, how or way of being
## done, a condition naming a fact that GuideFacts does not answer, a point that names a how
## its step does not have.
static func problems(steps: Array) -> Array[String]:
	var found: Array[String] = []
	var seen := {}
	for step: Dictionary in steps:
		var id := String(step.get("id", ""))
		if id.is_empty() or seen.has(id): found.append("step %s: no id, or the id is used twice" % id)
		seen[id] = true
		for key in ["line", "how"]:
			if String(step.get(key, "")).is_empty(): found.append("step %s: no %s" % [id, key])
		if step.get("done_when", []).is_empty(): found.append("step %s: no done_when" % id)
		var conditions: Array = step.get("done_when", []).duplicate()
		for candidate: Dictionary in step.get("points", []):
			conditions.append_array(candidate.get("when", []))
			if candidate.has("how") and not step.get("hows", {}).has(String(candidate.how)):
				found.append("step %s: a point names the how %s, which it does not have" % [id, candidate.how])
		for condition: Dictionary in conditions:
			if not FACTS.has(String(condition.get("fact", ""))):
				found.append("step %s: unknown fact %s" % [id, condition.get("fact", "")])
	return found


## Mistakes in the tips' data, one sentence each: a tip with no id, words or `when`, a condition
## naming a fact that GuideFacts does not answer, an id used twice.
static func tip_problems(tips: Array) -> Array[String]:
	var found: Array[String] = []
	var seen := {}
	for tip: Dictionary in tips:
		var id := String(tip.get("id", ""))
		if id.is_empty() or seen.has(id): found.append("tip %s: no id, or the id is used twice" % id)
		seen[id] = true
		if String(tip.get("text", "")).is_empty(): found.append("tip %s: no text" % id)
		if tip.get("when", []).is_empty(): found.append("tip %s: no when" % id)
		var conditions: Array = tip.get("when", []).duplicate()
		conditions.append_array(tip.get("unless", []))
		for condition: Dictionary in conditions:
			if not FACTS.has(String(condition.get("fact", ""))):
				found.append("tip %s: unknown fact %s" % [id, condition.get("fact", "")])
	return found
