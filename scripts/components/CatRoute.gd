extends RefCounted

## A bounded, resumable search for the colony cat's way (doc 321, step 2), over the cells its own
## navigation hops between (AnimalNavigation, with the cat's two cells of clearance: never the dwarves'
## NavGrid, Hard Rule 4). It looks for one of a set of goal cells (A*, by the shortest way in hops), or,
## with no goals, for the nearest cell an `accept` test takes (breadth first). It looks no farther than
## `radius` blocks from where it began, at most `nodes` cells in all, and `advance(budget, deadline)` looks at
## that many more, or for that long, and says where it stands. Once FOUND, `path` runs from the start to the goal and
## `step_from(cell)` is the cell the cat hops to next, and `walk` hops it there. Nothing is saved: a cat restored from a save
## begins its search afresh.

const Navigation = preload("res://scripts/components/AnimalNavigation.gd")
## `step_from` for a cell that is not on the route.
const OFF := Vector3i(-1, -1, -1)
enum State { SEARCHING, FOUND, NONE }
enum Walk { ARRIVED, WALKING, LOST }

## From the start's cell to the goal's, once the search has found it.
var path: Array[Vector3i] = []
var _start: Vector3i
var _clearance: int
var _radius: float
var _nodes: int
var _goals := {}                        # cell -> true
var _columns: Array[Vector2i] = []      # the goals' columns: the estimate's targets
var _accept: Callable
var _greed := 1.0
var _open := {}                         # hops so far + estimate -> the cells at it, the last looked at first
var _low := 0                           # the lowest key of _open
var _cost := {}                         # cell -> hops from the start
var _parent := {}                       # cell -> the cell before it on the way
var _closed := {}
var _looked := 0
var _state := State.SEARCHING


## A search from `start` for one of `goals` or, with none, for a cell `accept` (a Callable taking a cell)
## says yes to. A `greed` over 1 makes the search lean toward the goals, looking at far fewer cells where
## a wall is in the way, for a way a little longer than the shortest.
func _init(start: Vector3i, clearance: int, radius: float, nodes: int, goals: Array[Vector3i], accept := Callable(), greed := 1.0) -> void:
	_start = start
	_clearance = clearance
	_radius = radius
	_nodes = nodes
	_accept = accept
	_greed = greed
	for goal: Vector3i in goals:
		_goals[goal] = true
		_columns.append(Vector2i(goal.x, goal.z))
	_cost[start] = 0
	_low = _estimate(start)
	_push(start)


## Looks at up to `budget` more cells, or until `deadline` (Time.get_ticks_usec, 0 for none) has come, and
## says where the search stands. It always looks at one.
func advance(budget: int, deadline := 0) -> State:
	for step in range(budget):
		if _state != State.SEARCHING or (step > 0 and deadline > 0 and Time.get_ticks_usec() >= deadline): break
		var cell := _pop()
		if cell == OFF:
			_state = State.NONE
			break
		if _closed.has(cell): continue
		_closed[cell] = true
		if _goals.has(cell) or (_accept.is_valid() and bool(_accept.call(cell))):
			_build(cell)
			_state = State.FOUND
			break
		_looked += 1
		if _looked >= _nodes:
			_state = State.NONE
			break
		for next: Vector3i in Navigation.neighbors(cell, _clearance):
			if _closed.has(next) or Vector2(next.x - _start.x, next.z - _start.z).length() > _radius: continue
			var hops: int = int(_cost[cell]) + 1
			if _cost.has(next) and hops >= int(_cost[next]): continue
			_cost[next] = hops
			_parent[next] = cell
			_push(next)
	return _state


## The cell to hop to from `cell`, `cell` itself at the goal, or OFF when `cell` is not on the route.
func step_from(cell: Vector3i) -> Vector3i:
	var index := path.find(cell)
	if index < 0: return OFF
	return path[mini(index + 1, path.size() - 1)]


## One hop along the route when the cat is between hops, under `activity_code`: ARRIVED when it stands
## on the route's last cell, LOST when it is off the route or the next hop is no longer legal (the
## ground changed).
func walk(cat: Node3D, activity_code: String) -> Walk:
	if not cat.is_free(): return Walk.WALKING
	var next := step_from(cat.cell)
	if next == OFF: return Walk.LOST
	if next == cat.cell: return Walk.ARRIVED
	if next not in cat.hop_cells(): return Walk.LOST
	cat.hop_to(next, activity_code)
	return Walk.WALKING


## How many cells the search has looked at.
func looked() -> int:
	return _looked


func _push(cell: Vector3i) -> void:
	var key: int = int(_cost[cell]) + _estimate(cell)
	if not _open.has(key): _open[key] = []
	(_open[key] as Array).append(cell)
	_low = mini(_low, key)


## The next cell to look at: of the fewest hops so far plus the least still to go, the last pushed.
func _pop() -> Vector3i:
	while not _open.is_empty():
		var cells: Array = _open.get(_low, [])
		if not cells.is_empty(): return cells.pop_back()
		_open.erase(_low)
		_low += 1
	return OFF


## The least hops the goals' columns can still be away, times the greed: with a greed of 1 it is never
## more than the real way, so the way found is the shortest. Zero with no goals.
func _estimate(cell: Vector3i) -> int:
	var least := 0
	for index in range(_columns.size()):
		var column := _columns[index]
		var away := absi(cell.x - column.x) + absi(cell.z - column.y)
		if index == 0 or away < least: least = away
	return ceili(float(least) * _greed)


func _build(goal: Vector3i) -> void:
	path = []
	var at := goal
	while at != _start:
		path.push_front(at)
		at = _parent[at]
	path.push_front(_start)
