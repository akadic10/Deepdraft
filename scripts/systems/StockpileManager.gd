extends Node

## Colony storage coordinator (doc 18 §2.2 / Phase 3). Autoload, registered
## after InteriorTracker (needs TaskManager for work-source registration and
## config). Owns the zone registry and the aggregate view; the designation
## controller owns designation/overlay/window, ItemDropManager owns the item
## nodes and items.json.
##
## LEASE WAKE SOURCES (event-driven, doc 16 §2.5 discipline — never a frame
## scan): drop spawned (new loose item), zone registered, HAUL task left the
## system (completed/released/cancelled/failed). Wakes are throttled to one
## lease-posting pass per LEASE_REFRESH_S (the mining stalled-zone throttle
## pattern) and iterate zones only — zones themselves cap the work.
##
## SOURCE-ID NAMESPACE: TaskManager work-source keys are shared with mining
## zones (both count from 1), so stockpile sources live at SOURCE_ID_BASE +
## zone_id. Recorded tech debt: a TaskManager-owned source-id allocator is
## the clean fix when a third work-source system appears (doc 18 build log).

signal stockpile_changed(item_key: String, delta: int)
## A container left with its furniture (uninstalled, packed up): a window on it closes.
signal container_removed(container: StorageComponent)

const SOURCE_ID_BASE := 1_000_000
const LEASE_REFRESH_S := 0.25

var _zones: Dictionary = {}          # source_id -> StockpileZoneComponent
var _containers: Dictionary = {}     # source_id -> a furniture container (doc 294; FurnitureStorage)
var _totals: Dictionary = {}         # item_key -> stored count (aggregate)
var _max_haulers: int = 2
var _carry_mult_heavy: float = 0.7
var _carry_capacity: int = 4
var _pouch_radius: int = 8

var _drop_manager: ItemDropManager = null
var _drop_manager_connected: bool = false
var _lease_dirty: bool = false
var _lease_accum: float = 0.0
var hauling_revision: int = 0 # invalidates read-only scheduler pickup quotes
var _better := {}             # "key/priority" -> whether a better store takes it (better_store_takes)
var _better_revision := -1
var _better_msec := 0
const FoodSpoilage = preload("res://scripts/components/FoodSpoilage.gd")
## Food spoilage (doc 42 "Spoilage"): an hourly pass over stored, loose and carried food.
var spoilage: FoodSpoilage


func _ready() -> void:
	var hauling: Dictionary = TaskManager.get_config_section("hauling")
	_max_haulers = int(hauling.get("max_haulers_per_zone", _max_haulers))
	_carry_mult_heavy = float(hauling.get("carry_speed_mult_heavy", _carry_mult_heavy))
	_carry_capacity = maxi(1, int(hauling.get("carry_capacity", _carry_capacity)))
	_pouch_radius = int(hauling.get("pouch_bundle_radius", _pouch_radius))
	TaskManager.task_completed.connect(_on_task_completed)
	TaskManager.task_released.connect(_on_task_released)
	TaskManager.task_cancelled.connect(_on_task_gone_signal)
	TaskManager.task_failed.connect(_on_task_failed)
	spoilage = FoodSpoilage.new(self)
	WorldClock.hour_changed.connect(func(_hour: int) -> void: spoilage.on_hour())
	print("StockpileManager: ready (max haulers/zone %d, heavy carry ×%.2f)." % [
		_max_haulers, _carry_mult_heavy])


func _process(delta: float) -> void:
	# Lazy drop-manager hookup: the scene node may enter the tree after this
	# autoload's _ready. Connect once, then this branch never runs again.
	if not _drop_manager_connected:
		_drop_manager = ItemDropManager.find(get_tree())
		if _drop_manager != null:
			_drop_manager.drop_spawned.connect(_on_drop_spawned)
			_drop_manager.loose_items_changed.connect(_mark_dirty)
			_drop_manager_connected = true
			# Backfill zones registered before the scene node entered the tree.
			for source_id: int in _zones:
				(_zones[source_id] as StockpileZoneComponent).drop_manager = _drop_manager
			for container: StorageComponent in _containers.values(): container.drop_manager = _drop_manager
	spoilage.tick()
	if not _lease_dirty:
		return
	_lease_accum += delta
	if _lease_accum < LEASE_REFRESH_S:
		return
	_lease_accum = 0.0
	_lease_dirty = false
	for source_id: int in _zones:
		(_zones[source_id] as StockpileZoneComponent).update_leases()
	for container: StorageComponent in _containers.values(): container.update_leases()


## Every store, ground zones and furniture containers (doc 294). Containers stay out of
## get_zones(), whose callers expect zones.
func get_stores() -> Array:
	return _zones.values() + _containers.values()


## A furniture container goes live on install (FurnitureStorage); its source id is the caller's.
func register_container(container: StorageComponent) -> void:
	container.max_haulers = _max_haulers
	container.carry_speed_mult_heavy = _carry_mult_heavy
	container.carry_capacity = _carry_capacity
	container.pouch_bundle_radius = _pouch_radius
	container.spoil_band = float(spoilage.config.merge_band)
	container.drop_manager = _drop_manager
	container.changed_callback = _on_zone_deposit
	_containers[container.source_id] = container
	TaskManager.register_work_source(container.source_id, container)
	_mark_dirty()


## A container leaves on uninstall; its contents are the caller's to drop first.
func deregister_container(container: StorageComponent) -> void:
	if not _containers.has(container.source_id): return
	TaskManager.cancel_source_tasks(container.source_id)
	container.release_storage_claims()
	_containers.erase(container.source_id)
	TaskManager.unregister_work_source(container.source_id)
	_mark_dirty()
	container_removed.emit(container)


# ── Zone registry (called by StockpileDesignationController) ──────────────────

## Every registered stockpile zone (a copy of the list).
func get_zones() -> Array:
	return _zones.values()


func register_zone(zone: StockpileZoneComponent) -> void:
	zone.source_id = SOURCE_ID_BASE + zone.zone_id
	zone.max_haulers = _max_haulers
	zone.carry_speed_mult_heavy = _carry_mult_heavy
	zone.carry_capacity = _carry_capacity
	zone.pouch_bundle_radius = _pouch_radius
	zone.spoil_band = float(spoilage.config.merge_band)
	zone.drop_manager = _drop_manager
	zone.changed_callback = _on_zone_deposit
	_zones[zone.source_id] = zone
	TaskManager.register_work_source(zone.source_id, zone)
	_mark_dirty()


## Zone removed by the player: cancel its leases, free its work-source slot,
## and return its stored items to the world as loose drops (doc 18 §2.4 —
## stacked counts respawn so nothing is lost).
func deregister_zone(zone: StockpileZoneComponent) -> void:
	if not _zones.has(zone.source_id):
		return
	TaskManager.cancel_source_tasks(zone.source_id)
	zone.release_storage_claims()
	_zones.erase(zone.source_id)
	TaskManager.unregister_work_source(zone.source_id)
	for cell: Vector3i in zone.cell_stacks:
		var stack: Dictionary = zone.cell_stacks[cell]
		_apply_total(String(stack.get("item", "")), -int(stack.get("count", 0)))
	if _drop_manager != null and is_instance_valid(_drop_manager):
		_drop_manager.release_stored_cells(zone.cell_stacks)
	_mark_dirty()


## The floor went from under these cells: their goods drop as loose items and the zone keeps the
## rest. Its hauls and claims are released (Hard Rule 12), so nobody delivers to a lost cell.
func remove_zone_cells(zone: StockpileZoneComponent, cells: Array[Vector3i]) -> void:
	if not _zones.has(zone.source_id): return
	TaskManager.cancel_source_tasks(zone.source_id)
	zone.release_storage_claims()
	var stacks := {}
	for cell: Vector3i in cells:
		if not zone.cell_stacks.has(cell): continue
		stacks[cell] = zone.cell_stacks[cell]
		_apply_total(String(stacks[cell].get("item", "")), -int(stacks[cell].get("count", 0)))
	zone.forget_cells(cells)
	if _drop_manager != null and is_instance_valid(_drop_manager):
		_drop_manager.release_stored_cells(stacks)
	_mark_dirty()


# ── Aggregates (doc 23 API surface — status-bar counters consume this later) ──

func get_total(item_key: String) -> int:
	return int(_totals.get(item_key, 0))


func get_inventory_totals() -> Dictionary:
	return _totals.duplicate()


## Live storage owners holding a key; callers re-query before every action.
func get_item_locations(item_key: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for zone: StockpileZoneComponent in _zones.values():
		var count := 0
		var position := Vector3.ZERO
		for cell: Vector3i in zone.cell_stacks:
			var stack: Dictionary = zone.cell_stacks[cell]
			if String(stack.item) == item_key:
				count += int(stack.count)
				position = Vector3(cell) + Vector3(.5, 1, .5)
		if count > 0:
			result.append({"kind": "stockpile", "owner": zone, "count": count, "position": position})
	for container: StorageComponent in _containers.values():
		var held := int(container.contents().get(item_key, 0))
		if held > 0 and is_instance_valid(container.display_parent):
			result.append({"kind": "container", "owner": container, "count": held, "position": container.display_parent.global_position + Vector3(0, 1, 0)})
	return result


func get_stats() -> Dictionary:
	var cells: int = 0
	var stored: int = 0
	for source_id: int in _zones:
		var zone: StockpileZoneComponent = _zones[source_id]
		cells += zone.cell_count()
		stored += zone.stored_count()
	return { "zones": _zones.size(), "cells": cells, "stored": stored }


## Scene-reload boundary. Work-source state is transient and TaskManager is
## reset separately; restored zones register themselves afresh.
func reset_runtime_state() -> void:
	if _drop_manager_connected and _drop_manager != null \
			and is_instance_valid(_drop_manager) \
			and _drop_manager.drop_spawned.is_connected(_on_drop_spawned):
		_drop_manager.drop_spawned.disconnect(_on_drop_spawned)
		_drop_manager.loose_items_changed.disconnect(_mark_dirty)
	_zones.clear()
	_containers.clear()
	_totals.clear()
	_drop_manager = null
	_drop_manager_connected = false
	_lease_dirty = false
	_lease_accum = 0.0
	hauling_revision += 1
	spoilage.clear()


## Recomputes aggregate counts after all restored storage owners are present.
func rebuild_totals() -> void:
	_totals.clear()
	for source_id: int in _zones:
		var zone: StockpileZoneComponent = _zones[source_id]
		for cell: Vector3i in zone.cell_stacks:
			var stack: Dictionary = zone.cell_stacks[cell]
			var key := String(stack.get("item", ""))
			var count := int(stack.get("count", 0))
			if not key.is_empty() and count > 0:
				_totals[key] = int(_totals.get(key, 0)) + count
	for container: StorageComponent in _containers.values():
		var held := container.contents()
		for key: String in held: _totals[key] = int(_totals.get(key, 0)) + int(held[key])
	_mark_dirty()
	stockpile_changed.emit("", 0)


## Fetch withdraw (doc 19 §3.3): pull one stored unit of `item_key` out of
## the zone nearest `near`, reserved for `dwarf_id`. Null if no zone holds
## the item. `material_id` asks for a wood, met by any quality of it, or for one very make
## (CraftMaterials.is_of). Of a good that carries quality the best-made unit is taken before the
## nearest (doc 318).
func withdraw_item(item_key: String, near: Vector3i, dwarf_id: int, instance_id: String = "", material_id: String = "") -> Node3D:
	if not instance_id.is_empty() or not material_id.is_empty() or ItemQuality.carries(item_key):
		var candidates: Array = []
		for source: StorageComponent in get_stores():
			for slot in source.stored_entries():
				var stack: Dictionary = source.stored_entries()[slot]
				if not source.slot_allowed(slot) or source._outgoing.has(slot) or String(stack.item) != item_key: continue
				if not instance_id.is_empty() and String(stack.get("instance_id", "")) != instance_id: continue
				if not CraftMaterials.is_of(String(stack.get("material_id", "")), material_id): continue
				if instance_id.is_empty() and _drop_manager.instance_promised(String(stack.get("instance_id", ""))): continue
				candidates.append({"source": source, "slot": slot, "distance": near.distance_squared_to(source.withdrawal_item_cell(slot)),
					"step": ItemQuality.step(ItemQuality.tier_of(String(stack.get("material_id", ""))))})
		candidates.sort_custom(func(a: Dictionary, b: Dictionary): return a.distance < b.distance if a.step == b.step else a.step > b.step)
		for candidate: Dictionary in candidates:
			var node: Node3D = candidate.source.withdraw_stack(candidate.slot, 1, dwarf_id)
			if node != null: return node
		return null
	var best_zone: StockpileZoneComponent = null
	var best_dist: int = 0x7FFFFFFF
	for source_id: int in _zones:
		var zone: StockpileZoneComponent = _zones[source_id]
		var has_it := false
		for cell: Vector3i in zone.cell_stacks:
			if not zone.slot_allowed(cell): continue
			if int(zone.cell_stacks[cell].count) <= int(zone._outgoing.get(cell, {}).get("count", 0)): continue
			if _drop_manager.instance_promised(String(zone.cell_stacks[cell].get("instance_id", ""))): continue
			if String((zone.cell_stacks[cell] as Dictionary).get("item", "")) == item_key:
				has_it = true
				break
		if not has_it:
			continue
		var target := zone.nearest_stand_target(near)
		var d := target - near
		var dist := absi(d.x) + absi(d.y) + absi(d.z)
		if dist < best_dist:
			best_zone = zone
			best_dist = dist
	if best_zone != null:
		var node := best_zone.withdraw_nearest(item_key, near, dwarf_id)
		if node != null: return node
	var keys: Array[String] = [item_key]
	return _withdraw_from(_containers.values(), keys, near, dwarf_id)


## Crafting may permit several species. Choose a nearby unclaimed stored unit
## across the allowed keys instead of treating key sorting as a wood preference.
func withdraw_matching_item(keys: Array[String], near: Vector3i, dwarf_id: int) -> Node3D:
	return _withdraw_from(get_stores(), keys, near, dwarf_id)


func _withdraw_from(sources: Array, keys: Array[String], near: Vector3i, dwarf_id: int) -> Node3D:
	var candidates: Array[Dictionary] = []
	for source: StorageComponent in sources:
		var entries := source.stored_entries()
		for slot in entries:
			var stack: Dictionary = entries[slot]
			if not source.slot_allowed(slot): continue
			var key := String(stack.item)
			if key not in keys or int(stack.count) <= int(source._outgoing.get(slot,{}).get("count",0)): continue
			var delta := source.slot_cell(slot)-near
			var distance := absi(delta.x)+absi(delta.y)+absi(delta.z)
			candidates.append({"source":source,"slot":slot,"distance":distance})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary): return a.distance < b.distance)
	for candidate in candidates:
		# An unavailable pickup location must not hide other permitted timber.
		var item: Node3D = candidate.source.withdraw_stack(candidate.slot,1,dwarf_id)
		if item != null: return item
	return null


## Read-only, resumable material search. Compare storage with loose goods;
## withdrawal happens only after the scheduler has chosen a reachable worker.
## quality_margin and key_margins are ItemDropManager.advance_material_quote's: a better tool
## before a nearer one, and a kind of food gone without before a nearer one. A `max_distance`
## (not -1) passes over a stack farther than that, counted as the quote's `distance` is, along
## the axes: the colony's cat looks no farther than its radius (doc 321).
func advance_material_quote(keys: Array[String], near: Vector3i, query: Dictionary, deadline: int, excluded: Dictionary,
		claim_owner := -1, material_id := "", instance_id := "", spoil_margin := 0.0, quality_margin := 0.0, key_margins := {},
		max_distance := -1) -> bool:
	if query.is_empty():
		query.merge({"sources":get_stores(), "index":0,
			"slots":[], "slot_index":0, "best":{}, "score":INF, "distance":0x7FFFFFFF})
	while int(query.index) < query.sources.size():
		if Time.get_ticks_usec() >= deadline: return false
		var source: StorageComponent = query.sources[query.index]
		if is_registered(source):
			if query.slots.is_empty(): query.slots = source.stored_entries().keys()
			while int(query.slot_index) < query.slots.size():
				if Time.get_ticks_usec() >= deadline: return false
				var slot = query.slots[query.slot_index]
				query.slot_index += 1
				var stack: Dictionary = source.stored_entries().get(slot,{})
				if not source.slot_allowed(slot) or stack.is_empty() or String(stack.item) not in keys: continue
				if int(stack.count) <= int(source._outgoing.get(slot,{}).get("count",0)): continue
				if source.drop_manager.instance_promised(String(stack.get("instance_id","")),claim_owner): continue
				if not CraftMaterials.is_of(String(stack.get("material_id","")), material_id): continue   # a wanted wood, of any quality
				if not instance_id.is_empty() and String(stack.get("instance_id","")) != instance_id: continue
				var cell := source.withdrawal_item_cell(slot)
				if cell.x < 0 or excluded.has(cell): continue
				var delta := cell-near
				var distance := absi(delta.x)+absi(delta.y)+absi(delta.z)
				if max_distance >= 0 and distance > max_distance: continue
				# Meals take older food first (ItemDropManager.advance_material_quote).
				var score := distance-spoil_margin*float(stack.get("spoil",0.0))-float(key_margins.get(String(stack.item),0.0))
				if quality_margin != 0.0: score -= quality_margin*ItemQuality.step(ItemQuality.tier_of(String(stack.get("material_id",""))))
				if score < float(query.score):
					query.score = score
					query.distance = distance   # the chosen stack's, which callers compare across sources
					query.best = {"source":source, "slot":slot, "key":String(stack.item), "cell":cell, "distance":distance,
						"material_id":String(stack.get("material_id","")),"instance_id":String(stack.get("instance_id","")),"claim_owner":claim_owner}
		query.index += 1
		query.slots = []
		query.slot_index = 0
	return true


func withdraw_material_quote(quote: Dictionary, dwarf_id: int) -> Node3D:
	var source: StorageComponent = quote.get("source")
	if source == null or not is_registered(source): return null
	var stack: Dictionary = source.stored_entries().get(quote.slot,{})
	if not source.slot_allowed(quote.slot) or stack.is_empty() or String(stack.item) != quote.key: return null
	if int(stack.count) <= int(source._outgoing.get(quote.slot,{}).get("count",0)): return null
	if String(stack.get("material_id","")) != String(quote.get("material_id",stack.get("material_id",""))): return null
	if String(stack.get("instance_id","")) != String(quote.get("instance_id",stack.get("instance_id",""))): return null
	if source.drop_manager.instance_promised(String(stack.get("instance_id","")),int(quote.get("claim_owner",-1))): return null
	if source.withdrawal_item_cell(quote.slot) != quote.cell: return null
	return source.withdraw_stack(quote.slot,1,dwarf_id)


func is_registered(storage: StorageComponent) -> bool:
	return _zones.get(storage.source_id) == storage or _containers.get(storage.source_id) == storage


func storage_rules_changed() -> void:
	_mark_dirty()
	stockpile_changed.emit("", 0)


func get_available_total(key: String) -> int:
	var total := 0
	for storage: StorageComponent in get_stores():
		for slot in storage.stored_entries():
			var stack: Dictionary = storage.stored_entries()[slot]
			if storage.slot_allowed(slot) and String(stack.item)==key: total += int(stack.count)
	return total


func get_disallowed_total(key: String) -> int:
	var total := 0
	for storage: StorageComponent in get_stores():
		for slot in storage.stored_entries():
			var stack: Dictionary = storage.stored_entries()[slot]
			if not storage.slot_allowed(slot) and String(stack.item)==key: total += int(stack.count)
	return total


func permissions_changed() -> void:
	# Cancel only hauls touching the newly unavailable source or destination.
	var owners := {}
	for storage: StorageComponent in get_stores():
		for dwarf_id in storage._pulls:
			var pull: Dictionary = storage._pulls[dwarf_id]
			for item in pull.items:
				if not is_instance_valid(item) or pull.picked.has(item): continue
				if not preload("res://scripts/components/ItemPermission.gd").allowed(item): owners[dwarf_id]=true
			for item in pull.cargo:
				if not preload("res://scripts/components/ItemPermission.gd").allowed(item): owners[dwarf_id]=true
			for marker in pull.get("transfers", {}):
				var transfer: Dictionary = pull.transfers[marker]
				# A picked or skipped good's claim is already back with its store.
				if pull.picked.has(marker) or not bool(transfer.token.get("active", false)): continue
				if not transfer.source.slot_allowed(transfer.token.slot): owners[dwarf_id]=true
	for dwarf_id in owners: TaskManager.invalidate_dwarf_task(dwarf_id)
	storage_rules_changed()


## Whether a store ranked better than `store` (a lower priority number, doc 294) would take `key`
## now: it accepts the goods, has room for them, and its haulers aren't all blocked from reaching
## them. Worse stores leave such goods to it. Kept for a hauling revision and at most a second,
## since a blocked haul job frees on its own clock.
func better_store_takes(key: String, store: StorageComponent) -> bool:
	var now := Time.get_ticks_msec()
	if _better_revision != hauling_revision or now - _better_msec > 1000:
		_better.clear()
		_better_revision = hauling_revision
		_better_msec = now
	var cache_key := "%s/%d" % [key, store.priority]
	if _better.has(cache_key): return bool(_better[cache_key])
	var taken := false
	for other: StorageComponent in get_stores():
		if other.priority >= store.priority or not other.accepts_key(key): continue
		if other.has_room_for(key) and not other.hauling_blocked():
			taken = true
			break
	_better[cache_key] = taken
	return taken


## A stored stack moves when its store no longer takes it, or to a store ranked better than its
## own that takes it (doc 294): never between equal ones, so goods don't shuttle. A claim never
## changes ownership or totals; the source withdraws when the worker physically reaches it.
static func moves_to(origin: StorageComponent, destination: StorageComponent, key: String) -> bool:
	return (not origin.accepts_key(key) or destination.priority < origin.priority) and destination._can_haul_key(key)


## Rejected stored goods, and goods a better store takes, relocate (moves_to).
func relocation_candidates(destination: StorageComponent, near: Vector3i, exclude: Dictionary = {}, limit: int = 0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_registered(destination): return result
	for origin: StorageComponent in get_stores():
		if origin == destination: continue
		for slot in origin.stored_entries():
			if origin._outgoing.has(slot) or exclude.has(origin.relocation_id(slot)): continue
			if exclude.has(origin.withdrawal_item_cell(slot)): continue
			var stack: Dictionary = origin.stored_entries()[slot]
			if not origin.slot_allowed(slot): continue
			var key := String(stack.item)
			if not moves_to(origin, destination, key): continue
			var cell := origin.withdrawal_item_cell(slot)
			var distance := absi(cell.x - near.x) + absi(cell.y - near.y) + absi(cell.z - near.z)
			# One good, or one crate of produce, from each stored slot; a trip may gather several
			# slots up to the carrying limit (StorageComponent._reserve_relocation).
			result.append({"source": origin, "distance": distance,
				"token": {"slot": slot, "item": key, "count": mini(int(stack.count), _drop_manager.item_capacity(key)), "active": false}})
			if limit > 0 and result.size() >= limit: return result
	result.sort_custom(func(a: Dictionary, b: Dictionary): return a.distance < b.distance)
	return result


func get_outgoing_totals() -> Dictionary:
	var result := {}
	for origin: StorageComponent in get_stores():
		for token: Dictionary in origin._outgoing.values():
			result[token.item] = int(result.get(token.item, 0)) + int(token.count)
	return result


## Bounded counterpart to relocation_candidates, used only for worker ranking.
## Source/slot snapshots are transient, contain no claims and never own goods.
func advance_relocation_quote(destination: StorageComponent, near: Vector3i, query: Dictionary, deadline_usec: int, exclude_cells: Dictionary = {}) -> bool:
	if query.is_empty():
		query.merge({"sources": get_stores(), "source_index": 0,
			"slots": [], "slot_index": 0, "cell": Vector3i(-1, -1, -1), "distance": 0x7FFFFFFF})
	while int(query.source_index) < query.sources.size():
		if Time.get_ticks_usec() >= deadline_usec: return false
		var origin: StorageComponent = query.sources[query.source_index]
		if origin == destination or not is_registered(origin):
			query.source_index += 1
			continue
		if query.slots.is_empty(): query.slots = origin.stored_entries().keys()
		while int(query.slot_index) < query.slots.size():
			if Time.get_ticks_usec() >= deadline_usec: return false
			var slot = query.slots[query.slot_index]
			query.slot_index += 1
			if origin._outgoing.has(slot): continue
			var stack: Dictionary = origin.stored_entries().get(slot, {})
			if stack.is_empty() or not origin.slot_allowed(slot): continue
			var key := String(stack.item)
			if not moves_to(origin, destination, key): continue
			var cell := origin.withdrawal_item_cell(slot)
			if exclude_cells.has(cell): continue
			var distance := absi(cell.x - near.x) + absi(cell.y - near.y) + absi(cell.z - near.z)
			if distance < int(query.distance):
				query.cell = cell
				query.distance = distance
		query.source_index += 1
		query.slots = []
		query.slot_index = 0
	return true


# ── Wake plumbing ─────────────────────────────────────────────────────────────

func _mark_dirty() -> void:
	_lease_dirty = true
	hauling_revision += 1


func _on_drop_spawned(_item_key: String) -> void:
	_mark_dirty()


func _on_zone_deposit(item_key: String, delta: int) -> void:
	_apply_total(item_key, delta)


func _apply_total(item_key: String, delta: int) -> void:
	if item_key.is_empty() or delta == 0:
		return
	_totals[item_key] = int(_totals.get(item_key, 0)) + delta
	_mark_dirty()
	stockpile_changed.emit(item_key, delta)


func _route(task: Task, dwarf_id: int) -> void:
	if task.source_id < SOURCE_ID_BASE:
		return
	var store: StorageComponent = _zones.get(task.source_id, _containers.get(task.source_id))
	if store != null:
		store.on_task_gone(task.id, dwarf_id)
	_mark_dirty()


func _on_task_completed(task: Task) -> void:
	# Clean completion: the dwarf already resolved its pull; free the lease id
	# only (dwarf_id -1 skips the reservation cleanup).
	_route(task, -1)


func _on_task_released(task: Task, dwarf_id: int, _reason: int) -> void:
	# A released lease returns to PENDING — it still counts against
	# max_haulers, so only the dwarf's reservations are freed here.
	if task.source_id < SOURCE_ID_BASE:
		return
	var store: StorageComponent = _zones.get(task.source_id, _containers.get(task.source_id))
	if store != null:
		store.cancel_haul(dwarf_id)
	_mark_dirty()


func _on_task_gone_signal(task: Task) -> void:
	_route(task, task.assigned_to)


func _on_task_failed(task: Task, _reason: String) -> void:
	_route(task, task.assigned_to)


func has_stored_instance(item_key: String, instance_id: String) -> bool:
	for source: StorageComponent in get_stores():
		for slot in source.stored_entries():
			var stack: Dictionary = source.stored_entries()[slot]
			if not source.slot_allowed(slot): continue
			if String(stack.item) == item_key and String(stack.get("instance_id", "")) == instance_id and not source._outgoing.has(slot): return true
	return false


func get_promised_totals() -> Dictionary:
	var result := {}
	if not is_instance_valid(_drop_manager) or not _drop_manager.has_instance_promises(): return result
	for source: StorageComponent in get_stores():
		for slot in source.stored_entries():
			var stack: Dictionary = source.stored_entries()[slot]
			if not source.slot_allowed(slot): continue
			if not source._outgoing.has(slot) and _drop_manager.instance_promised(String(stack.get("instance_id", ""))):
				result[stack.item] = int(result.get(stack.item, 0)) + int(stack.count)
	return result

## Available stored units that are what a placement asks for: a wood of any quality, or one
## very make (CraftMaterials.is_of).
func available_of(item_key: String, wanted: String) -> int:
	var total := 0
	var makes := available_materials(item_key)
	for make: String in makes:
		if CraftMaterials.is_of(make, wanted): total += int(makes[make])
	return total


## Available physical units by make (a good's wood, with its quality when it is not Standard),
## excluding permissions and outgoing claims.
func available_materials(item_key: String) -> Dictionary:
	var result := {}
	for source: StorageComponent in get_stores():
		for slot in source.stored_entries():
			var stack: Dictionary = source.stored_entries()[slot]
			if String(stack.item) != item_key or not source.slot_allowed(slot): continue
			if _drop_manager.instance_promised(String(stack.get("instance_id", ""))): continue
			var id := String(stack.get("material_id", ""))
			result[id] = int(result.get(id, 0)) + maxi(0, int(stack.count) - int(source._outgoing.get(slot, {}).get("count", 0)))
	return result
