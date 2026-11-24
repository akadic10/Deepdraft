extends RefCounted

## The guide's rules (doc 319): whether a first step is done, what the guide points at, and whether a
## tip's moment has come, read from facts about the colony. A fact is asked as
## `value_of.call(fact, key)` and answers a number, so the same rules run on a stand-in in a test and
## on the live colony in the game (GuideFacts). Pure: no node, no file, no words.
## Used as: const Rules = preload("res://scripts/components/FirstStepRules.gd")

## The facts the data may name; GuideFacts answers each. `welcome` is one need of the newcomers' welcome
## (the key: "beds", "food" or "mood"), `newcomers` the dwarves who came after the founding's, and
## `traveler_waiting` a visit standing open with the welcome wanting (doc 320), and `pet_played` the dwarves who
## have lately played with the colony's cat (doc 321).
const FACTS := ["flag", "tool_on", "tasks", "stock", "tagged", "installed", "planned", "crafting", "zone_cells",
	"age_days", "night", "idle", "loose", "stores", "room", "small_zones", "welcome", "newcomers", "traveler_waiting", "pet_played"]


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


## Whether every one of `steps` is done. An empty list is.
static func all_done(steps: Array, done: Dictionary) -> bool:
	return current_index(steps, done) < 0


## The steps of the chapter `chapter_id`, in order. A step names its chapter (`chapter`); one that does not
## belongs to the first.
static func steps_of(steps: Array, chapters: Array, chapter_id: String) -> Array:
	var first := String(chapters[0].id) if not chapters.is_empty() else ""
	var found: Array = []
	for step: Dictionary in steps:
		if String(step.get("chapter", first)) == chapter_id: found.append(step)
	return found


## The chapter the card is on (doc 320): the first, in order, whose steps are not all done and whose window
## (`max_age_days` after the founding; `age` is the colony's) is still open, or -1. So a chapter is reached
## once the one before it is finished or its window has closed.
static func chapter(chapters: Array, steps: Array, done: Dictionary, age: float) -> int:
	for index in chapters.size():
		if all_done(steps_of(steps, chapters, String(chapters[index].id)), done): continue
		if age < float(chapters[index].max_age_days): return index
	return -1


## Mistakes in the steps' data, one sentence each: a step with no id, line, how or way of being
## done, a condition naming a fact that GuideFacts does not answer, a point that names a how
## its step does not have. With the `chapters` too (when given): a chapter with no id, title, finish,
## window or steps, or a step in a chapter that is not there.
static func problems(steps: Array, chapters: Array = []) -> Array[String]:
	var found: Array[String] = []
	var seen := {}
	var known := {}
	for chapter_data: Dictionary in chapters:
		var chapter_id := String(chapter_data.get("id", ""))
		if chapter_id.is_empty() or known.has(chapter_id): found.append("chapter %s: no id, or the id is used twice" % chapter_id)
		known[chapter_id] = true
		for key in ["title", "finished", "done_line"]:
			if String(chapter_data.get(key, "")).is_empty(): found.append("chapter %s: no %s" % [chapter_id, key])
		if float(chapter_data.get("max_age_days", 0.0)) <= 0.0: found.append("chapter %s: no window (max_age_days)" % chapter_id)
		if steps_of(steps, chapters, chapter_id).is_empty(): found.append("chapter %s: no steps" % chapter_id)
	for step: Dictionary in steps:
		if not chapters.is_empty() and step.has("chapter") and not known.has(String(step.chapter)):
			found.append("step %s: names the chapter %s, which is not there" % [step.get("id", ""), step.chapter])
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
