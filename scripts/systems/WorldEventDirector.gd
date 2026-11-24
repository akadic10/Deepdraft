extends Node
## Calendar opportunities are independent of population and kills. Providers own
## entry routing and actors; this owner owns decisions, expiry and batch progress.
## A group finished arriving; `place` is inland where it heads (-1 cells when unknown).
signal arrival_finished(event_id: String, count: int, edge: String, place: Vector3i)
## An opportunity ended with nobody entering; `reason` is a code ("expired", "full", "no_corridor", a provider's).
signal arrival_missed(event_id: String, reason: String)

const GROUP := "world_events"
const PREPARATION_BUDGET_USEC := 2000
const DATA_PATH := "res://data/world_events/arrivals.json"
var config: Dictionary = {}
var initialized := false
var schedules: Dictionary = {}
var pressure: Dictionary = {}
var history: Array = []
var serial := 0

## The scene's director, or null (doc 13, "One job, one way").
static func find(tree: SceneTree) -> Node:
	return tree.get_first_node_in_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(SaveManager.OWNER_GROUP)
	config = preload("res://scripts/registries/JsonData.gd").read_dict(DATA_PATH)
	arrival_finished.connect(_announce)

func _process(delta: float) -> void:
	if SaveManager.is_loading(): return
	var arrivals_ready := false
	for event: Dictionary in config.events:
		var provider := _provider(event)
		if provider != null and provider.arrival_ready(): arrivals_ready = true
	if arrivals_ready: advance(delta,Time.get_ticks_usec()+PREPARATION_BUDGET_USEC)

func initialize_schedule() -> void:
	initialized = true
	for event: Dictionary in config.events:
		# Newly introduced event definitions get their own delayed first chance
		# after loading; existing decisions are preserved. An event whose provider cannot count
		# days yet has no schedule until it can (the newcomers wait for the founding).
		if schedules.has(event.id): continue
		var pace := _pace(event)
		if float(pace.base) < 0.0: continue
		schedules[event.id] = {"next": _draw(event, float(pace.base), float(pace.scale), 0), "active": {}, "draws": 1}

## How an event counts its days, the provider's say: {"base": the elapsed_days() its first wait is
## counted from, or -1 when it cannot count yet; "scale": 1 for the usual wait, under 1 for a shorter one}.
## An event with no provider counts from now.
func _pace(event: Dictionary) -> Dictionary:
	var provider := _provider(event)
	return provider.arrival_pace(event) if provider != null else {"base": WorldClock.elapsed_days(), "scale": 1.0}

## The event's next opportunity: its date, group size, chance roll and route seed. Each event
## draws from a stream of its own, seeded by the world, the event and how many draws it has made,
## so scheduling one event (the newcomers wait for a founding the player chooses the moment of) never changes another's draws.
func _draw(event: Dictionary, base: float, scale: float, draw: int) -> Dictionary:
	serial += 1
	var random := RandomNumberGenerator.new()
	random.seed = _stream_seed(String(event.id), draw)
	var span: Array = event.first_days if draw == 0 and event.has("first_days") else event.interval_days
	return {"id": "%s:%d:%d" % [event.id, WorldGenerator.world_seed, serial],
		"due": base + random.randf_range(float(span[0]), float(span[1])) * scale,
		"count": random.randi_range(int(event.group_size[0]), int(event.group_size[1])),
		"roll": random.randf(), "seed": str(random.randi())}

func _stream_seed(event_id: String, draw: int) -> int:
	var mixed := (int(WorldGenerator.world_seed) + int(config.salt)) * 2654435761 + event_id.hash() * 40503 + (draw + 1) * 83492791
	mixed ^= (mixed >> 13)
	mixed *= 1274126177
	mixed ^= (mixed >> 16)
	return mixed

func advance(delta: float, deadline_usec: int = 0) -> void:
	if SaveManager.is_loading(): return
	initialize_schedule()
	if WorldClock.paused or WorldClock.speed <= 0: return
	var now := WorldClock.elapsed_days()
	for event: Dictionary in config.events:
		if not schedules.has(event.id): continue
		var state: Dictionary = schedules[event.id]
		if now >= float(state.next.due):
			# Consume once, schedule from now, and discard missed opportunities.
			# A long clock jump never creates a backlog or a burst of arrivals.
			var plan: Dictionary = state.next
			state.next = _draw(event, now, float(_pace(event).scale), int(state.draws))
			state.draws = int(state.draws) + 1
			if not state.active.is_empty(): _finish(event, state, "expired")
			if now > float(plan.due) + float(event.expiry_days):
				_record(plan.id, "missed", 0)
			elif float(plan.roll) >= float(event.season_chance.get(WorldClock.season, 0)):
				_record(plan.id, "season", 0)
			else:
				state.active = plan.duplicate(true)
				state.active.merge({"attempt": 0, "issued": 0, "wait": 0.0, "route": [], "edge": ""})
		var active: Dictionary = state.active
		if active.is_empty(): continue
		if now > float(active.due) + float(event.expiry_days):
			_finish(event, state, "expired")
			continue
		var provider := _provider(event)
		if provider == null or not provider.arrival_ready(): continue
		if active.route.is_empty():
			if deadline_usec>0 and Time.get_ticks_usec()>=deadline_usec: continue
			var result: Dictionary = provider.prepare_arrival(event, active, self, deadline_usec)
			if result.get("status", "retry")=="pending": continue
			active.attempt = int(active.attempt) + 1
			if result.get("status", "retry") == "blocked":
				_finish(event, state, String(result.get("reason", "blocked")))
				continue
			if result.get("status", "retry") == "ready": active.merge(result, true)
			elif int(active.attempt) >= int(event.entry_attempts):
				_finish(event, state, "no_corridor")
				continue
			else: continue # At most one bounded candidate search per frame.
		active.wait = maxf(0, float(active.wait) - delta * WorldClock.speed)
		if float(active.wait) > 0: continue
		var outcome: String = provider.spawn_arrival_member(event, active, self)
		if outcome == "spawned":
			active.issued = int(active.issued) + 1
			active.wait = float(event.member_seconds)
			if int(active.issued) >= int(active.count): _finish(event, state, "arrived")
		elif outcome != "wait": _finish(event, state, outcome)
		else: active.wait = float(event.member_seconds)

func _provider(event: Dictionary) -> Node:
	for provider in get_tree().get_nodes_in_group("arrival_provider"):
		if provider.arrival_provider_key() == event.provider: return provider
	return null

func _finish(event: Dictionary, state: Dictionary, reason: String) -> void:
	var provider:=_provider(event)
	if provider!=null and provider.has_method("cancel_arrival_preparation"): provider.cancel_arrival_preparation(event.id)
	var active: Dictionary = state.active
	_record(active.id, reason, int(active.issued))
	state.active = {}
	if int(active.issued) <= 0:
		arrival_missed.emit(event.id, reason)
		return
	var place := Vector3i(-1, -1, -1)
	if not active.route.is_empty():
		var inland: Array = active.route.back()
		place = Vector3i(int(inland[0]), int(inland[1]), int(inland[2]))
	arrival_finished.emit(event.id, int(active.issued), String(active.edge), place)

func _record(id: String, reason: String, count: int) -> void:
	history.append({"id": id, "result": reason, "count": count, "day": WorldClock.elapsed_days()})
	if history.size() > 12: history.pop_front()

## Arrivals land in the colony's event log (doc 23) with the species' picture, and
## Locate goes inland where the group heads. An event with `announces` false words its own
## arrivals (the newcomers: each dwarf is named, and Locate follows them).
func _announce(event_id: String, count: int, edge: String, place: Vector3i) -> void:
	for event: Dictionary in config.events:
		if event.id != event_id: continue
		if not bool(event.get("announces", true)): return
		var options := {"picture": String(event.picture)}
		if place.x >= 0: options.place = place
		EventLog.post("arrival", "arrived", {"count": count, "event": event_id, "edge": edge}, options)
		return

## What Events calls an arrival's animals, one and several ({one, other}: "wolf", "wolves");
## {} for an arrival the game does not have.
func arrival_names(event_id: String) -> Dictionary:
	for event: Dictionary in config.events:
		if event.id == event_id: return {"one": String(event.singular_name), "other": String(event.plural_name)}
	return {}

## An event's definition (arrivals.json), {} for one the game does not have.
func event_definition(event_id: String) -> Dictionary:
	for event: Dictionary in config.events:
		if event.id == event_id: return event
	return {}

## Days until the event's next opportunity, or -1 while none is scheduled (the newcomers before the founding).
func days_until_next(event_id: String) -> float:
	if not schedules.has(event_id): return -1.0
	return maxf(0.0, float(schedules[event_id].next.due) - WorldClock.elapsed_days())

## Whether an opportunity of the event is open: its group is being made ready, or is entering.
func is_open(event_id: String) -> bool:
	return schedules.has(event_id) and not schedules[event_id].active.is_empty()

func record_player_hunt(at: Vector3i) -> void:
	# Only the wildlife owner's successful player_hunt removal calls this hook.
	# Predation does not count. No schedule, count, roll or RNG changes here.
	var tuning: Dictionary = config.hunting_pressure
	var size := int(tuning.cell_size)
	var key := "%d:%d" % [floori(float(at.x)/size), floori(float(at.z)/size)]
	var now := WorldClock.elapsed_days()
	var old: Dictionary = pressure.get(key, {"level": 0.0, "day": now})
	var level := _pressure_level(old, now)
	pressure[key] = {"x": floori(float(at.x)/size)*size+size/2.0,
		"z": floori(float(at.z)/size)*size+size/2.0,
		"level": minf(float(tuning.maximum), level+float(tuning.per_kill)), "day": now}
	# Bounded by the world's fixed region grid; remove fully faded regions.
	for region in pressure.keys():
		if _pressure_level(pressure[region], now) <= 0: pressure.erase(region)

func _pressure_level(region: Dictionary, now: float) -> float:
	return maxf(0, float(region.level) - maxf(0, now-float(region.day))*float(config.hunting_pressure.decay_per_day))

func safe_arrival_cell(at: Vector3i) -> bool:
	var tuning: Dictionary = config.hunting_pressure
	for region: Dictionary in pressure.values():
		if Vector2(at.x-float(region.x), at.z-float(region.z)).length() <= float(tuning.radius) and _pressure_level(region, WorldClock.elapsed_days()) >= float(tuning.avoid_threshold): return false
	return true

func dev_status() -> String:
	if not initialized: return "Arrival schedule is waiting for the world."
	var lines := PackedStringArray()
	for event: Dictionary in config.events:
		if not schedules.has(event.id): continue
		var state: Dictionary = schedules[event.id]
		var days := maxf(0, float(state.next.due)-WorldClock.elapsed_days())
		var detail := "No arrivals yet."
		if not state.active.is_empty(): detail = "A group is entering."
		else:
			for i in range(history.size()-1, -1, -1):
				var last: Dictionary = history[i]
				if not String(last.id).begins_with(String(event.id)+":"): continue
				detail = "Last: %d arrived." % int(last.count) if int(last.count) > 0 else "Skipped: %s." % last.result
				break
		lines.append("%s opportunity in %.1f days. %s" % [String(event.singular_name).capitalize(), days, detail])
	return "\n".join(lines)

func save_section_key() -> String:
	return "world_events"

func save_restore_priority() -> int:
	return 66

func serialize_state() -> Dictionary:
	return {"initialized": initialized, "serial": serial,
		"schedules": schedules.duplicate(true), "pressure": pressure.duplicate(true), "history": history.duplicate(true)}

func restore_state(state: Dictionary) -> void:
	for event: Dictionary in config.events:
		var provider:=_provider(event)
		if provider!=null and provider.has_method("cancel_arrival_preparation"): provider.cancel_arrival_preparation(event.id)
	initialized = bool(state.get("initialized", false))
	serial = int(state.get("serial", 0))
	schedules = state.get("schedules", {}).duplicate(true)
	pressure = state.get("pressure", {}).duplicate(true)
	history = state.get("history", []).duplicate(true)
