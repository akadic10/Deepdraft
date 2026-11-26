class_name StorageComponent
extends RefCounted

## Shared hauling contract for ground zones and furniture. Each physical
## slot holds one item, or one automatic produce crate with up to 24 units.
## StorageStackSlots reserves quantity-bearing tokens; this base keeps each
## token paired with its source and picked cargo through reordering/skips.
## Ground token.slot is a floor cell; furniture token.slot is an anchor index.
## All task state is transient. Release frees claims and the dwarf drops cargo.

var source_id: int = -1                       # TaskManager work-source key
var max_haulers: int = 2
var carry_speed_mult_heavy: float = 0.7
var carry_capacity: int = 4                   # sum of per-object carry_cost points
var pouch_bundle_radius: int = 8              # extras within this radius of the MAIN item
var drop_manager: ItemDropManager = null      # guard is_instance_valid
var changed_callback: Callable = Callable()   # (item_key, delta) -> StockpileManager signal
var filter_tags: Array[String] = []
var filter_items: Array[String] = []
var excluded_items: Array[String] = []
## Food crates further apart in spoil than this stay apart while room allows (doc 42
## "Spoilage"); StockpileManager sets it from food.spoilage.merge_band.
var spoil_band: float = 1.0
## Its place in line (doc 294): 1 is filled first, 5 last. Ground zones start at 5 and furniture
## containers at 4; the player sets it in the storage window. A store takes the goods a better one
## accepts only while that one is full or its haulers can't reach anything, and draws its goods
## out of worse stores while it has room, never out of an equal one. A project's materials crate
## is 0: it always takes its project's goods.
const FIRST_PRIORITY := 1
const LAST_PRIORITY := 5
var priority: int = LAST_PRIORITY
signal changed

# One outgoing total per stack, optionally shared by individual meal claims.
# Goods stay stored until pickup contact.
var _outgoing: Dictionary = {}

var _lease_ids: Dictionary = {}               # task_id -> true (live HAUL leases)
var _pulls: Dictionary = {}                   # dwarf_id -> {items, deposits, cargo, picked}
const FruitPlanner = preload("res://scripts/components/FruitHaulPlanner.gd")
## Every stand ground_access_cells returns lies within these offsets of the item's floor cell.
const STAND_MIN := Vector3i(-1, -2, -1)
const STAND_MAX := Vector3i(1, 1, 1)


# ── Subclass surface (abstract — override all of these) ───────────────────────

## True while at least one more deposit could be reserved.
func has_any_room() -> bool:
	return false


## Reserve one deposit for `item_key`. Returns a token, or null when full. `spoil` is the
## food's (doc 42 "Spoilage"), -1 for goods that never spoil. `outside` is false for goods
## moving from one store to another, which never top up a crate far from them in freshness.
func _reserve_deposit(_item_key: String, _near: Vector3i, _dwarf_id: int, _amount: int = 1, _material_id: String = "", _spoil: float = -1.0,
		_outside: bool = true) -> Variant:
	return null


func _has_room_for_key(_key: String) -> bool:
	return has_any_room()


## Whether one more of `key` would fit, for other storage owners (doc 294's priority).
func has_room_for(key: String) -> bool:
	return _has_room_for_key(key)


func _item_capacity(key: String) -> int:
	return drop_manager.item_capacity(key) if is_instance_valid(drop_manager) else 1


func _carry_cost(key: String) -> int:
	var def: Dictionary = drop_manager.get_item_def(key)
	return maxi(1, int(def.get("carry_cost", 1)))


func _can_haul_key(key: String) -> bool:
	return accepts_key(key) and _carry_cost(key) <= carry_capacity and _has_room_for_key(key) \
		and not StockpileManager.better_store_takes(key, self)


## The player's priority for this store, 1 (filled first) to 5 (last) (doc 294).
func set_priority(value: int) -> void:
	value = clampi(value, FIRST_PRIORITY, LAST_PRIORITY)
	if value == priority: return
	priority = value
	StockpileManager.storage_rules_changed()
	changed.emit()


## Whether every haul job this store has posted is waiting out repeated failures to reach goods
## or its cells, or is paused for attention until the player retries it, so worse stores take
## the goods it would take meanwhile (doc 294). A paused haul's retry time has long passed, yet
## no hauler takes it: counted as free, it kept the store first in line while food rotted outside.
func hauling_blocked() -> bool:
	var now := Time.get_ticks_msec()
	var waiting := 0
	for task_id: int in _lease_ids:
		var task := TaskManager.get_task(task_id)
		if task == null: continue
		if task.status == Task.Status.BLOCKED or (task.status == Task.Status.PENDING and (task.recovery_paused or now < task.retry_at)): waiting += 1
		else: return false
	return waiting > 0


## A crate's spoil for choosing where it goes and what it travels with; -1 for goods that
## never spoil.
func _deposit_spoil(key: String, spoil: float) -> float:
	return spoil if float(drop_manager.food_definition(key).get("keeps_days", 0.0)) > 0.0 else -1.0


## Free an unused reservation token.
func _release_deposit(_token: Variant) -> void:
	pass


## Commit a token's quantity (the base fires changed_callback in units).
func _commit_one(_token: Variant, _item_key: String) -> void:
	pass


## Delivery reference (zone: the first reserved cell; container: a stand cell).
## delivery_stand_cells separates the worker's position from the item slot.
func _deposit_walk_target(_first_token: Variant) -> Vector3i:
	return Vector3i(-1, -1, -1)


## Cosmetic bundle handoff; the reserved tokens still own final placement.
## Dwarves currently hauling out of this storage.
func puller_ids() -> Array:
	return _pulls.keys()


## The dwarves that hold this source, for TaskManager's self-check (WorkSourceAdapter).
func claimed_workers() -> Array:
	return puller_ids()


func delivery_contact(stand: Vector3i) -> Vector3:
	return Vector3(stand.x + .5, stand.y + 1.0, stand.z + .5)


func delivery_stand_cells(target: Vector3i, _dwarf_id: int = -1) -> Array[Vector3i]:
	return [target]


## Cardinal access avoids reaching diagonally through a wall corner. Include
## neighbouring steps and a ledge within raised-hand reach. Reaching up two
## blocks does not make that ledge walkable; the agent still needs a real path
## and its normal three-block clearance beside it.
static func ground_access_cells(item_floor: Vector3i) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for offset: Vector3i in [Vector3i(0,0,-1), Vector3i(-1,0,0), Vector3i(1,0,0), Vector3i(0,0,1)]:
		for dy in [0, -1, 1]:
			cells.append(item_floor + offset + Vector3i(0,dy,0))
		var below := item_floor + offset + Vector3i(0,-2,0)
		if ledge_reach_clear(item_floor, below):
			cells.append(below)
	return cells


## The hand passes over the lip from a cardinal neighbour. Read live terrain
## and placed occupancy so both planning and pickup contact see new blockers.
static func ledge_reach_clear(item_floor: Vector3i, stand: Vector3i) -> bool:
	var offset := item_floor - stand
	if offset.y != 2 or absi(offset.x) + absi(offset.z) != 1:
		return false
	for cell: Vector3i in [item_floor + Vector3i.UP, stand + Vector3i(0,3,0)]:
		if WorldData.get_live_block(cell.x, cell.y, cell.z) != BlockRegistry.AIR_ID or PlacedEntityRegistry.occupies(cell):
			return false
	return true


## What happens to the carried node on deposit. Default: absorbed (freed) —
## the container look. The zone overrides to place_stored (WYSIWYG).
func _place_visual(node: Node3D, _token: Variant) -> void:
	if node != null and is_instance_valid(node):
		node.queue_free()


## Scheduler probe / hauler walk target nearest this dwarf.
func nearest_stand_target(_dwarf_cell: Vector3i) -> Vector3i:
	return Vector3i(-1, -1, -1)


# ── Shared queries ────────────────────────────────────────────────────────────

## Tag acceptance (capacity is the reserve step's problem). `item_tags` is
## the item's material_tags from items.json, queried through
## ItemDropManager — the registry pattern.
func accepts(item_tags: Array) -> bool:
	for tag: String in filter_tags:
		if item_tags.has(tag):
			return true
	return false


func accepts_key(key: String) -> bool:
	if key in excluded_items: return false
	if key in filter_items: return true
	if not is_instance_valid(drop_manager): return false
	return accepts(drop_manager.get_item_def(key).get("material_tags", []))


func serialize_filter() -> Dictionary:
	return {"tags": filter_tags.duplicate(), "items": filter_items.duplicate(),
		"excluded_items": excluded_items.duplicate()}


## Explicit empty arrays mean accept nothing. Restore does not cancel tasks
## while owners are loading.
func restore_filter(saved: Dictionary) -> void:
	filter_tags.assign(saved.tags)
	filter_items.assign(saved.items)
	excluded_items.assign(saved.excluded_items)


func set_all_accepted(allowed: bool) -> void:
	filter_tags.assign(StockpileZoneComponent.DEFAULT_FILTER_TAGS if allowed else [])
	filter_items.clear()
	excluded_items.clear()
	_filters_changed()


func set_item_accepted(key: String, allowed: bool) -> void:
	filter_items.erase(key)
	excluded_items.erase(key)
	var from_category := accepts(drop_manager.get_item_def(key).get("material_tags", []))
	if allowed and not from_category: filter_items.append(key)
	if not allowed and from_category: excluded_items.append(key)
	_filters_changed()


func set_category_accepted(tag: String, allowed: bool) -> void:
	filter_tags.erase(tag)
	if allowed: filter_tags.append(tag)
	# A category click replaces its individual exceptions, including items the
	# colony has not gathered yet. Identity still comes from the item registry.
	for key: String in drop_manager.get_item_defs():
		if tag in drop_manager.get_item_def(key).get("material_tags", []):
			filter_items.erase(key)
			excluded_items.erase(key)
	_filters_changed()


func _filters_changed() -> void:
	var invalid_owners := {}
	for dwarf_id: int in _pulls:
		for token: Dictionary in _pulls[dwarf_id].deposits.values():
			if bool(token.active) and not accepts_key(String(token.item)):
				invalid_owners[dwarf_id] = true
	if StockpileManager.is_registered(self):
		for task_id: int in _lease_ids.keys():
			var task := TaskManager.get_task(task_id)
			if task != null and (task.assigned_to < 0 or invalid_owners.has(task.assigned_to)):
				TaskManager.cancel_task(task_id)
	# Also covers callers holding a pull without a scheduler lease (fixtures).
	# Compatible deliveries continue; a mixed invalid bundle drops safely.
	for dwarf_id: int in invalid_owners: cancel_haul(dwarf_id)
	StockpileManager.storage_rules_changed()
	changed.emit()


func _query_tags() -> Array[String]:
	var result := filter_tags.duplicate()
	for key in filter_items:
		for tag: String in drop_manager.get_item_def(key).get("material_tags", []):
			if not tag in result: result.append(tag)
	return result


## Subclasses expose authoritative physical stacks; UI and relocation derive
## their views here, without introducing another inventory store.
func stored_entries() -> Dictionary:
	return {}


func slot_allowed(slot: Variant) -> bool:
	# Permission applies to goods outside storage. Stored goods are colony stock.
	return stored_entries().has(slot)


func storage_capacity() -> int:
	return 0


## What storage_capacity counts in use: a zone's cells, a container's goods or places (doc 294).
func storage_used() -> int:
	return stored_entries().size()


func slot_cell(_slot: Variant) -> Vector3i:
	return Vector3i(-1, -1, -1)


## The stands a dwarf should try first with this load; none means any delivery stand will do.
func stands_beside_load(_dwarf_id: int) -> Array[Vector3i]:
	return []


## Rot (doc 42 "Spoilage"): a rotten slot loses the units nobody has claimed. Returns how many went.
func discard_unclaimed(_slot: Variant) -> int:
	return 0


## Where its goods are, as a code Events words (EventLog, event_log.json's places): "storage",
## "stockpile:1" ("in Stockpile 1"), "piece:base:furniture:food_shelf" ("on the food shelf").
func place_code() -> String:
	return "storage"


## The node a slot's goods show on, if any. `stored` is ItemDropManager.stored_nodes(), which the
## spoilage pass keeps for the zones' cells.
func shown_goods(slot: Variant, stored: Dictionary) -> Variant:
	return stored.get(slot)


## Where a withdrawn good is set down: pickups from the slot are planned to stand beside it
## (fetches, relocations, promotions). A zone's own cell; a container's stand (doc 294).
func withdrawal_item_cell(slot: Variant) -> Vector3i:
	return slot_cell(slot)


func withdrawal_stands(slot: Variant) -> Array[Vector3i]:
	return ground_access_cells(slot_cell(slot))


func withdrawal_contact(slot: Variant) -> Vector3:
	return Vector3(slot_cell(slot)) + Vector3(.5, 1, .5)


func withdraw_stack(_slot: Variant, _amount: int, _dwarf_id: int) -> Node3D:
	return null


## Personal needs reserve a portion without moving it out of storage. The
## outgoing token participates in existing inventory/relocation accounting.
func reserve_portion(slot: Variant, key: String, dwarf_id: int) -> Dictionary:
	if not StockpileManager.is_registered(self): return {}
	var stack: Dictionary = stored_entries().get(slot, {})
	if not slot_allowed(slot) or stack.get("item") != key or int(stack.get("count", 0)) < 1: return {}
	var outgoing: Dictionary = _outgoing.get(slot,{})
	if not outgoing.is_empty() and (not outgoing.has("portions") or outgoing.item != key): return {}
	if int(stack.count) <= int(outgoing.get("count",0)): return {}
	if outgoing.is_empty():
		outgoing = {"slot":slot,"item":key,"count":0,"active":true,"portions":{}}
		_outgoing[slot] = outgoing
	if outgoing.portions.has(dwarf_id): return {}
	var token := {"slot":slot,"item":key,"count":1,"owner":dwarf_id,"active":true}
	outgoing.portions[dwarf_id] = token
	outgoing.count = int(outgoing.count)+1
	StockpileManager.storage_rules_changed()
	changed.emit()
	return token


## Whether any of a slot's goods are claimed to leave it.
func has_outgoing(slot: Variant) -> bool:
	return _outgoing.has(slot)


## How many of a slot's goods are claimed to leave it.
func outgoing_count(slot: Variant) -> int:
	return int(_outgoing.get(slot, {}).get("count", 0))


## Claims `count` of a slot's goods to leave on a haul, as one portion of the slot's outgoing
## claim beside others (a trip taking several stones from one quarter, doc 31). `owner` names
## the portion. Released with release_outgoing; {} if the slot is claimed another way.
func claim_outgoing_portion(slot: Variant, key: String, count: int, owner: String) -> Dictionary:
	var outgoing: Dictionary = _outgoing.get(slot, {})
	if not outgoing.is_empty() and (not outgoing.has("portions") or outgoing.item != key): return {}
	if outgoing.is_empty():
		outgoing = {"slot": slot, "item": key, "count": 0, "active": true, "portions": {}}
		_outgoing[slot] = outgoing
	var token := {"slot": slot, "item": key, "count": count, "owner": owner, "active": true}
	outgoing.portions[owner] = token
	outgoing.count = int(outgoing.count) + count
	return token


func portion_available(token: Dictionary, dwarf_id: int) -> bool:
	if not bool(token.get("active", false)) or int(token.get("owner", -1)) != dwarf_id: return false
	if not StockpileManager.is_registered(self): return false
	var stack: Dictionary = stored_entries().get(token.slot, {})
	var outgoing: Dictionary = _outgoing.get(token.slot,{})
	return outgoing.get("portions",{}).get(dwarf_id) == token and slot_allowed(token.slot) \
		and stack.get("item") == token.item and int(stack.get("count", 0)) >= int(outgoing.get("count",1))


func take_portion(token: Dictionary, dwarf_id: int, stand: Vector3i) -> Node3D:
	if not portion_available(token, dwarf_id) or stand not in withdrawal_stands(token.slot): return null
	var cargo := withdraw_stack(token.slot, int(token.count), dwarf_id)
	if cargo == null: return null
	release_outgoing(token)
	return drop_manager.take_quantity(cargo, int(token.count), dwarf_id)


func contents() -> Dictionary:
	var result := {}
	for stack: Dictionary in stored_entries().values():
		var key := String(stack.item)
		result[key] = int(result.get(key, 0)) + int(stack.count)
	return result


func relocation_id(slot: Variant) -> String:
	return "%d/%s" % [source_id, str(slot)]


func release_outgoing(token: Dictionary) -> void:
	if not bool(token.get("active", false)): return
	token.active = false
	var outgoing: Dictionary = _outgoing.get(token.slot,{})
	if token.has("owner") and outgoing.get("portions",{}).get(token.owner) == token:
		outgoing.portions.erase(token.owner)
		outgoing.count = int(outgoing.count)-int(token.count)
		if int(outgoing.count)<=0: _outgoing.erase(token.slot)
	elif outgoing == token:
		for portion: Dictionary in outgoing.get("portions",{}).values(): portion.active = false
		_outgoing.erase(token.slot)
	else: return # A stale release cannot erase a replacement claim.
	StockpileManager.storage_rules_changed()
	changed.emit()


func pickup_stand_cells(dwarf_id: int, index: int) -> Array[Vector3i]:
	var pull: Dictionary = _pulls.get(dwarf_id, {})
	if pull.is_empty() or index >= pull.items.size(): return []
	var transfer: Dictionary = pull.get("transfers", {}).get(pull.items[index], {})
	if not transfer.is_empty():
		return transfer.source.withdrawal_stands(transfer.token.slot)
	return ground_access_cells(drop_manager.item_floor_cell(pull.items[index]))


func scheduling_revision() -> int:
	return StockpileManager.hauling_revision


## Quote the same first pickup reserve_haul would choose, without claiming
## goods. Incremental scans keep the scheduler's time budget meaningful.
func advance_haul_quote(from: Vector3i, query: Dictionary, deadline_usec: int) -> bool:
	var revision := scheduling_revision()
	if int(query.get("stock_revision", -1)) != revision or query.get("source") != self or query.get("from") != from:
		query.erase("loose")
		query.erase("relocation")
		query["stock_revision"] = revision
		query["source"] = self
		query["from"] = from
	if not is_instance_valid(drop_manager) or not has_any_room():
		query.cell = Vector3i(-1, -1, -1)
		return true
	if not query.has("loose"): query.loose = {}
	if not query.has("pickup_snapshot"): query.pickup_snapshot = {}
	var exclude: Dictionary = query.get("exclude", {})
	if not drop_manager.advance_nearest_haul_query(from, _can_haul_key, query.loose, query.pickup_snapshot, deadline_usec, exclude): return false
	if is_instance_valid(query.loose.best):
		query.cell = drop_manager.item_floor_cell(query.loose.best)
		return true
	if not query.has("relocation"): query.relocation = {}
	if not StockpileManager.advance_relocation_quote(self, from, query.relocation, deadline_usec, exclude): return false
	query.cell = query.relocation.cell
	return true


## The loads one pickup search may end at: the quoted load first, then the nearest other
## eligible loads (hauling.pickup_search_cells in all) that keep the search heading the same
## way. Logs crowded on one shelf then cost one route search per dwarf, not one per log. A
## load that would bring the search's distance estimate below half the quoted load's, such as
## one on the dwarf's other side or on a level beneath it, keeps a search of its own, so a
## load without a route never holds up the search for one that has a route.
func pickup_group(from: Vector3i, quoted: Vector3i, snapshot: Dictionary, exclude: Dictionary) -> Array[Vector3i]:
	var group: Array[Vector3i] = [quoted]
	if not is_instance_valid(drop_manager): return group
	var limit := int(TaskManager.get_config_section("hauling").get("pickup_search_cells", 16))
	var lo := quoted + STAND_MIN
	var hi := quoted + STAND_MAX
	var estimate := _box_distance(from, lo, hi)
	for cell: Vector3i in drop_manager.snapshot_cells_near(snapshot, from, limit, exclude):
		if group.size() >= limit: break
		if cell == quoted: continue
		var grown_lo := Vector3i(mini(lo.x, cell.x + STAND_MIN.x), mini(lo.y, cell.y + STAND_MIN.y), mini(lo.z, cell.z + STAND_MIN.z))
		var grown_hi := Vector3i(maxi(hi.x, cell.x + STAND_MAX.x), maxi(hi.y, cell.y + STAND_MAX.y), maxi(hi.z, cell.z + STAND_MAX.z))
		if 2 * _box_distance(from, grown_lo, grown_hi) < estimate: continue
		lo = grown_lo
		hi = grown_hi
		group.append(cell)
	return group


## The loads of a pickup group still in the current quote snapshot and outside `exclude`. The
## quoted load leads the group and stays: the quote has just chosen it again.
func current_pickup_group(group: Array, snapshot: Dictionary, exclude: Dictionary) -> Array[Vector3i]:
	var kept: Array[Vector3i] = []
	for index in group.size():
		var cell: Vector3i = group[index]
		if index == 0 or (not exclude.has(cell) and drop_manager.snapshot_has_cell(snapshot, cell)): kept.append(cell)
	return kept


## The load a finished pickup search reached: the first group cell its end stand serves, or
## (-1, -1, -1) when none of them is left in the group.
func pickup_cell_for_stand(stand: Vector3i, group: Array) -> Vector3i:
	for cell: Vector3i in group:
		if stand in ground_access_cells(cell): return cell
	return Vector3i(-1, -1, -1)


static func _box_distance(cell: Vector3i, lo: Vector3i, hi: Vector3i) -> int:
	return maxi(0, maxi(lo.x - cell.x, cell.x - hi.x)) + maxi(0, maxi(lo.y - cell.y, cell.y - hi.y)) \
		+ maxi(0, maxi(lo.z - cell.z, cell.z - hi.z))


## Destination owns the HAUL lease. A hidden handoff marker supplies the
## existing reach animation; it is never a loose, stored or saved item.
## Goods moving from one store to another (to a better one, or out of one that no longer takes
## them) fill a trip as a ground haul does (doc 49): the nearest stored good first, then others
## stored within `pouch_bundle_radius` of it, each paying its carry_cost, until the carrying limit
## (owner, 2026-11-02: four stones to a raw materials crate, not one a trip). A slot of several
## goods (a crate's quarter of three stones) gives several in one trip too. Each good leaves as a
## portion of its slot's outgoing claim, with its own transfer and handoff marker.
func _reserve_relocation(dwarf_id: int, near: Vector3i, exclude: Dictionary) -> Dictionary:
	var items: Array[Node3D] = []
	var deposits: Dictionary = {}
	var transfers: Dictionary = {}           # handoff marker -> {source, token}, as ConstructionMaterials keeps them
	var remaining := carry_capacity
	var first_cell := Vector3i(-1, -1, -1)
	var any_heavy := false
	for candidate: Dictionary in StockpileManager.relocation_candidates(self, near, exclude):
		var origin: StorageComponent = candidate.source
		var slot: Variant = candidate.token.slot
		var key := String(candidate.token.item)
		var unit := int(candidate.token.count)   # one good, or one crate of produce
		var cost := _carry_cost(key)
		if cost > remaining or origin.has_outgoing(slot): continue
		var cell: Vector3i = origin.withdrawal_item_cell(slot)
		if not items.is_empty() and Vector3(cell - first_cell).length() > pouch_bundle_radius: continue
		var stack: Dictionary = origin.stored_entries()[slot]
		var material_id := String(stack.get("material_id", ""))
		var spoil := _deposit_spoil(key, float(stack.get("spoil", 0.0)))
		var portion := 0
		while cost <= remaining and int(stack.count) - origin.outgoing_count(slot) >= unit:
			var deposit: Variant = _reserve_deposit(key, near, dwarf_id, unit, material_id, spoil, false)
			if deposit == null: break
			var token := origin.claim_outgoing_portion(slot, key, int(deposit.count), "haul %d/%d" % [dwarf_id, portion])
			if token.is_empty():
				_release_deposit(deposit)
				break
			portion += 1
			var marker: Node3D = drop_manager.create_item_visual(key, int(token.count), "", material_id)
			if marker == null:
				_release_deposit(deposit)
				origin.release_outgoing(token)
				break
			marker.set_meta("relocation_id", origin.relocation_id(slot))
			# The hands reach for the contact (a rack's hook, doc 294); the goods are set down on
			# the floor cell, and the pickup's reach rules judge that cell.
			marker.set_meta("floor_cell", cell)
			marker.position = origin.withdrawal_contact(slot)
			drop_manager.add_child(marker)
			marker.visible = false
			if items.is_empty(): first_cell = cell
			items.append(marker)
			deposits[marker] = deposit
			transfers[marker] = {"source": origin, "token": token}
			if drop_manager.get_item_def(key).get("weight_class") == "heavy": any_heavy = true
			remaining -= cost
		if portion > 0: origin.changed.emit()
		if remaining <= 0: break
	if items.is_empty(): return {}
	var ordered := _visit_order(items, near)
	_pulls[dwarf_id] = {"items": ordered, "deposits": deposits, "cargo": {}, "picked": {}, "transfers": transfers}
	StockpileManager.storage_rules_changed()
	return {"items": ordered, "deposit_target": _deposit_walk_target(deposits[ordered[0]]),
		"carry_mult": carry_speed_mult_heavy if any_heavy else 1.0}


func _take_relocation(transfer: Dictionary, dwarf_id: int) -> Node3D:
	var origin: StorageComponent = transfer.source
	var token: Dictionary = transfer.token
	# Goods leave a store that no longer takes them, or for a better one (doc 294).
	if not bool(token.active) or not StockpileManager.is_registered(origin) or (origin.accepts_key(token.item) and priority >= origin.priority): return null
	var stack: Dictionary = origin.stored_entries().get(token.slot, {})
	if stack.get("item") != token.item or int(stack.get("count", 0)) < int(token.count): return null
	var cargo := origin.withdraw_stack(token.slot, token.count, dwarf_id)
	if cargo == null: return null
	origin.release_outgoing(token)
	return drop_manager.take_quantity(cargo, token.count, dwarf_id)


## Ends a relocation pull's transfers: each stored claim not yet picked up or skipped goes back,
## and each handoff marker (never the carried good itself) is freed.
func _release_transfers(pull: Dictionary) -> void:
	var transfers: Dictionary = pull.get("transfers", {})
	for marker: Variant in transfers.keys():
		_release_claim(pull, marker)
		if is_instance_valid(marker): marker.queue_free()


## Gives one good's stored claim back to its store (a no-op once picked up). A skipped good's
## marker stays in the bundle, hidden, until the haul ends, as a picked one does, so the
## bundle's loops never meet a freed marker.
func _release_claim(pull: Dictionary, marker: Variant) -> void:
	var transfer: Dictionary = pull.get("transfers", {}).get(marker, {})
	if not transfer.is_empty(): transfer.source.release_outgoing(transfer.token)


## Teardown also covers reservations whose worker no longer exists. Tokens
## held by another destination become invalid, so it cannot withdraw twice.
func release_storage_claims() -> void:
	for dwarf_id: int in _pulls.keys(): cancel_haul(dwarf_id)
	for token: Dictionary in _outgoing.values(): release_outgoing(token)
	_lease_ids.clear()


# ── Work source: lease posting (doc 18 §2.2 / doc 16 §2.1) ────────────────────

## Posts/top-ups HAUL leases: min(max_haulers, accepted loose items) while
## this storage has room, minus live leases. Called on wake events, never
## per frame. The payload key stays "zone_id" — the DwarfAgent HAUL executor
## resolves any storage family through it.
func update_leases() -> void:
	if source_id < 0 or drop_manager == null or not is_instance_valid(drop_manager):
		return
	if not has_any_room():
		return
	var candidates := drop_manager.count_loose(_query_tags(), max_haulers, _can_haul_key)
	if candidates < max_haulers:
		candidates += StockpileManager.relocation_candidates(self, Vector3i.ZERO, {}, max_haulers - candidates).size()
	var wanted := mini(max_haulers, candidates)
	var missing := wanted - _lease_ids.size()
	for i: int in range(missing):
		var target := nearest_stand_target(Vector3i.ZERO)
		var task_id := int(TaskManager.add_task(
			Task.Type.HAUL, target, { "zone_id": source_id }, source_id))
		_lease_ids[task_id] = true


## A lease left the system FOR GOOD (completed / cancelled / failed).
## NOT for releases — a released lease returns to PENDING and still counts
## against max_haulers. Reservation cleanup is idempotent.
func on_task_gone(task_id: int, dwarf_id: int) -> void:
	_lease_ids.erase(task_id)
	if dwarf_id >= 0:
		cancel_haul(dwarf_id)


# ── Carry-budget haul loop (doc 49) ─────────────────────────────────────────

## Step 1+2: reserve a BUNDLE within carry_capacity points. Each physical
## object pays its JSON carry_cost once, including partially filled crates.
## Nearby objects that do not fit are skipped so a cheaper one can fill the
## remaining budget. Only successful paired item/deposit claims spend points.
## `near` is the pickup the scheduler's route search reached, if any: the
## bundle starts from the load nearest it, so the claim follows the proven route.
func reserve_haul(dwarf_id: int, dwarf_cell: Vector3i, exclude: Dictionary, near := Vector3i(-1, -1, -1)) -> Dictionary:
	if drop_manager == null or not is_instance_valid(drop_manager):
		return {}
	var main := drop_manager.nearest_loose(_query_tags(), near if near.x >= 0 else dwarf_cell, exclude, _can_haul_key)
	if main == null:
		return _reserve_relocation(dwarf_id, dwarf_cell, exclude)
	var main_cell: Vector3i = drop_manager.item_floor_cell(main)

	var items: Array[Node3D] = [main]
	if _carry_cost(drop_manager.item_key_of(main)) < carry_capacity:
		var near_exclude := exclude.duplicate()
		near_exclude[main] = true
		var extras: Array[Node3D] = drop_manager.loose_near(
			_query_tags(), main_cell, pouch_bundle_radius,
			0, near_exclude, _can_haul_key)
		for extra: Node3D in extras:
			items.append(extra)

	var reserved_items: Array[Node3D] = []
	var deposits: Dictionary = {}             # source node -> quantity reservation
	var any_heavy := false
	var remaining := carry_capacity
	for item: Node3D in items:
		var key := drop_manager.item_key_of(item)
		var cost := _carry_cost(key)
		if cost > remaining:
			continue
		var amount := int(drop_manager.quantity_of(item))
		var fruit_item: bool = _item_capacity(key)>1 and not drop_manager.food_definition(key).is_empty() and not item.has_meta("instance_id")
		var spoil := _deposit_spoil(key, ItemDropManager.spoil_of(item))
		var token: Variant = _reserve_fruit_deposit(key,main_cell,dwarf_id,amount,CraftMaterials.of_item(item),spoil) if fruit_item \
			else _reserve_deposit(key,main_cell,dwarf_id,amount,CraftMaterials.of_item(item),spoil)
		if token == null:
			continue
		if not drop_manager.reserve(item, dwarf_id):
			_release_haul_deposit(token)
			continue   # raced another hauler; try the next candidate
		reserved_items.append(item)
		deposits[item] = token
		remaining -= cost
		var def: Dictionary = drop_manager.get_item_def(key)
		if String(def.get("weight_class", "light")) == "heavy":
			any_heavy = true
		if remaining == 0:
			break
	if reserved_items.is_empty():
		return {}

	var ordered := _visit_order(reserved_items, dwarf_cell)
	_pulls[dwarf_id] = { "items": ordered, "deposits": deposits, "cargo": {}, "picked": {} }
	# One edible produce basket may collect matching contents from other baskets.
	# Physical carry cost and non-food crates retain their existing rules.
	var main_key: String = drop_manager.item_key_of(main)
	if ordered.size()==1 and _item_capacity(main_key)>1 and not drop_manager.food_definition(main_key).is_empty() and not main.has_meta("instance_id"):
		_pulls[dwarf_id]["fruit"] = {"key":main_key,"material":CraftMaterials.of_item(main),
			"basket":null,"paths":{},"detour":0}
	return {
		"items": ordered,
		"deposit_target": _deposit_walk_target(deposits[ordered[0]]),
		"carry_mult": carry_speed_mult_heavy if any_heavy else 1.0,
	}


## All claims are made before pickup. Each source and destination retains its
## exact quantity, even though several sources become one physical carried node.
func plan_fruit_haul(dwarf_id: int, route: Array[Vector3i], exclude: Dictionary,
		pickup_path: Array[Vector3i] = []) -> bool:
	var pull: Dictionary = _pulls.get(dwarf_id,{})
	if not pull.has("fruit") or route.is_empty(): return false
	var fruit: Dictionary = pull.fruit
	if not accepts_key(fruit.key): return false
	if not pickup_path.is_empty() and (pickup_path.back()!=route.front() or not route.front() in pickup_stand_cells(dwarf_id,0)): return false
	var config := TaskManager.get_config_section("hauling")
	var deadline := Time.get_ticks_usec()+int(config.get("fruit_planning_budget_usec",750))
	var omitted := exclude.duplicate()
	var count := 0
	# Never key by key: a stack's node is freed once it is picked up and its key stays, and a loop
	# over a dictionary holding two freed keys that had one address never ends (doc 13, "Freed keys").
	for item: Variant in pull.deposits.keys(): omitted[item]=true
	for token: Dictionary in pull.deposits.values():
		if bool(token.active): count+=int(token.count)
	if not pickup_path.is_empty(): fruit.paths[pull.items[0]]=pickup_path
	var added := false
	while count < _item_capacity(fruit.key) and Time.get_ticks_usec()<deadline:
		var remaining_detour := maxi(0,int(config.get("fruit_detour_blocks",8))-int(fruit.detour))
		var choice := FruitPlanner.candidate(drop_manager,fruit.key,fruit.material,route,omitted,remaining_detour,deadline,config)
		if choice.is_empty(): break
		var item: Node3D = choice.item
		omitted[item]=true
		# Only crates of like freshness share one basket (doc 42 "Spoilage").
		var spoil := _deposit_spoil(fruit.key, ItemDropManager.spoil_of(item))
		if spoil >= 0.0 and absf(spoil-ItemDropManager.spoil_of(pull.items[0])) > spoil_band: continue
		var amount := mini(_item_capacity(fruit.key)-count,int(drop_manager.quantity_of(item)))
		var token = _reserve_fruit_deposit(fruit.key,drop_manager.item_floor_cell(item),dwarf_id,amount,fruit.material,spoil)
		if token==null: break
		if not drop_manager.reserve(item,dwarf_id):
			_release_haul_deposit(token)
			continue
		pull.items.append(item)
		pull.deposits[item]=token
		fruit.paths[item]=choice.pickup
		fruit.detour+=int(choice.detour)
		count+=int(token.count)
		route=choice.onward
		added=true
	return added


func fruit_pickup_path(dwarf_id: int, index: int) -> Array[Vector3i]:
	var pull: Dictionary = _pulls.get(dwarf_id,{})
	if not pull.has("fruit") or index<0 or index>=pull.items.size(): return []
	# Dictionary.get's untyped [] cannot be returned as Array[Vector3i]. A
	# retry can legitimately have no cached route and must use normal pathing.
	if not pull.fruit.paths.has(pull.items[index]): return []
	return pull.fruit.paths[pull.items[index]]


func is_fruit_topup(dwarf_id: int) -> bool:
	return is_instance_valid(_pulls.get(dwarf_id,{}).get("fruit",{}).get("basket"))


static func cargo_deposits(token: Dictionary) -> Array:
	return token.get("parts",[token])


func _reserve_fruit_deposit(key: String, near: Vector3i, owner: int, amount: int, material: String, spoil := -1.0) -> Variant:
	var parts: Array = []
	var remaining := amount
	while remaining>0:
		var token = _reserve_deposit(key,near,owner,remaining,material,spoil)
		if token==null: break
		parts.append(token)
		remaining-=int(token.count)
	if parts.is_empty(): return null
	var group: Dictionary=parts[0].duplicate()
	group["parts"]=parts
	group.count=amount-remaining
	return group


func _release_haul_deposit(token: Dictionary) -> void:
	for part: Dictionary in cargo_deposits(token): _release_deposit(part)
	if token.has("parts"): token.active=false


## Read-only placement offers from this haul. A relocation marker represents
## an outgoing stored claim, never an extra physical item. Picked cargo replaces
## its original node (which may have been split from a larger crate).
func placement_haul_items(dwarf_id: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var pull: Dictionary = _pulls.get(dwarf_id, {})
	if pull.is_empty() or not is_instance_valid(drop_manager): return result
	for item: Variant in pull.items:
		if not is_instance_valid(item) or item.is_queued_for_deletion() or pull.picked.has(item): continue
		var token: Dictionary = pull.deposits.get(item, {})
		if not bool(token.get("active", false)): continue
		var transfer: Dictionary = pull.get("transfers", {}).get(item, {})
		var stored := not transfer.is_empty()
		if not stored and not drop_manager.reserved_by(item, dwarf_id): continue
		var instance_id := String(item.get_meta("instance_id", ""))
		if stored:
			if not transfer.source.slot_allowed(transfer.token.slot): continue
			var stack: Dictionary = transfer.source.stored_entries().get(transfer.token.slot, {})
			instance_id = String(stack.get("instance_id", ""))
		result.append({"item": item, "key": String(token.item),
			"count": int(token.count) if stored else int(drop_manager.quantity_of(item)),
			"instance_id": instance_id, "carried": false})
	for item: Variant in pull.cargo.keys():
		if not is_instance_valid(item): continue
		if ItemDropManager.Permission.allowed(item) and not item.is_queued_for_deletion() and bool(pull.cargo[item].active):
			result.append({"item": item, "key": String(pull.cargo[item].item),
				"count": int(drop_manager.quantity_of(item)),
				"instance_id": String(item.get_meta("instance_id", "")), "carried": true})
	return result


## Release protocol: frees every remaining reservation. Safe to call twice.
func cancel_haul(dwarf_id: int) -> void:
	if not _pulls.has(dwarf_id):
		return
	var pull: Dictionary = _pulls[dwarf_id]
	_pulls.erase(dwarf_id)
	_release_transfers(pull)
	for token: Variant in pull["deposits"].values():
		_release_haul_deposit(token)
	if drop_manager == null or not is_instance_valid(drop_manager):
		return
	var items: Array = pull["items"]
	for i: int in range(items.size()):
		var item: Variant = items[i]
		if is_instance_valid(item):
			# Owner-guarded: skipped items in this range may have been
			# re-reserved by another hauler since (spam-robustness pass).
			drop_manager.unreserve(item, dwarf_id)


## Step 3: pick up the item at `index` in the visit order.
func take_item(dwarf_id: int, index: int) -> Node3D:
	if not _pulls.has(dwarf_id):
		return null
	var pull: Dictionary = _pulls[dwarf_id]
	var items: Array = pull["items"]
	if index < 0 or index >= items.size():
		return null
	var item: Node3D = items[index]
	if item == null or not is_instance_valid(item) \
			or drop_manager == null or not is_instance_valid(drop_manager):
		return null
	if not pull.deposits.has(item) or not bool(pull.deposits[item].active):
		return null
	if pull.picked.has(item):
		return null
	if not accepts_key(String(pull.deposits[item].item)): return null
	var transfers: Dictionary = pull.get("transfers", {})
	var cargo: Node3D = _take_relocation(transfers[item], dwarf_id) if transfers.has(item) else drop_manager.take_quantity(item, int(pull.deposits[item].count), dwarf_id)
	if cargo != null:
		pull.picked[item] = true
		if pull.has("fruit"):
			var basket: Node3D = pull.fruit.basket
			if is_instance_valid(basket):
				var basket_group: Dictionary = pull.cargo[basket]
				basket_group.parts.append_array(cargo_deposits(pull.deposits[item]))
				basket_group.count+=int(pull.deposits[item].count)
				drop_manager.join_cargo(basket, cargo)
				pull.items[index]=basket # Retain a live, already-picked identity in the visit list.
				pull.picked[basket]=true
				return basket
			pull.fruit.basket=cargo
			var group: Dictionary = pull.deposits[item].duplicate()
			group["parts"]=cargo_deposits(pull.deposits[item]).duplicate()
			pull.cargo[cargo]=group
		else:
			pull.cargo[cargo] = pull.deposits[item]
	return cargo


## An unpickable/unpathable bundle item: free its reservation and one
## deposit token; the rest of the bundle continues.
func skip_item(dwarf_id: int, index: int) -> void:
	if not _pulls.has(dwarf_id):
		return
	var pull: Dictionary = _pulls[dwarf_id]
	var items: Array = pull["items"]
	if index >= 0 and index < items.size():
		var item: Variant = items[index]
		_release_claim(pull, item)
		if is_instance_valid(item) and drop_manager != null and is_instance_valid(drop_manager):
			drop_manager.unreserve(item, dwarf_id)
		if pull.deposits.has(item):
			_release_haul_deposit(pull.deposits[item])


## Step 4: multi-deposit. `carried` = [[node, item_key], ...].
func commit_haul(dwarf_id: int, carried: Array) -> bool:
	if not _pulls.has(dwarf_id):
		return false
	var pull: Dictionary = _pulls[dwarf_id]
	# Validate the whole delivery before changing counts. A failed commit leaves
	# every node with the dwarf, whose release path drops all cargo safely.
	for entry: Array in carried:
		if not accepts_key(String(entry[1])) or not ItemDropManager.Permission.allowed(entry[0]): return false
		if not pull.cargo.has(entry[0]) or not bool(pull.cargo[entry[0]].active):
			return false
		var token: Dictionary = pull.cargo[entry[0]]
		if String(token.item) != String(entry[1]) or int(token.count) != drop_manager.quantity_of(entry[0]):
			return false
		var total := 0
		for part: Dictionary in cargo_deposits(token):
			if not bool(part.active) or part.item!=token.item or part.get("material_id","")!=CraftMaterials.of_item(entry[0]): return false
			total+=int(part.count)
		if total!=int(token.count): return false
	for entry: Array in carried:
		var node: Node3D = entry[0]
		var key: String = entry[1]
		var token: Dictionary = pull.cargo[node]
		var parts := cargo_deposits(token)
		for i in parts.size():
			var part: Dictionary = parts[i]
			var portion: Node3D = node
			if i < parts.size()-1:
				portion=drop_manager.create_item_visual(key,int(part.count),"",CraftMaterials.of_item(node))
			else:
				drop_manager.set_quantity(portion,int(part.count))
			if node.has_meta("instance_id"): part["instance_id"] = node.get_meta("instance_id")
			part["material_id"] = CraftMaterials.of_item(node)
			part["spoil"] = ItemDropManager.spoil_of(node)
			_commit_one(part, key)
			_place_visual(portion, part)
			if changed_callback.is_valid(): changed_callback.call(key, int(part.count))
	cancel_haul(dwarf_id)
	changed.emit()
	return not carried.is_empty()


## Greedy nearest-neighbour ordering of bundle items starting at `from_cell`.
func _visit_order(items: Array[Node3D], from_cell: Vector3i) -> Array[Node3D]:
	var remaining := items.duplicate()
	var ordered: Array[Node3D] = []
	var here := from_cell
	while not remaining.is_empty():
		var best_idx := 0
		var best_dist: int = 0x7FFFFFFF
		for i: int in range(remaining.size()):
			var cell: Vector3i = drop_manager.item_floor_cell(remaining[i])
			var d := cell - here
			var dist := absi(d.x) + absi(d.z)
			if dist < best_dist:
				best_idx = i
				best_dist = dist
		var next: Node3D = remaining[best_idx]
		remaining.remove_at(best_idx)
		ordered.append(next)
		here = drop_manager.item_floor_cell(next)
	return ordered
