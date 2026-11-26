extends RefCounted

## One player order, one batch lease. Ingredients stay physical until the final
## set-down commits output. A trip carries as many of the next ingredients as the
## carrying limit allows when they lie near the first (doc 44, "Trips"). A fixed good kept
## several to a crate travels and is set down as one crate holding the batch's count of it
## (a piece's nails, doc 313), so goods are counted by what they hold (_units). Goods set
## down beside the bench belong to the order, not the Worker: an interrupted Worker
## leaves them there, the bench goes to the next order in turn, and when this order's
## turn comes again a Worker fetches only what is missing at that bench (doc 44,
## "Interruption").
const SmeltPose = preload("res://scripts/components/DwarfSmeltPose.gd")

var manager: Node
var recipe: Dictionary
var id := 0
var quantity := 1
var maintain := false
var paused := false
var allowed_ingredients: Array[String] = []
var progress := 0.0
var source_id := -1
var lease_id := -1
var worker_id := -1
var bench_id := -1 # Claimed while a Worker crafts; with goods staged and no Worker, where they lie.
var queue_place := 0 # Turn at a busy bench, counted at the manager's last refresh.
var work_cell := Vector3i(-1,-1,-1)
var item: Node3D
var picked_up := false
var output_material_id := ""
var timber_key := "" # First timber locks the species for the whole batch.
var staged_items: Array[Node3D] = [] # Real loose goods beside the bench, claimed by the order.
var staged_cells: Array[Vector3i] = []
var carried: Array[Node3D] = [] # Picked up on this trip, in the order the batch needs them.
var _preferred_fetch: Dictionary = {}
var _delivery_stand := Vector3i(-1,-1,-1)
var _skipped: Dictionary = {} # Cells of extra ingredients this Worker could not reach.
var _choice: Array[String] = [] # The recipe's `one_of` goods this batch takes: its fuel, its haft.

func scheduling_signature() -> Array:
	return [manager.selection_revision, StockpileManager.hauling_revision,
		allowed_ingredients.duplicate(), paused, manager.bench_claims.duplicate()]

## Owner of the order's claim on its staged goods in ItemDropManager's reservation
## table: positive and far outside the dwarf-id range, like
## FurnitureGhostComponent.claim_owner_id (source ids are unique across sources).
func claim_owner_id() -> int:
	return 1_000_000_000 + source_id

## Goods lie beside the order's bench, claimed by the order.
func holds_goods() -> bool:
	return not staged_items.is_empty()

func advance_worker_quote(from: Vector3i, query: Dictionary, deadline: int, excluded: Dictionary) -> bool:
	return manager.advance_worker_quote(self,from,query,deadline,excluded)

func prefer_fetch_plan(plan: Dictionary) -> void:
	_preferred_fetch = plan

func nearest_stand_target(from: Vector3i) -> Vector3i:
	if worker_id >= 0:
		if _delivery_stand.x >= 0:
			work_cell = _delivery_stand
			return work_cell
		# Pickup can bring the worker around to another side. Use the closest
		# open edge of the claimed bench from their actual carrying position.
		if bench_id >= 0:
			var bench = manager.furniture.get_installed(bench_id)
			if bench == null or not manager.bench_valid(bench_id,id): return Vector3i(-1,-1,-1)
			work_cell = bench.nearest_stand_target(from, is_batch())
		elif picked_up and String(recipe.workshop).is_empty():
			# A bootstrap recipe has no fixed workshop. Work where the timber
			# was collected, not where the worker happened to accept the job.
			work_cell = from if NavGrid.is_walkable(from) else Vector3i(-1,-1,-1)
		return work_cell
	if String(recipe.workshop).is_empty(): return from
	return manager.bench_target(String(recipe.workshop), from, is_batch()).get("stand", Vector3i(-1,-1,-1))

## The dwarf that holds this order, for TaskManager's self-check (WorkSourceAdapter).
func claimed_workers() -> Array:
	return [worker_id] if worker_id >= 0 else []


func display_name() -> String:
	if bench_id >= 0:
		var bench = manager.furniture.get_installed(bench_id)
		if bench != null: return bench.display_name()
	return "Crafting spot"

func reserve_fetch(dwarf_id: int, from: Vector3i) -> Dictionary:
	if worker_id >= 0:
		if worker_id != dwarf_id or is_instance_valid(item) or not staged_valid(): return {}
		return _reserve_next(from)
	# Recheck at assignment: another delivery may have met a maintain target
	# since the last queue wake, or another Worker may have claimed the timber.
	if not manager.waiting_reason(self, manager.stock_snapshot()).is_empty(): return {}
	if not staged_valid(): return {} # the manager's refresh lets moved goods go
	if not _preferred_fetch.is_empty():
		var plan := _preferred_fetch
		_preferred_fetch = {}
		if int(plan.dwarf_id) != dwarf_id or plan.from != from: return {}
		# Goods beside a bench keep the order at that bench.
		if holds_goods() and int(plan.bench_id) != bench_id: return {}
		if int(plan.bench_id) >= 0 and not manager.bench_valid(int(plan.bench_id),id): return {}
		if _all_staged():
			if plan.material.get("node") == staged_items.back(): item = _lift_last_staged(dwarf_id)
		elif String(plan.material.key) in next_ingredient_keys(): item = manager.reserve_material_quote(plan.material,dwarf_id)
		if item == null: return {}
		if timber_key.is_empty() and _staged_units() >= fixed_keys().size():
			timber_key = manager.items.item_key_of(item)
		worker_id = dwarf_id
		bench_id = int(plan.bench_id)
		if bench_id >= 0: manager.bench_claims[bench_id] = id
		work_cell = plan.delivery_stand
		_delivery_stand = work_cell
		picked_up = false
		manager.wake()
		return {"item":item, "pickup_stand":plan.pickup_stand,
			"heavy":String(manager.items.get_item_def(plan.material.key).get("weight_class","light"))=="heavy"}
	if holds_goods():
		if not manager.bench_valid(bench_id,id): return {}
		work_cell = manager.furniture.get_installed(bench_id).nearest_stand_target(from, is_batch())
		manager.bench_claims[bench_id] = id
	else:
		work_cell = from
		if not String(recipe.workshop).is_empty():
			var bench: Dictionary = manager.bench_target(String(recipe.workshop), from, is_batch())
			if bench.is_empty(): return {}
			bench_id = int(bench.id)
			work_cell = bench.stand
			manager.bench_claims[bench_id] = id
	worker_id = dwarf_id
	return _reserve_next(from)

func _reserve_next(from: Vector3i) -> Dictionary:
	if _all_staged():
		item = _lift_last_staged(worker_id)
		if item == null:
			cancel_fetch(worker_id)
			return {}
		picked_up = false
		manager.wake()
		return {"item":item, "heavy":String(manager.items.get_item_def(manager.items.item_key_of(item)).get("weight_class","light")) == "heavy"}
	if not _preferred_fetch.is_empty():
		var plan := _preferred_fetch
		_preferred_fetch = {}
		if plan.from!=from or int(plan.dwarf_id)!=worker_id or not String(plan.material.key) in next_ingredient_keys(): return {}
		if bench_id>=0 and not manager.bench_valid(bench_id,id): return {}
		item = manager.reserve_material_quote(plan.material,worker_id)
		if item==null: return {}
		if _staged_units()>=fixed_keys().size() and timber_key.is_empty(): timber_key = manager.items.item_key_of(item)
		_delivery_stand = plan.delivery_stand
		work_cell = _delivery_stand
		picked_up = false
		return {"item":item,"pickup_stand":plan.pickup_stand,"heavy":String(manager.items.get_item_def(plan.material.key).get("weight_class","light"))=="heavy"}
	var extras: Array[String] = fixed_keys()
	var staged := _staged_units()
	if staged < extras.size():
		var keys: Array[String] = [extras[staged]]
		item = manager.reserve_material(keys, from, worker_id)
	else:
		if timber_key.is_empty():
			item = manager.reserve_ingredient(recipe, from, worker_id, allowed_ingredients, id)
			if item != null: timber_key = manager.items.item_key_of(item)
		else:
			var keys: Array[String] = [timber_key]
			item = manager.reserve_material(keys, from, worker_id)
	if item == null:
		cancel_fetch(worker_id)
		return {}
	picked_up = false
	manager.wake()
	return {"item":item, "heavy":String(manager.items.get_item_def(manager.items.item_key_of(item)).get("weight_class","light")) == "heavy"}

## The batch's fixed goods in the order it takes them: the recipe's own, then the choice it made
## of its `one_of` goods (doc 306: a coal or two logs under the copper, a tool's haft).
func fixed_keys() -> Array[String]:
	var keys: Array[String] = manager.additional_ingredient_keys(recipe)
	keys.append_array(_choice)
	return keys

## Chooses the batch's `one_of` goods by what the colony has, while the order waits. From the moment
## a Worker takes the order or goods lie beside its bench the choice is kept, so a batch never
## changes its fuel half way. [] when no choice can be supplied.
func settle_choice(totals: Dictionary) -> Array[String]:
	if worker_id < 0 and not holds_goods(): _choice = manager.choice_keys(recipe, totals)
	return _choice

## Every unit the batch takes: its fixed ingredients, then its logs.
func _total() -> int:
	return fixed_keys().size() + int(recipe.ingredient_count)

## Every ingredient lies beside the bench, an interrupted Worker's last log
## included: the next Worker lifts that log to work instead of fetching another.
func _all_staged() -> bool:
	return _staged_units() >= _total()

## The last staged log, as a read-only quote for comparing Workers; {} unless
## every ingredient is staged.
func final_quote(from: Vector3i) -> Dictionary:
	if not _all_staged() or not staged_valid(): return {}
	var node: Node3D = staged_items.back()
	var cell: Vector3i = manager.items.item_floor_cell(node)
	var delta := cell-from
	return {"node":node, "key":manager.items.item_key_of(node), "cell":cell, "distance":absi(delta.x)+absi(delta.y)+absi(delta.z)}

## The order's claim on the last staged log passes to the Worker who lifts it.
func _lift_last_staged(dwarf_id: int) -> Node3D:
	var node: Node3D = staged_items.back()
	manager.items.unreserve(node, claim_owner_id())
	if not manager.items.reserve(node, dwarf_id):
		manager.items.reserve(node, claim_owner_id())
		return null
	staged_items.pop_back()
	staged_cells.pop_back()
	return node

func needs_trip_plan() -> bool:
	return worker_id>=0 and not is_instance_valid(item) and _preferred_fetch.is_empty() and not _all_staged()

func next_ingredient_keys() -> Array[String]:
	var extras: Array[String] = fixed_keys()
	var staged := _staged_units()
	if staged<extras.size(): return [extras[staged]]
	if not timber_key.is_empty(): return [timber_key]
	return manager.batch_ingredient_keys(recipe,manager.stock_snapshot(),allowed_ingredients,id)

## Something carried must be set down before work: the batch is not all here yet,
## or the trip brought more than the one log worked in hand.
func needs_ingredient_delivery() -> bool:
	return _staged_units() < _total() - 1 or carried.size() > 1

func pending_timber_count() -> int:
	var logs := maxi(0,_units(_gathered())-fixed_keys().size())
	return maxi(0,int(recipe.ingredient_count)-logs)

## Staged, carried and reserved ingredients, in the order the batch needs them.
func _gathered() -> Array[Node3D]:
	var goods: Array[Node3D] = []
	goods.append_array(staged_items)
	goods.append_array(carried)
	if is_instance_valid(item) and item not in goods: goods.append(item)
	return goods

## How many of the batch's units a good stands for: one, but for a crate of a fixed good the
## Worker carries or has set down, which holds a run of them (a piece's nails). A crate only
## reserved gives the one unit that will leave it at pickup.
func _held(node: Node3D) -> int:
	if not is_instance_valid(node) or (node == item and not picked_up): return 1
	return manager.items.quantity_of(node)

func _units(goods: Array[Node3D]) -> int:
	var units := 0
	for node: Node3D in goods: units += _held(node)
	return units

func _staged_units() -> int:
	return _units(staged_items)

func _carried_units() -> int:
	return _units(carried)

## The gathered good that holds the batch's unit at `index`; null when it is not gathered yet.
func _good_at(index: int) -> Node3D:
	var at := 0
	for node: Node3D in _gathered():
		at += _held(node)
		if index < at: return node
	return null

## Whether a good is the batch's fixed goods from unit `at` on: one of them, or a crate holding
## a run of the same one and no more than the batch still takes.
func _fits_fixed(node: Node3D, at: int) -> bool:
	var extras: Array[String] = fixed_keys()
	var key: String = manager.items.item_key_of(node)
	var held: int = manager.items.quantity_of(node)
	if held < 1 or at + held > extras.size(): return false
	for unit in range(at, at + held):
		if extras[unit] != key: return false
	return true

## The keys that can fill the batch's unit at this index.
func _keys_at(index: int) -> Array[String]:
	var extras: Array[String] = fixed_keys()
	if index < extras.size(): return [extras[index]]
	if not timber_key.is_empty(): return [timber_key]
	return manager.batch_ingredient_keys(recipe,manager.stock_snapshot(),allowed_ingredients,id)

## After a pickup, the next ingredient the batch needs when it lies near and fits
## the carrying limit (doc 44, "Trips"); {} when the trip heads for the bench.
func reserve_trip_extra(dwarf_id: int, from: Vector3i) -> Dictionary:
	if dwarf_id != worker_id or not picked_up or carried.is_empty(): return {}
	var index := _staged_units() + _carried_units()
	if index >= _total(): return {}
	var hauling: Dictionary = TaskManager.get_config_section("hauling")
	var keys: Array[String] = []
	for key: String in _keys_at(index):
		if _load_with(key) <= int(hauling.get("carry_capacity",4)): keys.append(key)
	if keys.is_empty(): return {}
	var next: Node3D = manager.reserve_nearby(keys,from,dwarf_id,int(hauling.get("pouch_bundle_radius",8)),_skipped)
	if next == null: return {}
	item = next
	picked_up = false
	_settle_timber()
	manager.wake()
	return {"item":next, "heavy":String(manager.items.get_item_def(manager.items.item_key_of(next)).get("weight_class","light"))=="heavy"}

## An extra the Worker could not reach or lift stays where it is; the trip goes
## on to the bench. Returns the last ingredient carried, or null with none.
func drop_trip_extra(dwarf_id: int) -> Node3D:
	if dwarf_id != worker_id or carried.is_empty(): return null
	if is_instance_valid(item) and not picked_up:
		_skipped[manager.items.item_floor_cell(item)] = true
		manager.items.unreserve(item, dwarf_id)
	item = carried.back()
	picked_up = true
	_settle_timber()
	return item

## The log in the Worker's hands to be worked, once everything else is set down.
func held_item() -> Node3D:
	return item if picked_up and is_instance_valid(item) else null

func _carry_cost(key: String) -> int:
	return maxi(1,int(manager.items.get_item_def(key).get("carry_cost",1)))

## The load of the goods carried with one more `key`. Goods that travel in crates share
## one crate's load a kind, as a hauler carries a crate of fish; a log or a stone is
## its own load.
func _load_with(key: String) -> int:
	var units := {key: 1}
	for node: Node3D in carried:
		var carried_key: String = manager.items.item_key_of(node)
		units[carried_key] = int(units.get(carried_key,0)) + _held(node)
	var load := 0
	for each: String in units:
		load += ceili(float(units[each])/manager.items.item_capacity(each))*_carry_cost(each)
	return load

## Staged goods by key, split into the fixed ingredients and the timber, so the
## order's own goods count toward what it still needs.
func held_counts() -> Dictionary:
	var counts := {"extras":{}, "timber":{}}
	var extras: int = fixed_keys().size()
	var at := 0
	for node: Node3D in staged_items:
		var held := _held(node)
		if is_instance_valid(node):
			var group: Dictionary = counts.extras if at < extras else counts.timber
			var key: String = manager.items.item_key_of(node)
			group[key] = int(group.get(key,0)) + held
		at += held
	return counts

## Sets the trip's goods down beside the bench. When they complete the batch, its
## last log stays in hand to be worked (held_item).
func stage_ingredient(dwarf_id: int) -> bool:
	if dwarf_id != worker_id or not picked_up or carried.is_empty(): return false
	if not staged_valid() or not NavGrid.is_walkable(work_cell): return false
	if not String(recipe.workshop).is_empty() and not manager.bench_valid(bench_id,id): return false
	if not needs_ingredient_delivery(): return false
	var fixed: int = fixed_keys().size()
	var keep: Node3D = carried.back() if _staged_units() + _carried_units() >= _total() else null
	var put_down: Array[Node3D] = carried.filter(func(node: Node3D) -> bool: return node != keep)
	var at := _staged_units()
	for node: Node3D in put_down:
		if not is_instance_valid(node): return false
		if at < fixed:
			if not _fits_fixed(node, at): return false
		elif manager.items.item_key_of(node) != timber_key or manager.items.quantity_of(node) != 1: return false
		at += manager.items.quantity_of(node)
	for node: Node3D in put_down:
		# Rejoin the ordinary loose-item owner before the next trip. This keeps
		# saving, inventory and support-loss handling on their existing paths.
		manager.items.drop_loose(node, work_cell)
		if not manager.items.reserve(node, claim_owner_id()): return false
		carried.erase(node)
		staged_items.append(node)
		staged_cells.append(manager.items.item_floor_cell(node))
	_delivery_stand = Vector3i(-1,-1,-1)
	item = keep
	picked_up = keep != null
	manager.wake()
	return true

func staged_valid() -> bool:
	for index in range(staged_items.size()):
		var staged := staged_items[index]
		if not is_instance_valid(staged) or not manager.items.reserved_by(staged,claim_owner_id()): return false
		if manager.items.item_floor_cell(staged) != staged_cells[index]: return false
	return true

## A crate of fish may hold several. Only one unit leaves it at pickup; a single log is
## taken whole. A further unit of a fixed good kept several to a crate joins the crate the
## Worker already carries, so a piece's nails travel and are set down as one crate (doc 313).
func take_planting_item(node: Node3D, dwarf_id: int) -> Node3D:
	var cargo: Node3D = node
	if manager.items.quantity_of(node) <= 1:
		if manager.items.take(node).is_empty(): return null
	else:
		cargo = manager.items.take_quantity(node, 1, dwarf_id)
		if cargo == null: return null
	var crate := _crate_for(manager.items.item_key_of(cargo), CraftMaterials.of_item(cargo))
	if crate != null:
		manager.items.join_cargo(crate, cargo)
		cargo = crate
	if node == item: item = cargo
	return cargo

## Whether lifting this good adds it to the crate already carried, which the pickup then
## shows: one hand gathers while the other holds the crate (DwarfCarryWork).
func joins_carried(node: Node3D) -> bool:
	return is_instance_valid(node) and _crate_for(manager.items.item_key_of(node), CraftMaterials.of_item(node)) != null

## The crate the Worker carries that the next unit lifted joins: the same fixed good of the same
## make, kept several to a crate, with room. Null for the first of a run, for a good that is one
## to a crate (a stone, a log) and for the recipe's own ingredient, whose last unit is worked
## in hand.
func _crate_for(key: String, material: String) -> Node3D:
	if carried.is_empty() or not is_instance_valid(carried.back()): return null
	var crate: Node3D = carried.back()
	var extras: Array[String] = fixed_keys()
	var index := _staged_units() + _carried_units()
	if index >= extras.size() or extras[index] != key: return null
	if manager.items.item_key_of(crate) != key or CraftMaterials.of_item(crate) != material: return null
	return crate if manager.items.quantity_of(crate) < manager.items.item_capacity(key) else null

func notify_picked_up(_dwarf_id: int) -> void:
	picked_up = true
	if is_instance_valid(item) and item not in carried: carried.append(item)
	manager.wake()

## The Worker stops: sleep, a meal, a broken route or a finished batch. The bench
## goes to the next order in turn. Staged goods stay claimed by the order, and so
## does the ingredient in the Worker's hands once it lands beside the bench
## (keep_dropped). Only release_goods lets them go.
func cancel_fetch(dwarf_id: int) -> void:
	if worker_id != dwarf_id: return
	var carrying := not carried.is_empty()
	var reserved: Node3D = item if is_instance_valid(item) and not picked_up else null
	if reserved != null: manager.items.unreserve(reserved, dwarf_id)
	worker_id = -1
	item = null
	picked_up = false
	carried.clear()
	_preferred_fetch.clear()
	_delivery_stand = Vector3i(-1,-1,-1)
	_skipped.clear()
	_settle_timber()
	# A log lifted from the staged goods but not yet picked up goes back to the order.
	if reserved != null and not paused and _beside_bench(manager.items.item_floor_cell(reserved)): _claim(reserved)
	_release_claim()
	# The carried ingredients drop at the Worker's feet just after; keep_dropped
	# decides, and the manager's refresh frees the bench if none stays.
	if not holds_goods() and not carrying: _free_bench()
	manager.wake()

## An ingredient an interrupted Worker carried stays with the order when it lands
## beside the order's bench, as when they were setting goods down or working.
func keep_dropped(node: Node3D) -> void:
	if worker_id >= 0 or not is_instance_valid(node): return
	if not paused and _beside_bench(manager.items.item_floor_cell(node)): _claim(node)
	manager.wake()

## Lets every staged good go as ordinary loose goods, which hauling stores, and
## frees the bench: the order paused or cancelled, its bench gone, its wood
## excluded or its stock target met.
func release_goods() -> void:
	for staged: Node3D in staged_items:
		if is_instance_valid(staged): manager.items.unreserve(staged, claim_owner_id())
	staged_items.clear()
	staged_cells.clear()
	if worker_id < 0: _free_bench()
	manager.wake()

## A load claims the goods kept beside the bench again, in staging order. The
## first one no longer there ends the list; the rest stay ordinary goods.
func restore_goods(goods: Array, saved_bench: int) -> void:
	if goods.is_empty() or paused or String(recipe.workshop).is_empty(): return
	var bench = manager.furniture.get_installed(saved_bench)
	if bench == null or bench.furniture_key != String(recipe.workshop) or not manager.bench_usable(saved_bench): return
	bench_id = saved_bench
	# The fuel or the haft already beside the bench says which choice the batch had made.
	var staged: Array[String] = []
	for entry in goods:
		if entry is Dictionary: staged.append(String(entry.get("item","")))
	_choice = manager.choice_matching(recipe, staged, manager.stock_snapshot())
	for entry in goods:
		if not entry is Dictionary: break
		var cell: Vector3i = SaveManager.unpack_v3i(entry.get("cell",[]))
		var node: Node3D = manager.items.nearest_loose_of_key(String(entry.get("item","")),cell)
		if node == null: break
		var at: Vector3i = manager.items.item_floor_cell(node)
		# Cargo lands up to a quarter block from its carrier, so the next cell counts too.
		if at.y != cell.y or absi(at.x-cell.x) > 1 or absi(at.z-cell.z) > 1 or not _beside_bench(at) or not _claim(node): break
	if not holds_goods(): _free_bench()

## Claims a loose good as the next staged ingredient if it is the one the batch needs.
func _claim(node: Node3D) -> bool:
	if _all_staged(): return false
	var key: String = manager.items.item_key_of(node)
	var staged := _staged_units()
	if staged < fixed_keys().size():
		if not _fits_fixed(node, staged): return false
	elif manager.items.quantity_of(node) != 1 or key not in allowed_ingredients or (not timber_key.is_empty() and key != timber_key): return false
	if not manager.items.reserve(node, claim_owner_id()): return false
	staged_items.append(node)
	staged_cells.append(manager.items.item_floor_cell(node))
	_settle_timber()
	return true

## A floor cell beside the order's standing bench: where goods are set down and worked.
func _beside_bench(cell: Vector3i) -> bool:
	if bench_id < 0 or not manager.bench_usable(bench_id): return false
	var bench = manager.furniture.get_installed(bench_id)
	if cell in bench.cells: return false
	for footprint: Vector3i in bench.cells:
		for offset: Vector3i in [Vector3i.LEFT,Vector3i.RIGHT,Vector3i.FORWARD,Vector3i.BACK]:
			if footprint+offset == cell: return true
	return false

## The batch's first log gathered keeps its species; with none the next log chooses it.
func _settle_timber() -> void:
	var first := _good_at(fixed_keys().size())
	timber_key = manager.items.item_key_of(first) if is_instance_valid(first) else ""

func _release_claim() -> void:
	if manager.bench_claims.get(bench_id, -1) == id: manager.bench_claims.erase(bench_id)

func _free_bench() -> void:
	_release_claim()
	bench_id = -1
	timber_key = ""

func can_complete_build() -> bool:
	if worker_id < 0 or not picked_up or not is_instance_valid(item): return false
	if needs_ingredient_delivery() or not staged_valid(): return false
	if manager.items.quantity_of(item) != 1: return false
	if manager.items.item_key_of(item) not in allowed_ingredients: return false
	if manager.items.item_key_of(item) != timber_key: return false
	if not NavGrid.is_walkable(work_cell): return false
	return String(recipe.workshop).is_empty() or manager.bench_valid(bench_id, id)

func remaining_work() -> float:
	return maxf(0.0, float(recipe.work_seconds)-progress)

func advance_craft(delta: float) -> float:
	progress = minf(float(recipe.work_seconds), progress + delta)
	return remaining_work()

## How a Worker works at its bench (the bench's `crafting_motion`): "hew" with the axe at the
## workbench, "hands" hanging fish at the drying rack (doc 289). A batch takes the bench's
## `batch_crafting_motion` if it has one: the basic smelter's is "charge", each lump tipped into the
## pot by hand and the fire blown on, never hammered (owner, 2026-11-09; doc 300), while its
## tools keep the Blacksmith's maul.
func work_motion() -> String:
	var bench = manager.furniture.get_installed(bench_id) if bench_id >= 0 else null
	if bench == null: return "hew"
	if is_batch() and bench.def.has("batch_crafting_motion"): return String(bench.def.batch_crafting_motion)
	return String(bench.def.get("crafting_motion", "hew"))

## A recipe whose batch stays on its workshop (`batch_hours`: fish drying, copper melting).
func is_batch() -> bool:
	return recipe.has("batch_hours")

## Where a trip's goods are set down: before the Worker, on or at its bench; at the Worker's cell
## when it stands back to charge its workshop, as the basic smelter's boulder is nothing to set a
## load on (doc 300).
func placement_contact(from: Vector3) -> Vector3:
	var agent: Node3D = TaskManager.get_agent(worker_id)
	if agent == null or work_motion() == "charge": return from
	return agent.to_global(Vector3(0,0,1.25))

## How much of the work is done, 0 to 1.
func work_share() -> float:
	return progress/maxf(float(recipe.work_seconds),.001)

## Whether the batch shows on its workshop yet. Fish hang from the first moment; the basic smelter's
## coals glow and its copper melts once the whole charge is in the pot (doc 300).
func batch_showing() -> bool:
	return work_motion() != "charge" or work_share() >= SmeltPose.charging_share(_total())

## The goods a charge is made of, the one in hand first, then those set down beside the workshop.
func charge_goods() -> Array:
	var goods: Array = []
	if is_instance_valid(item): goods.append(item)
	for staged: Node3D in staged_items:
		if is_instance_valid(staged): goods.append(staged)
	return goods

## The charge's goods that feed the fire under the pot instead of going into it: its logs (doc 306).
## A coal goes into the pot with the ore.
func fire_goods() -> Array:
	return charge_goods().filter(func(node: Node3D) -> bool:
		return not CraftMaterials.from_ingredient(manager.items.item_key_of(node)).is_empty())

## Where the batch's fire is blown on: the workshop's fire hole, or its work surface if it has none.
func fire_hole() -> Vector3:
	var bench = manager.furniture.get_installed(bench_id) if bench_id >= 0 else null
	return bench.fire_hole() if bench != null and bench.def.has("batch_fire_hole") else work_surface()

## Where a worker standing at `feet` will work, before it gets there.
func work_surface_from(feet: Vector3) -> Vector3:
	var bench = manager.furniture.get_installed(bench_id) if bench_id >= 0 else null
	return manager.bench_surface(bench,feet,is_batch()) if bench != null else feet

func work_surface() -> Vector3:
	var agent: Node3D = TaskManager.get_agent(worker_id)
	if bench_id >= 0:
		var bench = manager.furniture.get_installed(bench_id)
		if bench != null:
			var from: Vector3 = agent.global_position if agent != null else bench.node.global_position+Vector3.FORWARD
			return manager.bench_surface(bench,from,is_batch())
	return agent.to_global(Vector3(0,0,1.35)) if agent != null else Vector3(work_cell)+Vector3(.5,1,.5)

func capture_item_properties(cargo: Node3D) -> void:
	output_material_id = ""
	if not recipe.has("material_group"): return
	output_material_id = CraftMaterials.of_item(cargo)
	if output_material_id.is_empty(): output_material_id = CraftMaterials.from_ingredient(manager.items.item_key_of(cargo))
	# A copper tool's own good is its bar: its wood is its haft's, the log set down beside the bench (doc 306).
	for staged: Node3D in staged_items:
		if not output_material_id.is_empty() or not is_instance_valid(staged): continue
		output_material_id = CraftMaterials.of_item(staged)
		if output_material_id.is_empty(): output_material_id = CraftMaterials.from_ingredient(manager.items.item_key_of(staged))

func complete_build(dwarf_id: int) -> void:
	# Called synchronously after the executor validates the whole batch and
	# consumes the final carried log. Staged materials commit exactly once.
	for staged: Node3D in staged_items:
		manager.items.take(staged)
		staged.queue_free()
	staged_items.clear()
	staged_cells.clear()
	var agent = TaskManager.get_agent(dwarf_id)
	# Fish hung on the rack dry there (doc 292), copper ore melts in the smelter (doc 297): the
	# batch stays on its workshop, which gives the output when its career takes it down. A good
	# that carries quality takes the tier of its maker's work as it is finished (doc 318).
	if is_batch(): manager.hang_batch(self)
	else: manager.items.spawn_drop(String(recipe.output), int(recipe.output_count), work_cell+Vector3i.UP,
		ItemQuality.stamp(String(recipe.output), output_material_id, agent))
	# A batch left on its workshop is not made yet: taking it down is (CraftingManager).
	if is_instance_valid(agent) and not is_batch(): agent.note_deed("made", {"thing": String(recipe.output)})
	# A crafting career earns one experience a batch (doc 293): the Carpenter, the Stonemason and the Blacksmith.
	if is_instance_valid(agent) and DwarfAssets.earns_by(agent.profession, "CRAFT"):
		var before := ItemQuality.work_of(agent)
		agent.profession_experience[agent.profession] = maxi(0, int(agent.profession_experience.get(agent.profession, 0))) + 1
		# A level can raise the tier of the crafter's work, which Events tells: the cue to make
		# its goods again (doc 44, "Quality"). No line for each piece.
		var after := ItemQuality.work_of(agent)
		if after != before and not ItemQuality.trade_goods(agent.profession).is_empty():
			var options := {"dwarves": [agent.dwarf_id]}
			var definition := DwarfAssets.profession_definition(agent.profession)
			if definition.has("icon"): options.picture = String(definition.icon)
			EventLog.post("colony", "work_better", {"name": agent.dwarf_name, "quality": after}, options)
	if not maintain: quantity -= 1
	progress = 0.0
	item = null # consumed with the batch
	carried.clear()
	cancel_fetch(dwarf_id)

func serialize() -> Dictionary:
	var data := {"id":id,"recipe":String(recipe.id), "quantity":quantity,
		"maintain":maintain, "paused":paused, "progress":progress,
		"allowed_ingredients":allowed_ingredients.duplicate()}
	# Goods beside the bench, in staging order, then the Worker's ingredients if
	# they hold them there: they land at their feet on load (DwarfDirector).
	var goods: Array = []
	for index in range(staged_items.size()):
		if is_instance_valid(staged_items[index]):
			goods.append({"item":manager.items.item_key_of(staged_items[index]), "cell":SaveManager.pack_v3i(staged_cells[index])})
	var agent = TaskManager.get_agent(worker_id) if worker_id >= 0 else null
	if is_instance_valid(agent) and _beside_bench(agent.current_cell()):
		for node: Node3D in carried:
			if is_instance_valid(node): goods.append({"item":manager.items.item_key_of(node), "cell":SaveManager.pack_v3i(agent.current_cell())})
	if not goods.is_empty() and bench_id >= 0:
		data["bench"] = bench_id
		data["staged"] = goods
	return data

func work_waiting_reason() -> String:
	return manager.waiting_reason(self,manager.stock_snapshot())

## Whether this dwarf may take the order by the quality of its work: a good that carries quality
## is made by the best of its trade (doc 31, "The best crafter").
func takes_crafter(agent: DwarfAgent) -> bool:
	return manager.makes_best(recipe, agent)
