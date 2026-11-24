extends RefCounted

## Read-only presentation of an agent's existing state. No task, reservation or
## inventory mutation belongs here; the inspector is safe even while paused.
const Phase = DwarfAgent.TaskPhase
const Pictures = preload("res://scripts/components/Pictures.gd")
const Wildlife = preload("res://scripts/systems/WildlifeManager.gd")


static func roster_state(agent: DwarfAgent) -> Dictionary:
	var data := describe(agent)
	var leisure: bool = agent.get_idle_behavior() != null and agent.get_idle_behavior().active()
	data.group = _base_group(agent, leisure)
	# Short labels for the overview; the existing inspector retains the exact
	# phase and destination. Classification never changes the underlying task.
	data.summary = data.activity
	match agent.get_task_phase():
		Phase.HAUL_TO_ITEM, Phase.HAUL_PICKUP, Phase.HAUL_TO_ZONE, Phase.HAUL_DEPOSIT:
			data.summary = "Hauling"
		Phase.FETCH_TO_ITEM, Phase.FETCH_PICKUP, Phase.FETCH_TO_GHOST, Phase.FETCH_WORKING, Phase.FETCH_DEPOSIT:
			data.summary = "Placing furniture"
			var task := TaskManager.get_task(agent.current_task_id)
			if task != null and task.type == Task.Type.CRAFT: data.summary = "Crafting"
		Phase.UNINSTALL_MOVING, Phase.UNINSTALL_WORKING:
			data.summary = "Removing furniture"
		Phase.ZONE_MOVING, Phase.ZONE_SWINGING:
			data.summary = "Mining"
		Phase.FELL_FINDING, Phase.FELL_MOVING, Phase.FELL_WORKING:
			data.summary = "Chopping"
			var task := TaskManager.get_task(agent.current_task_id)
			if task != null and task.type == Task.Type.CLEAR_BOULDER: data.summary = "Clearing stone"
			if task != null and task.type == Task.Type.GATHER_SCREE: data.summary = "Gathering stone"
	if task_is_shrub(agent): data.summary = "Harvesting" if TaskManager.get_task(agent.current_task_id).type == Task.Type.HARVEST_SHRUB else "Clearing shrubs"
	if agent.current_task_id >= 0:
		var plant_task := TaskManager.get_task(agent.current_task_id)
		if plant_task != null and plant_task.type == Task.Type.CLEAR_PLANT: data.summary = "Clearing plants"
	var live_task := TaskManager.get_task(agent.current_task_id)
	if live_task != null and live_task.type == Task.Type.HARVEST_TREE: data.summary = "Harvesting " + _tree_fruit_label(live_task)
	if live_task != null and live_task.type == Task.Type.UPROOT_SHRUB: data.summary = "Uprooting shrub"
	if live_task != null and live_task.type == Task.Type.FISH: data.summary = "Fishing"
	if live_task != null and live_task.type == Task.Type.FARM: data.summary = "Farming"
	if live_task != null and live_task.type == Task.Type.COLLECT: data.summary = String(_batch_words(live_task).collecting)
	var fetch := agent.fetch_source()
	if fetch != null and fetch.has_method("advance_plant"):
		data.summary = "Planting " + String(fetch.def.display_name).to_lower() if fetch.def.has("tree_species") \
			else "Planting cutting" if bool(fetch.def.get("from_cutting", false)) else "Replanting shrub"
	if data.group == "idle" and not leisure: data.summary = "Idle"
	if data.group == "resting": data.summary = "Resting"
	if agent.promotion_pending():
		data.group = "working"
		data.summary = "Fetching a better tool" if agent.get_equipment().swapping() else "Collecting profession tool"
	if agent.is_eating():
		data.group = "resting"
		data.summary = "Eating" if agent.get_food().state == "eating" else "Getting food"
	if agent.is_recreating():
		data.group = "resting"
		data.summary = data.activity
	return data


## Only the group roster_state files the dwarf under (working, resting or idle), without
## describing it: the dock's Colony count asks it of every dwarf each second.
static func roster_group(agent: DwarfAgent) -> String:
	if agent.is_recreating() or agent.is_eating(): return "resting"
	if agent.promotion_pending(): return "working"
	return _base_group(agent, agent.get_idle_behavior() != null and agent.get_idle_behavior().active())


## Before roster_state's overrides: asleep, at work (a task, a phase, or walking other than
## at leisure), or idle.
static func _base_group(agent: DwarfAgent, leisure: bool) -> String:
	if agent.is_sleeping(): return "resting"
	return "working" if agent.current_task_id >= 0 or agent.get_task_phase() != Phase.NONE or (agent.is_walking() and not leisure) else "idle"


static func describe(agent: DwarfAgent) -> Dictionary:
	var task := TaskManager.get_task(agent.current_task_id)
	var activity := "Ready for work"
	var explanation := "Waiting for an available job."
	var destination := ""   # where the dwarf is headed, in words; "" when nowhere
	var phase := agent.get_task_phase()
	var clearing_stone := task != null and task.type == Task.Type.CLEAR_BOULDER
	var gathering_stone := task != null and task.type == Task.Type.GATHER_SCREE
	if agent.is_sleeping():
		var rest: Dictionary = agent.get_rest_behavior().describe()
		activity = rest.activity
		explanation = "%s · %.1f game hours remaining" % [rest.explanation,agent.get_sleep_hours_left()]
		if agent.get_rest_behavior().state in ["travelling","travelling_bed"]: destination = "Resting spot (%d, %d, %d)" % [rest.destination.x,rest.destination.y,rest.destination.z]
	elif phase != Phase.NONE:
		match phase:
			Phase.FETCH_PLANNING:
				activity = "Finding accessible supplies"
				explanation = "Checking the next ingredient and return route."
			Phase.HAUL_TO_ITEM, Phase.FETCH_TO_ITEM:
				activity = "Collecting supplies"
				explanation = "Walking to the next item."
			Phase.HAUL_PICKUP, Phase.FETCH_PICKUP:
				activity = "Picking up supplies"
				explanation = "Lifting the item into their hands."
			Phase.HAUL_TO_ZONE:
				activity = "Delivering supplies"
				explanation = "Carrying goods to storage."
			Phase.HAUL_DEPOSIT:
				activity = "Putting supplies away"
				explanation = "Lowering goods into storage."
			Phase.FETCH_TO_GHOST:
				activity = "Delivering furniture"
				explanation = "Carrying a packed item to its placement."
			Phase.FETCH_WORKING, Phase.FETCH_DEPOSIT:
				activity = "Installing furniture"
				explanation = "Preparing and placing the delivered item."
			Phase.UNINSTALL_MOVING:
				activity = "Going to remove furniture"
				explanation = "Walking to the marked piece."
			Phase.UNINSTALL_WORKING:
				activity = "Packing furniture"
				explanation = "Preparing the piece for storage."
			Phase.ZONE_MOVING:
				activity = "Going to mine"
				explanation = "Walking to the next mining position."
			Phase.ZONE_SWINGING:
				activity = "Mining"
				explanation = "Working the selected block."
			Phase.FELL_FINDING:
				activity = "Finding a stone-clearing position" if clearing_stone else "Finding a chopping position"
				explanation = "Checking access around the boulder." if clearing_stone else "Checking access around the tree."
			Phase.FELL_MOVING:
				activity = "Going to clear stone" if clearing_stone else "Going to chop"
				explanation = "Walking to the boulder." if clearing_stone else "Walking to the tree."
			Phase.FELL_WORKING:
				activity = "Breaking a boulder" if clearing_stone else "Chopping a tree"
				explanation = "Clearing progress stays with the boulder." if clearing_stone else "Felling progress stays with the tree."
			_:
				activity = "Going to work" if agent.is_walking() else "Working"
				explanation = "Completing the assigned job."
		destination = _destination(agent, task)
		if task.type == Task.Type.HARVEST_TREE:
			var fruit_label := _tree_fruit_label(task)
			activity = ("Harvesting " if phase == Phase.FELL_WORKING else "Going to harvest ") + fruit_label
			explanation = "Picking this season's %s; the tree stays standing." % fruit_label
		if gathering_stone:
			activity = "Gathering loose stones" if phase == Phase.FELL_WORKING else "Going to gather stones"
			explanation = "Collecting the clump by hand. Partial work is retained." if phase == Phase.FELL_WORKING else "Walking to an accessible side of the clump."
		if task_is_shrub(agent):
			var harvest := task.type == Task.Type.HARVEST_SHRUB
			# A woodland plant names its own crop and goes with its one picking (doc 42).
			var crop_source := TaskManager.get_work_source(task.source_id)
			var crop := String(crop_source.get("state").get("crop_label", "")) if crop_source != null and crop_source.get("state") is Dictionary else ""
			activity = ("Harvesting " + (crop if not crop.is_empty() else "berries") if harvest else "Clearing a shrub") if phase == Phase.FELL_WORKING else ("Going to harvest" if harvest else "Going to clear a shrub")
			explanation = "Picking this season’s crop; the plant remains." if harvest else "Removing the plant with a chance to recover a cutting."
			if harvest and not crop.is_empty(): explanation = "Picking what has come up. It is gone once picked."
		if task.type == Task.Type.FISH:
			activity = "Fishing" if phase == Phase.FELL_WORKING else ("Going to fish" if phase == Phase.FELL_MOVING else "Finding a fishing spot")
			explanation = "Casting from the shore; a catch lands at the dwarf's feet." if phase == Phase.FELL_WORKING else "Walking to a spot of the Fishing zone."
		if task.type == Task.Type.FARM:
			# A field's job in the Farmer's words (doc 309): "Pulling carrots", "Hoeing the ground".
			var place: Object = TaskManager.get_work_source(task.source_id)
			var doing: String = preload("res://scripts/components/FarmFieldWork.gd").job_words(String(place.get("job")), String(place.get("crop"))) if is_instance_valid(place) else "farming"
			activity = doing.left(1).to_upper() + doing.substr(1) if phase == Phase.FELL_WORKING else "Going to the field"
			explanation = "Working a tile of the field. Work begun stays on the tile." if phase == Phase.FELL_WORKING else "Walking to a tile of the field."
		if task.type == Task.Type.COLLECT:
			var words := _batch_words(task)
			activity = String(words.collecting if phase == Phase.FELL_WORKING else words.going)
			explanation = String(words.collecting_why if phase == Phase.FELL_WORKING else words.going_why)
		if task.type == Task.Type.UPROOT_SHRUB:
			var plant_source := TaskManager.get_work_source(task.source_id)
			var label := "flowers" if plant_source != null and plant_source.get("state").get("plant_kind") == "flower" else "a shrub"
			activity = ("Uprooting " if phase == Phase.FELL_WORKING else "Going to uproot ") + label
			explanation = "Lifting the whole plant for storage or replanting. Its seasonal state is preserved."
		var fetch := agent.fetch_source()
		if fetch != null and fetch.has_method("advance_plant"):
			var label := "flowers" if fetch.def.has("plant_variant") else "a shrub"
			activity = ("Replanting " if phase in [Phase.FETCH_WORKING, Phase.FETCH_DEPOSIT] else "Carrying " if phase == Phase.FETCH_TO_GHOST else "Collecting ") + label
			explanation = "Moving the existing mature plant to its reserved location."
			if bool(fetch.def.get("from_cutting", false)):
				activity = "Planting a cutting" if phase in [Phase.FETCH_WORKING, Phase.FETCH_DEPOSIT] else "Carrying a cutting" if phase == Phase.FETCH_TO_GHOST else "Collecting a cutting"
				explanation = "Planting one cutting; the young shrub will grow with the seasons."
			if fetch.def.has("tree_species"):
				var seed_name := String(fetch.def.display_name).to_lower()
				activity = ("Planting " if phase in [Phase.FETCH_WORKING, Phase.FETCH_DEPOSIT] else "Carrying " if phase == Phase.FETCH_TO_GHOST else "Collecting ") + seed_name
				explanation = "Planting one %s; the sapling will grow into a tree with the seasons." % seed_name
		if task.type == Task.Type.CLEAR_PLANT:
			var plant_source := TaskManager.get_work_source(task.source_id)
			var plant_state: Dictionary = plant_source.get("state") if is_instance_valid(plant_source) else {}
			activity = String(plant_state.get("clearing_activity", "Clearing plants")) if phase == Phase.FELL_WORKING else "Going to clear plants"
			explanation = "Removing the clump by hand without a resource yield. Partial work is retained."
	elif agent.is_walking():
		activity = "Walking"
		explanation = "Moving to the requested position."
		destination = location(agent.get_move_path().back())
	var availability := TaskManager.worker_availability(agent)
	if availability == "trapped" and task == null and not agent.is_sleeping():
		activity = "Needs accessible footing"
		explanation = "This dwarf cannot start work from here. Restore a safe route or support."
	var items := _cargo(agent)
	if task != null and task.type == Task.Type.CRAFT:
		var craft_source = TaskManager.get_work_source(task.source_id)
		if craft_source != null:
			var material := String(items[0].name) if items.size() == 1 else "crafting materials"
			if phase == Phase.FETCH_TO_GHOST:
				activity = "Carrying " + material
				explanation = "Bringing materials to the crafting position."
			elif phase == Phase.FETCH_DEPOSIT and craft_source.needs_ingredient_delivery():
				activity = "Setting down " + material
				explanation = "Delivering this ingredient before collecting the next one." if items.size() == 1 else "Putting the load down beside the bench."
			elif phase in [Phase.FETCH_WORKING,Phase.FETCH_DEPOSIT]:
				activity = "Crafting " + String(craft_source.recipe.display_name).to_lower()
				explanation = "Working with the gathered materials to finish the recipe."
				if phase == Phase.FETCH_WORKING and craft_source.work_motion() == "charge":
					# The basic smelter's charge (doc 300): the lumps go into the pot, then the fire is blown on.
					var lit: bool = craft_source.batch_showing()
					activity = "Blowing on the smelter's fire" if lit else "Charging the smelter"
					explanation = "Blowing through a hollow stick to bring the fire up under the pot." if lit else ("Throwing the ore and the coal into the smelter's pot." if craft_source.fire_goods().is_empty() else "Throwing the ore into the smelter's pot and pushing the logs into its fire hole.")
	var ladder_build := agent.fetch_source()
	if task == null and not agent.is_sleeping() and availability != "trapped" and agent.get_idle_behavior() != null and agent.get_idle_behavior().active():
		var leisure: Dictionary = agent.get_idle_behavior().describe()
		activity = leisure.activity
		explanation = leisure.explanation
		destination = location(leisure.destination) if leisure.destination.x >= 0 else ""
	if ladder_build != null and ladder_build.has_method("advance_install"):
		if ladder_build.has_method("commit_staged_build"):
			activity = "Building stone blocks" if phase == Phase.FETCH_WORKING else "Going to build"
			explanation = "Hammering the structure using stone already delivered to its materials crate."
		else:
			activity = "Installing a ladder section" if phase == Phase.FETCH_WORKING else "Carrying a ladder section" if phase == Phase.FETCH_TO_GHOST else "Collecting a ladder section"
	var delivery := agent.haul_source()
	if delivery != null and delivery.has_method("site_supported"):
		activity = "Delivering construction materials" if phase in [Phase.HAUL_TO_ZONE,Phase.HAUL_DEPOSIT] else "Collecting construction materials"
		explanation = "Filling the project's temporary materials crate using the normal carrying limit."
	var ladder_removal := agent.uninstall_source()
	if ladder_removal != null and ladder_removal.has_method("advance_removal"):
		activity = "Dismantling a ladder" if phase == Phase.UNINSTALL_WORKING else "Going to dismantle a ladder"
	if agent.is_climbing():
		activity = "Climbing with supplies" if not agent.get_carried_entries().is_empty() else "Climbing a ladder"
		explanation = "Using the installed rungs to reach another level."
	if agent.is_ladder_exiting():
		activity = "Climbing down to safe ground"
		explanation = "Leaving the ladder before taking another job or resting."
	if agent.promotion_pending():
		activity = "Equipping profession tool" if agent.get_equipment().stage == "pickup" else "Collecting profession tool"
		explanation = "Promotion completes after collecting the reserved tool."
		# The same walk for a better tool of the dwarf's own kind (doc 318, "Tools find better hands").
		if agent.get_equipment().swapping():
			activity = "Taking up a better tool" if agent.get_equipment().stage == "pickup" else "Fetching a better tool"
			explanation = "A better-made tool of this trade is free. The old one is set down as a spare."
		destination = "Finding a reachable tool"
		if is_instance_valid(agent.get_equipment().item):
			destination = _item_name(agent, agent.get_equipment().item.get_meta("item_key", "")) + "\n" + location(agent.item_floor_cell(agent.get_equipment().item))
	var load_used := 0
	if agent.is_recreating():
		var game: Dictionary = agent.get_recreation().describe(agent)
		activity = game.activity
		explanation = game.explanation
		destination = location(game.destination)
	var food: Dictionary = agent.get_food().describe()
	if agent.is_eating():
		activity = food.activity
		explanation = food.explanation
		destination = location(food.destination) if food.destination.x >= 0 else "Finding reachable food"
	elif agent.get_food().hungry() and not food.explanation.is_empty():
		explanation += "\n"+String(food.explanation)
	for entry: Dictionary in items:
		load_used += int(entry.cost)
	var capacity := int(TaskManager.get_config_section("hauling").get("carry_capacity", 4))
	var source := agent.haul_source()
	if source is StorageComponent:
		capacity = source.carry_capacity
	var trait_names: Array[String] = []
	var trait_details: Array[Dictionary] = []
	var definitions: Dictionary = DwarfAssets.get_trait_data().get("traits", {})
	for key: String in agent.traits:
		var definition: Dictionary = definitions.get(key, {})
		var name := String(definition.get("display_name", key.get_slice(":", key.get_slice_count(":") - 1).capitalize()))
		trait_names.append(name)
		trait_details.append({"name": name, "positive": String(definition.get("polarity", "positive")) == "positive",
			"description": String(definition.get("description", "No description available."))})
	# The stats (doc 41 "Stats"), in stats.json's order: each step's word and what the stat does.
	# Health's stat gives the hit points, a stat that speeds work says how much ("Crafts and
	# builds 6% faster"), and the others say they are not active yet.
	var health: Dictionary = agent.get_health().describe() if agent.get_health() != null else {}
	var health_config := TaskManager.get_config_section("health")
	var chat_stat := String(TaskManager.get_config_section("mood").get("company", {}).get("stat", ""))
	var stat_details: Array[Dictionary] = []
	for id: String in DwarfAssets.stat_ids():
		var stat := DwarfAssets.stat_definition(id)
		var step := int(agent.stats.get(id, 0))
		var work: Array = stat.get("work", [])
		var live := not work.is_empty() or (id == String(health_config.get("stat", "")) and not health.is_empty())
		var effect := "Not active yet: " + String(stat.get("effect", ""))
		if not work.is_empty():
			var rate := DwarfAssets.work_rate(String(work[0]), agent.stats)
			var speed := "at the usual speed" if is_equal_approx(rate, 1.0) else "%d%% %s" % [roundi(absf(rate - 1.0) * 100.0), "faster" if rate > 1.0 else "slower"]
			effect = String(stat.get("does", "")).format({"speed": speed})
		elif live:
			effect = "%d hit points; Average is %d" % [health.maximum, int(health_config.get("base_hit_points", 100))]
		elif id == chat_stat and stat.has("does"):
			# Charisma (doc 41, "Company"): what a chat with this dwarf gives the other.
			live = true
			effect = String(stat.does).format({"points": "+%d" % roundi(preload("DwarfSocial.gd").talker_points(step) * 100.0)})
		stat_details.append({"id": id, "name": String(stat.get("display_name", id)), "step": step, "word": DwarfAssets.stat_word(step),
			"description": String(stat.get("description", "")), "effect": effect, "live": live})
	# The compact panel's mood badge (doc 260): happiness beside the step's face, with the
	# thought on hover.
	var badge := {}
	# The character sheet's mood (doc 261): the step, happiness and the thoughts as rows.
	var mood_sheet := {}
	if agent.get_mood() != null:
		var mood: Dictionary = agent.get_mood().describe()
		var step: Dictionary = agent.get_mood().step()
		badge = {"kind": "mood", "icon": String(step.icon), "value": "%d%%" % roundi(float(mood.value) * 100),
			"tooltip": "%s\n\n%s" % [mood.label, mood.thought]}
		mood_sheet = step.merged({"points": agent.get_mood().points(), "thoughts": agent.get_mood().thoughts()})
	return {
		"presentation": "dwarf", "family": "people", "agent": agent, "title": agent.dwarf_name, "badge": badge,
		"mood": mood_sheet, "experience": experience(agent), "crafting_section": crafting_section(agent),
		"profession_icon": String(DwarfAssets.profession_definition(agent.profession).get("icon", "")),
		"profession_name": String(DwarfAssets.profession_definition(agent.profession).get("display_name", "Worker")),
		"profession": String(DwarfAssets.profession_definition(agent.profession).get("display_name", "Worker")) + (" · Lv %d" % DwarfAssets.profession_level(agent.profession, agent.profession_experience) if DwarfAssets.earns_experience(agent.profession) else ""),
		"activity": activity, "explanation": explanation, "destination": destination,
		"equipment": equipment_description(agent),
		"equipment_details": equipment_details(agent),
		"location": location(agent.current_cell()), "rest": clampf(agent.sleep, 0.0, 1.0),
		"food": food,
		"concern": preload("DwarfConcern.gd").describe(agent), "cat_bond": cat_bond(agent),
		"sleeping": agent.is_sleeping(), "cargo": items, "load": load_used,
		"capacity": capacity, "traits": ", ".join(trait_names) if not trait_names.is_empty() else "No distinctive traits",
		"trait_details": trait_details, "stat_details": stat_details, "health": health,
	}


static func location(cell: Vector3i) -> String:
	return "X %d · Z %d · Level %d" % [cell.x, cell.z, cell.y]


## How the dwarf stands with the colony's cat (doc 321, step 4), for a row on the sheet's Overview: {"line":
## "Biscuit: Friend", "picture"}, or {} while they have no bond with it (or there is no cat).
static func cat_bond(agent: DwarfAgent) -> Dictionary:
	var wildlife: Node = Wildlife.find(agent.get_tree()) if agent.is_inside_tree() else null
	return wildlife.bond_with(agent.dwarf_id) if wildlife != null else {}


## The character sheet's Tastes tab (doc 41 "Tastes"): each taste the dwarf holds, loves
## first, with whether it is found, its name and picture; and how their own bedroom feels to
## them ({} without one): its name, appeal and word, and the appeal and word as they feel
## it, with the taste that moves it. Asked only while the tab shows.
static func tastes_sheet(agent: DwarfAgent) -> Dictionary:
	var tastes: RefCounted = agent.get_tastes()
	var things: Dictionary = DwarfAssets.get_taste_data().get("things", {})
	var held: Array[Dictionary] = []
	var ids: Array = tastes.tastes.keys()
	ids.sort()
	for kind: String in ["love", "like", "dislike"]:
		for id: String in ids:
			if tastes.tastes[id] != kind: continue
			held.append({"id": id, "kind": kind, "found": tastes.found.has(id), "name": tastes.display_name(id),
				"picture": String((things.get(id, {}) as Dictionary).get("picture", ""))})
	var own := {}
	for room: Dictionary in RoomManager.get_rooms().values():
		if int(room.get("owner_id", -1)) != agent.dwarf_id: continue
		var appeal: Dictionary = RoomManager.room_appeal(room)
		var felt: Dictionary = tastes.felt(appeal)
		own = {"name": "%s's bedroom" % agent.dwarf_name, "score": float(appeal.score), "word": String(appeal.word.get("word", "")),
			"felt_score": float(felt.score), "felt_word": String(felt.word.get("word", "")),
			"taste": tastes.describe(felt.taste) if not String(felt.taste).is_empty() else ""}
		break
	return {"name": agent.dwarf_name, "tastes": held, "own_room": own}


## The crafting section the dwarf's profession works in today, or "": Workers craft
## Rudimentary, Rangers their own (doc 292), and other careers once theirs is no longer planned.
static func crafting_section(agent: DwarfAgent) -> String:
	return DwarfAssets.craft_section(agent.profession)


## The profession's level, the way to the next and the level rewards, for every profession
## (doc 261). The Miner and the Ranger earn experience (`earns`); the others stay at level 1.
## A Ranger's also carries their catch log (CatchLog.describe), which the sheet shows instead
## of the rewards.
static func experience(agent: DwarfAgent) -> Dictionary:
	var key := agent.profession
	var name := String(DwarfAssets.profession_definition(key).get("display_name", "Worker"))
	var summary := ""
	for entry: Dictionary in DwarfAssets.promotion_entries():
		if "base:profession:" + String(entry.role) == key: summary = String(entry.summary)
	var level := DwarfAssets.profession_level(key, agent.profession_experience)
	# What the dwarf's work is worth and when that changes, for a trade whose goods carry quality (doc 318).
	var result := {"level": level, "progress": 0.0, "earns": false, "line": "%s levels are planned" % name, "summary": summary, "rewards": [],
		"quality": ItemQuality.work_line(key, agent.stats, agent.profession_experience)}
	if not DwarfAssets.earns_experience(key): return result
	var info: Dictionary = DwarfAssets.profession_definition(key).experience
	result.earns = true
	var count := maxi(0, int(agent.profession_experience.get(key, 0)))
	for reward: Dictionary in DwarfAssets.level_rewards(key):
		result.rewards.append({"level": int(reward.level), "text": String(reward.text), "earned": level >= int(reward.level)})
	if bool(info.get("catch_log", false)): result.catch_log = preload("CatchLog.gd").describe(agent)
	if level >= 5:
		result.progress = 1.0
		result.line = "%s · %d %s" % [info.master, count, DwarfAssets.experience_words(key, "noun", count)]
		return result
	var lower := DwarfAssets.experience_threshold(level, key) if level > 1 else 0
	result.progress = clampf(float(count - lower) / float(maxi(1, DwarfAssets.experience_threshold(level + 1, key) - lower)), 0.0, 1.0)
	result.line = "%d%% to level %d · %d %s" % [floori(result.progress * 100), level + 1, count, DwarfAssets.experience_words(key, "noun", count)]
	return result


static func equipment_description(agent: DwarfAgent) -> String:
	var key: String = agent.get_equipment().tool_key() if agent.get_equipment() != null else ""
	if not key.is_empty():
		# The tool's tier and what it gives, worked out from its make: the copper pick takes its share
		# off the digging time (doc 306), a better-made one more (doc 318).
		var manager := ItemDropManager.find(agent.get_tree())
		var details: Dictionary = manager.get_item_def(key).get("equipment", {}) if manager != null else {}
		var make: String = agent.get_equipment().tool_make()
		var gives := ItemQuality.tool_effect(key, make)
		return CraftMaterials.product_name(_item_name(agent, key), make) + "\n%s tool · %s" % [String(details.get("tier", "Crude")), gives if not gives.is_empty() else "No work-speed bonus"]
	return "Stone pick · No copper pick in hand" if agent.profession == "base:profession:miner" else "Default work tools"


static func equipment_details(agent: DwarfAgent) -> Dictionary:
	var preview: Dictionary = DwarfAssets.profession_definition(agent.profession).get("equipment_preview", {})
	var key: String = agent.get_equipment().tool_key() if agent.get_equipment() != null else ""
	var manager := ItemDropManager.find(agent.get_tree())
	var definition: Dictionary = manager.get_item_def(key) if manager != null and not key.is_empty() else {}
	var details: Dictionary = definition.get("equipment", {})
	var make: String = agent.get_equipment().tool_make() if agent.get_equipment() != null else ""
	return {
		"name": CraftMaterials.product_name(_item_name(agent, key), make) if not key.is_empty() else String(preview.get("default_name", "Basic work tools")),
		"tier": String(details.get("tier", "Basic")),
		# What the tool does to its work by how well it was made (doc 318), and its quality's code for its tile.
		"effect": ItemQuality.tool_effect(key, make) if not key.is_empty() else "",
		"quality": ItemQuality.tier_of(make),
		"materials": String(details.get("materials", "Included work tools")) + (" · " + CraftMaterials.material_name(make) if not CraftMaterials.material_of(make).is_empty() else ""),
		"benefit": String(details.get("benefit", preview.get("default_description", "No crafted tool equipped."))),
		"icon": Pictures.item(key) if not key.is_empty() else String(DwarfAssets.profession_definition(agent.profession).get("icon", "")),
		"upgrade_name": String(preview.get("upgrade_name", "Future tool upgrades")),
		"upgrade_status": String(preview.get("upgrade_status", "Choose a profession")),
		"upgrade_description": String(preview.get("upgrade_description", "Upgrade details will appear with this profession's gameplay.")),
		"upgrade_method": String(preview.get("upgrade_method", "")),
		# While a tool is being collected, its line; else the word that a better one lies free (doc 318).
		"pending": agent.get_equipment().message if agent.promotion_pending() else _better_tool_line(agent)
	}


## The Equipment tab's word that a better-made tool of the dwarf's kind lies free, "" with none.
static func _better_tool_line(agent: DwarfAgent) -> String:
	if agent.get_equipment() == null: return ""
	var better: Dictionary = agent.get_equipment().better_free()
	if better.is_empty(): return ""
	return ItemQuality.better_free_line(CraftMaterials.product_name(_item_name(agent, agent.get_equipment().tool_key()), String(better.make)))


static func _destination(agent: DwarfAgent, task: Task) -> String:
	var phase := agent.get_task_phase()
	if phase in [Phase.HAUL_TO_ITEM, Phase.HAUL_PICKUP, Phase.FETCH_TO_ITEM, Phase.FETCH_PICKUP]:
		var item: Node3D = agent.target_item()
		if is_instance_valid(item):
			return "%s\n%s" % [_item_name(agent, String(item.get_meta("item_key", ""))), location(agent.item_floor_cell(item))]
	if phase in [Phase.HAUL_TO_ZONE, Phase.HAUL_DEPOSIT]:
		var source := agent.haul_source()
		var label := "Storage"
		if source is StockpileZoneComponent:
			label = "Stockpile %d" % source.zone_id
		return "%s\n%s" % [label, location(agent.get_haul_deposit())]
	if task != null:
		var source: Object = TaskManager.get_work_source(task.source_id)
		if task.type == Task.Type.CRAFT and is_instance_valid(source):
			# Craft leases use a placeholder target; the order owns the live
			# pickup-selected ground spot or the claimed workshop's stand cell.
			return "%s\n%s" % [String(source.call("display_name")), location(source.get("work_cell"))]
		var label := "Work site"
		if is_instance_valid(source) and source.has_method("display_name"):
			label = String(source.call("display_name"))
		elif phase in [Phase.ZONE_MOVING, Phase.ZONE_SWINGING]:
			return "Mining site\n%s" % location(agent.get_zone_block())
		elif phase in [Phase.FELL_FINDING, Phase.FELL_MOVING, Phase.FELL_WORKING]:
			label = "Marked boulder" if task.type == Task.Type.CLEAR_BOULDER else "Marked tree"
			if task.type == Task.Type.GATHER_SCREE: label = "Loose stones"
			if task.type in Task.SHRUB_WORK: label = "Wild shrub"
			if task.type in [Task.Type.CLEAR_PLANT, Task.Type.UPROOT_SHRUB] and is_instance_valid(source): label = String(source.get("state").get("display_name", "Wild plants"))
		return "%s\n%s" % [label, location(task.target_pos)]
	return "Work site"


static func _item_name(agent: DwarfAgent, key: String) -> String:
	var manager := ItemDropManager.find(agent.get_tree())
	if manager != null:
		var definition: Dictionary = manager.get_item_def(key)
		return String(definition.get("display_name", key.get_slice(":", key.get_slice_count(":") - 1).capitalize()))
	return key.get_slice(":", key.get_slice_count(":") - 1).capitalize()


static func _cargo(agent: DwarfAgent) -> Array[Dictionary]:
	var grouped: Dictionary = {}
	var manager := ItemDropManager.find(agent.get_tree())
	for entry: Array in agent.get_carried_entries():
		if not is_instance_valid(entry[0]):
			continue
		var key := String(entry[1])
		var material_id := CraftMaterials.of_item(entry[0])
		var group_key := key + "|" + material_id
		var definition: Dictionary = manager.get_item_def(key) if manager != null else {}
		if not grouped.has(group_key):
			grouped[group_key] = {"key": key, "name": CraftMaterials.product_name(_item_name(agent, key), material_id), "count": 0, "objects": 0,
				"cost": 0, "crate": int(definition.get("crate_capacity", 1)) > 1}
		var row: Dictionary = grouped[group_key]
		row.count += int(entry[0].get_meta("quantity", 1))
		row.objects += 1
		row.cost += maxi(1, int(definition.get("carry_cost", 1)))
	var result: Array[Dictionary] = []
	for key: String in grouped:
		result.append(grouped[key])
	return result


static func task_is_shrub(agent: DwarfAgent) -> bool:
	var task := TaskManager.get_task(agent.current_task_id)
	return task != null and task.type in Task.SHRUB_WORK


static func _tree_fruit_label(task: Task) -> String:
	var source := TaskManager.get_work_source(task.source_id)
	return String(source.fruit_label) if source != null else "fruit"


## How the batch a COLLECT task takes down words it (doc 297): dried fish or a cast copper bar.
static func _batch_words(task: Task) -> Dictionary:
	var source: Object = TaskManager.get_work_source(task.source_id)
	return source.words() if is_instance_valid(source) and source.has_method("words") else preload("WorkshopBatch.gd").FISH_WORDS
