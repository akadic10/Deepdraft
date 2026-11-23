extends RefCounted

## Cliff passes (doc 43, "Cliff passes"): clefts cut through the cliffs between shelves, so the
## shelves can be walked between. Seeded, with no scene, registry or global RNG. WorldGenerator
## runs it after the river and before the caves, so everything later reads a cleft as natural
## ground.
##
## The dry ground is first sorted into walking areas: columns joined by a dwarf's step. A place is
## where a cleft fits on one plate edge between two areas. `base` is the lower shelf's first
## column at the cliff, `out` points from the cliff over the lower shelf and `along` runs along the
## cliff. _column(place, a, d) is the column a along from the middle and d out, where 1 is the
## lower shelf's first column and 0 and below lie in the upper shelf.

# All "/" between two ints in this file are intentional, exact integer divisions.
@warning_ignore_start("integer_division")

const WorldSize = preload("res://scripts/systems/WorldSize.gd")
const SIZE := WorldSize.WORLD_SIZE_X
## A dwarf's step up or down (doc 32).
const STEP := 1

var _seed := 0
var _heights: PackedInt32Array
var _water: PackedInt32Array
var _banks: Dictionary
var _reserved := Rect2i()
var _floor_half := 0
var _mouth_half := 0
var _mouth_depth := 0
var _landing := 0
var _wall_rise_min := 0
var _wall_rise_spread := 1
var _straight := 0
var _beyond := 0
var _away := 0
var _edge := 0
var _one_in := 1
var _min_area := 0
var _salt := 0

var _plate := 32                     # a plate's side, in columns
var _plates := 32                    # plates along one side of the world
var _wet_plates: PackedByteArray     # per plate: 1 where it holds water or a bank

# Walking areas. A run is a stretch of one row that a dwarf walks along; runs join across rows.
var _row_runs: Array = []            # per row: [first column, length] for each run
var _row_links: Array = []           # per row: [run here, run in the row before] for each join
var _row_start: PackedInt32Array     # per row: the number of its first run among all runs
var _area: PackedInt32Array          # per run: towards the run its walking area is named after
var _area_columns: PackedInt32Array  # per area: how many columns it holds


## Cuts the passes into `heights`. `banks` are the columns beside water, and `reserved` is ground
## no pass may come near. Returns:
##   passes   one record a cleft: base, out, along, low, up, foot, head (the walk's two ends)
##   columns  column index -> true for every column of a pass: its floor, leaning walls and
##            levelled mouth, and the landing kept open at its head
##   places   how many plate edges could take a cleft
##   areas    walking areas of the least size or more, the summit aside
##   apart    how many of those the passes leave outside the largest web
##   left     those areas: `at` their first column and how many `columns` they hold
func cut(seed_value: int, macro: Dictionary, heights: PackedInt32Array, water: PackedInt32Array,
		banks: Dictionary, profile: Dictionary, summit_y: int, reserved := Rect2i()) -> Dictionary:
	_seed = seed_value
	_heights = heights
	_water = water
	_banks = banks
	_reserved = reserved
	_floor_half = int(profile.floor_width) / 2
	_mouth_half = int(profile.mouth_width) / 2
	_mouth_depth = int(profile.mouth_depth)
	_landing = int(profile.landing_depth)
	_wall_rise_min = int(profile.wall_rise_min)
	_wall_rise_spread = maxi(1, int(profile.wall_rise_spread))
	_straight = int(profile.straight_run)
	_beyond = int(profile.shelf_beyond)
	_away = int(profile.water_distance)
	_edge = int(profile.edge_distance)
	_one_in = maxi(1, int(profile.one_in))
	_min_area = int(profile.min_area_columns)
	_salt = int(profile.salt)
	_plate = int(macro.macro_size)
	_plates = int(macro.macro_count)
	_wet_plates = PackedByteArray()
	_wet_plates.resize(_plates * _plates)
	var plate_water: PackedInt32Array = macro.water_index
	for plate in plate_water.size():
		if plate_water[plate] >= 0: _wet_plates[plate] = 1
	for col: Vector2i in banks: _wet_plates[(col.x / _plate) * _plates + col.y / _plate] = 1
	_sort_ground()
	var places := _places(macro, summit_y)
	var chosen := _choose(places)
	var columns: Dictionary = {}
	var passes: Array[Dictionary] = []
	for place: Dictionary in chosen:
		_cut(place, columns)
		var foot := _column(place, 0, _mouth_depth + 1)
		var head := _column(place, 0, 1 - (int(place.up) - int(place.low)))
		passes.append({"base": place.base, "out": place.out, "along": place.along, "low": place.low, "up": place.up,
			"foot": Vector3i(foot.x, place.low, foot.y), "head": Vector3i(head.x, place.up, head.y)})
	var result := _web(chosen, summit_y)
	result.merge({"passes": passes, "columns": columns, "places": places.size()})
	return result


# -- Walking areas ---------------------------------------------------------------

## Sorts every dry column into its walking area. Rows are read on worker threads, each writing
## only its own row; the joins between rows are then made here.
func _sort_ground() -> void:
	_row_runs.resize(SIZE)
	_row_links.resize(SIZE)
	for work: Callable in [_sort_row, _link_row]:
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, SIZE, -1, false, "walking areas"))
	_row_start = PackedInt32Array()
	_row_start.resize(SIZE + 1)
	for x in SIZE: _row_start[x + 1] = _row_start[x] + (_row_runs[x] as PackedInt32Array).size() / 2
	var total := _row_start[SIZE]
	_area = PackedInt32Array()
	_area.resize(total)
	for run in total: _area[run] = run
	for x in range(1, SIZE):
		var links: PackedInt32Array = _row_links[x]
		for i in range(0, links.size(), 2): _join(_row_start[x] + links[i], _row_start[x - 1] + links[i + 1])
	_area_columns = PackedInt32Array()
	_area_columns.resize(total)
	for x in SIZE:
		var runs: PackedInt32Array = _row_runs[x]
		for i in range(0, runs.size(), 2): _area_columns[_find(_row_start[x] + i / 2)] += runs[i + 1]


## One row's runs: [first column, length] for every stretch a dwarf walks along.
func _sort_row(x: int) -> void:
	var runs := PackedInt32Array()
	var row := x * SIZE
	var first := -1
	var before := 0
	for z in SIZE:
		var height := _heights[row + z]
		if _water[row + z] >= 0:
			if first >= 0:
				runs.append(first)
				runs.append(z - first)
				first = -1
			continue
		if first < 0: first = z
		elif absi(height - before) > STEP:
			runs.append(first)
			runs.append(z - first)
			first = z
		before = height
	if first >= 0:
		runs.append(first)
		runs.append(SIZE - first)
	_row_runs[x] = runs


## One row's joins with the row before: [run here, run there] wherever a step leads across.
func _link_row(x: int) -> void:
	var links := PackedInt32Array()
	if x > 0:
		var here: PackedInt32Array = _row_runs[x]
		var there: PackedInt32Array = _row_runs[x - 1]
		var row := x * SIZE
		var i := 0
		var j := 0
		while i < here.size() and j < there.size():
			var here_end := here[i] + here[i + 1]
			var there_end := there[j] + there[j + 1]
			for z in range(maxi(here[i], there[j]), mini(here_end, there_end)):
				if absi(_heights[row + z] - _heights[row - SIZE + z]) > STEP: continue
				links.append(i / 2)
				links.append(j / 2)
				break
			if here_end < there_end: i += 2
			else: j += 2
	_row_links[x] = links


func _find(run: int) -> int:
	while _area[run] != run:
		_area[run] = _area[_area[run]]
		run = _area[run]
	return run


func _join(a: int, b: int) -> void:
	a = _find(a)
	b = _find(b)
	if a != b: _area[maxi(a, b)] = mini(a, b)


## The walking area of a column, or -1 in water.
func _area_at(col: Vector2i) -> int:
	var runs: PackedInt32Array = _row_runs[col.x]
	var low := 0
	var high := runs.size() / 2 - 1
	while low <= high:
		var middle := (low + high) / 2
		if runs[middle * 2] > col.y: high = middle - 1
		elif runs[middle * 2] + runs[middle * 2 + 1] <= col.y: low = middle + 1
		else: return _find(_row_start[col.x] + middle)
	return -1


# -- Places ----------------------------------------------------------------------

## Every plate edge where a shelf meets the next one up and a cleft fits, in plate order.
func _places(macro: Dictionary, summit_y: int) -> Array[Dictionary]:
	var count := int(macro.macro_count)
	var plate := int(macro.macro_size)
	var plate_heights: PackedInt32Array = macro.heights
	var plate_water: PackedInt32Array = macro.water_index
	var places: Array[Dictionary] = []
	for mx in count:
		for mz in count:
			if plate_water[mx * count + mz] >= 0: continue
			for across: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var next := Vector2i(mx, mz) + across
				if next.x >= count or next.y >= count or plate_water[next.x * count + next.y] >= 0: continue
				var here := plate_heights[mx * count + mz]
				var there := plate_heights[next.x * count + next.y]
				# The summit stays whole: no pass climbs onto it.
				if here == there or maxi(here, there) >= summit_y: continue
				var lower := Vector2i(mx, mz) if here < there else next
				var place := _place_on_edge(lower * plate, plate, -across if here < there else across, mini(here, there), maxi(here, there))
				if place.is_empty(): continue
				# The two plate corners the edge runs between: places that share one follow each other along a cliff.
				place["ends"] = [next, next + Vector2i(across.y, across.x)]
				places.append(place)
	return places


## Where a cleft fits on one plate edge, tried from the middle outwards, or {} when nowhere.
## `corner` is the lower plate's first column and `out` points from the cliff over that plate.
func _place_on_edge(corner: Vector2i, plate: int, out: Vector2i, low: int, up: int) -> Dictionary:
	var axis := Vector2i(absi(out.y), absi(out.x))
	var start := corner
	if out.x < 0: start.x += plate - 1
	if out.y < 0: start.y += plate - 1
	var clear := _mouth_half + _away
	var reach := maxi(_straight, clear)
	# One answer for each line of columns across the cliff, kept between tries: 0 not looked at,
	# 1 fits, 2 does not. The straight answers come first, then the clear ones.
	var lines := PackedByteArray()
	var width := plate + reach * 2
	lines.resize(width * 2)
	var world := Rect2i(_edge, _edge, SIZE - _edge * 2, SIZE - _edge * 2)
	for turn in plate:
		var t := plate / 2 + (turn + 1) / 2 * (-1 if turn % 2 == 1 else 1)
		if t < _mouth_half or t > plate - 1 - _mouth_half: continue
		var fits := true
		for offset in range(-reach, reach + 1):
			var slot := t + offset + reach
			var at := start + axis * (t + offset)
			if absi(offset) <= _straight:
				if lines[slot] == 0: lines[slot] = 1 if _line_straight(at, out, low, up) else 2
				if lines[slot] == 2: fits = false
			if fits and absi(offset) <= clear:
				if lines[width + slot] == 0: lines[width + slot] = 1 if _line_clear(at, out, up - low) else 2
				if lines[width + slot] == 2: fits = false
			if not fits: break
		if not fits: continue
		var place := {"base": start + axis * t, "out": out, "along": Vector2i(-out.y, out.x), "low": low, "up": up}
		var ground := Rect2i(_column(place, -_mouth_half, 2 - (up - low)), Vector2i.ONE) \
			.merge(Rect2i(_column(place, _mouth_half, _mouth_depth), Vector2i.ONE))
		if not world.encloses(ground) or (_reserved.has_area() and ground.grow(_away).intersects(_reserved)): continue
		# Both ends must stand on ground worth joining: a ledge patch is no walking area.
		var low_area := _area_at(_column(place, 0, _mouth_depth + 1))
		var up_area := _area_at(_column(place, 0, 1 - (up - low)))
		if low_area < 0 or up_area < 0 or _area_columns[low_area] < _min_area or _area_columns[up_area] < _min_area: continue
		place["low_area"] = low_area
		place["up_area"] = up_area
		return place
	return {}


## The cliff is straight along this line: the upper shelf whole for the cleft's length and some
## more, and the lower shelf level past its ledges. `at` is the lower shelf's first column. A
## column under water never stands at a shelf's height, so the heights alone say it.
func _line_straight(at: Vector2i, out: Vector2i, low: int, up: int) -> bool:
	var deepest := at + out * (1 - (up - low) - _beyond)
	var level := at + out * (_mouth_depth - 1)
	if not _inside(deepest) or not _inside(level + out * _beyond): return false
	var stride := out.x * SIZE + out.y
	var index := deepest.x * SIZE + deepest.y
	for d in range(up - low + _beyond - 1):
		if _heights[index] != up: return false
		index += stride
	index = level.x * SIZE + level.y
	for d in range(_beyond + 1):
		if _heights[index] != low: return false
		index += stride
	return true


## No water or bank lies on this line within the keep-away distance of the cleft.
func _line_clear(at: Vector2i, out: Vector2i, step: int) -> bool:
	var deepest := at + out * (1 - step - _away)
	var farthest := at + out * (_mouth_depth + _away - 1)
	if not _inside(deepest) or not _inside(farthest): return false
	# The line lies in the two plates of its ends: most hold no water at all.
	if _wet_plates[(deepest.x / _plate) * _plates + deepest.y / _plate] == 0 \
			and _wet_plates[(farthest.x / _plate) * _plates + farthest.y / _plate] == 0: return true
	for d in range(2 - step - _away, _mouth_depth + _away + 1):
		var col := at + out * (d - 1)
		if _water[col.x * SIZE + col.y] >= 0 or _banks.has(col): return false
	return true


func _inside(col: Vector2i) -> bool:
	return col.x >= 0 and col.y >= 0 and col.x < SIZE and col.y < SIZE


func _column(place: Dictionary, a: int, d: int) -> Vector2i:
	return place.base + place.along * a + place.out * (d - 1)


# -- Which places are cut ----------------------------------------------------------

## On every cliff between two walking areas: one place in `one_in` along it, evenly spread from a
## seeded start, and never fewer than one.
func _choose(places: Array[Dictionary]) -> Array[Dictionary]:
	var cliffs: Dictionary = {}
	for place: Dictionary in places:
		var key := Vector2i(place.low_area, place.up_area)
		if not cliffs.has(key): cliffs[key] = []
		cliffs[key].append(place)
	var chosen: Array[Dictionary] = []
	for key: Vector2i in cliffs:
		var along := _order_along(cliffs[key])
		var count := along.size()
		var take := (count + _one_in - 1) / _one_in
		var first: Vector2i = cliffs[key][0].base
		var start := _roll(first.x, first.y, _salt) % maxi(1, count / take)
		for i in take: chosen.append(along[(start + i * count / take) % count])
	return chosen


## One cliff's places in the order they follow each other along it. A cliff the river or a lake
## breaks is walked a stretch at a time, each from one of its ends; a ring from its first place.
func _order_along(group: Array) -> Array:
	var at_corner: Dictionary = {}
	for place: Dictionary in group:
		for corner: Vector2i in place.ends:
			if not at_corner.has(corner): at_corner[corner] = []
			at_corner[corner].append(place)
	var ordered: Array = []
	var seen: Dictionary = {}
	for from_an_end: bool in [true, false]:
		for first: Dictionary in group:
			if seen.has(first.base) or (from_an_end and _beside(first, at_corner, seen).size() > 1): continue
			var waiting: Array = [first]
			while not waiting.is_empty():
				var place: Dictionary = waiting.pop_back()
				if seen.has(place.base): continue
				seen[place.base] = true
				ordered.append(place)
				waiting.append_array(_beside(place, at_corner, seen))
	return ordered


## The places not yet walked that share a plate corner with this one.
func _beside(place: Dictionary, at_corner: Dictionary, seen: Dictionary) -> Array:
	var beside: Array = []
	for corner: Vector2i in place.ends:
		for other: Dictionary in at_corner[corner]:
			if other.base != place.base and not seen.has(other.base): beside.append(other)
	return beside


# -- The cut ------------------------------------------------------------------------

## A cleft: the lower shelf's ledges levelled at its mouth, a floor rising one block a column into
## the upper shelf, and the column on each side cut down where that leaves it lower than the shelf.
## The landing at its head is not cut, only kept as part of the pass: ground nothing grows on, so
## no tree or stone of the world's own can stand across the way out.
func _cut(place: Dictionary, columns: Dictionary) -> void:
	var low: int = place.low
	var step := int(place.up) - low
	for a in range(-_mouth_half, _mouth_half + 1):
		for d in range(1, _mouth_depth + 1): _lower(_column(place, a, d), low, columns)
	for rise in range(1, step):
		for a in range(-_floor_half, _floor_half + 1): _lower(_column(place, a, 1 - rise), low + rise, columns)
		# The walls lean back a step, so it reads as a cleft and not a saw cut.
		for side: int in [-_floor_half - 1, _floor_half + 1]:
			var wall := _column(place, side, 1 - rise)
			var top := low + rise + _wall_rise_min + _roll(wall.x / 2, wall.y / 2, _salt + 1) % _wall_rise_spread
			if top < _heights[wall.x * SIZE + wall.y]: _lower(wall, top, columns)
	for a in range(-_floor_half - 1, _floor_half + 2):
		for d in range(2 - step - _landing, 2 - step): _keep(_column(place, a, d), columns)


func _lower(col: Vector2i, top: int, columns: Dictionary) -> void:
	var index := col.x * SIZE + col.y
	_heights[index] = mini(_heights[index], top)
	columns[index] = true


func _keep(col: Vector2i, columns: Dictionary) -> void:
	if _inside(col): columns[col.x * SIZE + col.y] = true


## Which walking areas the cut passes join. Every area of the least size or more should end in
## one web, the summit aside; `apart` counts those outside the web that holds the most ground.
func _web(chosen: Array[Dictionary], summit_y: int) -> Dictionary:
	var web: Dictionary = {}
	var first_column: Dictionary = {}
	for x in SIZE:
		var runs: PackedInt32Array = _row_runs[x]
		for i in range(0, runs.size(), 2):
			var run := _row_start[x] + i / 2
			if _find(run) != run or _area_columns[run] < _min_area or _heights[x * SIZE + runs[i]] >= summit_y: continue
			web[run] = run
			first_column[run] = Vector2i(x, runs[i])
	for place: Dictionary in chosen:
		var low := _web_of(web, place.low_area)
		var up := _web_of(web, place.up_area)
		if low != up: web[maxi(low, up)] = mini(low, up)
	var ground: Dictionary = {}
	for area: int in web: ground[_web_of(web, area)] = int(ground.get(_web_of(web, area), 0)) + _area_columns[area]
	var widest := -1
	for root: int in ground:
		if widest < 0 or int(ground[root]) > int(ground[widest]): widest = root
	var left: Array[Dictionary] = []
	for area: int in web:
		if _web_of(web, area) != widest: left.append({"at": first_column[area], "columns": _area_columns[area]})
	return {"areas": web.size(), "apart": left.size(), "left": left}


func _web_of(web: Dictionary, area: int) -> int:
	while int(web[area]) != area: area = int(web[area])
	return area


## A position's own roll: the same for a seed wherever it is asked from (Hard Rule 8).
func _roll(x: int, z: int, salt: int) -> int:
	return hash(Vector3i(x, salt ^ int(_seed & 0x7fffffff), z)) & 0x7fffffff
