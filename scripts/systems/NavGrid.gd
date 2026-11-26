extends Node

## Custom 3D A* navigation (doc 32, doc 16 step 3b). Autoload, loaded after
## PlacedEntityRegistry (walkability reads it), before the future TaskManager
## (reachability probes need it).
##
## WALKABILITY (doc 32, Hard Rule 3): a floor cell (x, y, z) is walkable iff
##   1. the block at y is SOLID (water is not solid — no walking on lakes),
##   2. the blocks at y+1, y+2, y+3 are air (the 3-block clearance envelope),
##   3. none of those three clearance cells is occupied by a placed entity
##      (tree trunks, the Settlement Flag — PlacedEntityRegistry.occupies).
## Logical dwarf height is 3 blocks — NEVER the 3.3 visual mesh (doc 41).
##
## TERRAIN SOURCE: WorldData where the chunk exists (real, mined-aware once
## mining execution writes void); otherwise the deterministic generated block
## (`WorldGenerator.get_generated_block_id`) so dwarves can walk the whole map
## without waiting for render streaming.
##   KNOWN DEV WART: DEV-instant-mined blocks in UNgenerated chunks live only
##   in the renderer's mined set, not WorldData — nav sees authored rock there.
##   Real mining execution (step 6) writes through WorldData.set_block (which
##   lazily creates chunks), closing the gap. Recorded in doc 16 build log.
##
## CACHING (doc 32): walkability memoised per CHUNK (lazy, invalidated by
## WorldData.chunk_dirtied and PlacedEntityRegistry.occupancy_changed);
## completed paths cached by (start, goal) with a 5 s TTL, dropped when an
## invalidation touches any chunk the path crosses.
##
## STEP RULES: cardinal moves with floor delta -1/0/+1 per step, PLUS flat
## diagonals (enabled 2026-06-10, Alen — L-shaped routes read wrong in play;
## doc 32 updated). Diagonal rules: same-level only (vertical steps stay
## cardinal), and NO corner cutting — both cardinal in-between cells must be
## walkable, so dwarves never clip tree trunks or wall corners.
## Costs: lateral 1.0, diagonal 1.414, up 1.2, down 0.9. The heuristic charges
## horizontal progress plus only the extra slope cost (or descent discount),
## bounded below by vertical travel. Installed ladder speeds constrain both.

const CLEARANCE := 3                  # air blocks above every floor cell
const PATH_CACHE_TTL_MSEC := 5000     # doc 32
const DEFAULT_MAX_NODES := 6000      # full-path expansion cap (never hangs)
const PROBE_NODE_CAP := 200           # scheduler reachability probes (doc 32)
const APPROACH_PROBE_NODES := 64     # cheaply reject a sealed destination pocket

const COST_LATERAL := 1.0
const COST_DIAGONAL := 1.414
const COST_UP := 1.2
const COST_DOWN := 0.9

var _walkable_cache: Dictionary = {}   # Vector3i chunk -> Dictionary[Vector3i cell -> bool]
var _path_cache: Dictionary = {}       # [start, goal] key -> { path, expires, chunks }
var _paths_served: int = 0
var _path_cache_hits: int = 0
var _probes_run: int = 0
var _nodes_expanded_total: int = 0
signal ladder_routes_changed
var ladder_revision := 0
const LADDER_CHANGE_LOG := 32
var _ladder_changes: Array[Dictionary] = []   # the latest changes: {revision, cells}, oldest first
var _ladders: Dictionary = {}
var _rungs: Dictionary = {}
var _min_climb_cost := COST_UP
var _min_vertical_cost := COST_DOWN
var navigation_revision := 0
var _chunk_revisions: Dictionary = {}
enum ProbeResult { SEARCHING, REACHABLE, UNREACHABLE, BUDGET_EXHAUSTED }

# ── Known ways and long searches (doc 32, "Known ways") ──────────────────────
# Fallbacks mirror data/tasks/task_config.json "ways"; TaskManager hands that section over.
var _way_config := {"min_steps": 48, "new_cells": 24, "limit": 16, "station_step": 8, "join_cells": 600,
	"join_reach": 48, "join_tries": 3, "join_retry_seconds": 30.0, "min_ride": 24, "far": 32, "try_after_cells": 300,
	"keep_seconds": 300.0, "long_search_cells": 400, "long_search_far": 48, "long_turn_cells": 6000,
	"long_search_idle_seconds": 2.0, "no_way_cells": 400, "no_way_seconds": 60.0, "no_way_reach": 32, "no_way_limit": 8}
var _ways: Dictionary = {}             # id -> {id, path, at, cost, lo, hi, chunks, proved_msec, used_msec}
var _next_way_id := 1
var ways_revision := 0                 # a way was kept or dropped: searches look at the ways again
var _way_chunks: Dictionary = {}       # chunk -> {way id: true}
var _ways_changed: Dictionary = {}     # way id -> true: ground it crosses changed; its steps are checked before its next use
var _long_search: Dictionary = {}      # the one long search that advances; the others give it their turns
var _long_touched_msec := 0
var _long_turn_from := 0               # what the holder had opened when its turn began
var _long_parked: Array[Dictionary] = [] # long searches set aside unfinished; one that would answer a later search is taken up again
var _no_ways: Array[Dictionary] = []   # long searches that ended without a way: {lo, hi, closed, status, at_msec, ladder_revision}
var no_ways_revision := 0
var _ways_ridden := 0
var _long_waits := 0


## Rungs are explicit traversal supports, never solid terrain/walkable floors.
func set_ladder(id: int, base: Vector3i, height: int, facing: Vector3i, speed: float, closing := false) -> void:
	var before: Dictionary = _ladders.get(id, {})
	var after := {"base":base, "height":height, "facing":facing, "speed":speed, "closing":closing}
	# A section added or taken off changes only those rungs; anything else changes the whole ladder.
	var same_climb: bool = not before.is_empty() and before.base == base and before.facing == facing \
			and before.speed == speed and before.closing == closing
	var changed := _rung_cells(before)
	changed.merge(_rung_cells(after))
	if same_climb:
		for y in range(base.y, base.y + mini(before.height, height) + 1):
			changed.erase(Vector3i(base.x, y, base.z))
	_note_ladder_change(changed)
	_ladders[id] = after
	_rebuild_ladders()


func remove_ladder(id: int) -> void:
	_note_ladder_change(_rung_cells(_ladders.get(id, {})))
	_ladders.erase(id)
	_rebuild_ladders()


func _rung_cells(ladder: Dictionary) -> Dictionary:
	var cells := {}
	if ladder.is_empty(): return cells
	for y in range(ladder.base.y, ladder.base.y + ladder.height + 1):
		cells[Vector3i(ladder.base.x, y, ladder.base.z)] = true
	return cells


func _note_ladder_change(cells: Dictionary) -> void:
	_ladder_changes.append({"revision":ladder_revision + 1, "cells":cells})
	if _ladder_changes.size() > LADDER_CHANGE_LOG: _ladder_changes.pop_front()


## Whether a ladder change since `since_revision` touched this route from `from_index` on (with the
## waypoint just left, which a climber may still be on). A walk too old for the log counts as touched.
func ladder_change_touches(path: Array, from_index: int, since_revision: int) -> bool:
	if since_revision == ladder_revision: return false
	if _ladder_changes.is_empty() or int(_ladder_changes[0].revision) > since_revision + 1: return true
	for change: Dictionary in _ladder_changes:
		if int(change.revision) <= since_revision: continue
		for i in range(maxi(from_index - 1, 0), path.size()):
			if change.cells.has(path[i]): return true
	return false


func _rebuild_ladders() -> void:
	navigation_revision += 1
	_rungs.clear()
	_min_climb_cost = COST_UP
	_min_vertical_cost = COST_DOWN
	for id: int in _ladders:
		var ladder: Dictionary = _ladders[id]
		var vertical_cost := 1.0 / maxf(.1, float(ladder.speed))
		_min_climb_cost = minf(_min_climb_cost, vertical_cost)
		_min_vertical_cost = minf(_min_vertical_cost, vertical_cost)
		for y in range(ladder.base.y, ladder.base.y + ladder.height + 1):
			_rungs[Vector3i(ladder.base.x, y, ladder.base.z)] = id
	_path_cache.clear()
	forget_ways()
	ladder_revision += 1
	ladder_routes_changed.emit()


## Every registered ladder record (read-only; do not mutate).
func ladder_records() -> Array:
	return _ladders.values()


func ladder_at(cell: Vector3i) -> Dictionary:
	return _ladders.get(_rungs.get(cell, -1), {})


func clear_for_climbing(cell: Vector3i) -> bool:
	if cell.x < 0 or cell.z < 0 or cell.x >= WorldData.WORLD_SIZE_X or cell.z >= WorldData.WORLD_SIZE_Z \
			or cell.y < 1 or cell.y + CLEARANCE >= WorldData.WORLD_SIZE_Y: return false
	for k in range(1, CLEARANCE + 1):
		var above := cell + Vector3i(0, k, 0)
		if _block_id(above.x, above.y, above.z) != BlockRegistry.AIR_ID or PlacedEntityRegistry.occupies(above): return false
	return true


func is_navigable(cell: Vector3i) -> bool:
	return is_walkable(cell) or (_rungs.has(cell) and clear_for_climbing(cell))


func _ladder_neighbors(cell: Vector3i, start: Vector3i, goal: Vector3i) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	if _rungs.is_empty(): return result
	for offset: Vector3i in [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
		var next := cell + offset
		var id: int = _rungs.get(cell, _rungs.get(next, -1))
		if id < 0: continue
		var route: Dictionary = _ladders[id]
		# Closing routes allow evacuation and explicit maintenance destinations.
		if route.closing and _rungs.get(start, -1) != id and _rungs.get(goal, -1) != id: continue
		if offset.y != 0:
			if _rungs.get(cell, -1) != id or _rungs.get(next, -1) != id: continue
		elif not (is_walkable(cell) or is_walkable(next)): continue
		if is_navigable(next): result.append(next)
	return result


func _ready() -> void:
	WorldData.chunk_dirtied.connect(_on_chunk_dirtied, CONNECT_DEFERRED)
	WaterManager.levels_changed.connect(_on_water_changed)
	PlacedEntityRegistry.occupancy_changed.connect(_on_occupancy_changed)
	print("NavGrid: ready.")

func _on_water_changed(cells: Array) -> void:
	var chunks: Dictionary = {}
	for cell: Vector3i in cells:
		# A reservoir can rise through several vertical chunks.
		for y in 8: chunks[Vector3i(cell.x >> 4,y,cell.z >> 4)] = true
	for key: Vector3i in chunks: _on_chunk_dirtied(key.x,key.y,key.z)


# ── Public API ────────────────────────────────────────────────────────────────

## Full pathfind between two FLOOR cells. Returns the ordered floor-cell path
## INCLUDING start and goal, or an empty array if unreachable within the node
## cap. Results are cached for PATH_CACHE_TTL_MSEC.
func find_path(start: Vector3i, goal: Vector3i, max_nodes: int = DEFAULT_MAX_NODES, floor_filter := Callable()) -> Array[Vector3i]:
	# Optional leisure policy is scoped to this search, never the shared work
	# cache. An owned bed can take a public detour around someone else's room.
	if floor_filter.is_valid():
		if not floor_filter.call(goal): return []
		var query := _new_search(start,goal,false)
		query["floor_filter"] = floor_filter
		_advance_search(query,max_nodes,0)
		return query.path
	var now := Time.get_ticks_msec()
	var key := [start, goal]
	if _path_cache.has(key):
		var entry: Dictionary = _path_cache[key]
		if now < int(entry["expires"]):
			_path_cache_hits += 1
			var cached: Array[Vector3i] = entry["path"]
			return cached
		_path_cache.erase(key)

	# A walk of its full allowance rides a known way where both its ends lie near one (doc 32,
	# "Known ways"): a long way round costs a few hundred cells then, not the whole allowance.
	# A search with a small allowance of its own (a join, a way round) stays the plain search.
	var whole := max_nodes >= DEFAULT_MAX_NODES
	var result: Array[Vector3i] = _way_path(start, goal, false) if whole else _astar(start, goal, max_nodes, false)
	if whole and result.is_empty():
		result = _astar(start, goal, max_nodes, false)
		if result.is_empty(): result = _way_path(start, goal, true)
		else: remember_way(result)
	if not result.is_empty():
		_path_cache[key] = {
			"path": result,
			"expires": now + PATH_CACHE_TTL_MSEC,
			"chunks": _path_chunk_set(result),
		}
		_paths_served += 1
	return result


## Synchronous diagnostic probe. Gameplay scheduling uses advance_reachability
## so exhausting a single wake never becomes a false unreachable result. True if
## `goal` or any cell laterally adjacent to it is reached within the node cap.
## A capped failure returns false. The caller
## may pass its configured cap (task_config.json probe_node_cap); the default
## is the doc-32 value.
func probe_reachable(start: Vector3i, goal: Vector3i, node_cap: int = PROBE_NODE_CAP) -> bool:
	_probes_run += 1
	return not _astar(start, goal, node_cap, true).is_empty()


## Scheduler searches retain their frontier when a wake runs out of time or
## nodes. SEARCHING is not an unreachable result. The overall limit matches
## ordinary walking; changed terrain, occupancy, ladders or endpoints restart.
## exact_goals optionally supplies alternative working positions for one search.
func advance_reachability(query: Dictionary, start: Vector3i, goal: Vector3i,
		node_budget: int, deadline_usec: int, adjacent_ok := true, exact_goals: Dictionary = {}) -> int:
	adjacent_ok = adjacent_ok and exact_goals.is_empty()
	if not query.has("start") or query.start != start or query.goal != goal or query.adjacent_ok != adjacent_ok \
			or query.get("goals", {}) != exact_goals or not search_is_current(query):
		# What the caller asked of the search outlives a fresh start: how far it may widen
		# (`search_ceiling`), whether it may ride a known way (`ways`) and whether it takes
		# turns with the other long searches (`turns`). WorkRouteProbe sets them.
		var asked := {}
		for key: String in ["search_ceiling", "ways", "turns"]:
			if query.has(key): asked[key] = query[key]
		query.clear()
		# With explicit work stands, the referenced item/block need not be a
		# place an actor can stand (e.g. ore on a shelf under a low ceiling).
		query.merge(_new_search(start, goal, adjacent_ok, true, exact_goals.is_empty()))
		query.merge(asked)
		if not exact_goals.is_empty():
			query["goals"] = exact_goals
			var lo := goal
			var hi := goal
			for cell: Vector3i in exact_goals:
				lo = Vector3i(mini(lo.x,cell.x),mini(lo.y,cell.y),mini(lo.z,cell.z))
				hi = Vector3i(maxi(hi.x,cell.x),maxi(hi.y,cell.y),maxi(hi.z,cell.z))
				_remember_search_area(query,cell)
			query["goal_min"] = lo
			query["goal_max"] = hi
			if not query.heap.is_empty(): query.heap[0][0] = _search_heuristic(query,start)
		query["approach_query"] = _new_approach_probe(start, goal, adjacent_ok, exact_goals)
		query["approach_nodes"] = 0
		query["far"] = _search_heuristic(query, start) >= float(_way_config.long_search_far)
		_probes_run += 1
	if int(query.status) != ProbeResult.SEARCHING: return int(query.status)
	# A long search from this ground that has just ended without a way to this goal, or to one
	# beside it, answers for this one too (doc 32, "No way found, remembered").
	if bool(query.get("turns", false)) and int(query.get("no_ways_seen", -1)) != no_ways_revision:
		var known := _no_way_known(query)
		if known != ProbeResult.SEARCHING:
			query.status = known
			query["answered"] = true # by a search just made, not by this one's own limit
			if is_same(query, _long_search): _long_search = {}
			return known
	# A small reverse search catches enclosed pickup/work areas before the
	# forward search explores a large open plateau. Only open (symmetric) ladder
	# graphs use it; closing routes retain the ordinary forward permission check.
	var approach: Dictionary = query.get("approach_query", {})
	if not approach.is_empty():
		var before: int = approach.expanded
		_advance_search(approach, mini(maxi(node_budget, 1), APPROACH_PROBE_NODES-before), deadline_usec)
		var used: int = int(approach.expanded)-before
		query.chunks.merge(approach.chunks)
		query.expanded += used
		query.approach_nodes += used
		node_budget -= used
		if int(approach.status) != ProbeResult.SEARCHING:
			query.status = approach.status
			query.path = approach.path
			query.path.reverse()
			query.erase("approach_query")
			return int(query.status)
		if int(approach.expanded) >= APPROACH_PROBE_NODES:
			query.erase("approach_query")
		else:
			return ProbeResult.SEARCHING
	# A way already proved between places near both ends is ridden before the ground is
	# searched again. Its joins count as cells opened, never against the search's own limit.
	if bool(query.get("ways", false)) and (query.has("way_join") or (_ways_due(query) and _begin_way_join(query))):
		var used := _advance_way_join(query, maxi(node_budget, 1), deadline_usec)
		query.expanded += used
		query.approach_nodes += used
		node_budget -= used
		if int(query.status) != ProbeResult.SEARCHING and is_same(query, _long_search): _long_search = {}
		if int(query.status) != ProbeResult.SEARCHING or query.has("way_join"): return int(query.status)
	# One long search advances at a time. Another that has grown long, or sets out for a far
	# goal, gives it this turn and waits for the way it finds.
	if is_long_search(query) and not _has_long_turn(query):
		_long_waits += 1
		_advance_forward(_long_search, node_budget, deadline_usec)
		return ProbeResult.SEARCHING
	_advance_forward(query, node_budget, deadline_usec)
	return int(query.status)


## One slice of a search's own forward part, to its limit. A search whose caller named a
## ceiling (`search_ceiling`, WorkRouteProbe) widens by doubling until it reaches it; reaching
## the limit otherwise means reachability unknown. A long way found is kept (remember_way).
func _advance_forward(query: Dictionary, node_budget: int, deadline_usec: int) -> void:
	if int(query.get("status", ProbeResult.UNREACHABLE)) != ProbeResult.SEARCHING: return
	var search_limit := int(query.get("search_limit",DEFAULT_MAX_NODES))
	var remaining := search_limit - (int(query.expanded) - int(query.approach_nodes))
	_advance_search(query, mini(maxi(node_budget, 0), remaining), deadline_usec)
	if int(query.status) == ProbeResult.SEARCHING and int(query.expanded) - int(query.approach_nodes) >= search_limit:
		var ceiling := int(query.get("search_ceiling", search_limit))
		if search_limit < ceiling: query["search_limit"] = mini(search_limit * 2, ceiling)
		else: query.status = ProbeResult.BUDGET_EXHAUSTED
	if int(query.status) == ProbeResult.SEARCHING: return
	if is_same(query, _long_search): _long_search = {}
	if int(query.status) == ProbeResult.REACHABLE: remember_way(query.path)
	elif bool(query.get("turns", false)): _remember_no_way(query)


## Whether a job's search has grown long: it has opened `long_search_cells`, or its goal lies
## `long_search_far` or more off. A long search belongs to the grid, not to the dwarf it was
## begun for: it takes turns, it goes on when that dwarf moves or takes other work, and what
## it finds (a way kept, or no way remembered) answers the searches from the ground round it.
## `min_steps` is no more than `long_search_far`, so the way to every far place is kept.
func is_long_search(query: Dictionary) -> bool:
	return bool(query.get("turns", false)) and (bool(query.get("far", false)) \
		or int(query.get("expanded", 0)) - int(query.get("approach_nodes", 0)) >= int(_way_config.long_search_cells))


## Whether a job's search has opened more ground than one walk may (DEFAULT_MAX_NODES). From
## there the scheduler no longer keeps its dwarf standing for it.
func outgrew_walk(query: Dictionary) -> bool:
	return bool(query.get("turns", false)) \
		and int(query.get("expanded", 0)) - int(query.get("approach_nodes", 0)) >= DEFAULT_MAX_NODES


## Whether this long search is the one that advances now. A search that asks while another
## holds the turn gives it this slice instead. The turn passes on when the holder ends or
## falls out of date; and, to a search it would not answer, when the holder has opened
## `long_turn_cells` in its turn or nobody has advanced it for `long_search_idle_seconds`. A
## holder set aside unfinished is kept, and taken up again by a search it would answer, so the
## ground a long search has covered is not lost when the dwarf it was begun for walks on.
func _has_long_turn(query: Dictionary) -> bool:
	var now := Time.get_ticks_msec()
	if is_same(_long_search, query):
		_long_touched_msec = now
		return true
	for i in range(_long_parked.size() - 1, -1, -1):
		var parked: Dictionary = _long_parked[i]
		if int(parked.get("status", ProbeResult.UNREACHABLE)) != ProbeResult.SEARCHING or not search_is_current(parked): _long_parked.remove_at(i)
	if not _long_search.is_empty() and int(_long_search.get("status", ProbeResult.UNREACHABLE)) == ProbeResult.SEARCHING \
			and search_is_current(_long_search):
		var in_turn := now - _long_touched_msec <= int(float(_way_config.long_search_idle_seconds) * 1000.0) \
			and int(_long_search.expanded) - _long_turn_from < int(_way_config.long_turn_cells)
		if in_turn or _answers(_long_search, query):
			_long_touched_msec = now # its turn, given by the search that waits
			return false
		if not _long_parked.any(func(parked: Dictionary) -> bool: return is_same(parked, _long_search)): _long_parked.append(_long_search)
		while _long_parked.size() > 4: _long_parked.pop_front()
	_long_touched_msec = now
	_long_search = query
	for i in _long_parked.size():
		if not is_same(_long_parked[i], query) and _answers(_long_parked[i], query):
			_long_search = _long_parked[i]
			break
	for i in range(_long_parked.size() - 1, -1, -1):
		if is_same(_long_parked[i], _long_search): _long_parked.remove_at(i)
	_long_turn_from = int(_long_search.expanded)
	return is_same(_long_search, query)


## Whether what `search` finds will answer `query` too: it has covered the ground `query`
## starts on, and its goal is the same or lies within `no_way_reach`.
func _answers(search: Dictionary, query: Dictionary) -> bool:
	if not search.closed.has(query.start): return false
	var mine := _goal_box(query)
	var theirs := _goal_box(search)
	return _box_gap(mine[0], mine[1], theirs[0], theirs[1]) <= int(_way_config.no_way_reach)


## The box round the cells a search may end at: [lowest corner, highest corner].
func _goal_box(query: Dictionary) -> Array[Vector3i]:
	var lo: Vector3i = query.goal
	var hi: Vector3i = query.goal
	var roots := _goal_roots(query)
	if not roots.is_empty():
		lo = roots[0]
		hi = roots[0]
	for cell: Vector3i in roots:
		lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
		hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
	return [lo, hi]


## Keeps a long search that ended without a way: for `no_way_seconds` it answers every search
## from the ground it covered to the same goal, or to a goal within `no_way_reach` that it did
## not reach either. Without it each free dwarf, from each cell it stood on, searched the same
## ground to its limit for each job across a river. A search that ran out of ground altogether
## (a sealed place) answers for every goal it did not reach.
func _remember_no_way(query: Dictionary) -> void:
	if int(query.expanded) - int(query.approach_nodes) < int(_way_config.no_way_cells): return
	if _goal_roots(query).is_empty(): return
	var box := _goal_box(query)
	while _no_ways.size() >= maxi(1, int(_way_config.no_way_limit)): _no_ways.pop_front()
	_no_ways.append({"lo": box[0], "hi": box[1], "closed": query.closed, "status": int(query.status),
		"at_msec": Time.get_ticks_msec(), "ladder_revision": ladder_revision})
	no_ways_revision += 1


## The remembered answer for this search, or SEARCHING when there is none.
func _no_way_known(query: Dictionary) -> int:
	query["no_ways_seen"] = no_ways_revision
	if _no_ways.is_empty(): return ProbeResult.SEARCHING
	var now := Time.get_ticks_msec()
	var keep := int(float(_way_config.no_way_seconds) * 1000.0)
	var roots: Array[Vector3i] = []
	var box: Array[Vector3i] = []
	for i in range(_no_ways.size() - 1, -1, -1):
		var record: Dictionary = _no_ways[i]
		if now - int(record.at_msec) > keep or int(record.ladder_revision) != ladder_revision:
			_no_ways.remove_at(i)
			continue
		if not record.closed.has(query.start): continue
		if roots.is_empty():
			roots = _goal_roots(query)
			if roots.is_empty(): return ProbeResult.SEARCHING
			box = _goal_box(query)
		if roots.any(func(cell: Vector3i) -> bool: return record.closed.has(cell)): continue # it reached this goal
		if int(record.status) == ProbeResult.UNREACHABLE or _box_gap(box[0], box[1], record.lo, record.hi) <= int(_way_config.no_way_reach):
			return int(record.status)
	return ProbeResult.SEARCHING


## A copy of a finished exact-goal search that carries on past the cell it stopped at, for a
## caller whose goals have shrunk since (a hauler's load was claimed meanwhile). `goals`
## becomes the copy's goals. Empty when the search did not end at a goal or is out of date.
func reopen_search(query: Dictionary, goals: Dictionary) -> Dictionary:
	if int(query.get("status", -1)) != ProbeResult.REACHABLE or not query.has("goals") \
			or (query.get("path", []) as Array).is_empty() or not search_is_current(query):
		return {}
	var copy := query.duplicate(true)
	var end: Vector3i = copy.path.back()
	var none: Array[Vector3i] = []
	copy.goals = goals
	copy.path = none
	copy.status = ProbeResult.SEARCHING
	# A proof that rode a known way looks at the ways again for the goals that are left.
	for key: String in ["way_join", "ways_tried", "ways_mark", "rode_way"]: copy.erase(key)
	copy["ways_seen"] = -1
	# The forward search stopped as it took this cell, before opening its neighbours.
	if copy.closed.has(end):
		copy.closed.erase(end)
		copy.tie += 1
		_heap_push(copy.heap, [float(copy.g[end]) + _search_heuristic(copy, end), copy.tie, end])
	return copy


# ── Known ways (doc 32) ───────────────────────────────────────────────────────

func configure_ways(section: Dictionary) -> void:
	for key: String in _way_config:
		if section.has(key): _way_config[key] = section[key]


## Keeps a long way a search has just found, so later searches between places near its ends
## ride it instead of crossing the same ground again. One that adds little to a way already
## kept renews that one. Only searched ways are kept, never one put together from a ride:
## each stretch of a kept way is then the shortest there was when it was found.
func remember_way(path: Array[Vector3i]) -> void:
	if path.size() < int(_way_config.min_steps): return
	for route: Dictionary in _ladders.values():
		if bool(route.closing): return # a closing ladder is one-way; a kept way is walked both ways
	var now := Time.get_ticks_msec()
	for way: Dictionary in _ways.values():
		var shared := 0
		for cell: Vector3i in path:
			if way.at.has(cell): shared += 1
		if path.size() - shared < int(_way_config.new_cells):
			way.proved_msec = now
			return
	var at := {}
	var cost := PackedFloat32Array()
	cost.resize(path.size())
	var lo := path[0]
	var hi := path[0]
	var area := {"track_changes": true, "chunks": {}}
	var total := 0.0
	for i in path.size():
		var cell := path[i]
		at[cell] = i
		if i > 0: total += _step_cost(path[i - 1], cell)
		cost[i] = total
		lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
		hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
		_remember_search_area(area, cell)
	while _ways.size() >= maxi(1, int(_way_config.limit)):
		var oldest := -1
		for id: int in _ways:
			if oldest < 0 or int(_ways[id].used_msec) < int(_ways[oldest].used_msec): oldest = id
		_drop_way(oldest)
	var id := _next_way_id
	_next_way_id += 1
	_ways[id] = {"id": id, "path": path.duplicate(), "at": at, "cost": cost, "lo": lo, "hi": hi,
		"chunks": area.chunks, "proved_msec": now, "used_msec": now, "no_join": {}}
	for chunk: Vector3i in area.chunks:
		if not _way_chunks.has(chunk): _way_chunks[chunk] = {}
		_way_chunks[chunk][id] = true
	ways_revision += 1


func _drop_way(id: int) -> void:
	var way: Dictionary = _ways.get(id, {})
	if way.is_empty(): return
	for chunk: Vector3i in way.chunks:
		var ids: Dictionary = _way_chunks.get(chunk, {})
		ids.erase(id)
		if ids.is_empty(): _way_chunks.erase(chunk)
	_ways.erase(id)
	_ways_changed.erase(id)
	ways_revision += 1


## Drops every kept way and every remembered search without a way: ladders changed, the scene
## is reloading, or a test wants the ground searched afresh.
func forget_ways() -> void:
	if not _ways.is_empty(): ways_revision += 1
	_ways.clear()
	_way_chunks.clear()
	_ways_changed.clear()
	_long_search = {}
	_long_parked.clear()
	if not _no_ways.is_empty(): no_ways_revision += 1
	_no_ways.clear()


## Whether a kept way can still be walked. It is dropped when it is older than `keep_seconds`
## (so a shorter way opened since is found by the next search), or when ground it crosses
## changed and one of its steps is no longer a step. Ground that changed and left every step
## whole keeps the way: water rising and falling in a river beside it does not cost its proof.
func _way_usable(way: Dictionary) -> bool:
	var id: int = way.id
	if Time.get_ticks_msec() - int(way.proved_msec) > int(float(_way_config.keep_seconds) * 1000.0):
		_drop_way(id)
		return false
	if not _ways_changed.has(id): return true
	_ways_changed.erase(id)
	var path: Array[Vector3i] = way.path
	for i in range(1, path.size()):
		if not _step_ok(path[i - 1], path[i]):
			_drop_way(id)
			return false
	return true


## Whether a walker may go from one cell to the next, by the rules the search itself follows.
func _step_ok(a: Vector3i, b: Vector3i) -> bool:
	if is_walkable(a) and is_walkable(b):
		var dx := absi(b.x - a.x)
		var dz := absi(b.z - a.z)
		if dx + dz == 1 and absi(b.y - a.y) <= 1: return true
		if dx == 1 and dz == 1 and a.y == b.y and is_walkable(Vector3i(b.x, a.y, a.z)) and is_walkable(Vector3i(a.x, a.y, b.z)): return true
	return (_rungs.has(a) or _rungs.has(b)) and b in _ladder_neighbors(a, a, b)


func _step_cost(a: Vector3i, b: Vector3i) -> float:
	if a.x != b.x and a.z != b.z: return COST_DIAGONAL
	if b.y > a.y: return COST_UP
	if b.y < a.y: return COST_DOWN
	return COST_LATERAL


## Whether a search should look at the kept ways now: when they have changed since it last
## looked, or when it has opened the ground it was given before trying them.
func _ways_due(query: Dictionary) -> bool:
	if _ways.is_empty(): return false
	if int(query.get("ways_seen", -1)) != ways_revision: return true
	return query.has("ways_mark") and int(query.expanded) - int(query.approach_nodes) >= int(query.ways_mark)


## The cells a search may end at, as far as they can be stood on.
func _goal_roots(query: Dictionary) -> Array[Vector3i]:
	var roots: Array[Vector3i] = []
	var goal: Vector3i = query.goal
	if query.has("goals"):
		for cell: Vector3i in query.goals:
			if is_navigable(cell): roots.append(cell)
		return roots
	if is_navigable(goal): roots.append(goal)
	if bool(query.adjacent_ok):
		for offset: Vector2i in _DIRS:
			for dy in [-1, 0, 1]:
				var cell := goal + Vector3i(offset.x, dy, offset.y)
				if is_navigable(cell): roots.append(cell)
	return roots


## The places to join or leave a way nearest a spot or a box of spots, nearest first: up to
## `join_tries` of its stations (every `station_step`-th cell and its ends) within
## `join_reach` by the estimate, none beside one already taken. The nearest by the estimate
## may lie across a cliff, which is why there are several.
func _way_stations_near(way: Dictionary, lo: Vector3i, hi: Vector3i) -> Array[Dictionary]:
	var path: Array[Vector3i] = way.path
	var step := maxi(1, int(_way_config.station_step))
	var reach := float(_way_config.join_reach)
	var found: Array[Dictionary] = []
	var last := path.size() - 1
	var index := 0
	while true:
		var distance := _heuristic_to_box(path[index], lo, hi)
		if distance <= reach: found.append({"index": index, "distance": distance})
		if index == last: break
		index = mini(index + step, last)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.distance) < float(b.distance))
	var taken: Array[Dictionary] = []
	for station: Dictionary in found:
		if taken.size() >= int(_way_config.join_tries): break
		if taken.any(func(other: Dictionary) -> bool: return absi(int(other.index) - int(station.index)) <= 2 * step): continue
		taken.append(station)
	return taken


## Picks the kept way this search could ride: one with stations near both its ends and a ride
## between them worth taking, the shortest by the estimate. Near at hand the search itself is
## quicker, so a search with a near goal looks only after it has opened `try_after_cells`.
func _begin_way_join(query: Dictionary) -> bool:
	query["ways_seen"] = ways_revision
	query.erase("ways_mark")
	for route: Dictionary in _ladders.values():
		if bool(route.closing): return false
	var start: Vector3i = query.start
	var roots := _goal_roots(query)
	if roots.is_empty(): return false
	var box := _goal_box(query)
	var lo := box[0]
	var hi := box[1]
	var after := int(_way_config.try_after_cells)
	if _heuristic_to_box(start, lo, hi) < float(_way_config.far) and int(query.expanded) - int(query.approach_nodes) < after:
		query["ways_mark"] = after
		return false
	var tried: Dictionary = query.get("ways_tried", {})
	var reach := int(_way_config.join_reach)
	var best := {}
	var least := INF
	for id: int in _ways.keys():
		if tried.has(id): continue
		var way: Dictionary = _ways[id]
		if _box_gap(start, start, way.lo, way.hi) > reach or _box_gap(lo, hi, way.lo, way.hi) > reach: continue
		if not _way_usable(way): continue
		# An end that could not be joined to this way a moment ago is not tried again yet.
		var now := Time.get_ticks_msec()
		if int(way.no_join.get(start, 0)) > now or roots.all(func(cell: Vector3i) -> bool: return int(way.no_join.get(cell, 0)) > now): continue
		var from := _way_stations_near(way, start, start)
		if from.is_empty(): continue
		var to := _way_stations_near(way, lo, hi)
		if to.is_empty(): continue
		var ride := absf(float(way.cost[int(to[0].index)]) - float(way.cost[int(from[0].index)]))
		if ride < float(_way_config.min_ride): continue
		var estimate := float(from[0].distance) + ride + float(to[0].distance)
		if estimate < least:
			least = estimate
			best = {"way": id, "from": from, "to": to, "index": 0}
	if best.is_empty(): return false
	query["way_join"] = best
	return true


## The level gap between two boxes, the wider of east-west and north-south.
func _box_gap(a_lo: Vector3i, a_hi: Vector3i, b_lo: Vector3i, b_hi: Vector3i) -> int:
	return maxi(maxi(0, maxi(b_lo.x - a_hi.x, a_lo.x - b_hi.x)), maxi(0, maxi(b_lo.z - a_hi.z, a_lo.z - b_hi.z)))


## One slice of joining a search onto its way: from its start to the way, then from its goals
## back to the way, each by a small search to the cells round one station, trying the next
## station when one cannot be reached. With both joined the search ends with the ride. A way
## that cannot be joined is left, and the search goes on as if it were not there. Returns the
## cells opened.
func _advance_way_join(query: Dictionary, node_budget: int, deadline_usec: int) -> int:
	var join: Dictionary = query.way_join
	var way: Dictionary = _ways.get(int(join.way), {})
	var used := 0
	while not way.is_empty():
		var goal_side := join.has("start_path")
		var stations: Array = join.to if goal_side else join.from
		if int(join.index) >= stations.size(): break
		var station: Dictionary = stations[int(join.index)]
		var cap := clampi(int(float(station.distance) * 12.0) + 64, 96, int(_way_config.join_cells))
		if not join.has("search"):
			var step := int(_way_config.station_step)
			var path: Array[Vector3i] = way.path
			var goals := {}
			for i in range(maxi(0, int(station.index) - step), mini(path.size(), int(station.index) + step + 1)): goals[path[i]] = true
			# The goals as they are now: a hauler's search loses the stands of loads claimed meanwhile.
			var from: Array[Vector3i] = []
			if goal_side: from = _goal_roots(query)
			else: from.append(query.start)
			if from.is_empty(): break
			join["search"] = _new_join_search(from, goals)
		var search: Dictionary = join.search
		var before := int(search.expanded)
		_advance_search(search, mini(node_budget - used, cap - before), deadline_usec)
		used += int(search.expanded) - before
		query.chunks.merge(search.chunks)
		if int(search.status) == ProbeResult.REACHABLE:
			join.erase("search")
			if not goal_side:
				join["start_path"] = search.path
				join.index = 0
				continue
			if query.has("goals") and not query.goals.has(search.path.front()): continue # that goal went while the join ran: again
			query.path = _ride_way(way, join.start_path, search.path)
			query.status = ProbeResult.REACHABLE
			query["rode_way"] = true
			for chunk: Vector3i in way.chunks:
				if not query.chunks.has(chunk): query.chunks[chunk] = int(_chunk_revisions.get(chunk, 0))
			query.erase("way_join")
			way.used_msec = Time.get_ticks_msec()
			_ways_ridden += 1
			return used
		if int(search.status) == ProbeResult.UNREACHABLE or int(search.expanded) >= cap:
			join.erase("search")
			join.index += 1
			continue
		return used # out of cells or time for this slice; the join goes on in the next
	if not way.is_empty():
		var again := Time.get_ticks_msec() + int(float(_way_config.join_retry_seconds) * 1000.0)
		if way.no_join.size() > 512: way.no_join.clear()
		if join.has("start_path"):
			for cell: Vector3i in _goal_roots(query): way.no_join[cell] = again
		else: way.no_join[query.start] = again
	if not query.has("ways_tried"): query["ways_tried"] = {}
	query.ways_tried[int(join.way)] = true
	query.erase("way_join")
	query["ways_seen"] = -1
	return used


## A search from several cells at once to any of `goals`, for a join onto a way.
func _new_join_search(from: Array[Vector3i], goals: Dictionary) -> Dictionary:
	var first: Vector3i = goals.keys()[0]
	var query := _new_search(from[0], first, false, true, false)
	query.heap.clear()
	query.g.clear()
	query.status = ProbeResult.SEARCHING
	query["goals"] = goals
	var lo := first
	var hi := first
	for cell: Vector3i in goals:
		lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
		hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
	query["goal_min"] = lo
	query["goal_max"] = hi
	for cell: Vector3i in from:
		if not is_navigable(cell) or query.g.has(cell): continue
		query.g[cell] = 0.0
		query.tie += 1
		_heap_push(query.heap, [_search_heuristic(query, cell), query.tie, cell])
	if query.heap.is_empty(): query.status = ProbeResult.UNREACHABLE
	return query


## The walk from a search's start along `way` to one of its goals: the join from the start, the
## stretch of the way between the two joins, and the join from the goal walked backwards.
func _ride_way(way: Dictionary, start_path: Array, goal_path: Array) -> Array[Vector3i]:
	var path: Array[Vector3i] = []
	path.assign(start_path)
	var kept: Array[Vector3i] = way.path
	var at: int = way.at[start_path.back()]
	var to: int = way.at[goal_path.back()]
	while at != to:
		at += 1 if to > at else -1
		path.append(kept[at])
	for i in range(goal_path.size() - 2, -1, -1): path.append(goal_path[i])
	# A join may cross the way before it ends on it: a cell met twice closes a loop, which is cut out.
	var seen := {}
	var whole: Array[Vector3i] = []
	for cell: Vector3i in path:
		if seen.has(cell):
			var keep: int = seen[cell] + 1
			for i in range(keep, whole.size()): seen.erase(whole[i])
			whole.resize(keep)
		else:
			seen[cell] = whole.size()
			whole.append(cell)
	return whole


## A walk between two cells by a kept way, or none. `long_on_foot` is for a goal near in a line
## that the plain search has just failed to reach.
func _way_path(start: Vector3i, goal: Vector3i, long_on_foot: bool) -> Array[Vector3i]:
	var none: Array[Vector3i] = []
	if _ways.is_empty() or not is_navigable(start) or not is_navigable(goal): return none
	var query := {"start": start, "goal": goal, "adjacent_ok": false, "chunks": {}, "approach_nodes": 0,
		"expanded": int(_way_config.try_after_cells) if long_on_foot else 0,
		"status": ProbeResult.SEARCHING, "path": none}
	while int(query.status) == ProbeResult.SEARCHING:
		if not query.has("way_join") and not _begin_way_join(query): break
		_advance_way_join(query, 1 << 30, 0)
	return query.path


## Cache only a current exact proof for immediate worker execution.
func remember_reachable_path(query: Dictionary) -> void:
	if int(query.get("status", ProbeResult.SEARCHING)) != ProbeResult.REACHABLE \
			or bool(query.adjacent_ok) or not search_is_current(query): return
	var path: Array[Vector3i] = query.path
	if path.is_empty() or path.front() != query.start: return
	var endpoint: Vector3i = path.back()
	if endpoint != query.goal and not query.get("goals", {}).has(endpoint): return
	_path_cache[[query.start, endpoint]] = {"path":path,
		"expires":Time.get_ticks_msec()+PATH_CACHE_TTL_MSEC, "chunks":query.chunks.duplicate()}


## Streaming/mining elsewhere must not repeatedly restart a long route.
## Record every examined cell's clearance/neighbour chunks, including walls
## that were rejected, so opening a previously closed approach still restarts.
func search_is_current(query: Dictionary) -> bool:
	if query.is_empty() or int(query.ladder_revision) != ladder_revision: return false
	if int(query.revision) == navigation_revision: return true
	for chunk: Vector3i in query.chunks:
		if int(query.chunks[chunk]) != int(_chunk_revisions.get(chunk, 0)): return false
	query.revision = navigation_revision
	return true


func _remember_search_area(query: Dictionary, cell: Vector3i) -> void:
	if not bool(query.track_changes): return
	var lo := cell - Vector3i.ONE
	var hi := cell + Vector3i(1, CLEARANCE+1, 1)
	for cx in range(lo.x >> 4, (hi.x >> 4)+1):
		for cy in range(lo.y >> 4, (hi.y >> 4)+1):
			for cz in range(lo.z >> 4, (hi.z >> 4)+1):
				var key := Vector3i(cx,cy,cz)
				if not query.chunks.has(key): query.chunks[key] = int(_chunk_revisions.get(key,0))


func _new_approach_probe(start: Vector3i, goal: Vector3i, adjacent_ok := true, exact_goals: Dictionary = {}) -> Dictionary:
	for route: Dictionary in _ladders.values():
		if bool(route.closing): return {}
	var query := _new_search(goal, start, false, true)
	query.heap.clear()
	query.g.clear()
	query.status = ProbeResult.SEARCHING
	# Every cell that satisfies the forward probe is a reverse-search root.
	var roots: Array[Vector3i] = [goal]
	if not exact_goals.is_empty():
		roots.assign(exact_goals.keys())
	elif adjacent_ok:
		for offset: Vector2i in _DIRS:
			for dy in [-1,0,1]: roots.append(goal + Vector3i(offset.x,dy,offset.y))
	for cell: Vector3i in roots:
		if not is_navigable(cell): continue
		query.g[cell] = 0.0
		query.tie += 1
		_heap_push(query.heap, [_heuristic(cell,start), query.tie, cell])
	query["route_start"] = start
	query["route_goal"] = goal
	if query.heap.is_empty(): query.status = ProbeResult.UNREACHABLE
	return query


## The doc-32 walkability test for one floor cell (cached).
func is_walkable(cell: Vector3i) -> bool:
	if cell.y < 1 or cell.y + CLEARANCE >= WorldData.WORLD_SIZE_Y \
			or cell.x < 0 or cell.x >= WorldData.WORLD_SIZE_X \
			or cell.z < 0 or cell.z >= WorldData.WORLD_SIZE_Z:
		return false
	var chunk_key := Vector3i(cell.x >> 4, cell.y >> 4, cell.z >> 4)
	var chunk_cache: Dictionary = _walkable_cache.get(chunk_key, {})
	if chunk_cache.has(cell):
		return chunk_cache[cell]
	var walkable := _compute_walkable(cell)
	if chunk_cache.is_empty():
		_walkable_cache[chunk_key] = chunk_cache
	chunk_cache[cell] = walkable
	return walkable


## Finds the walkable floor cell of a column near an expected Y (snap helper
## for click targets and spawn points). Returns cell or Vector3i(-1,-1,-1).
func walkable_floor_at(wx: int, wz: int, near_y: int, scan: int = 4) -> Vector3i:
	var offsets: Array[int] = [0]
	for dy in range(1, scan + 1):
		offsets.append(dy)
		offsets.append(-dy)
	for dy in offsets:
		var cell := Vector3i(wx, near_y + dy, wz)
		if is_walkable(cell):
			return cell
	return Vector3i(-1, -1, -1)


## String-pulling support (agent movement smoothing): true if an agent can walk
## a straight FLAT line between two same-level floor-cell centres without
## crossing an unwalkable cell. Samples the segment with a small agent radius —
## the corner-safety margin. Grid paths stay the correctness authority; this
## only lets agents cut the staircase zigzag between waypoints.
func line_walkable_flat(a: Vector3i, b: Vector3i, radius: float = 0.3) -> bool:
	return line_walkable_flat_from(Vector3(a) + Vector3(.5,1,.5), b, radius)


## Moving actors are usually between cell centres. Checking a parallel line
## from current_cell() can approve a shortcut that steps off a narrow deck's corner.
func line_walkable_flat_from(position: Vector3, b: Vector3i, radius: float = 0.3) -> bool:
	var a := Vector3i(floori(position.x), roundi(position.y)-1, floori(position.z))
	if a.y != b.y or not is_walkable(a) or not is_walkable(b):
		return false
	# Recentring stays entirely inside one known-clear, supported cell. An
	# interrupted actor may already be within the corner margin of its edge;
	# requiring that margin here would prevent it from moving back to safety.
	if a == b: return true
	var from := Vector2(position.x, position.z)
	var to := Vector2(float(b.x) + 0.5, float(b.z) + 0.5)
	var length := from.distance_to(to)
	if length < 0.001:
		return true
	var dir := (to - from) / length
	var side := Vector2(-dir.y, dir.x) * radius
	var t := 0.0
	while t <= length:
		var p := from + dir * t
		for offset in [Vector2.ZERO, side, -side]:
			var q: Vector2 = p + offset
			var sample := Vector3i(floori(q.x), a.y, floori(q.y))
			if not is_walkable(sample):
				return false
		t += 0.25
	return true


func get_stats() -> Dictionary:
	return {
		"paths_served": _paths_served,
		"path_cache_hits": _path_cache_hits,
		"path_cache_size": _path_cache.size(),
		"probes_run": _probes_run,
		"walkable_chunks_cached": _walkable_cache.size(),
		"nodes_expanded_total": _nodes_expanded_total,
		"ways_kept": _ways.size(),
		"ways_ridden": _ways_ridden,
		"long_search_waits": _long_waits,
		"no_ways_kept": _no_ways.size(),
	}


func clear_runtime_state() -> void:
	_chunk_revisions.clear()
	_ladders.clear()
	_ladder_changes.clear()
	_rebuild_ladders()
	forget_ways()
	_ways_ridden = 0
	_long_waits = 0
	_walkable_cache.clear()
	_path_cache.clear()
	_paths_served = 0
	_path_cache_hits = 0
	_probes_run = 0
	_nodes_expanded_total = 0


# ── Walkability ───────────────────────────────────────────────────────────────

func _compute_walkable(cell: Vector3i) -> bool:
	if not BlockRegistry.is_solid(_block_id(cell.x, cell.y, cell.z)):
		return false
	for k in range(1, CLEARANCE + 1):
		var above := Vector3i(cell.x, cell.y + k, cell.z)
		if _block_id(above.x, above.y, above.z) != BlockRegistry.AIR_ID:
			return false
		if PlacedEntityRegistry.occupies(above):
			return false
	return true


## Real block where a chunk exists; deterministic generated block elsewhere.
func _block_id(wx: int, wy: int, wz: int) -> int:
	return WorldData.get_live_block(wx,wy,wz)


# ── A* core ───────────────────────────────────────────────────────────────────

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const _DIAGS: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

func _astar(start: Vector3i, goal: Vector3i, max_nodes: int, adjacent_ok: bool) -> Array[Vector3i]:
	var query := _new_search(start, goal, adjacent_ok)
	_advance_search(query, max_nodes, 0)
	var result: Array[Vector3i] = query.path
	return result


func _new_search(start: Vector3i, goal: Vector3i, adjacent_ok: bool, track_changes := false, validate_goal := true) -> Dictionary:
	# Binary min-heap of [f, tie, cell]; g + came-from maps.
	var heap: Array = []
	var path: Array[Vector3i] = []
	var status := ProbeResult.SEARCHING
	if not is_navigable(start) or (validate_goal and not adjacent_ok and not is_navigable(goal)):
		status = ProbeResult.UNREACHABLE
	else:
		_heap_push(heap, [_heuristic(start, goal), 0, start])
	var query := {"start":start, "goal":goal, "adjacent_ok":adjacent_ok, "heap":heap,
		"g":{start:0.0}, "came":{}, "closed":{}, "tie":0, "expanded":0,
		"status":status, "path":path, "revision":navigation_revision,
		"chunks":{}, "ladder_revision":ladder_revision, "track_changes":track_changes}
	_remember_search_area(query,start)
	_remember_search_area(query,goal)
	return query


func _advance_search(query: Dictionary, node_budget: int, deadline_usec: int) -> void:
	if int(query.status) != ProbeResult.SEARCHING: return
	var start: Vector3i = query.start
	var goal: Vector3i = query.goal
	var heap: Array = query.heap
	var g: Dictionary = query.g
	var came: Dictionary = query.came
	var closed: Dictionary = query.closed
	var goals: Dictionary = query.get("goals", {})
	var floor_filter: Callable = query.get("floor_filter",Callable())
	var slice_nodes := 0
	while not heap.is_empty():
		if slice_nodes >= node_budget or (deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec): return
		var top: Array = _heap_pop(heap)
		var current: Vector3i = top[2]
		if closed.has(current):
			continue
		closed[current] = true
		_remember_search_area(query,current)
		slice_nodes += 1
		query.expanded += 1
		_nodes_expanded_total += 1

		var reached := goals.has(current) if not goals.is_empty() else \
			(current == goal or (bool(query.adjacent_ok) and _lateral_adjacent(current, goal)))
		if reached:
			query.path = _reconstruct(came, current)
			query.status = ProbeResult.REACHABLE
			return

		var g_cur: float = g[current]
		for neighbor: Vector3i in _ladder_neighbors(current, query.get("route_start",start), query.get("route_goal",goal)):
			if floor_filter.is_valid() and not floor_filter.call(neighbor): continue
			if closed.has(neighbor): continue
			var route: Dictionary = ladder_at(current) if _rungs.has(current) else ladder_at(neighbor)
			var g_new := g_cur + (1.0 / maxf(.1, float(route.speed)) if neighbor.y != current.y else COST_LATERAL)
			if g.has(neighbor) and g_new >= float(g[neighbor]): continue
			g[neighbor] = g_new
			came[neighbor] = current
			query.tie += 1
			_heap_push(heap, [g_new + _search_heuristic(query, neighbor), query.tie, neighbor])
		if not is_walkable(current): continue
		for dir: Vector2i in _DIRS:
			var nx := current.x + dir.x
			var nz := current.z + dir.y
			# At most one walkable floor exists among y-1/y/y+1 in a column
			# (a walkable floor's clearance forbids another directly above).
			for dy: int in [0, 1, -1]:
				var neighbor := Vector3i(nx, current.y + dy, nz)
				if floor_filter.is_valid() and not floor_filter.call(neighbor): continue
				if closed.has(neighbor) or not is_walkable(neighbor):
					continue
				var step_cost := COST_LATERAL
				if dy > 0:
					step_cost = COST_UP
				elif dy < 0:
					step_cost = COST_DOWN
				var g_new := g_cur + step_cost
				if g.has(neighbor) and g_new >= float(g[neighbor]):
					break
				g[neighbor] = g_new
				came[neighbor] = current
				query.tie += 1
				_heap_push(heap, [g_new + _search_heuristic(query, neighbor), query.tie, neighbor])
				break   # one floor per column — stop scanning dy

		# Flat diagonals (no corner cutting): destination at the SAME level,
		# and both cardinal in-between cells walkable.
		for dir: Vector2i in _DIAGS:
			var neighbor := Vector3i(current.x + dir.x, current.y, current.z + dir.y)
			if floor_filter.is_valid() and (not floor_filter.call(neighbor) or not floor_filter.call(Vector3i(current.x+dir.x,current.y,current.z)) or not floor_filter.call(Vector3i(current.x,current.y,current.z+dir.y))): continue
			if closed.has(neighbor) or not is_walkable(neighbor):
				continue
			if not is_walkable(Vector3i(current.x + dir.x, current.y, current.z)):
				continue
			if not is_walkable(Vector3i(current.x, current.y, current.z + dir.y)):
				continue
			var g_new := g_cur + COST_DIAGONAL
			if g.has(neighbor) and g_new >= float(g[neighbor]):
				continue
			g[neighbor] = g_new
			came[neighbor] = current
			query.tie += 1
			_heap_push(heap, [g_new + _search_heuristic(query, neighbor), query.tie, neighbor])
	query.status = ProbeResult.UNREACHABLE


## Multi-position work searches use distance to the goals' bounding box: a
## cheap distance estimate, independent of how many blocks were designated. Every
## goal still requires an exact match; empty space in the box is not success.
func _search_heuristic(query: Dictionary, cell: Vector3i) -> float:
	if query.has("goal_min"):
		var lo: Vector3i = query.goal_min
		var hi: Vector3i = query.goal_max
		return _heuristic_to_box(cell,lo,hi)
	if bool(query.adjacent_ok):
		# A superset of the accepted neighbouring stands is still a lower bound.
		var goal: Vector3i = query.goal
		return _heuristic_to_box(cell,goal-Vector3i.ONE,goal+Vector3i.ONE)
	return _heuristic(cell,query.goal)


## Consistent lower bounds on the same route, combined with max. On ordinary
## terrain, octile XZ pays 1 per cardinal: an ascent adds only 0.2, a descent
## discounts 0.1. A very fast ladder may make climb + downhill cheaper than
## flat travel, so cap that horizontal cost and its height adjustment too.
## Each bound changes by at most the cost of a legal edge; their maximum is
## also consistent, so closed A* nodes need not be reopened.
func _heuristic(a: Vector3i, b: Vector3i) -> float:
	return _heuristic_to_box(a,b,b)


func _heuristic_to_box(a: Vector3i, lo: Vector3i, hi: Vector3i) -> float:
	var dx := absi(a.x - clampi(a.x,lo.x,hi.x))
	var dz := absi(a.z - clampi(a.z,lo.z,hi.z))
	var cardinal := minf(COST_LATERAL, COST_DOWN + _min_climb_cost)
	var horizontal := cardinal * float(maxi(dx,dz)) + (COST_DIAGONAL-cardinal) * float(mini(dx,dz))
	# Minimise each bound over the goal box independently. The horizontal
	# bound gets its largest descent discount at the LOWEST goal, which need
	# not be the nearest goal height used by the vertical bound.
	var lowest_dy := lo.y - a.y
	var slope := minf(COST_UP-cardinal, _min_climb_cost) if lowest_dy >= 0 else cardinal-COST_DOWN
	var dy := clampi(a.y,lo.y,hi.y) - a.y
	var vertical := _min_climb_cost * dy if dy >= 0 else _min_vertical_cost * -dy
	return maxf(horizontal + slope * lowest_dy, vertical)


func _lateral_adjacent(a: Vector3i, b: Vector3i) -> bool:
	return absi(a.x - b.x) + absi(a.z - b.z) == 1 and absi(a.y - b.y) <= 1


func _reconstruct(came: Dictionary, current: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = [current]
	while came.has(current):
		current = came[current]
		path.push_front(current)
	return path


# ── Binary heap (min on element[0], tie-break element[1]) ─────────────────────

func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		@warning_ignore("integer_division")
		var parent := (i - 1) / 2
		if _heap_less(heap[i], heap[parent]):
			var tmp = heap[i]
			heap[i] = heap[parent]
			heap[parent] = tmp
			i = parent
		else:
			break


func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var i := 0
		var n := heap.size()
		while true:
			var smallest := i
			var l := i * 2 + 1
			var r := i * 2 + 2
			if l < n and _heap_less(heap[l], heap[smallest]):
				smallest = l
			if r < n and _heap_less(heap[r], heap[smallest]):
				smallest = r
			if smallest == i:
				break
			var tmp = heap[i]
			heap[i] = heap[smallest]
			heap[smallest] = tmp
			i = smallest
	return top


func _heap_less(a: Array, b: Array) -> bool:
	if float(a[0]) != float(b[0]):
		return float(a[0]) < float(b[0])
	return int(a[1]) < int(b[1])


# ── Invalidation (doc 32: rebuild lazily on change) ──────────────────────────

## Main-thread mining commits need fresh floors before the worker snaps or
## pulls its next block. The deferred chunk signal remains the general path.
func refresh_mined_block(block: Vector3i) -> void:
	_on_chunk_dirtied(block.x >> 4,block.y >> 4,block.z >> 4)


func _on_chunk_dirtied(cx: int, cy: int, cz: int) -> void:
	_invalidate_chunk(Vector3i(cx, cy, cz))
	# A floor cell's walkability depends on CLEARANCE air blocks *above* it,
	# which can live in the chunk above the floor's own chunk. The worldgen
	# path (WorldData.submit_chunk) dirties all six neighbours, but the
	# gameplay path (WorldData.set_block → mark_chunk_dirty) dirties only the
	# edited chunk — so a block mined in this chunk's bottom rows must also
	# refresh cached walkability for floors in the chunk below (mirrors the
	# downward CLEARANCE extension in _on_occupancy_changed). Without this,
	# floors exposed near vertical chunk boundaries (y = 15/31/47…) stayed
	# cached unwalkable until an unrelated invalidation.
	if cy > 0:
		_invalidate_chunk(Vector3i(cx, cy - 1, cz))


func _on_occupancy_changed(box_min: Vector3i, box_size: Vector3i) -> void:
	# Occupancy affects walkability of cells whose CLEARANCE intersects the box,
	# so extend down by the clearance height before mapping to chunks.
	var lo := Vector3i(box_min.x, maxi(box_min.y - CLEARANCE, 0), box_min.z)
	var hi := box_min + box_size - Vector3i.ONE
	for cx in range(lo.x >> 4, (hi.x >> 4) + 1):
		for cy in range(lo.y >> 4, (hi.y >> 4) + 1):
			for cz in range(lo.z >> 4, (hi.z >> 4) + 1):
				_invalidate_chunk(Vector3i(cx, cy, cz))


func _invalidate_chunk(chunk_key: Vector3i) -> void:
	navigation_revision += 1
	_chunk_revisions[chunk_key] = int(_chunk_revisions.get(chunk_key,0)) + 1
	_walkable_cache.erase(chunk_key)
	for id: int in _way_chunks.get(chunk_key, {}): _ways_changed[id] = true
	if _path_cache.is_empty():
		return
	var stale: Array = []
	for key in _path_cache:
		var chunks: Dictionary = (_path_cache[key] as Dictionary)["chunks"]
		if chunks.has(chunk_key):
			stale.append(key)
	for key in stale:
		_path_cache.erase(key)


func _path_chunk_set(path: Array[Vector3i]) -> Dictionary:
	# Diagonal corner checks and headroom can depend on neighbouring chunks,
	# even when none of the route's own floor cells lies in those chunks.
	var query := {"track_changes":true, "chunks":{}}
	for cell in path:
		_remember_search_area(query,cell)
	return query.chunks
