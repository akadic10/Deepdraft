extends RefCounted

## The newcomers (doc 320): dwarves who walk in once the camp has a spare bed, food in store and a good
## mood. DwarfDirector is the arrival provider the scheduler (WorldEventDirector) talks to; this holds what
## it does for the `newcomers` event of data/world_events/arrivals.json, which the scheduler passes in.
##
## A visit is due on the scheduler's clock. Then:
##   1. the welcome is looked for (ColonyVitals), with the newcomers counted; while it is wanting the visit
##      waits, `pending`, until the event's expiry, and says what is missing once for each need;
##   2. a way in is searched: entry cells on a ring round the flag, each tried with the search a job's way is
##      found by (WorkRouteProbe), a slice a frame under the scheduler's deadline, until one reaches the camp;
##   3. the way is handed to the scheduler at the next look, so the first dwarf enters in a frame that searched
##      nothing; the dwarves enter one at a time, in the morning, each walking the route to the flag.
## Nothing here reads a sentence the player reads: needs and reasons are codes, and their words are
## event_log.json's lines.

const Vitals = preload("res://scripts/components/ColonyVitals.gd")
const Route = preload("res://scripts/components/WorkRouteProbe.gd")
const WorldEvents = preload("res://scripts/systems/WorldEventDirector.gd")
const KEY := "dwarves"
const EVENT := "newcomers"
## The seconds between two looks at the welcome while a visit waits for it.
const CHECK_SECONDS := 1.0
## Nodes the path search may spend in one call; the scheduler's deadline cuts it shorter.
const SEARCH_NODES_PER_CALL := 2000
## Spots looked at on the ring, free of any search, before an attempt is given up.
const SPOTS_PER_ATTEMPT := 6
## The line event_log.json words for each need a visit finds wanting.
const WAITING := {"beds": "newcomers_wait_beds", "food": "newcomers_wait_food", "mood": "newcomers_wait_mood"}

var _plan_id := ""
var _group := 0                 # how many the welcome allowed, once it holds
var _candidate: Dictionary = {} # the entry being tried: {entry, edge, query, cells}
var _way: Dictionary = {}       # the way found, the answer for the scheduler's next look
var _said := ""                 # the need last told to the player for this visit
var _next_check_msec := 0
var _events: Node               # the scheduler, for its signal and its definitions
var _director: Node             # DwarfDirector, which holds this


## The founded settlement can be walked into: the world's maps are ready and the flag has been planted.
func is_ready(director: Node) -> bool:
	return director.settlement_anchor.y >= 0 and bool(WorldGenerator.get_streaming_stats().get("maps_ready", false))


## How the scheduler counts this event's days (WorldEventDirector._pace): from the founding, and a Joyful
## colony's wait is shorter. Before the founding it cannot count.
func pace(event: Dictionary, director: Node) -> Dictionary:
	var flag := director.get_tree().get_first_node_in_group("settlement")
	if flag == null or not flag.is_founded(): return {"base": -1.0, "scale": 1.0}
	var scale := 1.0
	if int(Vitals.read(director.get_tree()).step) >= int(event.joyful.step): scale = float(event.joyful.pace)
	return {"base": float(flag.founded_day), "scale": scale}


## One look at the open visit (the scheduler's `prepare_arrival`): {"status": "pending"} while it waits for the
## welcome or searches, {} when an entry failed (the scheduler counts the attempt), {"status": "blocked",
## "reason": code} when nobody can come, {"status": "ready", "route", "edge", "count"} when they can, at the
## look after the one that found the way.
func prepare(event: Dictionary, plan: Dictionary, director: Node, deadline_usec: int) -> Dictionary:
	_begin(plan, director)
	if _group <= 0:
		if Time.get_ticks_msec() < _next_check_msec: return {"status": "pending"}
		_next_check_msec = Time.get_ticks_msec() + int(CHECK_SECONDS * 1000.0)
		var vitals := Vitals.read(director.get_tree())
		var room := int(event.population_cap) - int(vitals.dwarves)
		if room <= 0: return {"status": "blocked", "reason": "full"}
		var wanted := mini(mini(int(plan.count), room), Vitals.group_limit(event.group_by_population, int(vitals.dwarves)))
		_group = Vitals.largest_group(vitals, event.welcome, wanted)
		if _group <= 0:
			_tell_missing(event, Vitals.welcome(vitals, event.welcome, 1).missing, director)
			return {"status": "pending"}
	return _find_way(event, plan, director, deadline_usec)


## One dwarf of the group enters (the scheduler's `spawn_arrival_member`): "spawned", "wait" (not morning yet, the
## welcome is wanting again, or the entry is taken: the traveler waits out the visit's days) or a code that ends
## the group ("full", "blocked").
func spawn_member(event: Dictionary, batch: Dictionary, director: Node) -> String:
	var hour := WorldClock.hour
	if hour < float(event.entry_hours[0]) or hour >= float(event.entry_hours[1]): return "wait"
	var vitals := Vitals.read(director.get_tree())
	if int(vitals.dwarves) >= int(event.population_cap): return "full"
	if not Vitals.welcome(vitals, event.welcome, 1).ok: return "wait"
	var path: Array[Vector3i] = []
	for packed: Array in batch.route: path.append(SaveManager.unpack_v3i(packed))
	if path.size() < 2 or not NavGrid.is_walkable(path[0]): return "blocked"
	for dwarf: DwarfAgent in director.get_roster():
		if Vector2(dwarf.global_position.x - path[0].x - 0.5, dwarf.global_position.z - path[0].z - 0.5).length() < 2.0: return "wait"
	var agent: DwarfAgent = director.spawn_newcomer(path, float(event.arrive_distance))
	if agent == null: return "blocked"
	EventLog.post("arrival", "newcomer_walks_in", {"name": agent.dwarf_name, "edge": String(batch.edge)},
		{"picture": String(event.picture), "dwarves": [agent.dwarf_id]})
	return "spawned"


## The visit's preparation was cancelled (it ended, or a save was loaded): what is being tried is dropped.
## What was said stays until the next visit begins, for the line that closes this one.
func cancel() -> void:
	_plan_id = ""
	_group = 0
	_candidate = {}
	_way = {}
	_next_check_msec = 0


# ── The way in ─────────────────────────────────────────────────────────────────

func _find_way(event: Dictionary, plan: Dictionary, director: Node, deadline_usec: int) -> Dictionary:
	# A way found at the last look is the answer now. The scheduler lets the first dwarf in at once, and the
	# entering (the welcome's look, the dwarf) is a frame's share of its own: it is kept off the search's last slice.
	if not _way.is_empty():
		var found := _way
		_way = {}
		return found
	var goal: Vector3i = director.camp_goal()
	if goal.y < 0: return {"status": "blocked", "reason": "no camp"}
	if _candidate.is_empty():
		_candidate = _pick_entry(event, plan, director.settlement_anchor, director)
		if _candidate.is_empty(): return {}
	# The search widens past one walk's allowance as a job's does, up to the event's `search_nodes` for the try.
	# Every cell opened counts, also by a search the changing ground made begin again, so the try ends.
	var query: Dictionary = _candidate.query
	var before := int(query.get("expanded", 0))
	var status: int = Route.advance(query, _candidate.entry, goal, SEARCH_NODES_PER_CALL, deadline_usec)
	var opened := int(query.get("expanded", 0))
	_candidate.cells = int(_candidate.cells) + (opened - before if opened >= before else opened)
	if status == NavGrid.ProbeResult.SEARCHING and int(_candidate.cells) < int(event.search_nodes): return {"status": "pending"}
	if status != NavGrid.ProbeResult.REACHABLE:
		_candidate = {}
		return {}
	var route: Array = []
	for cell: Vector3i in query.path: route.append(SaveManager.pack_v3i(cell))
	_way = {"status": "ready", "route": route, "edge": String(_candidate.edge), "count": _group}
	_candidate = {}
	return {"status": "pending"}


## An entry cell on the ring round the flag for this attempt, seeded by the visit's own seed, or {} when no
## spot tried is a place to walk in from (a floor, not a lake, clear of the dwarves). A few spots are looked at
## before an attempt is given up, since a lake or a cliff costs nothing to see and a search costs seconds.
func _pick_entry(event: Dictionary, plan: Dictionary, anchor: Vector3i, director: Node) -> Dictionary:
	var span: Array = event.entry_distance
	for look in range(SPOTS_PER_ATTEMPT):
		var random := RandomNumberGenerator.new()
		random.seed = int(String(plan.seed)) + int(plan.attempt) * 104729 + look * 7919
		var angle := random.randf() * TAU
		var distance := random.randf_range(float(span[0]), float(span[1]))
		var x := clampi(anchor.x + roundi(cos(angle) * distance), 4, WorldData.WORLD_SIZE_X - 5)
		var z := clampi(anchor.z + roundi(sin(angle) * distance), 4, WorldData.WORLD_SIZE_Z - 5)
		if WorldGenerator.lake_columns.has(Vector2i(x, z)) or WorldGenerator.tarn_columns.has(Vector2i(x, z)): continue
		var entry: Vector3i = NavGrid.walkable_floor_at(x, z, int(WorldGenerator.get_surface_y(x, z)), 3)
		if entry.y < 0: continue
		var crowded := false
		for dwarf: DwarfAgent in director.get_roster():
			if Vector2(dwarf.global_position.x - x, dwarf.global_position.z - z).length() < float(event.keep_away): crowded = true
		if not crowded: return {"entry": entry, "edge": _compass(anchor, entry), "query": {}, "cells": 0}
	return {}


## The side of the camp the entry lies on: the map's north is z = 0.
static func _compass(from: Vector3i, to: Vector3i) -> String:
	var across := Vector2(to.x - from.x, to.z - from.z)
	if absf(across.x) > absf(across.y): return "east" if across.x > 0.0 else "west"
	return "south" if across.y > 0.0 else "north"


# ── What the player is told ──────────────────────────────────────────────────────

## Says once what the camp lacks for the first need not met, and again when that need changes.
func _tell_missing(event: Dictionary, missing: Array, director: Node) -> void:
	if missing.is_empty() or String(missing[0]) == _said: return
	_said = String(missing[0])
	EventLog.post("colony", String(WAITING[_said]), {"need": roundi(Vitals.short_days())},
		{"picture": String(event.picture), "place": director.settlement_anchor})


## A visit that ended with nobody coming: the traveler walked on after waiting, or found no way in.
func _on_missed(event_id: String, reason: String) -> void:
	if event_id != EVENT or _events == null: return
	var event: Dictionary = _events.event_definition(EVENT)
	var line := ""
	if reason == "expired" and not _said.is_empty(): line = "newcomers_left"
	elif reason == "no_corridor": line = "newcomers_no_way"
	if line.is_empty(): return
	EventLog.post("colony", line, {}, {"picture": String(event.picture), "place": _director.settlement_anchor})


## A new visit starts from nothing: its own tries, its own say.
func _begin(plan: Dictionary, director: Node) -> void:
	_director = director
	if _events == null:
		_events = WorldEvents.find(director.get_tree())
		if _events != null: _events.arrival_missed.connect(_on_missed)
	if String(plan.id) == _plan_id: return
	cancel()
	_said = ""
	_plan_id = String(plan.id)
