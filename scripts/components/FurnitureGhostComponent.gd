class_name FurnitureGhostComponent
extends RefCounted

## A placed-but-unbuilt furniture designation (doc 19 §3.2–3.3) — the SH
## ghost form translated: a translucent placed-form marker that persists in
## the world as a standing request until a dwarf fetches the matching item
## and installs it.
##
## Phase 3 made this a WORK SOURCE (the fifth lease family): the ghost posts
## ONE FETCH_BUILD lease, and only while a matching item is AVAILABLE — loose
## and unreserved, or stored in colony storage (type-matched, SH parity: any
## item of the URI satisfies the ghost). The fetching dwarf pulls via
## reserve_fetch (loose first, else a storage withdraw), carries the item to
## the ghost's stand cell, plays one set-down, and complete_build hands
## off to the controller's shared _install path.
##
## Ghosts are NON-SOLID (SH parity): no PlacedEntityRegistry registration,
## no nav impact — nav changes only when the piece is actually installed.
## Owned by FurniturePlacementController (the zone/mining ownership shape).
##
## ITEM CLAIMS (2026-08-07, Alen playtest — the HAUL/FETCH_BUILD item race):
## task priority (FETCH_BUILD 45 > HAUL 40) orders ASSIGNMENT, but the
## physical item had none — a stockpile hauler could pouch the last matching
## loose item, and while it rode the pouch item_available() was false, so the
## ghost had NO lease and idle dwarves stood around until the deposit wake
## (then walked to the zone and all the way back). SH restock parity: an item
## pending placement is never restocked. The ghost now CLAIMS the nearest
## matching loose item the moment one exists (wake-driven, like the lease):
## a claim is an ItemDropManager reservation under claim_owner_id(), so every
## hauler scan (unreserved-only) skips it. reserve_fetch hands the claim to
## the fetching dwarf; cancel_fetch re-claims on release; the controller
## releases the claim on ghost teardown. Confirmed placement may interrupt a
## storage haul; already-carried single objects continue with their carrier.
##
## ONE UNIT (2026-11-15, log torches kept 24 to a crate): a plan claims one unit,
## never a crate. Out of a loose crate of several, the claim and the fetch set one
## unit aside (ItemDropManager.reserve_unit), so the rest stays free: every plan
## waiting on the same crate gets its own unit and its own worker at once, and
## haulers may store the remainder. A claim given up puts its unit back
## (release_unit). Storage withdrawals already hand over one unit.

var ghost_id: int = -1
var furniture_key: String = ""      # base:furniture:* (namespaced — Hard Rule 3)
var item_key: String = ""           # the items.json item form to fetch
var def: Dictionary = {}            # parsed data/furniture/*.json definition
var origin_cell: Vector3i = Vector3i(-1, -1, -1)   # floor footprint or fixed wall placement reference
var yaw_steps: int = 0              # 0..3 — 90° each (R key)
var node: Node3D = null             # translucent in-world marker (controller-owned)

# ── Work-source state (doc 19 Phase 3 — injected by the controller) ───────────
var source_id: int = -1             # TaskManager.allocate_source_id()
var drop_manager: ItemDropManager = null # guard is_instance_valid
var install_callback: Callable = Callable()   # (ghost) -> controller install path
var build_valid_callback: Callable = Callable() # support check before consuming item

var required_instance_id := "" # Empty = any item of this catalog key.
var fetched_instance_id := ""
var material_id := ""
var required_material_id := ""
var _lease_id: int = -1             # the ONE FETCH_BUILD lease, -1 = none
var _fetches: Dictionary = {}       # dwarf_id -> Node3D (reserved item, pre-pickup)
var _claim: Node3D = null           # ghost-held item claim (see header) — runtime only, never saved
var _carried_by: Dictionary = {}    # picked up for this plan; not a loose/store unit anymore
var _preferred_fetch: Dictionary = {}
var _delivery_stands: Dictionary = {}
var _delivery_routes: Dictionary = {}   # dwarf id -> the planner's proven way from the load to the work stand
var _stored_first := false              # a fetch with no plan takes a stored unit before a loose one (a fire, when its stores lie nearer)

func work_stands(_from: Vector3i) -> Array[Vector3i]:
	if def.has("grid_fence"): return preload("GridFence.gd").work_stands(def,origin_cell,yaw_steps)
	if String(def.get("placement","floor")) == "wall":
		return preload("res://scripts/components/WallFurnitureMount.gd").work_stands(def,origin_cell,yaw_steps)
	var result: Array[Vector3i] = []
	var cells: Array[Vector3i] = footprint_cells()
	for cell: Vector3i in cells:
		for offset: Vector3i in [Vector3i.ZERO,Vector3i.LEFT,Vector3i.RIGHT,Vector3i.FORWARD,Vector3i.BACK]:
			var stand := cell+offset
			if _cell_in_footprint(stand) or not NavGrid.is_walkable(stand): continue
			if not result.has(stand): result.append(stand)
	return result

func prefer_fetch_plan(plan: Dictionary) -> void:
	_preferred_fetch = plan

## The way from the load to the work stand as the planner proved it, for a long second leg (doc 31,
## "Proven routes"); empty when the fetch had no plan.
func delivery_route(dwarf_id: int) -> Array[Vector3i]:
	var route: Array[Vector3i] = []
	route.assign(_delivery_routes.get(dwarf_id, []))
	return route

func delivery_stand(dwarf_id: int, from: Vector3i) -> Vector3i:
	var stand: Vector3i = _delivery_stands.get(dwarf_id,nearest_stand_target(from))
	if String(def.get("placement","floor")) == "wall" and not stand in work_stands(from): return nearest_stand_target(from)
	return stand


func can_build_from(cell: Vector3i) -> bool:
	if def.has("grid_fence"): return cell in work_stands(cell)
	return String(def.get("placement","floor")) != "wall" or cell in work_stands(cell)


func setup(id: int, key: String, definition: Dictionary, cell: Vector3i, yaw: int) -> void:
	ghost_id = id
	furniture_key = key
	def = definition
	item_key = String(definition.get("item_key", ""))
	origin_cell = cell
	yaw_steps = yaw


## Floor cells covered by the footprint (v1 pieces are all 1×1; width/depth
## swap under odd yaw steps so the math stays correct for future 2×1 pieces).
func footprint_cells() -> Array[Vector3i]:
	if def.has("grid_fence"): return []
	if String(def.get("placement", "floor")) == "wall":
		return []
	var fp: Dictionary = def.get("footprint", {})
	var w := int(fp.get("width", 1))
	var d := int(fp.get("depth", 1))
	if yaw_steps % 2 == 1:
		var t := w
		w = d
		d = t
	var cells: Array[Vector3i] = []
	for dx: int in range(w):
		for dz: int in range(d):
			cells.append(origin_cell + Vector3i(dx, 0, dz))
	return cells


func capture_item_properties(cargo: Node3D) -> void:
	material_id = CraftMaterials.of_item(cargo)


func display_name() -> String:
	return String(def.get("display_name", furniture_key))


# ── Work source (doc 19 §3.3) ─────────────────────────────────────────────────

## Owner id for the ghost's item claim in ItemDropManager's reservation
## table. POSITIVE and far outside the dwarf-id range, so unreserve()'s
## owner guard stays effective (a negative id would read as "unconditional"
## there). source_id comes from TaskManager.allocate_source_id() (>= 10M),
## so claim owners live at >= 1_010_000_000 — no dwarf id ever collides.
func claim_owner_id() -> int:
	return 1_000_000_000 + source_id


func _claim_valid() -> bool:
	return _claim != null and preload("res://scripts/components/ItemPermission.gd").allowed(_claim)


## A matching item exists somewhere the fetch can reach it: claimed by this
## ghost, loose and unreserved, or stored in colony storage (aggregates).
func item_available() -> bool:
	if _claim_valid():
		return true
	if ((StockpileManager.get_available_total(item_key) > 0 if required_material_id.is_empty() else StockpileManager.available_of(item_key, required_material_id) > 0) if required_instance_id.is_empty() else StockpileManager.has_stored_instance(item_key, required_instance_id)):
		return true
	if drop_manager == null or not is_instance_valid(drop_manager):
		return false
	return drop_manager.nearest_loose_of_key(item_key, origin_cell, {}, required_instance_id, -1, required_material_id) != null


## Posts/retires the single FETCH_BUILD lease, and keeps the item claim
## current (see header — the claim is what stops haulers pouching the item
## out from under a pending lease). Called by the controller on wake events
## (drop spawned, stockpile changed, ghost placed) — never per frame
## (doc 16 §2.5 discipline).
func update_lease() -> void:
	if source_id < 0:
		return
	ensure_claim()
	if not has_committed_item():
		var best := {}
		var distance := INF
		for offer: Dictionary in TaskManager.placement_haul_offers(claim_owner_id()):
			if String(offer.key) != item_key: continue
			if not CraftMaterials.is_of(CraftMaterials.of_item(offer.item), required_material_id): continue
			if not required_instance_id.is_empty() and String(offer.instance_id) != required_instance_id: continue
			var candidate: float = offer.item.global_position.distance_squared_to(Vector3(origin_cell))
			if candidate < distance:
				best = offer
				distance = candidate
		if not best.is_empty():
			if _lease_id < 0:
				_lease_id = int(TaskManager.add_task(Task.Type.FETCH_BUILD, origin_cell, {"ghost_id": ghost_id}, source_id))
			TaskManager.redirect_haul_to_placement(_lease_id, best)
	if _lease_id < 0 and item_available():
		_lease_id = int(TaskManager.add_task(
			Task.Type.FETCH_BUILD, origin_cell, { "ghost_id": ghost_id }, source_id))


## Claim one unit of the nearest matching loose item if we hold none and no
## fetching dwarf already owns one for this ghost. Claimed = reserved under
## claim_owner_id(), invisible to every unreserved-only scan (haul pouches,
## other ghosts' claims and fetches).
func ensure_claim() -> void:
	if not required_instance_id.is_empty() and is_instance_valid(drop_manager):
		drop_manager.promise_instance(required_instance_id, claim_owner_id())
	if not _fetches.is_empty() or not _carried_by.is_empty():
		return                        # a dwarf already holds an item for this ghost
	if _claim_valid():
		return
	_claim = null
	if drop_manager == null or not is_instance_valid(drop_manager):
		return
	# The best-made piece of the wanted wood, and the nearest of that tier (doc 318).
	var item: Node3D = drop_manager.nearest_loose_of_key(item_key, origin_cell, {}, required_instance_id, claim_owner_id(), required_material_id, ItemQuality.BEST_FIRST)
	if item == null: return
	_claim = item if drop_manager.reserved_by(item, claim_owner_id()) else drop_manager.reserve_unit(item, claim_owner_id())


## The loose item this plan holds a soft claim on, or null.
func claimed_item() -> Node3D: return _claim
## Dwarves fetching an item for this plan.
func fetching_workers() -> Array: return _fetches.keys()
## The dwarves that hold this source, for TaskManager's self-check (WorkSourceAdapter).
func claimed_workers() -> Array: return fetching_workers()
## True when the item is this plan's claim or a fetching dwarf's reservation.
func holds_item(item: Node3D) -> bool: return _claim == item or item in _fetches.values()


## Frees the ghost's item claim (owner-guarded). Controller calls this on
## ghost teardown (cancel / build-complete); safe to call with no claim.
func release_claim() -> void:
	if not required_instance_id.is_empty() and is_instance_valid(drop_manager):
		drop_manager.release_instance_promise(required_instance_id, claim_owner_id())
	if _claim != null and is_instance_valid(_claim) \
			and drop_manager != null and is_instance_valid(drop_manager):
		drop_manager.release_unit(_claim, claim_owner_id())
	_claim = null


func has_lease() -> bool:
	return _lease_id >= 0


## Prevent the catalog subtracting a plan twice after its item was claimed,
## withdrawn, or picked up. Runtime only: save restores cargo as loose items.
func has_committed_item() -> bool:
	if _claim_valid() or not _carried_by.is_empty():
		return true
	for item in _fetches.values():
		if is_instance_valid(item): return true
	return false


## The lease left the system FOR GOOD (completed / cancelled / failed) —
## NOT on releases (a released lease returns to PENDING and stays counted).
func on_task_gone(task_id: int, dwarf_id: int) -> void:
	if task_id == _lease_id:
		_lease_id = -1
	if dwarf_id >= 0:
		cancel_fetch(dwarf_id)


# WorkSourceTable routing contract. A release keeps the pending lease; only the
# worker's transient item claim changes.
func work_task_gone(task: Task, dwarf_id: int) -> void:
	on_task_gone(task.id, dwarf_id)


func work_task_released(_task: Task, dwarf_id: int) -> void:
	cancel_fetch(dwarf_id)


func work_source_retired() -> void:
	release_claim()


## Scheduler probe / builder stand target: the nearest walkable cell BESIDE
## the footprint — NEVER the footprint itself. DEFECT FIX (Alen, 2026-07-11):
## the first cut returned origin_cell; the builder stood ON the ghost, the
## install registered occupancy around them, and the trapped dwarf's every
## subsequent probe failed — each install silently ate a worker until the
## whole crew stood frozen inside furniture. Build from beside, like mining.
func nearest_stand_target(dwarf_cell: Vector3i) -> Vector3i:
	if def.has("grid_fence"): return preload("GridFence.gd").nearest_stand(def,origin_cell,yaw_steps,dwarf_cell)
	if String(def.get("placement", "floor")) == "wall":
		return preload("res://scripts/components/WallFurnitureMount.gd").nearest_stand(def,origin_cell,yaw_steps,dwarf_cell)
	var best := Vector3i(-1, -1, -1)
	var best_dist: int = 0x7FFFFFFF
	for cell: Vector3i in footprint_cells():
		for offset: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var stand := cell + offset
			if _cell_in_footprint(stand):
				continue
			if not NavGrid.is_walkable(stand):
				continue
			var d := stand - dwarf_cell
			var dist := absi(d.x) + absi(d.y) + absi(d.z)
			if dist < best_dist:
				best = stand
				best_dist = dist
	return best


func _cell_in_footprint(cell: Vector3i) -> bool:
	for fp_cell: Vector3i in footprint_cells():
		if fp_cell == cell:
			return true
	return false


## Put the packed item into the nearest part of the designated footprint,
## rather than an arbitrary point along the worker's last walking direction.
## Wall pieces use a raised handoff just in front of their actual mount.
func placement_contact(from: Vector3) -> Vector3:
	if def.has("grid_fence"): return preload("GridFence.gd").position(def,origin_cell,yaw_steps)
	if String(def.get("placement", "floor")) == "wall":
		var mount = preload("res://scripts/components/WallFurnitureMount.gd")
		return mount.position_for(def, origin_cell, yaw_steps) - Vector3(mount.back(yaw_steps)) * .5
	var contact := Vector3(origin_cell) + Vector3(.5, 1, .5)
	for cell: Vector3i in footprint_cells():
		var candidate := Vector3(cell) + Vector3(.5, 1, .5)
		if from.distance_squared_to(candidate) < from.distance_squared_to(contact):
			contact = candidate
	return contact


## Step 1 of the fetch (doc 19 §3.3): hand over the ghost's claim if it
## holds one (claimed items are reserved, so the unreserved-only scan below
## would never find them) — else one unit of the nearest matching loose item,
## else a storage withdraw. {} = nothing available (the lease completes early
## and re-posts on the next wake).
func reserve_fetch(dwarf_id: int, dwarf_cell: Vector3i) -> Dictionary:
	if drop_manager == null or not is_instance_valid(drop_manager):
		return {}
	var item: Node3D = null
	if not _preferred_fetch.is_empty():
		var plan := _preferred_fetch
		_preferred_fetch = {}
		if int(plan.dwarf_id) != dwarf_id or plan.from != dwarf_cell: return {}
		if not plan.delivery_stand in work_stands(plan.pickup_stand): return {}
		var quote: Dictionary = plan.material
		if quote.has("source"):
			item = StockpileManager.withdraw_material_quote(quote,dwarf_id)
		else:
			var quoted: Node3D = quote.get("node")
			if not preload("res://scripts/components/ItemPermission.gd").allowed(quoted): return {}
			if drop_manager.item_floor_cell(quoted) != quote.cell or drop_manager.item_key_of(quoted) != item_key: return {}
			if not CraftMaterials.is_of(CraftMaterials.of_item(quoted), required_material_id): return {}
			if not required_instance_id.is_empty() and String(quoted.get_meta("instance_id","")) != required_instance_id: return {}
			if bool(quoted.get_meta("stored",false)) or drop_manager.quantity_of(quoted) <= 0: return {}
			if quoted == _claim:
				drop_manager.unreserve(quoted,claim_owner_id())
				_claim = null
			item = drop_manager.reserve_unit(quoted,dwarf_id)
		if item == null: return {}
		# A disconnected earlier soft claim must not stay reserved after a
		# reachable replacement has actually been acquired.
		if is_instance_valid(_claim):
			drop_manager.release_unit(_claim,claim_owner_id())
			_claim = null
		_fetches[dwarf_id] = item
		_delivery_stands[dwarf_id] = plan.delivery_stand
		_delivery_routes[dwarf_id] = plan.get("route_query", {}).get("path", [])
		fetched_instance_id = String(item.get_meta("instance_id",""))
		return {"item":item,"pickup_stand":plan.pickup_stand,
			"heavy":String(drop_manager.get_item_def(item_key).get("weight_class","light"))=="heavy"}
	if _claim_valid():
		# Transfer the claim to the fetching dwarf (owner-guarded swap).
		item = _claim
		_claim = null
		drop_manager.unreserve(item, claim_owner_id())
		if not drop_manager.reserve(item, dwarf_id):
			item = null
	if item == null and not _stored_first: item = _reserve_loose(dwarf_id, dwarf_cell)
	if item == null:
		item = StockpileManager.withdraw_item(item_key, dwarf_cell, dwarf_id, required_instance_id, required_material_id)
	if item == null and _stored_first: item = _reserve_loose(dwarf_id, dwarf_cell)
	if item == null:
		return {}
	_fetches[dwarf_id] = item
	_delivery_routes.erase(dwarf_id)   # no plan, so no proven way: an earlier fetch's is not this one's
	fetched_instance_id = String(item.get_meta("instance_id", ""))
	var item_def: Dictionary = drop_manager.get_item_def(item_key)
	return {
		"item": item,
		"heavy": String(item_def.get("weight_class", "light")) == "heavy",
	}


func _reserve_loose(dwarf_id: int, dwarf_cell: Vector3i) -> Node3D:
	var item: Node3D = drop_manager.nearest_loose_of_key(item_key, dwarf_cell, {}, required_instance_id, -1, required_material_id, ItemQuality.BEST_FIRST)
	return drop_manager.reserve_unit(item, dwarf_id) if item != null else null


## Release protocol: frees the item reservation (owner-guarded — doc 18
## spam-robustness pass). Safe to call twice; a carried item is the dwarf's
## to drop at its feet (Hard Rule 12), not ours to unreserve. The freed item
## is immediately RE-CLAIMED for the ghost so a hauler cannot poach it in
## the gap before the next lease wake.
func cancel_fetch(dwarf_id: int) -> void:
	_delivery_stands.erase(dwarf_id)
	_delivery_routes.erase(dwarf_id)
	_preferred_fetch.clear()
	_carried_by.erase(dwarf_id)
	if not _fetches.has(dwarf_id):
		return
	var item: Node3D = _fetches[dwarf_id]
	_fetches.erase(dwarf_id)
	if item != null and is_instance_valid(item) \
			and drop_manager != null and is_instance_valid(drop_manager):
		drop_manager.unreserve(item, dwarf_id)
		if not _claim_valid() and drop_manager.reserve(item, claim_owner_id()):
			_claim = item


## The dwarf picked the item up — it left the loose index; our reservation
## bookkeeping for it is done.
func notify_picked_up(dwarf_id: int) -> void:
	_fetches.erase(dwarf_id)
	_carried_by[dwarf_id] = true


## Step 4: the placement animation finished — hand off to the controller's shared
## install path (the same _install the DEV button uses).
func complete_build(dwarf_id: int) -> void:
	if install_callback.is_valid():
		install_callback.call(self)
	var placer: DwarfAgent = TaskManager.get_agent(dwarf_id)
	if placer != null: placer.note_deed("placed", {"thing": furniture_key})


func can_complete_build() -> bool:
	return not build_valid_callback.is_valid() or bool(build_valid_callback.call(self))
