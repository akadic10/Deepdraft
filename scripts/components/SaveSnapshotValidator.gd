extends RefCounted

## Pure structural validation, shared by every SaveManager read/commit path.
## Keep this contract in step with scene-owner serializers. Empty collections
## are valid (including an unsettled world); missing sections are data loss
## (the guide's two aside: see SCENE).
## Dictionary fields are required unless prefixed with ?. A single-element
## array describes its entries; * describes values in a keyed dictionary.
## Additional fields are allowed; required fields must still match their types.
## Autoload-free (worker threads and startup use it), hence WorldSize.
const WorldSize = preload("res://scripts/systems/WorldSize.gd")
const ItemMake = preload("res://scripts/components/ItemMake.gd")
const SettlementName = preload("res://scripts/components/SettlementName.gd")

const FILTER := {"tags": [TYPE_STRING], "items": [TYPE_STRING], "excluded_items": [TYPE_STRING]}
## A furniture container's goods (doc 294), saved with its piece.
const CONTAINER := {"stacks": [{"slot": TYPE_INT, "item": "item", "count": "positive_int", "material_id": "make", "?instance_id": TYPE_STRING, "?spoil": TYPE_FLOAT}],
	"storage_filter": FILTER, "priority": TYPE_INT}
const CARGO := {"item_key": "item", "count": "positive_int", "disallowed": TYPE_BOOL, "?instance_id": TYPE_STRING, "?material_id": "make", "?spoil": TYPE_FLOAT}
## What an event's words take (EventLog): numbers, proper names, and ids the game still has.
const EVENT_FIELDS := {"?count": TYPE_INT, "?name": TYPE_STRING, "?item": "item", "?crop": "crop", "?profession": "profession",
	"?season": "key", "?event": "key", "?edge": TYPE_STRING, "?where": "key", "?days": TYPE_FLOAT, "?field": TYPE_INT,
	"?pet": TYPE_STRING}
const ANIMAL := {
	"id": "key", "cell": "cell", "home": "cell", "target": "cell", "position": "vector",
	"yaw": TYPE_FLOAT, "hunger": TYPE_FLOAT, "fatigue": TYPE_FLOAT, "activity": "state_code",
	"timer": TYPE_FLOAT, "calm_left": TYPE_FLOAT, "hop_progress": TYPE_FLOAT,
	"hop_seconds": TYPE_FLOAT, "rest_offset": TYPE_FLOAT, "pose_time": TYPE_FLOAT,
	"rng_state": "rng", "?arrival": {"status": "state_code"}, "?herd_id": TYPE_STRING,
	"?hunt_target_id": TYPE_STRING, "?hunt_left": TYPE_FLOAT,
	"?retry_hours": TYPE_FLOAT, "?satisfied_hours": TYPE_FLOAT,
}
const DUCK := {"flock_id":TYPE_STRING,"sex":"key","mode":"key","step_from":"vector",
	"flight":["vector"],"flight_index":"positive_int","launch_left":TYPE_FLOAT,"flight_left":TYPE_FLOAT,
	"quack_left":TYPE_FLOAT,"shore_left":TYPE_FLOAT}
## The colony's cat (doc 321): the animal state above, and `pet`: its name, its look (a code of cat.json's
## looks, which the wildlife owner holds: it makes a cat whose look the game no longer has in the look the
## world's seed gives), and whatever its behaviours keep (each an optional "?key" here, as the steps that
## add them list them).
const CAT := {"pet": {"name": TYPE_STRING, "look": "key", "?satisfied_hours": TYPE_FLOAT, "?famished_hours": TYPE_FLOAT, "?hinted": TYPE_BOOL,
	"?bonds": [{"dwarf": TYPE_INT, "points": TYPE_INT}]}}
const EVENT_PLAN := {"id": "key", "due": TYPE_FLOAT, "count": "positive_int", "roll": TYPE_FLOAT, "seed": "rng"}
const ACTIVE_EVENT := {
	"id": "key", "due": TYPE_FLOAT, "count": "positive_int", "roll": TYPE_FLOAT, "seed": "rng",
	"attempt": TYPE_INT, "issued": TYPE_INT, "wait": TYPE_FLOAT, "route": ["cell"], "edge": TYPE_STRING,
	"?member_routes": [["cell"]],
}
const SCENE := {
	"construction": {"next_id":"positive_int",
		"orders":[{"id":"positive_int","kind":"key","cells":[{"cell":"cell","work":TYPE_FLOAT,"?dir":TYPE_STRING,"?kind":"key","?wood":TYPE_STRING}],
			"total_blocks":"positive_int","?wood":TYPE_STRING,"?name":TYPE_STRING,"?totals":{"*":"positive_int"},
			"?crate_cell":"cell","?materials":{"*":{"*":"positive_int"}}}]},
	"jobs": {"next_order":"positive_int","next_attempt":"positive_int","time":TYPE_FLOAT,
		"records":{"*":{"key":"key","label":TYPE_STRING,"state":"key","reason":TYPE_STRING,"failures":TYPE_INT,"last_transition":TYPE_FLOAT}},
		"history":[{"order":"key","state":"key","reason":TYPE_STRING,"attempt":TYPE_INT,"worker":TYPE_INT,"time":TYPE_FLOAT}]},
	"water": {"layout_version":TYPE_INT,"flow":{"cells":[{"cell":"cell","units":TYPE_INT}],"active":["cell"],
		"displaced":[{"cell":"cell","units":TYPE_INT}],"added_units":TYPE_INT,"drained_units":TYPE_INT,"extracted_units":TYPE_INT},
		"source_enabled":TYPE_BOOL,"outlet_enabled":TYPE_BOOL,"elapsed_usec":TYPE_INT,"accumulator_usec":TYPE_INT,
		"next_stone_id":"positive_int", "stones":{"*":{"kind":"key","cell":"cell","intake":"cell","level":TYPE_FLOAT,
			"placed":TYPE_BOOL,"disallowed":TYPE_BOOL,"packing":TYPE_BOOL,"work":TYPE_FLOAT}},
		"test_dam":[{"cell":"cell","block":"key"}],
		"moisture":[{"cell":"cell","value":TYPE_INT,"target":TYPE_INT,"since":TYPE_INT}]},
	"mining": {"zones": [{"id": TYPE_INT, "blocks": ["cell"]}]},
	"fishing": {"next_id": "positive_int", "zones": [{"id": "positive_int", "cells": ["cell"], "keep": TYPE_INT}],
		"stocks": {"*": {"fish": TYPE_FLOAT, "day": TYPE_FLOAT}}},
	"farming": {"next_id": "positive_int", "zones": [{"id": "positive_int", "cells": ["cell"], "plan": {"*": TYPE_STRING},
		"tiles": [{"cell": "cell", "crop": TYPE_STRING, "credit": TYPE_FLOAT, "ripe": TYPE_BOOL,
			"?picked": TYPE_BOOL, "?regrow": TYPE_FLOAT, "?work": TYPE_FLOAT, "?job": TYPE_STRING}]}]},
	"terrain": {"edits": [{"cell": "cell", "block": "key"}]},
	"exploration": {"cells": ["cell"], "caves": [TYPE_INT]},
	"flora": {"trees": [{
		"origin": "cell", "species": "tree", "stage": "key", "work_seconds": TYPE_FLOAT,
		"action": TYPE_STRING, "fell_work_seconds": TYPE_FLOAT, "harvest_work_seconds": TYPE_FLOAT,
		"harvest_work_cycle": TYPE_STRING, "harvested_cycle": TYPE_STRING,
		"felled": TYPE_BOOL, "designated": TYPE_BOOL,
		"?planted": TYPE_BOOL, "?anchor": "cell", "?planted_at": TYPE_FLOAT, "?growth_credit": TYPE_FLOAT,
	}]},
	"surface_details": {
		"changes": [{"id": "key", "removed": TYPE_BOOL, "designated": TYPE_BOOL,
			"work_seconds": TYPE_FLOAT, "reason": TYPE_STRING, "?origin": "cell", "?yaw": TYPE_INT,
			"?packed": TYPE_BOOL, "?planted_at": TYPE_FLOAT, "?growth_credit": TYPE_FLOAT,
			"?action": TYPE_STRING, "?harvested_cycle": TYPE_STRING, "?harvest_work_cycle": TYPE_STRING,
			"?regrow_started_at":TYPE_FLOAT,"?regrow_credit":TYPE_FLOAT,
			"?clear_work_seconds": TYPE_FLOAT, "?harvest_work_seconds": TYPE_FLOAT,
			"?uproot_work_seconds": TYPE_FLOAT}],
		"planted": [{"id": "key", "definition": "plant", "origin": "cell", "yaw": TYPE_INT}],
		"next_plant_id": TYPE_INT,
		"?woodland": {"wet": TYPE_BOOL, "plants": [{"id": "key", "definition": "plant", "origin": "cell", "yaw": TYPE_INT, "day": TYPE_INT}]},
	},
	"settlement_flag": {"founded": TYPE_BOOL, "cell": "cell", "name": TYPE_STRING, "founded_day": TYPE_INT},
	"stockpiles": {"zones": [{"id": TYPE_INT, "cells": ["cell"],
		"storage_filter": FILTER, "?priority": TYPE_INT,
		"stacks": [{"cell": "cell", "item": "item", "count": "positive_int", "disallowed": TYPE_BOOL, "?instance_id": TYPE_STRING, "?material_id": "make", "?spoil": TYPE_FLOAT}]}]},
	"furniture": {
		"moves": {"next_id":"positive_int","records":{"*":{"key":"furniture","installed_id":TYPE_INT,"assigned_dwarf_id":TYPE_INT,
			"?storage": {"storage_filter": FILTER, "priority": TYPE_INT}}}},
		"ghosts": [{"id": TYPE_INT, "key": "furniture", "origin": "cell", "yaw": TYPE_INT,
			"required_material_id": "make", "?plant_work": TYPE_FLOAT, "?plant_id": TYPE_STRING, "?stone_id": TYPE_STRING, "?move_id":TYPE_STRING}],
		"installed": [{"id": TYPE_INT, "key": "furniture", "origin": "cell", "yaw": TYPE_INT,
			"flagged_uninstall": TYPE_BOOL, "material_id": "make", "?assigned_dwarf_id": TYPE_INT, "?storage": CONTAINER,
			"?fire_log": "item", "?fire_log_material": TYPE_STRING, "?fire_until": TYPE_FLOAT, "?fire_choice": TYPE_BOOL,
			"?fire_fuel": [{"item": "item", "material_id": TYPE_STRING}]}],
	},
	"ladders": {"routes": [{"id": TYPE_INT, "key": "key", "base": "cell", "yaw": TYPE_INT,
		"height": TYPE_INT, "built": TYPE_INT, "?materials": ["material"], "?required_material_id": "material", "mode": TYPE_STRING, "progress": TYPE_FLOAT}], "next_id": TYPE_INT},
	"items": {"loose": [{"item_key": "item", "position": "vector", "rotation_y": TYPE_FLOAT,
		"count": "positive_int", "disallowed": TYPE_BOOL, "?instance_id": TYPE_STRING, "?material_id": "make", "?spoil": TYPE_FLOAT}]},
	"dwarves": {"birth_index": TYPE_INT, "settlement_anchor": "cell", "?arriving": [{"id": TYPE_INT, "near": TYPE_FLOAT, "retried": TYPE_BOOL}], "roster": [{
		"id": TYPE_INT, "name": TYPE_STRING, "gender": TYPE_STRING, "appearance": {"*": TYPE_STRING},
		"traits": ["trait"], "tastes": {"*": "key"}, "found_tastes": ["key"], "stats": {"*": TYPE_INT}, "?health": TYPE_FLOAT, "profession": "profession", "profession_experience": {"*": TYPE_INT},
		"?catch_log": {"?caught": {"*": TYPE_INT}, "?big": TYPE_INT, "?dried": TYPE_INT, "?day": TYPE_INT, "?today": TYPE_INT, "?best": TYPE_INT, "?best_day": TYPE_INT},
		"work_permissions": {"*": TYPE_BOOL}, "position": "vector", "rotation_y": TYPE_FLOAT,
		"sleep": TYPE_FLOAT, "sleeping": TYPE_BOOL, "sleep_hours_left": TYPE_FLOAT,
		"food": {"value":TYPE_FLOAT,"last_meal":TYPE_STRING,"last_dining":TYPE_STRING,"hours_since_meal":TYPE_FLOAT,"retry_hours":TYPE_FLOAT,
			"diet": {"eating_hours":TYPE_FLOAT,"kinds":{"*":TYPE_FLOAT}}},
		"mood": {"personal_sleep_hours":TYPE_FLOAT,"bedroom_memory_hours":TYPE_FLOAT,
			"dining_outcome":TYPE_STRING,"dining_memory_hours":TYPE_FLOAT,
			"recreation_memory_hours":TYPE_FLOAT,"recreation_retry_hours":TYPE_FLOAT,
			"?solo_recreation_memory_hours":TYPE_FLOAT,
			"?grill_memory_hours":TYPE_FLOAT,"?grill_together_memory_hours":TYPE_FLOAT,
			"?hello_hours":TYPE_FLOAT,"?chat_hours":TYPE_FLOAT,"?chat_bonus":TYPE_FLOAT,"?chat_with":TYPE_STRING,
			"?pet_hours":TYPE_FLOAT,"?pet_bonus":TYPE_FLOAT,"?pet_with":TYPE_STRING,"?pet_retry_hours":TYPE_FLOAT,
			"?cat_sleep_hours":TYPE_FLOAT,"?cat_sleep_with":TYPE_STRING,
			"cold_sleep_hours":TYPE_FLOAT,"cold_memory_hours":TYPE_FLOAT,
			"chilly_sleep_hours":TYPE_FLOAT,"chilly_memory_hours":TYPE_FLOAT,
			"hot_sleep_hours":TYPE_FLOAT,"hot_memory_hours":TYPE_FLOAT,
			"slept_room":TYPE_STRING,"slept_room_hours":TYPE_FLOAT,"ate_room":TYPE_STRING,"ate_room_hours":TYPE_FLOAT,
			"played_room":TYPE_STRING,"played_room_hours":TYPE_FLOAT,
			"slept_room_taste":TYPE_STRING,"ate_room_taste":TYPE_STRING,"played_room_taste":TYPE_STRING},
		"carried_items": [CARGO], "equipment": {"*": TYPE_STRING},
	}]},
	"wildlife": {"initialized": TYPE_BOOL, "rabbits": [ANIMAL], "deer_initialized": TYPE_BOOL,
		"deer": [ANIMAL], "wolf_initialized": TYPE_BOOL, "wolves": [ANIMAL], "duck_initialized":TYPE_BOOL,"ducks":["duck"],"cats":["cat"]},
	"world_events": {"initialized": TYPE_BOOL, "serial": TYPE_INT,
		"schedules": {"*": {"next": EVENT_PLAN, "active": "active_event", "draws": TYPE_INT}},
		"pressure": {"*": {"x": TYPE_FLOAT, "z": TYPE_FLOAT, "level": TYPE_FLOAT, "day": TYPE_FLOAT}},
		"history": [{"id": "key", "result": TYPE_STRING, "count": TYPE_INT, "day": TYPE_FLOAT}]},
	"worker_crafting": {"orders": [{"id":"positive_int","recipe": "recipe", "quantity": "positive_int", "maintain": TYPE_BOOL,
		"paused": TYPE_BOOL, "progress": TYPE_FLOAT, "allowed_ingredients": ["item"],
		"?bench": TYPE_INT, "?staged": [{"item": "item", "cell": "cell"}]}],
		"?batches": [{"bench": TYPE_INT, "origin": "cell", "recipe": "recipe", "input": "item", "inputs": "positive_int",
			"started": TYPE_FLOAT, "?material": "material"}]},
	"camera": {"target_position": "vector", "zoom": TYPE_FLOAT, "pitch": TYPE_FLOAT, "orbit_y": TYPE_FLOAT},
	"slice": {"active": TYPE_BOOL, "seeded": TYPE_BOOL, "slice_y": TYPE_INT, "last_slice_y": TYPE_INT},
	# Both keep codes, never sentences (doc 13, "Codes and words"): an event its line and the
	# fields its words take, a journal line its topic and the taste its thought names.
	"events": {"next_id": "positive_int", "seen_id": TYPE_INT, "entries": [{"id": "positive_int", "kind": "key",
		"line": "event line", "fields": EVENT_FIELDS, "picture": TYPE_STRING, "time": TYPE_FLOAT, "?place": "cell",
		"?dwarves": [TYPE_INT], "?warning": "key", "?raised": TYPE_FLOAT, "?hold": TYPE_FLOAT, "?resolved": TYPE_FLOAT}]},
	"journal": {"lines": [{"day": TYPE_INT, "topic": "key", "tone": "key", "dwarves": [TYPE_INT],
		"speaker": TYPE_INT, "name": TYPE_STRING, "fields": {"?taste": "key", "?feeling": "key"}}]},
	# The guide (doc 23, "First steps" and "Tips"): the steps a colony has ticked, whether its card was
	# hidden, and the tips it has been told. The only sections a save may lack (owner, 2026-11-26): a save
	# from before they were kept has neither and still loads, its guide starting from what the colony
	# shows. The ids are codes only: the guide passes over a step or a tip the game no longer has.
	"?first_steps": {"done": ["key"], "closed": TYPE_BOOL},
	"?tips": {"seen": ["key"]},
}
const EVENT_KINDS := ["arrival", "discovery", "colony", "warning"]
## The seasons a field's plan may name (doc 309).
const FIELD_SEASONS := ["spring", "summer", "autumn", "winter"]
## Validation rule -> ContentRegistry.save_catalogs() key set.
const CONTENT_CATALOGS := {"furniture": "furniture", "item": "items", "recipe": "recipes", "tree": "trees", "plant": "plants",
	"profession": "professions", "trait": "traits", "crop": "crops", "event line": "event_lines"}
const SNAPSHOT := {
	"schema_version": TYPE_INT, "project": TYPE_STRING, "saved_at_utc": "key", "world_seed": TYPE_INT, "colony_name": TYPE_STRING,
	"?save_name": TYPE_STRING,
	"clock": {"day": "positive_int", "season": "key", "year": "positive_int",
		"hour": TYPE_FLOAT, "speed": TYPE_FLOAT, "paused": TYPE_BOOL},
	"weather": {"current_id": "key", "rng_state": "rng"}, "scene": SCENE,
}


static func _construction_cell(cell: Vector3i) -> bool:
	return cell.x>=0 and cell.x<WorldSize.WORLD_SIZE_X and cell.y>3 and cell.y<WorldSize.WORLD_SIZE_Y and cell.z>=0 and cell.z<WorldSize.WORLD_SIZE_Z


static func validate_captured(snapshot: Dictionary, schema_version: int, catalogs: Dictionary) -> String:
	# Check metadata before comparing/casting it. JSON decodes numbers as floats,
	# so whole finite numbers are accepted where serializers supply integers.
	var error := _validate(snapshot, SNAPSHOT, "save", catalogs)
	if not error.is_empty(): return error
	if snapshot.project != "Deepdraft": return "this file belongs to a different project."
	# Development saves are never migrated (CLAUDE.md): any other version is rejected.
	if snapshot.schema_version != schema_version: return "this development save is from another game version; start a new world."
	if snapshot.world_seed == 0: return "the world seed is missing."
	if snapshot.scene.water.layout_version != preload("res://scripts/components/RiverLayout.gd").VERSION:
		return "this development save uses an outdated river layout; start a new world."
	if snapshot.clock.hour < 0 or snapshot.clock.speed < 0: return "the saved clock has negative time or speed."
	# A founded settlement has a name in the rules and a founding day; an unfounded one neither.
	var settlement: Dictionary = snapshot.scene.settlement_flag
	var named: bool = SettlementName.is_valid(settlement.name) and settlement.founded_day >= 0
	var unnamed: bool = settlement.name == "" and settlement.founded_day == -1
	if not (named if settlement.founded else unnamed):
		return "save.scene.settlement_flag has an invalid name or founding day."
	var terrain_cells := {}
	for entry: Dictionary in snapshot.scene.terrain.edits:
		var cell := Vector3i(entry.cell[0],entry.cell[1],entry.cell[2])
		var block: Dictionary = catalogs.blocks.get(entry.block,{})
		if not _construction_cell(cell) or terrain_cells.has(cell) or block.is_empty() \
			or (not block.solid and entry.block != "base:terrain:void"):
			return "save.scene.terrain contains an invalid or duplicate voxel."
		terrain_cells[cell] = true
	for packed: Array in snapshot.scene.exploration.cells:
		if not _construction_cell(Vector3i(packed[0],packed[1],packed[2])):
			return "save.scene.exploration contains an invalid cell."
	for cave_id in snapshot.scene.exploration.caves:
		if cave_id < 0: return "save.scene.exploration contains an invalid cave."
	var construction: Dictionary = snapshot.scene.construction
	var construction_cells := {}
	var construction_ids := {}
	for order: Dictionary in construction.orders:
		if not catalogs.construction.has(String(order.kind)): return "save.scene.construction has an unknown construction type."
		# Logs (doc 275) name a wood the game knows and which way each log lies. A placed
		# blueprint's block of another material names its own kind and wood (doc 276).
		var plan_logs := String(catalogs.construction[order.kind].get("logs", "")) if catalogs.construction[order.kind] is Dictionary else ""
		if not plan_logs.is_empty() and not catalogs.woods.has(String(order.get("wood", ""))): return "save.scene.construction has an unknown wood."
		var needs := {}   # good -> the unbuilt blocks built from it
		for entry: Dictionary in order.cells:
			var kind := String(entry.get("kind", order.kind))
			if not catalogs.construction.has(kind) or not catalogs.construction[kind] is Dictionary: return "save.scene.construction has an unknown construction type."
			var logs := String(catalogs.construction[kind].get("logs", ""))
			var wood := String(entry.get("wood", "")) if entry.has("kind") else String(order.get("wood", ""))
			if not logs.is_empty() and not catalogs.woods.has(wood): return "save.scene.construction has an unknown wood."
			var direction := String(entry.get("dir", ""))
			if (logs.is_empty() and not direction.is_empty()) or (not logs.is_empty() and not direction in (["up"] if logs == "up" else ["x", "z"])):
				return "save.scene.construction has a log lying an unknown way."
			var good := String(catalogs.woods[wood]) if not logs.is_empty() else String(catalogs.construction[kind].get("item", ""))
			needs[good] = int(needs.get(good, 0))+1
		for item: String in order.get("totals", {}):
			if not catalogs.items.has(item): return "save.scene.construction has an unknown material."
		if order.id >= construction.next_id or construction_ids.has(order.id) or order.cells.is_empty(): return "save.scene.construction has an invalid order."
		construction_ids[order.id] = true
		if int(order.total_blocks) < order.cells.size():
			return "save.scene.construction has an invalid total block count."
		# Staged goods by item, then material, each no more than its own blocks need.
		for item: String in order.get("materials",{}):
			if not catalogs.items.has(item): return "save.scene.construction has an unknown material."
			var staged := 0
			for material: String in order.materials[item]:
				if not material.is_empty() and not catalogs.materials.has(material): return "save.scene.construction has an unknown material."
				staged += int(order.materials[item][material])
			if staged > int(needs.get(item, 0)): return "save.scene.construction has excess staged materials."
		for entry: Dictionary in order.cells:
			var cell := Vector3i(entry.cell[0],entry.cell[1],entry.cell[2])
			if not _construction_cell(cell) or construction_cells.has(cell) or entry.work<0: return "save.scene.construction has invalid planned work."
			construction_cells[cell] = true
	# Fishing (doc 289): zones with their own ids and cells, a Keep never below nought, and a
	# stock no water can hold less than none of.
	var fishing: Dictionary = snapshot.scene.fishing
	var fishing_ids := {}
	var fishing_cells := {}
	for zone: Dictionary in fishing.zones:
		if zone.id >= fishing.next_id or fishing_ids.has(zone.id) or zone.cells.is_empty() or zone.keep < 0:
			return "save.scene.fishing has an invalid zone."
		fishing_ids[zone.id] = true
		for packed: Array in zone.cells:
			var cell := Vector3i(packed[0], packed[1], packed[2])
			if not _construction_cell(cell) or fishing_cells.has(cell): return "save.scene.fishing has an invalid or shared spot."
			fishing_cells[cell] = true
	for water: String in fishing.stocks:
		if fishing.stocks[water].fish < 0 or fishing.stocks[water].day < 0: return "save.scene.fishing has an invalid stock."
	# Farming (doc 309): fields with their own ids and tiles, a plan that names seasons and crops
	# the game has, and plants only on a field's own tiles.
	var farming: Dictionary = snapshot.scene.farming
	var field_ids := {}
	var field_cells := {}
	var crops: Dictionary = catalogs.get("crops", {})
	for field: Dictionary in farming.zones:
		if field.id >= farming.next_id or field_ids.has(field.id) or field.cells.is_empty(): return "save.scene.farming has an invalid field."
		field_ids[field.id] = true
		var own := {}
		for packed: Array in field.cells:
			var cell := Vector3i(packed[0], packed[1], packed[2])
			if not _construction_cell(cell) or field_cells.has(cell): return "save.scene.farming has an invalid or shared tile."
			field_cells[cell] = true
			own[cell] = true
		for season: String in field.plan:
			if season not in FIELD_SEASONS or (not String(field.plan[season]).is_empty() and not crops.has(field.plan[season])):
				return "save.scene.farming names a season or a crop the game lacks; start a new world."
		for tile: Dictionary in field.tiles:
			var cell := Vector3i(tile.cell[0], tile.cell[1], tile.cell[2])
			if not own.has(cell) or tile.credit < 0 or (not String(tile.crop).is_empty() and not crops.has(tile.crop)):
				return "save.scene.farming has a plant the game cannot restore; start a new world."
	var jobs: Dictionary = snapshot.scene.jobs
	if jobs.time < 0 or jobs.history.size() > 200: return "save.scene.jobs has invalid diagnostic bounds."
	var order_keys := {}
	for record: Dictionary in jobs.records.values():
		var number := int(String(record.key).get_slice(":",1))
		if number < 1 or number >= int(jobs.next_order) or order_keys.has(record.key) or record.failures < 0 or record.last_transition < 0:
			return "save.scene.jobs has invalid order identities."
		order_keys[record.key] = true
	var events: Dictionary = snapshot.scene.events
	# EventLog keeps at most MAX_ENTRIES (200).
	if events.entries.size() > 200 or events.seen_id < 0 or events.seen_id >= events.next_id:
		return "save.scene.events has invalid bounds."
	var event_ids := {}
	for entry: Dictionary in events.entries:
		if entry.id >= events.next_id or event_ids.has(entry.id) or entry.time < 0 or not entry.kind in EVENT_KINDS \
			or (entry.has("warning") and entry.kind != "warning") or (entry.has("hold") and not entry.has("raised")):
			return "save.scene.events has an invalid entry."
		event_ids[entry.id] = true
	# ColonyJournal keeps at most MAX_LINES (200), one line per topic a day, spoken by one of its dwarves.
	# A topic is a thought's id, or a found taste's code with its thing after a colon; the
	# journal has lines for it, and a taste a thought names comes with the dwarf's feeling.
	var topics := {}
	if snapshot.scene.journal.lines.size() > 200: return "save.scene.journal has too many lines."
	for line: Dictionary in snapshot.scene.journal.lines:
		var topic := "%d|%s" % [line.day, line.topic]
		if line.day < 0 or not line.tone in ["complaint", "praise"] or not line.speaker in line.dwarves or topics.has(topic) \
			or line.fields.has("taste") != line.fields.has("feeling") or not line.fields.get("feeling", "like") in ["love", "like", "dislike"]:
			return "save.scene.journal has an invalid line."
		if not catalogs.journal_lines.has(String(line.topic).get_slice(":", 0)):
			return "save.scene.journal names a thought the game no longer has ('%s'); start a new world." % line.topic
		topics[topic] = true
	var craft_ids := {}
	if snapshot.scene.worker_crafting.orders.size() > int(catalogs.max_craft_orders):
		return "save.scene.worker_crafting has more orders than the queue allows."
	for order: Dictionary in snapshot.scene.worker_crafting.orders:
		if craft_ids.has(int(order.id)): return "save.scene.worker_crafting has duplicate order identities."
		craft_ids[int(order.id)] = true
	for tree: Dictionary in snapshot.scene.flora.trees:
		if not catalogs.trees[tree.species].has(tree.stage):
			return "save.scene.flora names an unknown growth stage '%s'; start a new world." % tree.stage
		if bool(tree.get("planted", false)) and not (tree.has("anchor") and tree.has("planted_at")):
			return "save.scene.flora has a planted tree without its seed cell or planting day."
	var residents := {}
	for dwarf: Dictionary in snapshot.scene.dwarves.roster:
		residents[int(dwarf.id)] = true
		# Restore never skips an unknown id (docs 12 and 13): a hammer the game no longer knows
		# would load a Blacksmith with no tool.
		var tool := String(dwarf.equipment.get("tool", ""))
		if not tool.is_empty() and not catalogs.items.has(tool): return "save.scene.dwarves names unknown item '%s'; start a new world." % tool
		if float(dwarf.food.value)<0.0 or float(dwarf.food.value)>1.0 or float(dwarf.food.hours_since_meal)<0.0 or float(dwarf.food.retry_hours)<0.0:
			return "save.scene.dwarves has invalid food need or meal timing."
		if float(dwarf.food.diet.eating_hours)<0.0 or dwarf.food.diet.kinds.values().any(func(hours: Variant) -> bool: return float(hours)<0.0):
			return "save.scene.dwarves has invalid diet timing."
		for outcome in [dwarf.food.last_dining,dwarf.mood.dining_outcome]:
			if outcome not in ["","proper","seat_only","table_only","neither","fire"]: return "save.scene.dwarves has an invalid dining outcome."
		for field: String in dwarf.mood:
			if not dwarf.mood[field] is String and float(dwarf.mood[field])<0: return "save.scene.dwarves has a negative mood timer."
		for activity: String in ["slept", "ate", "played"]:
			if not catalogs.appeal_words.has(String(dwarf.mood[activity + "_room"])): return "save.scene.dwarves names an unknown room appeal word."
			var room_taste := String(dwarf.mood[activity + "_room_taste"])
			if not room_taste.is_empty() and not room_taste in dwarf.found_tastes: return "save.scene.dwarves names a room taste the dwarf has not found."
		# Tastes name furniture designs or woods the game has; the found ones are tastes held.
		for thing: String in dwarf.tastes:
			if not (catalogs.furniture.has(thing) or (catalogs.materials.has(thing) and not thing.is_empty())): return "save.scene.dwarves has a taste for an unknown thing."
			if dwarf.tastes[thing] not in ["love", "like", "dislike"]: return "save.scene.dwarves has an invalid taste."
		for thing: String in dwarf.found_tastes:
			if not dwarf.tastes.has(thing): return "save.scene.dwarves has found a taste it does not hold."
		# Stats (doc 41 "Stats"): every stat the game has, each a step from the first to the last.
		for id: String in catalogs.stats:
			if not dwarf.stats.has(id): return "save.scene.dwarves is missing a stat."
		for id: String in dwarf.stats:
			if not catalogs.stats.has(id): return "save.scene.dwarves names an unknown stat."
			if int(dwarf.stats[id]) < 1 or int(dwarf.stats[id]) > int(catalogs.stat_steps): return "save.scene.dwarves has a stat outside its steps."
		# Health is saved only while hurt, and nothing yet takes a dwarf below one hit point.
		if dwarf.has("health") and float(dwarf.health) < 1.0: return "save.scene.dwarves has a dwarf below one hit point."
	var assigned_beds := {}
	for piece: Dictionary in snapshot.scene.furniture.installed:
		var resident := int(piece.get("assigned_dwarf_id",-1))
		if resident < -1: return "save.scene.furniture has an invalid bed assignment."
		if resident<0: continue
		if not residents.has(resident) or assigned_beds.has(resident): return "save.scene.furniture has a missing or duplicate bed owner."
		assigned_beds[resident] = true
	for list_name: String in ["cells","displaced"]:
		var seen: Dictionary = {}
		for entry: Dictionary in snapshot.scene.water.flow[list_name]:
			var p: Array = entry.cell
			if entry.units < 0 or entry.units > 124000000 or p[0] < 0 or p[0] >= WorldSize.WORLD_SIZE_X or p[1] < 4 or p[1] > WorldSize.WORLD_SIZE_Y or p[2] < 0 or p[2] >= WorldSize.WORLD_SIZE_Z:
				return "save.scene.water has an invalid volume or location."
			if list_name=="cells" and (p[1]>=128 or entry.units>(128-p[1])*1000000): return "save.scene.water exceeds the column's capacity."
			if list_name == "cells" and seen.has(str(p)): return "save.scene.water has duplicate cells."
			seen[str(p)] = true
	for field: String in ["elapsed_usec","accumulator_usec"]:
		if snapshot.scene.water[field] < 0: return "save.scene.water has negative time."
	var moist_cells: Dictionary = {}
	for entry: Dictionary in snapshot.scene.water.moisture:
		if entry.value<0 or entry.value>1000000 or entry.target<0 or entry.target>1000000 or entry.since<0 or entry.since>snapshot.scene.water.elapsed_usec:
			return "save.scene.water has invalid soil moisture."
		var p: Array = entry.cell
		if p[0]<0 or p[0]>=WorldSize.WORLD_SIZE_X or p[1]<4 or p[1]>=WorldSize.WORLD_SIZE_Y or p[2]<0 or p[2]>=WorldSize.WORLD_SIZE_Z or moist_cells.has(str(p)): return "save.scene.water has an invalid soil location."
		moist_cells[str(p)] = true
	for field: String in ["added_units","drained_units","extracted_units"]:
		if snapshot.scene.water.flow[field] < 0: return "save.scene.water has negative accounting."
	var queued: Dictionary = {}
	for p: Array in snapshot.scene.water.flow.active:
		if p[0]<0 or p[0]>=WorldSize.WORLD_SIZE_X or p[1]<4 or p[1]>=WorldSize.WORLD_SIZE_Y or p[2]<0 or p[2]>=WorldSize.WORLD_SIZE_Z or queued.has(str(p)): return "save.scene.water has an invalid active cell."
		queued[str(p)] = true
	var dam_cells: Dictionary = {}
	for entry: Dictionary in snapshot.scene.water.test_dam:
		var p: Array = entry.cell
		if p[0]<0 or p[0]>=WorldSize.WORLD_SIZE_X or p[1]<4 or p[1]>=WorldSize.WORLD_SIZE_Y or p[2]<0 or p[2]>=WorldSize.WORLD_SIZE_Z or dam_cells.has(str(p)): return "save.scene.water has an invalid terrain edit."
		dam_cells[str(p)] = true
	for section: String in snapshot.scene:
		if not snapshot.scene[section] is Dictionary: return "save.scene.%s must be a dictionary." % section
	return _validate_stones(snapshot.scene,catalogs)


static func _validate_stones(scene: Dictionary, catalogs: Dictionary) -> String:
	if not scene.water.stones.has("wet") or not scene.water.stones.has("dry"):
		return "save.scene.water is missing a natural stone identity."
	var owners := {}
	for id: String in scene.water.stones:
		var stone: Dictionary = scene.water.stones[id]
		if id.is_empty() or stone.kind not in ["wet", "dry"] or stone.level<4 or stone.level>128 or stone.work<0:
			return "save.scene.water has an invalid stone."
		if id.begins_with("water_stone:") and int(id.get_slice(":",1))>=scene.water.next_stone_id:
			return "save.scene.water has an invalid stone serial."
		for location: Array in [stone.cell, stone.intake]:
			if location[0]<0 or location[0]>=WorldSize.WORLD_SIZE_X or location[1]<4 or location[1]>=WorldSize.WORLD_SIZE_Y or location[2]<0 or location[2]>=WorldSize.WORLD_SIZE_Z:
				return "save.scene.water has an invalid stone location."
		if stone.packing and (not stone.placed or stone.disallowed): return "save.scene.water has an invalid packing order."
		owners[id] = 1 if stone.placed else 0
	var goods := saved_goods(scene)
	for dwarf: Dictionary in scene.dwarves.roster:
		var make := String(dwarf.equipment.get("material_id", ""))
		if not _validate(make, "make", "save.scene.dwarves equipment", catalogs).is_empty(): return "save.scene has an unknown equipped material."
		if not _carries(String(dwarf.equipment.get("tool", "")), make, catalogs): return "save.scene has an equipped tool with a quality it cannot carry."
	# Only a good that says so carries quality (doc 318): a tier on any other is not a save the game wrote.
	for item: Dictionary in goods:
		if not _carries(String(item.get("item_key", item.get("item", ""))), String(item.get("material_id", "")), catalogs):
			return "save.scene has a good with a quality it cannot carry."
	for piece: Dictionary in scene.furniture.installed:
		if not _carries(String(catalogs.furniture.get(String(piece.key), {}).get("item_key", "")), String(piece.get("material_id", "")), catalogs):
			return "save.scene.furniture has a piece with a quality it cannot carry."
	for item: Dictionary in goods:
		var key := String(item.get("item_key", item.get("item", "")))
		if key not in ["base:item:wet_stone", "base:item:dry_stone"]: continue
		var id := String(item.get("instance_id", ""))
		if not owners.has(id) or item.count!=1 or key!="base:item:"+scene.water.stones[id].kind+"_stone":
			return "save.scene has a water stone without a matching identity."
		owners[id] += 1
	for count: int in owners.values():
		if count!=1: return "save.scene has a missing or duplicated water stone."
	var moves := {}
	for ghost: Dictionary in scene.furniture.ghosts:
		var id := String(ghost.get("stone_id", ""))
		if id.is_empty(): continue
		if not owners.has(id) or moves.has(id) or ghost.key!="base:furniture:"+scene.water.stones[id].kind+"_stone": return "save.scene has an invalid water stone move."
		moves[id] = true
	return _validate_furniture_moves(scene, goods)


## Every good a save holds: loose, in stockpile zones, in storage furniture (doc 294) and carried.
## Stacks name their item "item_key" or "item"; the checks read either.
## Whether a good may have this make by its quality: none recorded, or the good carries quality.
static func _carries(item_key: String, make: String, catalogs: Dictionary) -> bool:
	return ItemMake.quality(make).is_empty() or bool(catalogs.items.get(item_key, {}).get("quality", false))


static func saved_goods(scene: Dictionary) -> Array:
	var goods: Array = scene.items.loose.duplicate()
	for zone: Dictionary in scene.stockpiles.zones: goods.append_array(zone.stacks)
	for piece: Dictionary in scene.furniture.installed:
		if piece.has("storage"): goods.append_array(piece.storage.stacks)
	for dwarf: Dictionary in scene.dwarves.roster: goods.append_array(dwarf.carried_items)
	return goods


static func _validate_furniture_moves(scene: Dictionary, goods: Array) -> String:
	var moves: Dictionary = scene.furniture.moves
	var plans := {}
	var sources := {}
	for ghost: Dictionary in scene.furniture.ghosts:
		var id := String(ghost.get("move_id", ""))
		if id.is_empty(): continue
		if not moves.records.has(id) or plans.has(id) or ghost.key != moves.records[id].key:
			return "save.scene.furniture has an invalid move destination."
		plans[id] = true
	var counts := {}
	for item: Dictionary in goods:
		var id := String(item.get("instance_id", ""))
		if not id.begins_with("furniture_move:"): continue
		if not moves.records.has(id) or item.count != 1:
			return "save.scene.furniture has a packed move item without its settings."
		counts[id] = int(counts.get(id,0)) + 1
	for id: String in moves.records:
		var record: Dictionary = moves.records[id]
		var serial := int(id.get_slice(":",1))
		if id != "furniture_move:%d" % serial or serial < 1 or serial >= int(moves.next_id) or record.installed_id < -1 or record.assigned_dwarf_id < -1:
			return "save.scene.furniture has an invalid move identity."
		if record.installed_id >= 0:
			var pieces: Array = scene.furniture.installed.filter(func(piece): return piece.id == record.installed_id and piece.key == record.key and piece.flagged_uninstall)
			if pieces.size() != 1 or sources.has(record.installed_id) or not plans.has(id) or counts.has(id):
				return "save.scene.furniture has a missing or duplicated move source."
			sources[record.installed_id] = true
		elif int(counts.get(id,0)) != 1:
			return "save.scene.furniture has missing or duplicated packed furniture."
	return ""


static func _validate(value: Variant, rule: Variant, path: String, catalogs: Dictionary) -> String:
	if rule is Dictionary:
		if not value is Dictionary: return path + " must be a dictionary."
		if rule.has("*"):
			for key: Variant in value:
				if not key is String: return path + " must have string keys."
				var error := _validate(value[key], rule["*"], path + "." + key, catalogs)
				if not error.is_empty(): return error
		else:
			for field: String in rule:
				var key := field.trim_prefix("?")
				if not value.has(key):
					if field.begins_with("?"): continue
					return path + "." + key + " is missing."
				var error := _validate(value[key], rule[field], path + "." + key, catalogs)
				if not error.is_empty(): return error
		return ""
	if rule is Array:
		if not value is Array: return path + " must be an array."
		for index in value.size():
			var error := _validate(value[index], rule[0], "%s[%d]" % [path, index], catalogs)
			if not error.is_empty(): return error
		return ""
	if rule is int:
		if rule == TYPE_INT:
			if _is_integer(value): return ""
		elif rule == TYPE_FLOAT:
			if (value is int or value is float) and is_finite(float(value)): return ""
		elif typeof(value) == rule:
			return ""
		return "%s must be %s." % [path, type_string(rule)]
	match rule:
		"cat":
			for schema: Dictionary in [ANIMAL, CAT]:
				var error := _validate(value, schema, path, catalogs)
				if not error.is_empty(): return error
			# A cat is named in the rules a settlement's name keeps (doc 321).
			if not SettlementName.is_valid(value.pet.name): return path + " has an invalid name."
			# A bond is a dwarf's id and the points it has (CatBonds holds them between none and the most a bond has).
			for bond: Dictionary in value.pet.get("bonds", []):
				if bond.dwarf < 0 or bond.points < 0: return path + " has an invalid bond."
			if value.hop_seconds <= 0 or value.hop_progress < 0 or value.hop_progress > 1: return path + " has invalid movement progress."
			return ""
		"duck":
			for schema: Dictionary in [ANIMAL,DUCK]:
				var error := _validate(value,schema,path,catalogs)
				if not error.is_empty(): return error
			if value.sex not in ["male","female"] or value.mode not in ["land","water","air"]: return path+" has an invalid duck state."
			if not value.flight.is_empty() and (value.flight.size()<2 or value.flight_index>=value.flight.size() or value.mode!="air"): return path+" has an invalid flight."
			if value.hop_seconds<=0 or value.hop_progress<0 or value.hop_progress>1: return path+" has invalid movement progress."
			for point: Array in [value.position,value.step_from]+value.flight:
				if point[0]<0 or point[0]>=WorldSize.WORLD_SIZE_X or point[1]<4 or point[1]>=158 or point[2]<0 or point[2]>=WorldSize.WORLD_SIZE_Z: return path+" has an invalid movement location."
			for field: String in ["launch_left","flight_left","shore_left"]:
				if value[field]<0: return path+" has a negative timer."
			return ""
		"material":
			return "" if value is String and catalogs.materials.has(value) else "%s has an unknown material." % path
		"make":
			# A good's make (doc 318): its material, with its quality when it is not Standard.
			if not value is String or not catalogs.materials.has(ItemMake.material(value)): return "%s has an unknown material." % path
			if value.contains(ItemMake.MARK) and not catalogs.qualities.has(ItemMake.quality(value)): return "%s has an unknown quality." % path
			return ""
		"furniture", "item", "recipe", "tree", "plant", "profession", "trait", "crop", "event line":
			# Content the game no longer defines cannot be restored.
			var catalog: Dictionary = catalogs[CONTENT_CATALOGS[rule]]
			if value is String and catalog.has(value): return ""
			return "%s names unknown %s '%s'; start a new world." % [path, rule, str(value)]
		"key":
			if value is String and not value.is_empty(): return ""
			return path + " must be a non-empty string."
		"state_code":
			# A state by its code ("grazing"), never the words shown for it.
			if value is String and _is_state_code(value): return ""
			return path + " must be a state's code, in lower case."
		"positive_int":
			if _is_integer(value) and value > 0: return ""
			return path + " must be a positive integer."
		"rng":
			# Canonical signed decimal text also rejects overflow before restore.
			if value is String and value.is_valid_int() and str(int(value)) == value: return ""
			return path + " must be a 64-bit integer stored as decimal text."
		"cell", "vector":
			if not value is Array or value.size() != 3: return path + " must have three coordinates."
			for index in 3:
				var error := _validate(value[index], TYPE_INT if rule == "cell" else TYPE_FLOAT,
					"%s[%d]" % [path, index], catalogs)
				if not error.is_empty(): return error
			return ""
		"active_event":
			if value is Dictionary and value.is_empty(): return ""
			var error := _validate(value, ACTIVE_EVENT, path, catalogs)
			if not error.is_empty(): return error
			if value.id.begins_with("duck_arrival:") and not value.route.is_empty():
				if not value.has("member_routes") or value.member_routes.size()!=value.count or value.issued<0 or value.issued>=value.count: return path+" has invalid duck arrival members."
				for route: Array in value.member_routes:
					if route.size()!=2: return path+" has an invalid duck arrival route."
			return ""
	return path + " has an unknown validation rule."


## A code as states use them: lower-case letters and digits joined by underscores ("taking_off").
static func _is_state_code(value: String) -> bool:
	if value.is_empty() or value[0] < "a" or value[0] > "z": return false
	for character: String in value:
		if not ((character >= "a" and character <= "z") or (character >= "0" and character <= "9") or character == "_"): return false
	return true


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value)
		and value >= -9223372036854775808.0 and value < 9223372036854775808.0)
