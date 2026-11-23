extends RefCounted

## A personal appointment, not a colony job another dwarf can claim. The tool
## stays a real item: loose/reserved -> carried at contact -> equipped child.
## A promotion collects the tool of a new role. A swap (doc 318, "Tools find better hands") is
## the same appointment for the role the dwarf already has: between jobs it fetches a better
## tool of its own kind when one lies free, and sets the old one down as a spare. Either way the
## best free tool is taken before the nearest.
const Inventory = preload("res://scripts/components/ColonyInventory.gd")
const CarryPose = preload("res://scripts/components/DwarfCarryPose.gd")
var agent: DwarfAgent
var pending_role := ""
var message := ""
var equipped: Node3D
var item: Node3D
var stage := ""
var _items: ItemDropManager
var _loose := {}
var _stored := {}
var _excluded := {}
var _quote := {}
var _route := {}
var _elapsed := 0.0
var _lifted := false
var _origin := Transform3D.IDENTITY
var _yaw := 0.0
var _target_yaw := 0.0
var _swap_wait := 0.0   # game seconds until the dwarf looks again for a better tool

func _init(owner: DwarfAgent) -> void:
	agent = owner

func active() -> bool:
	return not pending_role.is_empty()

func tool_key() -> String:
	return String(equipped.get_meta("item_key", "")) if is_instance_valid(equipped) else ""

## The equipped tool's make: its wood, and its quality when it is not Standard (doc 318).
func tool_make() -> String:
	return CraftMaterials.of_item(equipped)

## Whether the appointment under way swaps the tool in hand for a better one of its kind, not
## a promotion: the role asked for is the one the dwarf has.
func swapping() -> bool:
	return active() and pending_role == agent.profession

## The best free tool of the dwarf's own kind when it is better made than the one in hand:
## {"make": its make}, or {} with none. Free is lying loose and unclaimed, or stored and not on
## its way out; a forbidden tool is not free. {} for a tool that carries no quality.
func better_free() -> Dictionary:
	var key := tool_key()
	if key.is_empty() or not ItemQuality.carries(key) or items() == null: return {}
	var found := {}
	var best := ItemQuality.step(ItemQuality.tier_of(tool_make()))
	for free: Dictionary in [_items.free_loose_makes(key), StockpileManager.available_materials(key)]:
		for make: String in free:
			var step := ItemQuality.step(ItemQuality.tier_of(make))
			if int(free[make]) > 0 and step > best:
				best = step
				found = {"make": make}
	return found

## The agent's clock for the swap, in game seconds.
func pass_time(seconds: float) -> void:
	_swap_wait = maxf(0.0, _swap_wait - seconds)

## Between jobs: sets out for a better tool of the dwarf's own kind when one lies free. It looks
## at most every `check_seconds` (quality.json), and waits `retry_seconds` after a fetch that
## failed. True once the fetch is under way, when the caller gives up its job.
func begin_swap_if_due() -> bool:
	if _swap_wait > 0.0 or active() or not is_instance_valid(equipped): return false
	_swap_wait = ItemQuality.swap_seconds("check")
	if not _unready().is_empty() or better_free().is_empty(): return false
	_begin(agent.profession, "Finding a better tool.")
	return true

func items() -> ItemDropManager:
	if not is_instance_valid(_items) and agent.is_inside_tree():
		_items = ItemDropManager.find(agent.get_tree())
	return _items

## Why a promotion to `role` can't start now, by kind: "sleeping", "ladder" (off solid ground),
## "tool" (no spare tool), or "" when it can. The career map words each kind.
func blocked_kind(role: String) -> String:
	var required := DwarfAssets.profession_tool(role)
	if required.is_empty(): return ""
	var unready := _unready()
	if not unready.is_empty(): return unready
	if items() == null or int(Inventory.snapshot(_items, null).get(required, {}).get("available", 0)) < 1: return "tool"
	return ""

## Why the dwarf cannot set out for a tool now: "sleeping", "ladder" (off solid ground), or "".
func _unready() -> String:
	if agent.is_sleeping(): return "sleeping"
	if agent.needs_ladder_exit() or agent._ladder_exiting: return "ladder"
	return ""

func blocked_reason(role: String) -> String:
	match blocked_kind(role):
		"sleeping": return "Let this dwarf wake before collecting a tool."
		"ladder": return "Let this dwarf reach solid ground first."
		"tool":
			if items() == null: return "No tools are available."
			var tool := DwarfAssets.profession_tool(role)
			return ("No spare %s. %s" % [String(_items.get_item_def(tool).get("display_name", "tool")).to_lower(), DwarfAssets.tool_source_text(tool)]).strip_edges()
	return ""

func request(role: String) -> bool:
	message = blocked_reason(role)
	if not message.is_empty(): return false
	_begin(role, "Finding the tool.")
	return true

## Starts the appointment for `role`'s tool: a promotion, or a swap when it is the dwarf's own.
func _begin(role: String, words: String) -> void:
	agent._release_for_assignment_change()
	cancel("", false)
	if agent._idle_behavior != null: agent._idle_behavior.cancel()
	agent.stop_walking()
	_clear_search()
	_excluded.clear()
	pending_role = role
	stage = "finding"
	message = words
	TaskManager.notify_dwarf_unavailable(agent.dwarf_id)

func tick(delta: float) -> void:
	if stage == "finding":
		_find_tool()
		return
	if not preload("res://scripts/components/ItemPermission.gd").allowed(item) or (not _lifted and not _items.reserved_by(item, agent.dwarf_id)):
		cancel("Promotion cancelled: the tool is no longer available.")
		return
	if stage == "walking":
		if agent._move_path.is_empty():
			cancel("Promotion cancelled: the route to the tool changed.")
			return
		agent._follow_path(delta * WorldClock.speed)
	elif stage == "pickup":
		if not _lifted and not agent.current_cell() in StorageComponent.ground_access_cells(_items.item_floor_cell(item)):
			cancel("Promotion cancelled: the tool moved out of reach.")
			return
		_pickup(delta * WorldClock.speed)

func _find_tool() -> void:
	if items() == null:
		cancel("Promotion cancelled: no tools are available.")
		return
	var deadline := Time.get_ticks_usec() + 2000
	var keys: Array[String] = [DwarfAssets.profession_tool(pending_role)]
	if _quote.is_empty():
		# The best free tool of its kind, and the nearest of that tier (doc 318, "Tools find better
		# hands"): a tier counts for more than any distance. One out of reach is left out, and the
		# next best is looked for.
		if not _items.advance_material_quote(keys, agent.current_cell(), _loose, deadline, _excluded, -1, "", "", true, 0.0, ItemQuality.BEST_FIRST): return
		if not StockpileManager.advance_material_quote(keys, agent.current_cell(), _stored, deadline, _excluded, -1, "", "", 0.0, ItemQuality.BEST_FIRST): return
		_quote = _loose.best
		if _quote.is_empty() or (not _stored.best.is_empty() and float(_stored.score) < float(_loose.score)):
			_quote = _stored.best
		# A swap is only for a better tool than the one in hand.
		if _quote.is_empty() or (swapping() and not _better(_quote)):
			cancel("Promotion cancelled: no unreserved, reachable tool. Make one or clear a path.")
			return
	var goals := {}
	for cell in StorageComponent.ground_access_cells(_quote.cell):
		if NavGrid.is_walkable(cell): goals[cell] = true
	var result: int = NavGrid.ProbeResult.UNREACHABLE
	if not goals.is_empty():
		result = NavGrid.advance_reachability(_route, agent.current_cell(), goals.keys()[0], 128, deadline, false, goals)
	if result == NavGrid.ProbeResult.SEARCHING: return
	if result == NavGrid.ProbeResult.UNREACHABLE:
		_excluded[_quote.cell] = true
		_clear_search()
		return
	if _quote.has("source"):
		item = StockpileManager.withdraw_material_quote(_quote, agent.dwarf_id)
	else:
		var candidate: Node3D = _quote.get("node")
		if is_instance_valid(candidate) and _items.item_key_of(candidate) == keys[0] and _items.quantity_of(candidate) == 1 \
				and _items.item_floor_cell(candidate) == _quote.cell and _items.reserve(candidate, agent.dwarf_id):
			item = candidate
	if not is_instance_valid(item):
		_clear_search() # Another appointment/hauler claimed this quote first.
		return
	stage = "walking"
	var tool_name := String(_items.get_item_def(keys[0]).get("display_name", "tool"))
	message = ItemQuality.fetching_line(CraftMaterials.product_name(tool_name, CraftMaterials.of_item(item))) if swapping() \
		else "Collecting %s before promotion." % tool_name
	# Reuse the checked route, rather than performing a second unbounded search.
	agent.start_route(_route.path)
	_clear_search()

func walk_finished(success: bool) -> void:
	if stage != "walking": return
	if not success or not is_instance_valid(item) or not agent.current_cell() in StorageComponent.ground_access_cells(_items.item_floor_cell(item)):
		cancel("Promotion cancelled: the route to the tool was interrupted.")
		return
	stage = "pickup"
	_elapsed = 0.0
	_origin = item.global_transform
	_yaw = agent.rotation.y
	var toward := item.global_position - agent.global_position
	_target_yaw = atan2(toward.x, toward.z)
	agent._reset_part_offsets()

func _pickup(delta: float) -> void:
	var duration := maxf(.05, float(TaskManager.get_config_section("hauling").get("pickup_time_seconds", .75)))
	_elapsed += delta
	var phase := minf(1.0, _elapsed / duration)
	agent.rotation.y = lerp_angle(_yaw, _target_yaw, smoothstep(0.0, .28, phase))
	if not _lifted and phase >= CarryPose.CONTACT_PHASE:
		var key := _items.take(item)
		if key.is_empty():
			cancel("Promotion cancelled: the tool could not be collected.")
			return
		agent.add_child(item)
		agent._carried_entries.append([item, key])
		_lifted = true
	agent._carry_pose.pickup(phase, item, agent.global_transform.affine_inverse() * _origin, agent._carried_entries, _lifted)
	if phase < 1.0: return
	var role := pending_role
	var swap := swapping()
	return_tool()   # the tool in hand is set down here, a spare for the next dwarf
	equipped = item
	equipped.set_meta("equipped", true)
	equipped.hide()
	agent._carried_entries = []
	agent._carry_pose.clear_items()
	item = null
	_lifted = false
	pending_role = ""
	stage = ""
	agent._reset_part_offsets()
	if swap:
		# The same trade with a better tool: no promotion, no news.
		message = ""
		_swap_wait = ItemQuality.swap_seconds("check")
	else:
		agent._complete_profession_change(role)
		message = "%s is now a %s." % [agent.dwarf_name, DwarfAssets.profession_definition(role).display_name]
	_items.loose_items_changed.emit()
	TaskManager.notify_dwarf_idle(agent.dwarf_id)

func cancel(reason := "Promotion cancelled.", resume := true) -> void:
	if not active(): return
	# A swap given up says nothing, and the dwarf waits a while before it looks again.
	var swap := swapping()
	if swap: _swap_wait = ItemQuality.swap_seconds("retry")
	pending_role = ""
	stage = "" # Clear before stop_walking emits its callback.
	if is_instance_valid(item) and is_instance_valid(items()):
		if _lifted:
			agent._drop_carried_at_feet()
		else:
			_items.unreserve(item, agent.dwarf_id)
	item = null
	_lifted = false
	_clear_search()
	_excluded.clear()
	agent.stop_walking()
	agent._reset_part_offsets()
	message = "" if swap else reason
	if resume and not agent.is_sleeping(): TaskManager.notify_dwarf_idle(agent.dwarf_id)

func return_tool() -> void:
	if not is_instance_valid(equipped): return
	equipped.remove_meta("equipped")
	items().drop_loose(equipped, agent.current_cell())
	equipped = null

## Whether a found tool is better made than the one in hand.
func _better(quote: Dictionary) -> bool:
	var make: String = String(quote.get("material_id", "")) if quote.has("source") else CraftMaterials.of_item(quote.get("node"))
	return ItemQuality.step(ItemQuality.tier_of(make)) > ItemQuality.step(ItemQuality.tier_of(tool_make()))

func _clear_search() -> void:
	_loose = {}
	_stored = {}
	_quote = {}
	_route = {}

func serialize() -> Dictionary:
	return {"tool": tool_key(), "pending_role": pending_role, "material_id": CraftMaterials.of_item(equipped)}

func restore(state: Dictionary) -> void:
	var key := String(state.get("tool", ""))
	if not key.is_empty() and items() != null:
		equipped = _items.spawn_reserved(key, agent.current_cell(), agent.dwarf_id, "", String(state.get("material_id", "")))
		if is_instance_valid(equipped):
			_items.take(equipped)
			agent.add_child(equipped)
			equipped.set_meta("equipped", true)
			equipped.hide()
	pending_role = String(state.get("pending_role", ""))
	if active():
		stage = "finding"
		message = "Finding the tool."

func release_reservation() -> void:
	# Scene teardown destroys owned children; never spawn/drop save copies here.
	if is_instance_valid(item) and is_instance_valid(_items) and not _lifted:
		_items.unreserve(item, agent.dwarf_id)
