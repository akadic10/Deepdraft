extends RefCounted

## Fed fires (FedFire): the fires that burn what workers bring them, of two kinds. Light, heat
## and crackle follow the lit state; stools face a fire lit or cold. The burning piece is saved on
## the installed piece; the jobs are not, and are posted again after a load. Owned by
## FurniturePlacementController.
##
## Nightly fires (doc 279). A campfire or fire stone holds no wood of its own. At dusk
## each cold one posts a job to bring a log and light it; it burns until dawn, and
## then its log is gone.
## A fire in a sealed room is lit only while the room is below Comfortable without it
## (owner, 2026-10-29): a warm room keeps its log and does not overheat. Room changes
## re-check, so a second fire stone stands down once the first has warmed the room.
## Bedtime fires (owner, 2026-10-30): a tired dwarf whose bed is in a cold room lights
## that room's fire before bed, by day too, through this same job. By day a fire then
## burns while someone sleeps in its room, going out at dawn or when the last one wakes.
##
## Kept fires (doc 34, "The hearth"; owner, 2026-11-24). A hearth keeps its own fuel: the piece
## that burns and those waiting beside it, `holds` in all. While it has room a job brings one
## more, by day too. A piece burns for its fuel's hours by the game clock, then the next one
## waiting takes over. Its room rule is the nightly fire's: it burns while its sealed room is
## below Comfortable without it, and always outside one; in a room warm enough its fuel waits,
## though a piece once lit burns out. A fuel marked by_choice (coal) burns only where the player
## has switched it on, and is then brought before the others while the colony has any. The clock
## at which the burning piece is spent, the waiting pieces and the switch are saved too.

const FireSource = preload("res://scripts/components/FireLightingComponent.gd")
const Lighting = preload("res://scripts/components/FurnitureLighting.gd")
const FedFire = preload("res://scripts/components/FedFire.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const LOG_NODE := "FireLog"
const WAITING_NODE := "FireFuel"   # a kept fire's waiting pieces, under one node
const ROOMS_WAIT_MSEC := 10000     # the longest a loaded kept fire waits for its rooms; they take a second or two

var controller: Node
var work := preload("res://scripts/components/WorkSourceTable.gd").new() # installed id -> light job
var night := false
var dirty := true            # a load resyncs every fire against the clock
var leases_dirty := false    # a job ended without lighting: post it again
var restoring := false       # the owner is rebuilding saved pieces; their log comes from the save
var woke := false            # a dwarf woke: by day, fires nobody sleeps by go out
var _reloaded := false       # saved pieces came back: the next re-check reads the restored clock
var _fuel_keys: Dictionary = {} # fuel tag -> item keys
var _bedtime: Dictionary = {}   # installed id -> the tired dwarf lighting it before bed
var _kept: Dictionary = {}      # installed id -> a kept fire's piece
var _kept_dirty := false        # kept fires look again at their rooms, their fuel and their jobs
var _await_rooms := false       # a load: kept fires wait for the rooms' first rebuild
var _await_rooms_until := 0     # the real time (msec) at which they stop waiting for it


func _init(owner: Node) -> void:
	controller = owner
	night = WorldClock.is_night()
	work.on_gone = func(_id: Variant, _task: Task) -> void: leases_dirty = true


## Whether a piece's fire burns: a fed fire while it has its burning piece; a workshop whose fire is
## its batch's (the basic smelter, doc 300) while that batch shows unfinished; any other (a torch) always.
static func burning(piece: InstalledFurnitureComponent) -> bool:
	if piece.def.has("batch_model"): return piece.batch_showing()
	return not FedFire.applies(piece.def) or not piece.fire_log.is_empty()


## Every frame: follow dusk and dawn, and repost jobs after supply or task changes.
## Lit fires go out only at dawn or when a sleeper wakes, never on a room or load
## re-check, which may come before a loaded save's rooms are rebuilt. A load restores
## the clock after the furniture, so its first re-check is no dawn either.
func tick() -> void:
	var now := WorldClock.is_night()
	if now != night or dirty or woke:
		var put_out := not _reloaded and not now and (night or woke)
		night = now
		dirty = false
		woke = false
		_reloaded = false
		_sync(put_out)
	_tend_kept()
	if leases_dirty:
		leases_dirty = false
		update_leases()


## Supply or a job changed: a kept fire's job follows the fuel the colony has now, and every
## job looks for its piece again.
func update_leases() -> void:
	for piece: InstalledFurnitureComponent in _kept.values(): _want_fuel(piece)
	var drops: Variant = controller.get_drop_manager()
	for key: Variant in work.keys():
		var source: FireSource = work.get_source(key)
		if is_instance_valid(drops): source.drop_manager = drops
		source.update_lease()


## A new piece starts cold, and at night posts its job at once if its room needs it, so a
## save taken straight away already holds it. A restored piece waits for its saved log.
func installed(piece: InstalledFurnitureComponent) -> void:
	if not FedFire.applies(piece.def): return
	_show(piece, false)
	if FedFire.keeps_fuel(piece.def):
		# A kept fire asks for fuel at once; a restored one waits for its rooms, which a load
		# rebuilds after the furniture, so that a warm room's hearth is not lit on every load.
		_kept[piece.installed_id] = piece
		_kept_dirty = true
		if restoring:
			_await_rooms = true
			_await_rooms_until = Time.get_ticks_msec() + ROOMS_WAIT_MSEC
	elif restoring:
		dirty = true
		_reloaded = true
	elif WorldClock.is_night() and not piece.flagged_uninstall and needed(piece): _post(piece)


## Rooms were rebuilt or their temperatures moved: each cold fire checks its need again.
func rooms_changed() -> void:
	dirty = true
	_kept_dirty = true


## Whether a fire should burn now (a nightly fire: tonight): always outside a sealed room (the
## campfire's gathering light), and in a sealed room only while it is below Comfortable without
## this fire's own heat (what the room keeps of it past its doors). Fires are tended
## (owner, 2026-10-30): a cold one beside a fire already holding the room at the tended
## cap would add nothing, so it stays unlit.
func needed(piece: InstalledFurnitureComponent) -> bool:
	var cells: Array[Vector3i] = controller.room_cells(piece)
	if cells.is_empty(): return true
	var air := cells[0] + Vector3i.UP
	var room: Dictionary = RoomManager.get_room_at(air)
	if room.is_empty(): return true
	var units := int(piece.def.get("heat_source", {}).get("heat_units", 0))
	var without := float(room.temp_c)
	if not piece.fire_log.is_empty(): without -= RoomManager.heat_kept(air, units)
	elif RoomManager.heat_kept(air, units, false) < 0.05: return false
	return without < float(RoomManager.temperature_config.comfortable_min_c)


## The cold fire a dwarf going to sleep in `bed` lights first: one in the bed's sealed
## room that the room needs (owner, 2026-10-30). Null when there is none.
func bedroom_fire(bed: InstalledFurnitureComponent) -> InstalledFurnitureComponent:
	var room := RoomManager.get_room_id_at(bed.origin_cell + Vector3i.UP)
	if room < 0: return null
	for piece: InstalledFurnitureComponent in controller.get_installed_pieces():
		if piece.def.has("nightly_fire") and not piece.flagged_uninstall and piece.fire_log.is_empty() \
				and _room_of(piece) == room and needed(piece): return piece
	return null


## The fire's light job for the tired dwarf to take, posted now even by day. -1 when
## another worker already has it, there is no log, or the nearest log lies more than a short
## walk from the fire (`rest.bedtime_fire_walk`): the dwarf then just goes to bed, and a free
## worker brings the log at dusk as ever.
func bedtime_job(piece: InstalledFurnitureComponent, dwarf_id: int) -> int:
	var posted := not work.has(piece.installed_id)
	if posted: _post(piece)
	var source: FireSource = work.get_source(piece.installed_id)
	var task: Task = TaskManager.get_task(source.lease_id())
	var rest: Dictionary = TaskManager.get_config_section("rest")
	if task != null and (task.assigned_to == dwarf_id or (task.status == Task.Status.PENDING \
			and source.fuel_within_walk(float(rest.get("bedtime_fire_walk", 64)), int(rest.get("bedtime_fire_cells", 1500))))):
		_bedtime[piece.installed_id] = dwarf_id
		return task.id
	if posted and not night: work.retire(piece.installed_id, true)
	return -1


## The tired dwarf is done with the job, lit or not. By day nobody else takes it up.
func end_bedtime(piece: InstalledFurnitureComponent) -> void:
	_bedtime.erase(piece.installed_id)
	if not night and work.has(piece.installed_id): work.retire(piece.installed_id, true)


## A dwarf woke up: by day, a fire whose room has nobody left asleep goes out.
func dwarf_woke() -> void:
	woke = true


## Teardown: the burning piece is lost with the fire. A kept fire's waiting pieces fall where it stood.
func removed(piece: InstalledFurnitureComponent) -> void:
	if not FedFire.applies(piece.def): return
	_bedtime.erase(piece.installed_id)
	_kept.erase(piece.installed_id)
	if work.has(piece.installed_id): work.retire(piece.installed_id, true)
	var drops: Variant = controller.get_drop_manager()
	for fuel: Dictionary in piece.fire_fuel:
		if is_instance_valid(drops): drops.spawn_drop(String(fuel.item), 1, piece.origin_cell + Vector3i.UP, String(fuel.get("material_id", "")))
	piece.fire_fuel.clear()
	if not piece.fire_log.is_empty():
		piece.fire_log = ""
		RoomManager.set_fire_lit(controller.room_cells(piece), piece.def, false)


## What a save keeps of a piece's fire, added to its saved entry.
func save(piece: InstalledFurnitureComponent, entry: Dictionary) -> void:
	if not piece.fire_log.is_empty():
		entry["fire_log"] = piece.fire_log
		entry["fire_log_material"] = piece.fire_log_material
	if not FedFire.keeps_fuel(piece.def): return
	if not piece.fire_log.is_empty(): entry["fire_until"] = piece.fire_until
	if not piece.fire_fuel.is_empty(): entry["fire_fuel"] = piece.fire_fuel.duplicate(true)
	if piece.fire_choice: entry["fire_choice"] = true


## A saved entry's fire, back on its piece. The clock is restored after the furniture, so a kept
## fire's burning piece keeps the clock it was saved with.
func restore(piece: InstalledFurnitureComponent, saved: Dictionary) -> void:
	if not FedFire.applies(piece.def): return
	if FedFire.keeps_fuel(piece.def):
		piece.fire_choice = bool(saved.get("fire_choice", false))
		for fuel: Dictionary in saved.get("fire_fuel", []):
			piece.fire_fuel.append({"item": String(fuel.item), "material_id": String(fuel.get("material_id", ""))})
		_show(piece, false)
	var log_key := String(saved.get("fire_log", ""))
	if log_key.is_empty(): return
	light(piece, log_key, String(saved.get("fire_log_material", "")))
	if FedFire.keeps_fuel(piece.def): piece.fire_until = float(saved.get("fire_until", piece.fire_until))


## Lights a cold fire with one piece of fuel. A nightly fire's job is done with it; a kept fire's
## piece burns for its hours from now.
func light(piece: InstalledFurnitureComponent, log_key: String, material_id: String) -> void:
	var kept := FedFire.keeps_fuel(piece.def)
	if not kept:
		if work.has(piece.installed_id): work.retire(piece.installed_id, true)
		_bedtime.erase(piece.installed_id)
	if not piece.fire_log.is_empty(): return
	piece.fire_log = log_key
	piece.fire_log_material = material_id
	if kept: piece.fire_until = WorldClock.elapsed_days() + _hours_of(piece.def.kept_fire, log_key) / float(WorldClock.hours_per_day())
	_show(piece, true)
	RoomManager.set_fire_lit(controller.room_cells(piece), piece.def, true)


## A piece of fuel set in a kept fire: it is lit at once where the room needs the fire and
## nothing burns, else it waits its turn.
func feed(piece: InstalledFurnitureComponent, item_key: String, material_id: String) -> void:
	piece.fire_fuel.append({"item": item_key, "material_id": material_id})
	_show(piece, not piece.fire_log.is_empty())
	_tend(piece, WorldClock.elapsed_days())


## The player lets a kept fire burn its fuel by choice (coal), or no longer. Pieces already
## beside the fire burn in their turn either way.
func set_choice(piece: InstalledFurnitureComponent, allowed: bool) -> void:
	if piece.fire_choice == allowed: return
	piece.fire_choice = allowed
	_want_fuel(piece)


## The furniture window's button for that choice; {} for a fire without one.
func choice_action(piece: InstalledFurnitureComponent) -> Dictionary:
	var fire: Dictionary = piece.def.get("kept_fire", {})
	if piece.flagged_uninstall or not _has_choice(fire): return {}
	return {"id": "fire_choice", "text": Wording.of(fire.get("lines", {}), "choice_refuse" if piece.fire_choice else "choice_allow")}


func extinguish(piece: InstalledFurnitureComponent) -> void:
	if piece.fire_log.is_empty(): return
	piece.fire_log = ""
	piece.fire_log_material = ""
	_show(piece, false)
	RoomManager.set_fire_lit(controller.room_cells(piece), piece.def, false)


## The compact panel's line and the window's Fire row for one fed fire.
func status(piece: InstalledFurnitureComponent) -> Dictionary:
	if FedFire.keeps_fuel(piece.def): return _kept_status(piece)
	if not piece.fire_log.is_empty():
		var drops: Variant = controller.get_drop_manager()
		var log_name := String(drops.get_item_def(piece.fire_log).get("display_name", "")) if is_instance_valid(drops) else ""
		return {"text": "Burning until dawn" if night else "Burning while a dwarf sleeps here", "tone": "fine", "log": log_name}
	if not piece.flagged_uninstall and not needed(piece):
		return {"text": "Unlit · the room is warm enough" if _room_warm(piece) else "Unlit · another fire already heats the room", "tone": "fine"}
	var source: FireSource = work.get_source(piece.installed_id)
	var task: Task = TaskManager.get_task(source.lease_id()) if source != null else null
	if task != null and task.assigned_to >= 0:
		return {"text": "A worker is bringing a log", "tone": "fine"}
	if not night or piece.flagged_uninstall:
		return {"text": "Cold · lit at dusk or at bedtime" if _room_of(piece) >= 0 else "Cold · lit at dusk", "tone": "waiting"}
	if source != null and source.item_available():
		return {"text": "Waiting for a worker to light it", "tone": "waiting"}
	return {"text": "No log to light it", "tone": "blocked"}


## A kept fire's line (doc 34, "The hearth"): its state's code, the words for it from the piece's
## own lines, and the window's rows. {count} is the hours or whole days its fuel lasts.
func _kept_status(piece: InstalledFurnitureComponent) -> Dictionary:
	var fire: Dictionary = piece.def.kept_fire
	var lines: Dictionary = fire.get("lines", {})
	var rows: Array = [["Fuel", Wording.of(lines, "held", {"count": _held(piece), "holds": int(fire.get("holds", 1))})]]
	if _has_choice(fire): rows.append(["Burns", Wording.of(lines, "choice_on" if piece.fire_choice else "choice_off")])
	var code := "kindling"
	var tone := "fine"
	var fields := {}
	var burning_piece := ""
	if not piece.fire_log.is_empty():
		var day := float(WorldClock.hours_per_day())
		var piece_hours := maxf(0.0, (piece.fire_until - WorldClock.elapsed_days()) * day)
		var hours := piece_hours
		for fuel: Dictionary in piece.fire_fuel: hours += _hours_of(fire, String(fuel.item))
		code = "burning_days" if hours >= 2.0 * day else "burning_hours"
		fields = {"count": floori(hours / day) if code == "burning_days" else maxi(1, ceili(hours))}
		burning_piece = Wording.of(lines, "piece", {"name": String(ContentRegistry.items.get(piece.fire_log, {}).get("display_name", "")), "count": maxi(1, ceili(piece_hours))})
	elif piece.flagged_uninstall:
		code = "cold"
		tone = "waiting"
	elif not needed(piece):
		code = "banked" if _room_warm(piece) else "banked_other"
	elif piece.fire_fuel.is_empty():
		var source: FireSource = work.get_source(piece.installed_id)
		if source != null and _on_the_way(source): code = "out_bringing"
		elif source != null and source.item_available():
			code = "out_waiting"
			tone = "waiting"
		else:
			code = "out_none_choice" if piece.fire_choice and _has_choice(fire) else "out_none"
			tone = "blocked"
	return {"code": code, "text": Wording.of(lines, code, fields), "tone": tone, "log": burning_piece, "rows": rows, "panel_line": true}


## Whether the fire's sealed room is Comfortable or warmer as it is.
func _room_warm(piece: InstalledFurnitureComponent) -> bool:
	var room: Dictionary = RoomManager.get_room_at(controller.room_cells(piece)[0] + Vector3i.UP)
	return not room.is_empty() and float(room.temp_c) >= float(RoomManager.temperature_config.comfortable_min_c)


# ── Kept fires ────────────────────────────────────────────────────────────────

## Every frame the clock is read for a piece burnt out, which is cheap. Rooms, waiting fuel and
## jobs are looked at again only after something changed.
func _tend_kept() -> void:
	if _kept.is_empty(): return
	if _await_rooms:
		# Streaming chunks can keep the rooms rebuilding; past the wait a hearth is tended anyway.
		if RoomManager.is_updating() and Time.get_ticks_msec() < _await_rooms_until: return
		_await_rooms = false
		_kept_dirty = true
	var all := _kept_dirty
	_kept_dirty = false
	var days := WorldClock.elapsed_days()
	for piece: InstalledFurnitureComponent in _kept.values():
		if all or (not piece.fire_log.is_empty() and days >= piece.fire_until): _tend(piece, days)


## One kept fire brought to where it should be at the clock `days`: a spent piece gone and the
## next one burning on from it while the room needs the fire, a cold fire lit from its waiting
## fuel, and a job to bring a piece while it has room.
func _tend(piece: InstalledFurnitureComponent, days: float) -> void:
	while not piece.fire_log.is_empty() and days >= piece.fire_until:
		if piece.fire_fuel.is_empty() or not needed(piece):
			extinguish(piece)
		else:
			_kindle(piece, piece.fire_until)
	if piece.fire_log.is_empty() and not piece.fire_fuel.is_empty() and needed(piece):
		_kindle(piece, days)
		RoomManager.set_fire_lit(controller.room_cells(piece), piece.def, true)
	_want_fuel(piece)


## The next waiting piece starts to burn, from the clock `from`.
func _kindle(piece: InstalledFurnitureComponent, from: float) -> void:
	var next: Dictionary = piece.fire_fuel.pop_front()
	piece.fire_log = String(next.item)
	piece.fire_log_material = String(next.get("material_id", ""))
	piece.fire_until = from + _hours_of(piece.def.kept_fire, piece.fire_log) / float(WorldClock.hours_per_day())
	_show(piece, true)


## A kept fire's job: one more piece while it has room, of the fuel it is to burn now. A worker
## on the way keeps the piece it carries (Hard Rule 12); a job nobody has taken follows the fuel.
func _want_fuel(piece: InstalledFurnitureComponent) -> void:
	var id := piece.installed_id
	var wanted := not piece.flagged_uninstall and _held(piece) < int(piece.def.kept_fire.get("holds", 1))
	var keys: Array[String] = []
	if wanted: keys = _fuel_for(piece)
	if work.has(id):
		var source: FireSource = work.get_source(id)
		if wanted and (source.fuel_keys == keys or _on_the_way(source)): return
		work.retire(id, true)
	if wanted and not keys.is_empty(): _post(piece, keys)


## What workers bring a kept fire now: its fuel by choice (coal), where the player has switched
## it on and the colony has any or its job already holds one, else its other fuels.
func _fuel_for(piece: InstalledFurnitureComponent) -> Array[String]:
	var plain: Array[String] = []
	var chosen: Array[String] = []
	for fuel: Dictionary in piece.def.kept_fire.get("fuels", []):
		if not bool(fuel.get("by_choice", false)): plain.append_array(_keys_of(fuel))
		elif piece.fire_choice: chosen.append_array(_keys_of(fuel))
	if chosen.is_empty(): return plain
	var source: FireSource = work.get_source(piece.installed_id)
	if source != null and source.has_committed_item() and source.item_key in chosen: return chosen
	var drops: Variant = controller.get_drop_manager()
	for key: String in chosen:
		if StockpileManager.get_available_total(key) > 0: return chosen
		if is_instance_valid(drops) and drops.nearest_loose_of_key(key, piece.origin_cell) != null: return chosen
	return plain


## The pieces a kept fire holds: the burning one and those waiting.
func _held(piece: InstalledFurnitureComponent) -> int:
	return piece.fire_fuel.size() + (0 if piece.fire_log.is_empty() else 1)


func _has_choice(fire: Dictionary) -> bool:
	return fire.get("fuels", []).any(func(fuel: Dictionary) -> bool: return bool(fuel.get("by_choice", false)))


## The goods one of a kept fire's fuels takes: its one item, or every item of its tag.
func _keys_of(fuel: Dictionary) -> Array[String]:
	if not fuel.has("item"): return _keys_for(String(fuel.get("tag", "timber")))
	var one: Array[String] = [String(fuel.item)]
	return one


## The game hours a piece of `item_key` burns in a kept fire.
func _hours_of(fire: Dictionary, item_key: String) -> float:
	for fuel: Dictionary in fire.get("fuels", []):
		if item_key in _keys_of(fuel): return float(fuel.get("hours", 0.0))
	return 0.0


func _on_the_way(source: FireSource) -> bool:
	var task: Task = TaskManager.get_task(source.lease_id())
	return task != null and task.assigned_to >= 0


# ── Nightly fires ─────────────────────────────────────────────────────────────

## By day only a bedtime job stays posted. `put_out` (dawn, or a sleeper woke) puts out
## each lit fire with nobody asleep in its room.
func _sync(put_out: bool) -> void:
	for piece: InstalledFurnitureComponent in controller.get_installed_pieces():
		if not piece.def.has("nightly_fire"): continue
		if not night:
			if work.has(piece.installed_id) and not _bedtime.has(piece.installed_id): work.retire(piece.installed_id, true)
			if put_out and not piece.fire_log.is_empty() and not _slept_in(piece): extinguish(piece)
		elif piece.fire_log.is_empty() and not piece.flagged_uninstall:
			# A worker already on the way drops the log intact (Hard Rule 12).
			if not needed(piece):
				if work.has(piece.installed_id): work.retire(piece.installed_id, true)
			elif not work.has(piece.installed_id): _post(piece)


# ── Shared ────────────────────────────────────────────────────────────────────

## Posts the job that brings one piece of fuel: a nightly fire's log, to light it; or one of
## `keys` for a kept fire, to burn in its turn.
func _post(piece: InstalledFurnitureComponent, keys: Array[String] = []) -> void:
	var fire := FedFire.of(piece.def)
	var source := FireSource.new()
	source.setup(piece.installed_id, piece.furniture_key, piece.def, piece.origin_cell, piece.yaw_steps)
	source.ghost_id = -1 # identity is the installed fire's, not a placement's
	source.installed_id = piece.installed_id
	source.front_stands = String(fire.get("light_from", "")) == "front"
	source.keeps_fuel = FedFire.keeps_fuel(piece.def)
	source.fuel_keys = keys if source.keeps_fuel else _keys_for(String(fire.get("fuel_tag", "timber")))
	if not source.fuel_keys.is_empty(): source.item_key = source.fuel_keys[0] # not the packed fire's own item
	source.log_contact = _log_transform(piece).origin
	var drops: Variant = controller.get_drop_manager()
	if is_instance_valid(drops): source.drop_manager = drops
	source.light_callback = func(lit: FireSource) -> void:
		var fire_piece: InstalledFurnitureComponent = controller.get_installed(lit.installed_id)
		# The worker's own completion resolves the lease, so the job is retired as it stands.
		work.retire(lit.installed_id, false)
		if fire_piece == null: return
		if lit.keeps_fuel: feed(fire_piece, lit.delivered_key, lit.material_id)
		else: light(fire_piece, lit.delivered_key, lit.material_id)
	source.can_light_callback = func(lit: FireSource) -> bool:
		var fire_piece: InstalledFurnitureComponent = controller.get_installed(lit.installed_id)
		if fire_piece == null or fire_piece.flagged_uninstall: return false
		if lit.keeps_fuel: return _held(fire_piece) < int(fire_piece.def.kept_fire.get("holds", 1))
		return (night or _bedtime.has(lit.installed_id)) and fire_piece.fire_log.is_empty() and needed(fire_piece)
	work.add(piece.installed_id, source)
	source.update_lease()


## The sealed room a fire stands in, or -1.
func _room_of(piece: InstalledFurnitureComponent) -> int:
	var cells: Array[Vector3i] = controller.room_cells(piece)
	return RoomManager.get_room_id_at(cells[0] + Vector3i.UP) if not cells.is_empty() else -1


## Someone asleep, or tired enough to sleep, in the fire's room keeps it burning by day.
func _slept_in(piece: InstalledFurnitureComponent) -> bool:
	var room := _room_of(piece)
	if room < 0: return false
	for agent: DwarfAgent in TaskManager.get_agents():
		if (agent.is_sleeping() or agent.sleep <= DwarfAgent.SLEEP_THRESHOLD) \
				and RoomManager.get_room_id_at(agent.current_cell() + Vector3i.UP) == room: return true
	return false


## Light, flame and the burning piece together, and a kept fire's waiting pieces beside the
## fire, lit or cold. Each piece is the delivered good's own model.
func _show(piece: InstalledFurnitureComponent, lit: bool) -> void:
	if not is_instance_valid(piece.node): return
	Lighting.set_lit(piece.node, piece.def, lit)
	for part: String in [LOG_NODE, WAITING_NODE]:
		var old := piece.node.get_node_or_null(part)
		if old != null:
			piece.node.remove_child(old)
			old.queue_free()
	var drops: Variant = controller.get_drop_manager()
	if not is_instance_valid(drops): return
	var log_node: Node3D = drops.create_item_visual(piece.fire_log, 1, "", piece.fire_log_material) if lit else null
	if log_node != null:
		log_node.name = LOG_NODE
		piece.node.add_child(log_node)
		log_node.global_transform = _log_transform(piece)
	if piece.fire_fuel.is_empty(): return
	var fire := FedFire.of(piece.def)
	var spots: Array = fire.get("waiting", [])
	var waiting := Node3D.new()
	waiting.name = WAITING_NODE
	piece.node.add_child(waiting)
	var size := float(fire.get("waiting_scale", 1.0))
	var tops: Array[float] = []   # how high each placed piece reaches, for one that rests on it
	for index in mini(piece.fire_fuel.size(), spots.size()):
		var fuel: Dictionary = piece.fire_fuel[index]
		var fuel_node: Node3D = drops.create_item_visual(String(fuel.item), 1, "", String(fuel.get("material_id", "")))
		var spot: Array = spots[index]
		var height := float(spot[1])
		# A piece drawn on another (a fifth number: that one's place) rests on whatever lies there:
		# a log on a coal sits lower than a log on a log.
		if spot.size() > 4 and int(spot[4]) < tops.size(): height = tops[int(spot[4])]
		tops.append(height)
		if fuel_node == null: continue
		waiting.add_child(fuel_node)
		fuel_node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(spot[3]))).scaled(Vector3.ONE * size), Vector3(float(spot[0]), height, float(spot[2])))
		tops[index] = height + _model_height(fuel_node) * size


## How high a good's model stands above its own origin, before any scaling.
func _model_height(model: Node3D) -> float:
	var top := 0.0
	var inverse := model.global_transform.affine_inverse()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		top = maxf(top, ((inverse * mesh.global_transform) * mesh.get_aabb()).end.y)
	return top


func _log_transform(piece: InstalledFurnitureComponent) -> Transform3D:
	var fire := FedFire.of(piece.def)
	var at: Array = fire.get("log_position", [0, 0, 0])
	var local := Transform3D(Basis(Vector3.UP, deg_to_rad(float(fire.get("log_yaw_degrees", 0.0)))).scaled(Vector3.ONE * float(fire.get("log_scale", 1.0))),
		Vector3(float(at[0]), float(at[1]), float(at[2])))
	if is_instance_valid(piece.node): return piece.node.global_transform * local
	var root := Transform3D(Basis(Vector3.UP, float(piece.yaw_steps) * PI * 0.5),
		preload("res://scripts/components/FurniturePlacementRules.gd").world_pos(piece.def, piece.origin_cell, piece.yaw_steps))
	return root * local


func _keys_for(tag: String) -> Array[String]:
	if not _fuel_keys.has(tag):
		var keys: Array[String] = []
		for key: String in ContentRegistry.items:
			if tag in ContentRegistry.items[key].get("material_tags", []): keys.append(key)
		keys.sort()
		_fuel_keys[tag] = keys
	return _fuel_keys[tag]
