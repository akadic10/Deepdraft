extends "res://scripts/tests/DwarfLongWayTest.gd"

## Regression for the far hauls of the season run of 2026-11-25 (doc 326). Wood lay 200 steps from the
## store and was not carried in: up to 24 searches crossed the same ground at once, none ended, and six
## bushes marked across the river sent every free dwarf's search to its limit of 24,000 cells. Checked
## here on the grid itself, in the long-way fixture's walled pocket and a sealed yard:
##   1. A long way that a job's search finds is kept, and the next search between places near its ends
##      rides it for a few hundred cells. The ride is a walk a dwarf can make, little longer than the
##      shortest. A walk of full allowance rides it too.
##   2. Ground that changes beside a kept way leaves it; a rock on it drops it, and the next search
##      finds the way round and keeps that.
##   3. One long search advances at a time: the other gives it its turns and opens nothing.
##   4. A search that ends without a way is remembered: the next from the same ground to that goal, or
##      to one beside it, is answered at once, and a goal elsewhere is searched as ever.
##   5. A long search set aside unfinished is taken up again by a search it would answer.
var probe   # WorkRouteProbe, loaded once the autoloads it names exist
const HALL := Vector3i(40,20,39)
const HALL_2 := Vector3i(44,20,36)
const POCKET_2 := Vector3i(46,20,56)
const POCKET_EAST := Vector3i(100,20,60)
const POCKET_WEST := Vector3i(20,20,100)
const YARD := Vector3i(80,20,24)      # in the sealed yard
const YARD_2 := Vector3i(84,20,28)


func _run() -> void:
	create_timer(150).timeout.connect(func(): push_error("Known ways test timed out"); quit(1))
	await _setup_crafting_fixture()
	nav = root.get_node("NavGrid")
	probe = load("res://scripts/components/WorkRouteProbe.gd")
	_build_pocket()
	_build_yard()
	await process_frame; await process_frame

	_kept_and_ridden()
	_changed_ground()
	_one_at_a_time()
	await _no_way_remembered()
	_taken_up_again()
	for failure in failures: push_error(failure)
	print("KNOWN_WAYS_OK" if failures.is_empty() else "KNOWN_WAYS_FAIL: %s" % str(failures))
	quit(0 if failures.is_empty() else 1)


## A wall four high round x 70..90, z 14..34 with no gap: nothing inside can be reached.
func _build_yard() -> void:
	var rock: int = blocks.get_id("base:terrain:rock:rock01")
	world.begin_edit_batch()
	for y in range(21,25):
		for i in range(70,91):
			for cell: Vector2i in [Vector2i(i,14), Vector2i(i,34), Vector2i(70,i-56), Vector2i(90,i-56)]:
				world.set_block(cell.x,y,cell.y,rock)
	world.end_edit_batch()


## A job's search to one cell, slice by slice, until it has an answer.
func _job(query: Dictionary, from: Vector3i, goal: Vector3i, slices := 600, cells := 500) -> int:
	var result: int = nav.ProbeResult.SEARCHING
	for i in slices:
		result = probe.advance_job(query,from,goal,cells,0,false,{goal:true})
		if result != nav.ProbeResult.SEARCHING: break
	return result


func _opened(query: Dictionary) -> int:
	return int(query.get("expanded",0))-int(query.get("approach_nodes",0))


## Whether `path` is a walk from `from` to `to` that a dwarf can make: each step a step, no cell twice.
func _is_walk(path: Array, from: Vector3i, to: Vector3i) -> bool:
	if path.is_empty() or path.front() != from or path.back() != to: return false
	var seen := {}
	for i in path.size():
		if seen.has(path[i]): return false
		seen[path[i]] = true
		if i > 0 and not nav._step_ok(path[i-1],path[i]): return false
	return true


func _rock(cell: Vector3i, on: bool) -> void:
	var id: int = blocks.get_id("base:terrain:rock:rock01") if on else blocks.AIR_ID
	for y in range(21,25):
		world.set_block(cell.x,y,cell.z,id)
		nav.refresh_mined_block(Vector3i(cell.x,y,cell.z))


func _kept_and_ridden() -> void:
	nav.forget_ways()
	var first := {}
	_expect(_job(first,HALL,NEAR) == nav.ProbeResult.REACHABLE and _opened(first) > 3000 and first.path.size() > 150,
		"the first search from the hall into the pocket goes the long way round (%d cells, %d steps)" % [_opened(first),first.path.size()])
	_expect(int(nav.get_stats().ways_kept) == 1,"and its way is kept")
	var second := {}
	_expect(_job(second,HALL_2,POCKET_2) == nav.ProbeResult.REACHABLE and bool(second.get("rode_way",false)),"a search between places near its two ends rides it")
	_expect(int(second.expanded) < 1000,"for a few hundred cells, not the ground again (%d)" % int(second.expanded))
	_expect(_is_walk(second.path,HALL_2,POCKET_2),"the ride is a walk a dwarf can make, from the one cell to the other")
	var plain := {"search_ceiling":24000}
	while nav.advance_reachability(plain,HALL_2,POCKET_2,4000,0,false,{POCKET_2:true}) == nav.ProbeResult.SEARCHING: pass
	_expect(not plain.path.is_empty() and second.path.size() <= plain.path.size()+30,
		"and little longer than the shortest (%d steps against %d)" % [second.path.size(),plain.path.size()])
	# A walk out of the pocket: the plain search opens 6,000 cells and finds nothing. By the way,
	# walked the other way round, it is found.
	nav._path_cache.clear()
	var from := Vector3i(44,20,58)
	var to := Vector3i(42,20,37)
	_expect(nav._astar(from,to,nav.DEFAULT_MAX_NODES,false).is_empty(),"a walk's own search cannot find the way out of the pocket")
	_expect(_is_walk(nav.find_path(from,to),from,to),"but the walk rides the kept way out, backwards")
	_expect(nav.find_path(to,Vector3i(43,20,37)).size() == 2,"and a step next door is still the plain search's")


func _changed_ground() -> void:
	nav.forget_ways()
	var first := {}
	_job(first,HALL,NEAR)
	_expect(nav._ways.size() == 1,"one way is kept")
	var way: Dictionary = nav._ways.values()[0]
	var middle: Vector3i = way.path[way.path.size()/2]
	# A cell to stand on two blocks or more from every cell of the way, so no step of it passes its corner.
	var beside := Vector3i(-1,-1,-1)
	for dx in range(-6,7):
		for dz in range(-6,7):
			var cell := middle+Vector3i(dx,0,dz)
			if beside.x >= 0 or not nav.is_walkable(cell): continue
			var clear := true
			for x in range(-1,2):
				for z in range(-1,2):
					if way.at.has(cell+Vector3i(x,0,z)): clear = false
			if clear: beside = cell
	_expect(beside.x >= 0,"the fixture has ground beside the way")
	_rock(beside,true)
	var again := {}
	_expect(_job(again,HALL_2,POCKET_2) == nav.ProbeResult.REACHABLE and bool(again.get("rode_way",false)) and int(nav.get_stats().ways_kept) == 1,
		"a rock put up beside a kept way leaves it, and it is ridden still")
	_rock(middle,true)
	var blocked := {}
	_expect(_job(blocked,HALL_2,POCKET_2) == nav.ProbeResult.REACHABLE and not bool(blocked.get("rode_way",false)) and _opened(blocked) > 3000,
		"a rock on it drops it: the next search goes over the ground again (%d cells)" % _opened(blocked))
	_expect(_is_walk(blocked.path,HALL_2,POCKET_2) and not blocked.path.has(middle) and int(nav.get_stats().ways_kept) == 1,"finds the way round the rock, and keeps that")
	_rock(beside,false)
	_rock(middle,false)


func _one_at_a_time() -> void:
	nav.forget_ways()
	var first := {}
	var other := {}
	for round in 8:
		probe.advance_job(first,HALL,POCKET_EAST,300,0,false,{POCKET_EAST:true})
		probe.advance_job(other,HALL,POCKET_WEST,300,0,false,{POCKET_WEST:true})
	_expect(_opened(other) == 0 and _opened(first) >= 4500,
		"of two searches for far places the first has every turn (%d cells) and the other opens nothing (%d)" % [_opened(first),_opened(other)])
	_expect(_job(first,HALL,POCKET_EAST) == nav.ProbeResult.REACHABLE and _job(other,HALL,POCKET_WEST) == nav.ProbeResult.REACHABLE and _is_walk(other.path,HALL,POCKET_WEST),
		"both end with their ways, the other after the first")


func _no_way_remembered() -> void:
	nav.forget_ways()
	var first := {}
	_expect(_job(first,HALL,YARD) == nav.ProbeResult.UNREACHABLE and _opened(first) > 6000,"a search for a place in the sealed yard runs out of ground (%d cells)" % _opened(first))
	var same := {}
	_expect(_job(same,HALL_2,YARD,1) == nav.ProbeResult.UNREACHABLE and int(same.get("expanded",0)) == 0,"the next search for it, from ground the first covered, is answered at once")
	var beside := {}
	_expect(_job(beside,HALL_2,YARD_2,1) == nav.ProbeResult.UNREACHABLE and int(beside.get("expanded",0)) == 0,"and so is one for another place in the yard")
	var reachable := {}
	_expect(_job(reachable,HALL_2,NEAR) == nav.ProbeResult.REACHABLE,"a place that can be reached is found as ever")
	var keep: float = nav._way_config.no_way_seconds
	nav._way_config["no_way_seconds"] = 0.05
	await create_timer(0.15).timeout
	var later := {}
	_expect(_job(later,HALL_2,YARD) == nav.ProbeResult.UNREACHABLE and _opened(later) > 6000,"once the answer is old the ground is searched again")
	nav._way_config["no_way_seconds"] = keep

	# A search stopped at its limit knows less: it answers for its goal and for goals beside it only.
	nav.forget_ways()
	var supervision: Dictionary = tasks.get_config_section("supervision")
	var ceiling: int = supervision.maximum_search_nodes
	supervision["maximum_search_nodes"] = nav.DEFAULT_MAX_NODES
	var stopped := {}
	_expect(_job(stopped,HALL,YARD) == nav.ProbeResult.BUDGET_EXHAUSTED,"with a small limit the search for the yard stops unfinished")
	var near_it := {}
	_expect(_job(near_it,HALL_2,YARD_2,1) == nav.ProbeResult.BUDGET_EXHAUSTED and near_it.has("answered") and int(near_it.get("expanded",0)) == 0,
		"a goal five blocks from that one has the same answer at once")
	var elsewhere := {}
	_job(elsewhere,HALL_2,NEAR)
	_expect(not elsewhere.has("answered") and _opened(elsewhere) > 1000,"a goal a long way from it is searched for itself (%d cells)" % _opened(elsewhere))
	supervision["maximum_search_nodes"] = ceiling


func _taken_up_again() -> void:
	nav.forget_ways()
	var turn: int = nav._way_config.long_turn_cells
	nav._way_config["long_turn_cells"] = 1000
	var hopeless := {}
	var far := {}
	var passed := false
	for round in 400:
		probe.advance_job(hopeless,HALL,YARD,300,0,false,{YARD:true})
		var result: int = probe.advance_job(far,HALL,POCKET_EAST,300,0,false,{POCKET_EAST:true})
		passed = passed or (_opened(far) > 0 and int(hopeless.status) == nav.ProbeResult.SEARCHING)
		if result != nav.ProbeResult.SEARCHING: break
	_expect(passed and int(far.status) == nav.ProbeResult.REACHABLE and int(hopeless.status) == nav.ProbeResult.SEARCHING,
		"after its turn a search that will find nothing gives way, and the other ends with its way")
	var covered := _opened(hopeless)
	var asker := {}
	var result := _job(asker,HALL_2,YARD)
	_expect(result == nav.ProbeResult.UNREACHABLE and asker.has("answered") and _opened(asker) <= 1000,
		"a new search for the same place, from beside where the first began, opens little of its own (%d cells)" % _opened(asker))
	_expect(int(hopeless.status) == nav.ProbeResult.UNREACHABLE and _opened(hopeless) > covered,
		"it gave its turns to the search set aside, which went on from %d cells to its end at %d" % [covered,_opened(hopeless)])
	nav._way_config["long_turn_cells"] = turn
