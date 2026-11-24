extends RefCounted

## The colony's facts for the guide, the first steps and the tips (doc 319), read live from the game
## and answered one at a time as `value(fact, key)`. FirstStepRules.FACTS lists them and says how
## the data asks.
## Each answer is a number, kept until the next `begin_tick`, so asking twice costs once. Only
## public answers are read, so a system that changes inside keeps this one working.
## Used as: const Facts = preload("res://scripts/components/GuideFacts.gd")

const ColonyInventory = preload("res://scripts/components/ColonyInventory.gd")
const Inspection = preload("res://scripts/components/DwarfInspection.gd")
const Vitals = preload("res://scripts/components/ColonyVitals.gd")
const Newcomers = preload("res://scripts/components/NewcomerArrivals.gd")
const WorldEvents = preload("res://scripts/systems/WorldEventDirector.gd")

var _tree: SceneTree
var _answers := {}
var _rows := {}
var _have_rows := false
var _vitals := {}
var _have_vitals := false


func _init(tree: SceneTree) -> void:
	_tree = tree


## A new reading of the colony: what was answered before is asked again.
func begin_tick() -> void:
	_answers.clear()
	_have_rows = false
	_have_vitals = false


## The fact `fact` for `key` as a number; 0 for a fact the colony cannot answer.
func value(fact: String, key: String) -> int:
	var asked := fact + "|" + key
	if not _answers.has(asked): _answers[asked] = _ask(fact, key)
	return int(_answers[asked])


func _ask(fact: String, key: String) -> int:
	match fact:
		"flag": return int(_flag() != null and _flag().is_founded())
		"tool_on": return int(_tool_on(key))
		"tasks": return TaskManager.open_count(Task.Type.get(key, -1))
		"stock": return int(_inventory().get(key, {}).get("total", 0))
		"tagged": return _tagged(key)
		"installed": return _count(_furniture().get_installed_pieces() if _furniture() != null else [], key)
		"planned": return _count(_furniture().get_ghost_pieces() if _furniture() != null else [], key)
		"crafting": return _crafting(key)
		"zone_cells": return _biggest_zone()
		"age_days": return _age_days()
		"night": return int(WorldClock.is_night())
		"idle": return _idle()
		"loose": return _loose()
		"stores": return StockpileManager.get_stores().size()
		"room": return _stores_with_room()
		"small_zones": return _small_zones()
		"welcome": return _welcome(key)
		"newcomers": return _newcomers()
		"traveler_waiting": return _traveler_waiting()
		"pet_played": return _pet_played()
	push_error("GuideFacts: nothing answers the fact '%s'." % fact)
	return 0


func _flag() -> FlagPlacementController:
	return _tree.get_first_node_in_group("settlement") as FlagPlacementController


func _furniture() -> FurniturePlacementController:
	return _tree.get_first_node_in_group("furniture_controller") as FurniturePlacementController


## Whether the tool the key names is on: the flag, or Place's furniture tool.
func _tool_on(key: String) -> bool:
	match key:
		"flag": return _flag() != null and _flag().is_active()
		"furniture": return _furniture() != null and _furniture().is_active()
	return false


## The colony's goods as ColonyInventory counts them: key -> its row, with a `total`.
func _inventory() -> Dictionary:
	if not _have_rows:
		_rows = ColonyInventory.snapshot(ItemDropManager.find(_tree), _furniture())
		_have_rows = true
	return _rows


## How many goods carry an item tag, whatever their kind: the logs are all `timber`.
func _tagged(tag: String) -> int:
	var total := 0
	var rows := _inventory()
	for key: String in rows:
		if ContentRegistry.items.get(key, {}).get("material_tags", []).has(tag): total += int(rows[key].total)
	return total


## How many of the pieces are the furniture `key`.
func _count(pieces: Array, key: String) -> int:
	var count := 0
	for piece in pieces:
		if is_instance_valid(piece) and piece.furniture_key == key: count += 1
	return count


## How many craft orders are queued for the recipe `key`.
func _crafting(key: String) -> int:
	var manager := _tree.get_first_node_in_group("crafting_manager")
	var count := 0
	if manager == null: return count
	for order in manager.orders:
		if String(order.recipe.id) == key: count += 1
	return count


## The tiles of the biggest storage zone: a zone of one or two tiles is not yet a store.
func _biggest_zone() -> int:
	var biggest := 0
	for zone: StockpileZoneComponent in StockpileManager.get_zones():
		biggest = maxi(biggest, zone.cell_count())
	return biggest


## Whole days since the settlement was founded; 0 before.
func _age_days() -> int:
	var flag := _flag()
	if flag == null or not flag.is_founded(): return 0
	return int(floorf(WorldClock.elapsed_days() - float(flag.founded_day)))


## Dwarves the roster files under Idle: no work, nothing to see to (the dock's count, without its wait).
func _idle() -> int:
	var count := 0
	for agent: DwarfAgent in TaskManager.get_agents():
		if is_instance_valid(agent) and Inspection.roster_group(agent) == "idle": count += 1
	return count


## Goods lying loose on the ground, carried or stored ones not counted.
func _loose() -> int:
	var total := 0
	var rows := _inventory()
	for key: String in rows: total += int(rows[key].loose)
	return total


## How many dwarves still hold the thought of a play with the colony's cat (doc 321, step 3): the cat has lately been petted.
func _pet_played() -> int:
	var count := 0
	for agent: DwarfAgent in TaskManager.get_agents():
		if is_instance_valid(agent) and agent.get_mood() != null and agent.get_mood().pet_hours > 0.0: count += 1
	return count


## How many stores, ground zones and containers, still have a place for a good.
func _stores_with_room() -> int:
	var count := 0
	for store: StorageComponent in StockpileManager.get_stores():
		if store.has_any_room(): count += 1
	return count


## Storage zones of a single tile: what a click makes, where a drag was meant.
func _small_zones() -> int:
	var count := 0
	for zone: StockpileZoneComponent in StockpileManager.get_zones():
		if zone.cell_count() == 1: count += 1
	return count


# ── The newcomers (doc 320) ───────────────────────────────────────────────────

## The colony's vital numbers as ColonyVitals reads them, once for a tick.
func _vital_numbers() -> Dictionary:
	if not _have_vitals:
		_vitals = Vitals.read(_tree)
		_have_vitals = true
	return _vitals


## The newcomers' event (arrivals.json), or {} where the scene has no arrival scheduler.
func _newcomer_event() -> Dictionary:
	var director := WorldEvents.find(_tree)
	return director.event_definition(Newcomers.EVENT) if director != null else {}


## 1 when the colony meets one need of the welcome for one more dwarf ("beds", "food" or "mood"), else 0.
func _welcome(need: String) -> int:
	var event := _newcomer_event()
	if event.is_empty(): return 0
	return int(bool(Vitals.welcome(_vital_numbers(), event.welcome, 1).checks.get(need, {}).get("ok", false)))


## The dwarves who came after the founding's: the newcomers.
func _newcomers() -> int:
	var flag := _flag()
	if flag == null or not flag.is_founded(): return 0
	return maxi(0, int(_vital_numbers().dwarves) - flag.founding_dwarves())


## 1 while a visit stands open and the welcome is wanting: a traveler came and could not stay.
func _traveler_waiting() -> int:
	var event := _newcomer_event()
	if event.is_empty() or not WorldEvents.find(_tree).is_open(Newcomers.EVENT): return 0
	return int(not Vitals.welcome(_vital_numbers(), event.welcome, 1).ok)

