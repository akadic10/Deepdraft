extends FurnitureGhostComponent

## Bring one piece of fuel to a fed fire (FedFire). For a nightly fire (doc 279) the fire's
## owner (FurnitureFires) adds this source at dusk and retires it once the fire is lit
## or at dawn; for a kept fire (the hearth, doc 34) whenever it has room for a piece.
## It is the placement fetch with any fuel as the item: the planner quotes every fuel
## key, and the delivered piece's key and make are kept so the fire shows the very
## piece it burns.

var installed_id := -1                  # the fire's installed id: the order's saved identity
var fuel_keys: Array[String] = []       # every good that may burn here now
var keeps_fuel := false                 # a kept fire: the piece may wait its turn beside the fire
var log_contact := Vector3.ZERO         # world point the log is set down on
var front_stands := false               # a hearth is fed through its opening (local +Z)
var light_callback: Callable = Callable()     # (source) -> the owner lights the fire
var can_light_callback: Callable = Callable() # (source) -> still cold, installed and night
var delivered_key := ""


func fetch_keys() -> Array[String]:
	return fuel_keys


func lease_id() -> int:
	return _lease_id


## A hearth's worker stands before the opening; any side when that is blocked.
func work_stands(from: Vector3i) -> Array[Vector3i]:
	var stands := super.work_stands(from)
	var front := _front(stands)
	return front if not front.is_empty() else stands


func nearest_stand_target(dwarf_cell: Vector3i) -> Vector3i:
	var front := _front(work_stands(dwarf_cell))
	if front.is_empty():
		return super.nearest_stand_target(dwarf_cell)
	var best := front[0]
	for stand: Vector3i in front:
		if (stand - dwarf_cell).length_squared() < (best - dwarf_cell).length_squared(): best = stand
	return best


func display_name() -> String:
	return ("Bring fuel to the %s" if keeps_fuel else "Light the %s") % String(def.get("display_name", "fire")).to_lower()


func work_waiting_reason() -> String:
	return "Waiting for fuel" if keeps_fuel else "Waiting for a log"


## Any log, loose or stored. The claim keeps the nearest loose one from haulers.
func item_available() -> bool:
	if _claim_valid():
		return true
	for key: String in fuel_keys:
		if StockpileManager.get_available_total(key) > 0:
			return true
		if is_instance_valid(drop_manager) and drop_manager.nearest_loose_of_key(key, origin_cell) != null:
			return true
	return false


## Posts the one FETCH_BUILD lease. Unlike a placement it never redirects a
## storage haul: a hauler keeps its whole load of logs.
func update_lease() -> void:
	if source_id < 0:
		return
	if not has_committed_item():
		item_key = _nearest_key()
	ensure_claim()
	if _lease_id < 0 and item_available():
		_lease_id = int(TaskManager.add_task(Task.Type.FETCH_BUILD, origin_cell, {"installed_id": installed_id}, source_id))


## The planner may quote a different wood than the soft claim; fetch that one. A job taken with no
## plan (a bedtime fire's goes straight to its dwarf) takes the nearer of a loose log and a stored one.
func reserve_fetch(dwarf_id: int, dwarf_cell: Vector3i) -> Dictionary:
	if not _preferred_fetch.is_empty():
		item_key = String(_preferred_fetch.get("material", {}).get("key", item_key))
	elif not _claim_valid():
		var fuel := _nearest_fuel(dwarf_cell)
		if not fuel.is_empty():
			item_key = String(fuel.key)
			_stored_first = fuel.has("source")
	var pull := super.reserve_fetch(dwarf_id, dwarf_cell)
	_stored_first = false
	return pull


## A fire keeps a loose log from the haulers only while no stored one lies nearer (doc 34, "Which
## log"). The claim used to go to the nearest loose log however far off it lay: with logs lying where
## trees were felled, 200 steps from stores full of them, every cold fire claimed one out there, the
## haulers could not bring those in, and a dwarf going to bed walked out for its fire's.
func ensure_claim() -> void:
	if _nearest_fuel(origin_cell).has("source"):
		if _fetches.is_empty() and _carried_by.is_empty(): release_claim()
		return
	super.ensure_claim()


## The piece of fuel nearest `from`, loose or stored, as the fetch planner quotes one: {} when there
## is none, else the quote, which has "source" for a stored piece.
func _nearest_fuel(from: Vector3i) -> Dictionary:
	if fuel_keys.is_empty(): return {}
	var far := Time.get_ticks_usec()+1000000   # each quote ends in one call; the bound is a guard
	var loose := {}
	var stored := {}
	if is_instance_valid(drop_manager):
		drop_manager.advance_material_quote(fuel_keys,from,loose,far,{},claim_owner_id(),"","",false)
	StockpileManager.advance_material_quote(fuel_keys,from,stored,far,{},claim_owner_id())
	var lying: Dictionary = loose.get("best",{})
	var kept: Dictionary = stored.get("best",{})
	if lying.is_empty() or (not kept.is_empty() and int(stored.distance) < int(loose.distance)): return kept
	return lying


## Whether the fuel this fire would burn lies a short walk from it: `blocks` or less on foot, not
## in a line, as a meal's seat is near by its walk (doc 34, "Bedtime fires"). A tired dwarf lights
## its fire only then. One search of `cells` cells at most; a way it does not find counts as far.
func fuel_within_walk(blocks: float, cells: int) -> bool:
	var fuel := _nearest_fuel(origin_cell)
	if fuel.is_empty(): return false
	var goals := {}
	for stand: Vector3i in StorageComponent.ground_access_cells(fuel.cell):
		if NavGrid.is_walkable(stand): goals[stand] = true
	var from := nearest_stand_target(fuel.cell)
	if goals.is_empty() or from.x < 0: return false
	if goals.has(from): return true
	var query := {}
	var result := NavGrid.ProbeResult.SEARCHING
	for slice in 2: # the first may end with the quick look back from the goal
		result = NavGrid.advance_reachability(query, from, goals.keys()[0], cells, 0, false, goals) as NavGrid.ProbeResult
		if result != NavGrid.ProbeResult.SEARCHING: break
	if result != NavGrid.ProbeResult.REACHABLE: return false
	var length := 0.0
	var previous := from
	for cell: Vector3i in query.path:
		length += Vector3(cell - previous).length()
		previous = cell
	return length <= blocks


func placement_contact(_from: Vector3) -> Vector3:
	return log_contact


func capture_item_properties(cargo: Node3D) -> void:
	super.capture_item_properties(cargo)
	delivered_key = String(cargo.get_meta("item_key", item_key))


func complete_build(_dwarf_id: int) -> void:
	if light_callback.is_valid():
		light_callback.call(self)


func can_complete_build() -> bool:
	return not can_light_callback.is_valid() or bool(can_light_callback.call(self))


## The stands just in front of the opening, when the fire is fed from the front.
func _front(stands: Array[Vector3i]) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	if not front_stands:
		return result
	var ahead: Vector3i = [Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(0, 0, -1), Vector3i(-1, 0, 0)][posmod(yaw_steps, 4)]
	var cells := footprint_cells()
	for cell: Vector3i in cells:
		if cell + ahead in stands and not cell + ahead in cells and not cell + ahead in result: result.append(cell + ahead)
	return result


## The nearest loose log's key, else any wood in storage, else the current key.
func _nearest_key() -> String:
	var fuel := _nearest_fuel(origin_cell)
	if fuel.has("source"): return String(fuel.key)
	var best := item_key if item_key in fuel_keys else (fuel_keys[0] if not fuel_keys.is_empty() else "")
	var distance := INF
	if is_instance_valid(drop_manager):
		for key: String in fuel_keys:
			var item: Node3D = drop_manager.nearest_loose_of_key(key, origin_cell)
			if item != null and item.global_position.distance_squared_to(Vector3(origin_cell)) < distance:
				best = key
				distance = item.global_position.distance_squared_to(Vector3(origin_cell))
	if distance == INF:
		for key: String in fuel_keys:
			if StockpileManager.get_available_total(key) > 0:
				return key
	return best
