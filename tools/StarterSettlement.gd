extends SceneTree

## Builds the starter settlement (doc 13, "The starter settlement"): a small colony already
## standing, saved under a name, so a feature can be tested without building a base first.
## Saves are not kept across changes that end them, so this script makes the save again from
## tools/starter_settlement.json, in the game as it is now. Run it through its launcher, which
## gives it a profile of its own and puts the save in the Load list:
##   python3 tools/build_starter_settlement.py
##
## It starts a new world from the plan's seed, finds the place, digs the rooms, stands every
## piece where the Place tool's own rules allow it, lays the zones and the goods, founds the
## settlement, gives each dwarf a trade by its tool as in play, checks the rooms came out as
## the plan says, and saves. With --check it loads that save as the game does and plays it for
## a while; with --pictures=<folder> it draws it (on the hidden screen, tools/run_offscreen.py).
## It may not name an autoload: it runs with --script.
const PLAN_PATH := "res://tools/starter_settlement.json"
const WORLD_SCENE := "res://scenes/main/debug_world.tscn"
const REPORT_PATH := "user://starter_settlement_report.json"
const JsonData = preload("res://scripts/registries/JsonData.gd")
const WorldSize = preload("res://scripts/systems/WorldSize.gd")
const F := "base:furniture:"
const I := "base:item:"
const P := "base:profession:"
const M := "base:material:"
const FACES := {"s": 0, "e": 1, "n": 2, "w": 3}
const TORCH_WALLS := {"^": 0, "<": 1, "v": 2, ">": 3}
const UNDUG := "# "
const SIZE := WorldSize.WORLD_SIZE_X
const EDGE := 8
const NOWHERE := Vector3i(-1, -1, -1)
const PICTURE_SIZE := Vector2i(1920, 1200)

var plan: Dictionary = {}
var rows: Array[String] = []
var width := 0
var mouth_rows: Array[int] = []
var floor_y := 0
var dig_height := 4
var wood := "pine"
var problems: Array[String] = []
var report: Dictionary = {}

# The place: the map's cell (0, first mouth row), and the way the map is turned.
var anchor := Vector2i.ZERO
var turns := 0
var into := Vector2i(1, 0)
var along := Vector2i(0, 1)

var scene: Node
var generator: Node
var world: Node
var blocks: Node
var nav: Node
var rooms: Node
var stockpiles: Node
var clock: Node
var saves: Node
var assets: Node
var mining: Node
var furniture: Node
var zone_tool: Node
var drops: Node
var director: Node
var flag: Node
var farming: Node
var fishing: Node
var construction: Node
var water: Node
var defs: Dictionary = {}
var stores: Dictionary = {}   # a store's name -> {"zone": its zone} or {"pieces": [its pieces]}
var beds: Array = []
var ground: Dictionary = {}   # open shelf a dwarf can walk to from the mouth: Vector2i column -> true
var taken: Dictionary = {}    # ground the camp has used: Vector2i column -> what stands there
var flag_cell := NOWHERE


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(840).timeout.connect(func(): _fail("ran out of time"))
	if not "/tmp/" in OS.get_user_data_dir().replace("\\", "/"):
		_fail("needs a profile of its own: run python3 tools/build_starter_settlement.py, not this script (it would save into %s)" % OS.get_user_data_dir())
		return
	plan = JsonData.read_dict(PLAN_PATH)
	if plan.is_empty():
		_fail("no plan at %s" % PLAN_PATH)
		return
	_read_plan()
	for slip: String in map_problems(plan.map): _problem(slip)
	if _stopped("the map as drawn"): return
	var pictures := ""
	var check := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--check": check = true
		if arg.begins_with("--pictures="): pictures = arg.trim_prefix("--pictures=")
	if not pictures.is_empty(): await _draw(pictures)
	elif check: await _check()
	else: await _build()


func _fail(reason: String) -> void:
	for problem in problems: print("STARTER_SETTLEMENT_PROBLEM ", problem)
	push_error("StarterSettlement: " + reason)
	print("STARTER_SETTLEMENT_FAILED ", reason)
	if is_instance_valid(generator): generator.prepare_for_world_reload()
	quit(1)


func _problem(text: String) -> void:
	problems.append(text)


## Ends the run when a step left problems behind. True when it did.
func _stopped(step: String) -> bool:
	if problems.is_empty(): return false
	_fail("%s: %d problem%s" % [step, problems.size(), "" if problems.size() == 1 else "s"])
	return true


# ── The plan ──────────────────────────────────────────────────────────────────

func _read_plan() -> void:
	rows.assign(plan.map)
	for row in rows: width = maxi(width, row.length())
	for r in rows.size():
		if glyph(0, r) == "E": mouth_rows.append(r)
	var site: Dictionary = plan.site
	floor_y = int(site.floor_y)
	dig_height = int(site.get("dig_height", 4))
	wood = String(plan.get("wood", "pine"))


func glyph(c: int, r: int) -> String:
	if r < 0 or r >= rows.size() or c < 0 or c >= rows[r].length(): return " "
	return rows[r][c]


## What is wrong with a map as drawn, before anything is built. A slip of one character in a row
## moves every wall after it by a block and still builds sealed rooms of the right types (the
## owner, 2026-11-24: "the starter bedrooms shifted a bit", from one dot too many in a row typed
## by hand), so the drawing is checked on its own:
## - every row is the same length, with spaces where nothing is drawn;
## - a dug cell has rock or floor drawn on all four sides, since rock is only looked at where it
##   is drawn. The mouth opens on the outside and is left out.
static func map_problems(map: Array) -> Array[String]:
	var found: Array[String] = []
	# The length most rows have is the map's; a row of another length is the slip.
	var counts := {}
	for row: String in map: counts[row.length()] = int(counts.get(row.length(), 0)) + 1
	var wide := 0
	for length: int in counts:
		if int(counts[length]) > int(counts.get(wide, 0)): wide = length
	for r in map.size():
		var length := String(map[r]).length()
		if length != wide:
			found.append("the map's row %d is %d characters and the others are %d: every row is the same length, with spaces where nothing is drawn" % [r, length, wide])
	if not found.is_empty(): return found
	for r in map.size():
		for c in wide:
			var g: String = map[r][c]
			if g in UNDUG or g == "E": continue
			for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var at := Vector2i(c, r) + step
				var drawn: bool = at.x >= 0 and at.y >= 0 and at.y < map.size() and at.x < wide and String(map[at.y][at.x]) != " "
				if not drawn: found.append("the map's '%s' at (%d, %d) is dug with nothing drawn beside it at (%d, %d): draw the rock there" % [g, c, r, at.x, at.y])
	return found


## A quarter turn against the clock seen from above, `count` times: east to north to west.
static func _turn(v: Vector2i, count: int) -> Vector2i:
	for i in posmod(count, 4): v = Vector2i(v.y, -v.x)
	return v


## The world column of a place on the map's grid.
func _column(c: int, r: int) -> Vector2i:
	return anchor + into * c + along * (r - mouth_rows[0])


## The floor block of a place on the map's grid.
func _floor(c: int, r: int) -> Vector3i:
	var column := _column(c, r)
	return Vector3i(column.x, floor_y, column.y)


## The lowest corner, in the world, of a w x d patch drawn at (c, r) on the map's grid.
func _origin(c: int, r: int, w: int, d: int) -> Vector3i:
	var first := _floor(c, r)
	var last := _floor(c + w - 1, r + d - 1)
	return Vector3i(mini(first.x, last.x), floor_y, mini(first.z, last.z))


## Every floor block of that patch.
func _patch(c: int, r: int, w: int, d: int) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for dr in d:
		for dc in w: cells.append(_floor(c + dc, r + dr))
	return cells


## A piece's footprint as the map draws it: its width and depth there, by the way it faces.
func _drawn(key: String, plan_yaw: int) -> Vector2i:
	var footprint: Dictionary = defs[key].get("footprint", {})
	var size := Vector2i(maxi(1, int(footprint.get("width", 1))), maxi(1, int(footprint.get("depth", 1))))
	return size if plan_yaw % 2 == 0 else Vector2i(size.y, size.x)


## A piece's make: the plan's wood for a wooden piece, nothing for stone.
func _make(definition: Dictionary, entry: Dictionary = {}) -> String:
	return M + String(entry.get("wood", wood)) if String(definition.get("material_group", "")) == "wood" else ""


# ── The world ─────────────────────────────────────────────────────────────────

## Starts the world scene. With a seed it is a new world of that seed; without one the scene
## starts as it does in the game, and resumes the newest save in this profile.
func _start_world(world_seed: int) -> bool:
	if world_seed != 0:
		scene = load(WORLD_SCENE).instantiate()
		scene.get_node("Renderer").world_seed = world_seed
		var publish := func(node: Node) -> void:
			if node == scene: current_scene = scene
		node_added.connect(publish)
		root.add_child(scene)
		node_added.disconnect(publish)
	else:
		change_scene_to_file(WORLD_SCENE)
		while current_scene == null or current_scene.scene_file_path != WORLD_SCENE: await process_frame
		scene = current_scene
	saves = root.get_node("SaveManager")
	generator = root.get_node("WorldGenerator")
	var loading: CanvasLayer = scene.get_node("WorldLoadingScreen")
	var waited := 0.0
	while (loading.visible or saves.is_loading()) and waited < 400.0:
		if not String(generator.generation_error).is_empty(): break
		await create_timer(0.25).timeout
		waited += 0.25
	if loading.visible or saves.is_loading():
		_fail("the world did not finish loading (%s)" % String(generator.generation_error))
		return false
	scene = current_scene
	world = root.get_node("WorldData")
	blocks = root.get_node("BlockRegistry")
	nav = root.get_node("NavGrid")
	rooms = root.get_node("RoomManager")
	stockpiles = root.get_node("StockpileManager")
	clock = root.get_node("WorldClock")
	assets = root.get_node("DwarfAssets")
	mining = scene.get_node("MiningDesignationController")
	furniture = scene.get_node("FurniturePlacementController")
	zone_tool = scene.get_node("StockpileDesignationController")
	drops = scene.get_node("ItemDropManager")
	director = scene.get_node("DwarfDirector")
	flag = scene.get_node("FlagPlacementController")
	farming = scene.get_node("FarmingSystem")
	fishing = scene.get_node("FishingSystem")
	construction = scene.get_node("ConstructionController")
	water = root.get_node("WaterManager")
	defs = furniture.get_defs()
	print("StarterSettlement: world %d ready after %.0f s." % [int(generator.world_seed), waited])
	return true


func _frames(count: int) -> void:
	for i in count: await process_frame


func _seconds(count: float) -> void:
	await create_timer(count).timeout


# ── The place ─────────────────────────────────────────────────────────────────

## Finds where the settlement goes: a shelf at the plan's height with the cliff before it, rock
## enough for every room, no cave, water or cliff pass in the way, and open ground in front.
## The valid place nearest the plan's `near` is taken, else the one nearest the river.
func _find_site() -> bool:
	var site: Dictionary = plan.site
	var heights: PackedInt32Array = generator.heightmap
	var need := floor_y + dig_height + int(site.get("roof", 2))
	var door_column := rows[mouth_rows[0]].find("D")
	if mouth_rows.is_empty() or door_column < 1:
		_fail("the map needs a mouth (E in its first column) with a door (D) behind it")
		return false
	var started := Time.get_ticks_msec()
	var found := {}
	if site.has("near"):
		var near := Vector2i(int(site.near[0]), int(site.near[1]))
		var reach := int(site.get("near_reach", 48))
		var box := Rect2i(near - Vector2i(reach, reach), Vector2i(reach, reach) * 2 + Vector2i.ONE)
		var score := func(column: Vector2i) -> float: return Vector2(column - near).length()
		found = _best_site(_site_candidates(heights, need, door_column, box, score), heights, need)
		if found.is_empty(): print("StarterSettlement: nothing valid within %d blocks of %s; looking along the whole river." % [reach, near])
	if found.is_empty():
		var distance := _river_distance()
		var by_river := func(column: Vector2i) -> float: return float(distance[column.x * SIZE + column.y])
		found = _best_site(_site_candidates(heights, need, door_column, Rect2i(0, 0, SIZE, SIZE), by_river), heights, need)
	if found.is_empty():
		_fail("this world has no place for the plan: a shelf at Y%d before a cliff with %d rows by %d columns of rock behind it" % [floor_y, rows.size(), width])
		return false
	anchor = found.anchor
	turns = int(found.turns)
	into = _turn(Vector2i(1, 0), turns)
	along = _turn(Vector2i(0, 1), turns)
	var facing: String = ["west", "south", "east", "north"][turns]
	report["site"] = {"anchor": [anchor.x, floor_y, anchor.y], "faces": facing, "tried": int(found.tried)}
	print("StarterSettlement: the entrance is at %s on Y%d, facing %s (%d places tried, %d ms)." % [anchor, floor_y, facing, int(found.tried), Time.get_ticks_msec() - started])
	return true


## Every place the map's mouth could stand in `box`, nearest first by `score`: the shelf's last
## column with the cliff behind it, for each of the four ways the map may face.
func _site_candidates(heights: PackedInt32Array, need: int, door_column: int, box: Rect2i, score: Callable) -> Array:
	var candidates: Array = []
	var low := Vector2i(maxi(box.position.x, EDGE), maxi(box.position.y, EDGE))
	var high := Vector2i(mini(box.end.x, SIZE - EDGE), mini(box.end.y, SIZE - EDGE))
	for k in 4:
		var inward := _turn(Vector2i(1, 0), k)
		for x in range(low.x, high.x):
			for z in range(low.y, high.y):
				if heights[x * SIZE + z] != floor_y: continue
				var door := Vector2i(x, z) + inward * (door_column + 1)
				if door.x < EDGE or door.y < EDGE or door.x >= SIZE - EDGE or door.y >= SIZE - EDGE: continue
				if heights[door.x * SIZE + door.y] < need: continue
				var column := Vector2i(x, z) + inward
				candidates.append([float(score.call(column)), column, k])
	candidates.sort_custom(func(a: Array, b: Array) -> bool:
		if a[0] != b[0]: return a[0] < b[0]
		if a[1] != b[1]: return a[1] < b[1]
		return a[2] < b[2])
	return candidates


func _best_site(candidates: Array, heights: PackedInt32Array, need: int) -> Dictionary:
	var tried := 0
	var reasons := {}
	for candidate: Array in candidates:
		tried += 1
		var reason := _site_problem(candidate[1], int(candidate[2]), heights, need)
		if reason.is_empty(): return {"anchor": candidate[1], "turns": int(candidate[2]), "tried": tried}
		reasons[reason] = int(reasons.get(reason, 0)) + 1
	if tried > 0: print("StarterSettlement: %d places refused: %s" % [tried, reasons])
	return {}


## Why the map can't stand with its mouth at `at`, turned `k` quarter turns, or "" when it can.
func _site_problem(at: Vector2i, k: int, heights: PackedInt32Array, need: int) -> String:
	var inward := _turn(Vector2i(1, 0), k)
	var sideways := _turn(Vector2i(0, 1), k)
	var waters: PackedInt32Array = generator.waterline_map
	var river: Dictionary = generator.river_layout.get("columns", {})
	for r in rows.size():
		for c in rows[r].length():
			var g := rows[r][c]
			if g == " ": continue
			var column := at + inward * c + sideways * (r - mouth_rows[0])
			if column.x < EDGE or column.y < EDGE or column.x >= SIZE - EDGE or column.y >= SIZE - EDGE: return "the world's edge"
			var index := column.x * SIZE + column.y
			if waters[index] >= 0 or river.has(column): return "water"
			if g == "E":
				if heights[index] < floor_y: return "a mouth below the shelf"
			elif heights[index] < need: return "thin rock"
			if generator.is_pass_column(column.x, column.y): return "a cliff pass"
			var cave: Vector3i = generator.get_cave_column(index)
			if cave.z >= 0 and cave.y >= floor_y - 1 and cave.x <= need: return "a cave"
	# Open ground before the mouth, and a forecourt on the shelf.
	for r: int in mouth_rows:
		var column := at - inward + sideways * (r - mouth_rows[0])
		var index := column.x * SIZE + column.y
		if heights[index] != floor_y or waters[index] >= 0 or river.has(column): return "no way in"
	var apron: Dictionary = plan.site.get("apron", {})
	var depth := int(apron.get("depth", 8))
	var half := int(apron.get("width", 24)) / 2
	var middle := (mouth_rows[0] + mouth_rows[-1]) / 2
	var flat := 0
	var total := 0
	for c in range(-depth, 0):
		for r in range(middle - half, middle + half + 1):
			var column := at + inward * c + sideways * (r - mouth_rows[0])
			total += 1
			if column.x < EDGE or column.y < EDGE or column.x >= SIZE - EDGE or column.y >= SIZE - EDGE: continue
			var index := column.x * SIZE + column.y
			if heights[index] == floor_y and waters[index] < 0 and not river.has(column): flat += 1
	if float(flat) < float(total) * float(apron.get("flat_share", 0.9)): return "too little flat ground in front"
	return ""


## Steps to the nearest river column, for every column of the world.
func _river_distance() -> PackedInt32Array:
	var distance := PackedInt32Array()
	distance.resize(SIZE * SIZE)
	distance.fill(-1)
	var queue := PackedInt32Array()
	for column: Vector2i in generator.river_layout.get("columns", {}):
		distance[column.x * SIZE + column.y] = 0
		queue.append(column.x * SIZE + column.y)
	var read := 0
	while read < queue.size():
		var index := queue[read]
		read += 1
		var x := index / SIZE
		var z := index % SIZE
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var nx := x + step.x
			var nz := z + step.y
			if nx < 0 or nz < 0 or nx >= SIZE or nz >= SIZE: continue
			var next := nx * SIZE + nz
			if distance[next] >= 0: continue
			distance[next] = distance[index] + 1
			queue.append(next)
	return distance


# ── Building ──────────────────────────────────────────────────────────────────

func _build() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(REPORT_PATH))
	if not await _start_world(int(plan.world_seed)): return
	clock.set_paused(true)
	if not _find_site(): return
	_dig()
	if _stopped("digging"): return
	await _frames(6)
	_stand_rooms()
	if _stopped("the rooms' furniture"): return
	_lay_camp()
	if _stopped("the camp"): return
	await _frames(3)
	_check_crossing()
	if _stopped("the crossing"): return
	_fill_stores()
	if _stopped("the goods"): return
	_found()
	if _stopped("the founding"): return
	await _frames(6)
	await _give_trades()
	if _stopped("the trades"): return
	if plan.has("weather"): root.get_node("WeatherManager").set_weather(String(plan.weather))
	await _rooms_settled()
	_check_rooms()
	_check_loose()
	if _stopped("the finished colony"): return
	_set_view()
	await _frames(3)
	if not await _save(): return
	_write_report()
	print("STARTER_SETTLEMENT_BUILT ", JSON.stringify(report))
	generator.prepare_for_world_reload()
	quit(0)


## Digs every cell the map does not leave as rock: the rooms' height over each floor.
func _dig() -> void:
	var cells: Array[Vector3i] = []
	var floors := 0
	for r in rows.size():
		for c in rows[r].length():
			if rows[r][c] in UNDUG: continue
			var floor_cell := _floor(c, r)
			floors += 1
			if not blocks.is_solid(world.get_live_block(floor_cell.x, floor_cell.y, floor_cell.z)):
				_problem("no floor under the map's (%d, %d) at %s" % [c, r, floor_cell])
			# A piece set into a wall has a recess of its own height (the legend's `height`).
			var high := int(plan.legend.get(rows[r][c], {}).get("height", dig_height))
			for up in range(1, high + 1):
				var cell := floor_cell + Vector3i(0, up, 0)
				if blocks.is_solid(world.get_live_block(cell.x, cell.y, cell.z)): cells.append(cell)
	if not problems.is_empty(): return
	mining._mine_blocks_world(cells)
	report["dug"] = {"floors": floors, "blocks": cells.size()}
	print("StarterSettlement: dug %d blocks over %d floor cells." % [cells.size(), floors])


## Stands a piece where the Place tool's rules allow it. Returns the piece, or null with a problem.
func _stand(key: String, origin: Vector3i, yaw: int, what: String, entry: Dictionary = {}):
	var definition: Dictionary = defs.get(key, {})
	if definition.is_empty():
		_problem("%s: the game has no piece %s" % [what, key])
		return null
	var wall := String(definition.get("placement", "floor")) == "wall"
	var reason: String = furniture._rules.wall_placement_reason(definition, origin, yaw) if wall \
		else furniture._floor_placement_reason(definition, origin, yaw)
	if not reason.is_empty():
		_problem("%s can't stand at %s (yaw %d): %s" % [what, origin, yaw, reason])
		return null
	furniture._install(key, definition, origin, yaw, _make(definition, entry))
	var ids: Array = furniture.get_installed_ids()
	var piece = furniture.get_installed(int(ids.max()))
	if entry.has("store"):
		if not stores.has(entry.store): stores[entry.store] = {"pieces": []}
		stores[entry.store].pieces.append(piece)
	if definition.has("sleep_surface"): beds.append(piece)
	# A hearth's first fuel (the legend's `fuel`), set in as a worker sets it: a cold room's lights at once.
	for i in int(entry.get("fuel", 0)): furniture.get_fires().feed(piece, I + wood + "_log", M + wood)
	return piece


## The stools a table's guides take, each at its guide.
func _seat_table(table, entry: Dictionary, what: String) -> void:
	if table == null or not entry.has("stools") or not (entry.stools is String): return
	for slot: Dictionary in furniture.get_seating().slots_for(table):
		_stand(F + String(entry.stools), slot.origin, int(slot.yaw), "%s's %s stool" % [what, slot.id])


## Everything the map draws inside the mountain: doors, torches, pieces and zones.
func _stand_rooms() -> void:
	var legend: Dictionary = plan.legend
	var used := {}
	var zone_cells := {}
	var counts := {}
	for r in rows.size():
		for c in rows[r].length():
			var g := rows[r][c]
			var at := Vector2i(c, r)
			if used.has(at) or g in UNDUG or g == "." or g == "E": continue
			if g == "D":
				var across := 1
				while glyph(c + across, r) == "D": across += 1
				var down := 1
				while across == 1 and glyph(c, r + down) == "D": down += 1
				var length := maxi(across, down)
				for i in length: used[Vector2i(c + i, r) if across > 1 else Vector2i(c, r + i)] = true
				if not defs.has(F + "door_%d" % length):
					_problem("the map's door at (%d, %d) is %d wide; doors are 2, 3 or 4" % [c, r, length])
					continue
				var size := Vector2i(length, 1) if across > 1 else Vector2i(1, length)
				_stand(F + "door_%d" % length, _origin(c, r, size.x, size.y), posmod((0 if across > 1 else 1) + turns, 4), "the door at (%d, %d)" % [c, r])
				counts["door"] = int(counts.get("door", 0)) + 1
			elif TORCH_WALLS.has(g):
				_stand(F + "torch", _floor(c, r), posmod(int(TORCH_WALLS[g]) + turns, 4), "the torch at (%d, %d)" % [c, r])
				counts["torch"] = int(counts.get("torch", 0)) + 1
			elif not legend.has(g):
				_problem("the map's '%s' at (%d, %d) is not in the legend" % [g, c, r])
			elif legend[g].has("zone"):
				if not zone_cells.has(g): zone_cells[g] = []
				zone_cells[g].append(_floor(c, r))
			else:
				var entry: Dictionary = legend[g]
				var key := F + String(entry.piece)
				if not defs.has(key):
					_problem("the legend's '%s' names a piece the game lacks: %s" % [g, key])
					continue
				var plan_yaw := int(FACES.get(String(entry.get("faces", "s")), 0))
				var size := _drawn(key, plan_yaw)
				var whole := true
				for dr in size.y:
					for dc in size.x:
						if glyph(c + dc, r + dr) != g or used.has(Vector2i(c + dc, r + dr)): whole = false
				if not whole:
					_problem("the map's '%s' at (%d, %d) does not draw the whole %d x %d of a %s facing %s" % [g, c, r, size.x, size.y, entry.piece, entry.get("faces", "s")])
					used[at] = true
					continue
				for dr in size.y:
					for dc in size.x: used[Vector2i(c + dc, r + dr)] = true
				var what := "the %s at (%d, %d)" % [String(entry.piece).replace("_", " "), c, r]
				var piece = _stand(key, _origin(c, r, size.x, size.y), posmod(plan_yaw + turns, 4), what, entry)
				_seat_table(piece, entry, what)
				counts[entry.piece] = int(counts.get(entry.piece, 0)) + 1
	for g: String in zone_cells:
		_lay_storage(String(legend[g].get("name", g)), zone_cells[g], legend[g])
	report["pieces"] = counts


## A storage zone over `cells`, taking what its entry says.
func _lay_storage(zone_name: String, cells: Array, entry: Dictionary) -> void:
	var typed: Array[Vector3i] = []
	for cell: Vector3i in cells:
		var reason: String = zone_tool.cell_reason(cell)
		if not reason.is_empty(): _problem("the %s zone can't take %s: %s" % [zone_name, cell, reason])
		typed.append(cell)
	if not problems.is_empty(): return
	var zone = zone_tool._create_zone(typed)
	if entry.has("accepts"):
		zone.set_all_accepted(false)
		for tag: String in entry.accepts: zone.set_category_accepted(tag, true)
	if entry.has("priority"): zone.set_priority(int(entry.priority))
	stores[zone_name] = {"zone": zone}


# ── The camp ──────────────────────────────────────────────────────────────────

## The place on the map's grid nearest to `at` that `fits`, looking outward ring by ring; a
## place off the grid's left is outside. Vector2i(0, -9999) with none.
func _nearest(at: Array, fits: Callable, rings := 28) -> Vector2i:
	var from := Vector2i(int(at[0]), int(at[1]))
	for ring in rings:
		var best := Vector2i(0, -9999)
		var best_distance := INF
		for dc in range(-ring, ring + 1):
			for dr in range(-ring, ring + 1):
				if maxi(absi(dc), absi(dr)) != ring: continue
				var place := from + Vector2i(dc, dr)
				var distance := Vector2(dc, dr).length()
				if distance < best_distance and fits.call(place):
					best = place
					best_distance = distance
		if best.y > -9999: return best
	return Vector2i(0, -9999)


## The camp's ground: every column of the shelf a dwarf can walk to from the mouth without
## crossing water or climbing, within the plan's camp_reach of it. Trees and stones are not ground.
func _survey_ground() -> void:
	var reach := int(plan.site.get("camp_reach", 96))
	var start := _column(-1, mouth_rows[0])
	var queue: Array[Vector2i] = [start]
	ground[start] = true
	var read := 0
	while read < queue.size():
		var column := queue[read]
		read += 1
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := column + step
			if ground.has(next) or absi(next.x - anchor.x) > reach or absi(next.y - anchor.y) > reach: continue
			if int(generator.get_surface_y(next.x, next.y)) != floor_y or not nav.is_walkable(Vector3i(next.x, floor_y, next.y)): continue
			ground[next] = true
			queue.append(next)


## Whether a w x d patch at a place on the grid is ground nothing of the camp has used, with
## as many clear cells all round as `margin` asks for.
func _open_ground(place: Vector2i, w: int, d: int, margin: int) -> bool:
	for dr in range(-margin, d + margin):
		for dc in range(-margin, w + margin):
			var column := _column(place.x + dc, place.y + dr)
			if taken.has(column) or not ground.has(column): return false
	return true


func _take_ground(place: Vector2i, w: int, d: int, margin: int, what: String) -> void:
	for dr in range(-margin, d + margin):
		for dc in range(-margin, w + margin):
			var inside := dr >= 0 and dr < d and dc >= 0 and dc < w
			taken[_column(place.x + dc, place.y + dr)] = what if inside else " "


## The place on the map's grid of a world column.
func _place_of(column: Vector2i) -> Vector2i:
	var offset := column - anchor
	return Vector2i(offset.x * into.x + offset.y * into.y, offset.x * along.x + offset.y * along.y + mouth_rows[0])


## The camp as it was laid, on the map's grid: each thing by its first letter, ground a dwarf can
## reach as a dot, the map's own cells as #, everything else blank. For whoever moves the camp:
## it shows what ground there is within `margin` cells of the camp's things.
func _print_camp(margin := 6) -> void:
	var low := Vector2i(-8, mouth_rows[0] - 4)
	var high := Vector2i(-1, mouth_rows[-1] + 4)
	var spots := {}
	for column: Vector2i in taken:
		if String(taken[column]).strip_edges().is_empty(): continue
		var place := _place_of(column)
		spots[place] = String(taken[column]).left(1)
		low = Vector2i(mini(low.x, place.x), mini(low.y, place.y))
		high = Vector2i(maxi(high.x, place.x), maxi(high.y, place.y))
	low -= Vector2i(margin, margin)
	high += Vector2i(margin, margin)
	print("StarterSettlement: the camp on the map's grid, columns %d to %d (left to right), rows %d to %d:" % [low.x, high.x, low.y, high.y])
	for r in range(low.y, high.y + 1):
		var line := ""
		for c in range(low.x, high.x + 1):
			if spots.has(Vector2i(c, r)): line += String(spots[Vector2i(c, r)])
			elif glyph(c, r) != " ": line += "#"
			else: line += "." if ground.has(_column(c, r)) else " "
		print("  %4d %s" % [r, line])


## What stands outside, each on the nearest ground that takes it. The way in stays clear.
func _lay_camp() -> void:
	_survey_ground()
	for r: int in mouth_rows:
		for c in range(-12, 0): taken[_column(c, r)] = " "
	for entry: Dictionary in plan.get("camp", []):
		if entry.has("flag"): continue   # planted when the settlement is founded
		if entry.has("piece"): _camp_piece(entry)
		elif String(entry.get("zone", "")) == "storage": _camp_storage(entry)
		elif String(entry.get("zone", "")) == "field": _camp_field(entry)
		elif String(entry.get("zone", "")) == "fishing": _camp_fishing(entry)
		elif entry.has("crossing"): _camp_crossing(entry)
		else: _problem("the camp has an entry the builder does not know: %s" % [entry])
	if not problems.is_empty(): _print_camp(40)


func _camp_piece(entry: Dictionary) -> void:
	var key := F + String(entry.piece)
	if not defs.has(key):
		_problem("the camp names a piece the game lacks: %s" % key)
		return
	var plan_yaw := int(FACES.get(String(entry.get("faces", "s")), 0))
	var yaw := posmod(plan_yaw + turns, 4)
	var size := _drawn(key, plan_yaw)
	var stools := int(entry.get("stools", 0))
	var margin := 2 if stools > 0 else 1
	var fits := func(place: Vector2i) -> bool:
		return _open_ground(place, size.x, size.y, margin) \
			and String(furniture._floor_placement_reason(defs[key], _origin(place.x, place.y, size.x, size.y), yaw)).is_empty()
	var place := _nearest(entry.at, fits)
	var what := "the camp's %s" % String(entry.piece).replace("_", " ")
	if place.y <= -9999:
		_problem("%s finds no ground near %s" % [what, entry.at])
		return
	_take_ground(place, size.x, size.y, margin, String(entry.piece))
	var piece = _stand(key, _origin(place.x, place.y, size.x, size.y), yaw, what, entry)
	if piece == null or stools <= 0: return
	# Stools round a fire: one before the middle of each side, facing it.
	var sides := [[Vector2i(size.x / 2, -1), "n"], [Vector2i(size.x, size.y / 2), "w"], [Vector2i(size.x / 2, size.y), "s"], [Vector2i(-1, size.y / 2), "e"]]
	for i in mini(stools, sides.size()):
		var seat: Vector2i = place + sides[i][0]
		var faces: String = {"n": "s", "s": "n", "e": "e", "w": "w"}[sides[i][1]]
		_stand(F + String(entry.get("stool", "log_stool")), _floor(seat.x, seat.y), posmod(int(FACES[faces]) + turns, 4), "%s's stool" % what)


func _camp_storage(entry: Dictionary) -> void:
	var size := Vector2i(int(entry.size[0]), int(entry.size[1]))
	var fits := func(place: Vector2i) -> bool:
		if not _open_ground(place, size.x, size.y, 0): return false
		for cell: Vector3i in _patch(place.x, place.y, size.x, size.y):
			if not String(zone_tool.cell_reason(cell)).is_empty(): return false
		return true
	var place := _nearest(entry.at, fits)
	if place.y <= -9999:
		_problem("the %s zone finds no %d x %d ground near %s" % [entry.get("name", "storage"), size.x, size.y, entry.at])
		return
	_take_ground(place, size.x, size.y, 1, String(entry.get("name", "storage")))
	_lay_storage(String(entry.get("name", "storage")), _patch(place.x, place.y, size.x, size.y), entry)


func _camp_field(entry: Dictionary) -> void:
	var size := Vector2i(int(entry.size[0]), int(entry.size[1]))
	var fits := func(place: Vector2i) -> bool:
		if not _open_ground(place, size.x, size.y, 0): return false
		for cell: Vector3i in _patch(place.x, place.y, size.x, size.y):
			if not String(farming.tile_reason(cell)).is_empty(): return false
		return true
	var place := _nearest(entry.at, fits)
	if place.y <= -9999:
		_problem("the field finds no %d x %d ground near %s" % [size.x, size.y, entry.at])
		return
	_take_ground(place, size.x, size.y, 1, "field")
	var field: int = farming.create_zone(_patch(place.x, place.y, size.x, size.y))
	if field <= 0: _problem("the field was refused at %s" % [_floor(place.x, place.y)])
	report["field"] = {"at": _pack(_floor(place.x, place.y)), "tiles": size.x * size.y}


## Fishing spots on the bank nearest the entry's place, side by side on one water.
func _camp_fishing(entry: Dictionary) -> void:
	var wanted := int(entry.get("spots", 4))
	var good := func(place: Vector2i) -> bool:
		if place.x >= 0: return false
		var cell := _floor(place.x, place.y)
		return not taken.has(Vector2i(cell.x, cell.z)) and ground.has(Vector2i(cell.x, cell.z)) and String(fishing.spot_reason(cell)).is_empty()
	var first := _nearest(entry.at, good, 80)
	if first.y <= -9999:
		_problem("no fishing spot within 80 blocks of %s" % [entry.at])
		return
	var water: String = fishing.water_of_spot(_floor(first.x, first.y))
	var spots: Array[Vector3i] = []
	var queue: Array[Vector2i] = [first]
	var seen := {first: true}
	while not queue.is_empty() and spots.size() < wanted:
		var place: Vector2i = queue.pop_front()
		spots.append(_floor(place.x, place.y))
		# A bank is ragged: the next spot along it may lie cornerwise.
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
			var next := place + step
			if seen.has(next) or not good.call(next) or fishing.water_of_spot(_floor(next.x, next.y)) != water: continue
			seen[next] = true
			queue.append(next)
	var zone: int = fishing.create_zone(spots)
	if zone <= 0:
		_problem("the fishing zone was refused at %s" % [spots])
		return
	for cell: Vector3i in spots: taken[Vector2i(cell.x, cell.z)] = "~"
	if spots.size() < wanted: print("StarterSettlement: the bank near %s has %d fishing spots side by side, not the %d the plan asks for." % [entry.at, spots.size(), wanted])
	report["fishing"] = {"spots": spots.size(), "water": water, "at": _pack(spots[0])}


## A crossing of logs over the water nearest the entry's place (doc 32, "River crossings"), so
## the far bank is in reach of the camp. It runs straight across from ground the camp can walk
## to, where a short crossing lies near `at` (a block narrower is worth six blocks of walk), to
## a far bank that is more than an islet, two logs wide where both banks allow it. The logs lie
## level with the banks, or a block higher with a log on each bank as the step where water
## stands at the banks' own height. Every log passes the Build tool's rule for its cell
## (ConstructionController.build_reason) and is laid as DEV Build lays it.
func _camp_crossing(entry: Dictionary) -> void:
	var at := _column(int(entry.at[0]), int(entry.at[1]))
	var reach := int(entry.get("reach", 24))
	var longest := int(entry.get("longest", 12))
	var best := {}
	for column: Vector2i in ground:
		if taken.has(column) or absi(column.x - at.x) > reach or absi(column.y - at.y) > reach: continue
		for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var across := _water_span(column, way, longest)
			if across.is_empty(): continue
			var score := float(across.size()) * 6.0 + Vector2(column - at).length()
			if not best.is_empty() and score >= float(best.score): continue
			if _shelf_size(across[-1] + way, 300) < 300: continue   # an islet in the river
			best = {"from": column, "step": way, "span": across, "score": score}
	if best.is_empty():
		_problem("no place for a crossing within %d blocks of %s: no water %d blocks wide or less between the camp's ground and a far bank at the same height" % [reach, entry.at, longest])
		return
	var step: Vector2i = best.step
	var lanes: Array = [{"from": best.from, "span": best.span}]
	for side: Vector2i in [Vector2i(step.y, step.x), Vector2i(-step.y, -step.x)]:
		var beside: Vector2i = best.from + side
		if not ground.has(beside) or taken.has(beside): continue
		var span := _water_span(beside, step, longest)
		if span.is_empty(): continue
		lanes.append({"from": beside, "span": span})
		break
	var axis := "x" if step.x != 0 else "z"
	for raised: bool in ([true] if bool(entry.get("raised", false)) else [false, true]):
		var cells: Array[Vector3i] = []
		var directions := {}
		var refused := ""
		for lane: Dictionary in lanes:
			var columns: Array = (lane.span as Array).duplicate()
			if raised:
				# A log on each bank is the step up and down, so the ground before each must be walked on.
				var far: Vector2i = columns[-1] + step
				if not ground.has(lane.from - step) or not nav.is_walkable(Vector3i(far.x + step.x, floor_y, far.y + step.y)):
					refused = "no ground before a bank step at %s" % [lane.from]
				columns.push_front(lane.from)
				columns.append(far)
			for column: Vector2i in columns:
				var cell := Vector3i(column.x, floor_y + (1 if raised else 0), column.y)
				var reason := String(construction.build_reason(cell, true, false, "log_horizontal"))
				if not reason.is_empty() and refused.is_empty(): refused = "%s at %s" % [reason, cell]
				cells.append(cell)
				directions[cell] = axis
		if not refused.is_empty():
			if raised: _problem("the crossing from %s was refused: %s" % [best.from, refused])
			continue
		var order: int = construction.create_order(cells, -1, false, "log_horizontal", wood, directions)
		var laid: int = construction.dev_build_order(order) if order > 0 else 0
		if laid != cells.size():
			_problem("the crossing from %s laid %d of its %d logs" % [best.from, laid, cells.size()])
			return
		for lane: Dictionary in lanes:
			for column: Vector2i in lane.span: taken[column] = "="
			# The way onto it stays clear of the camp's pieces.
			for back in range(0, 4): taken[lane.from - step * back] = " "
		var far_bank: Vector2i = (best.span as Array)[-1] + step * (2 if raised else 1)
		report["crossing"] = {"from": _pack(Vector3i(best.from.x, floor_y, best.from.y)), "far": _pack(Vector3i(far_bank.x, floor_y, far_bank.y)),
			"water": (best.span as Array).size(), "lanes": lanes.size(), "logs": cells.size(), "raised": raised}
		return


## The columns between `from` and a far bank at the shelf's height, going by `step`: every one
## of them water, and no more than `longest`. Empty when this is not a crossing.
func _water_span(from: Vector2i, step: Vector2i, longest: int) -> Array[Vector2i]:
	var span: Array[Vector2i] = []
	var column := from + step
	while span.size() <= longest:
		if ground.has(column): return []
		if nav.is_walkable(Vector3i(column.x, floor_y, column.y)): return span
		var wet := false
		for y in range(floor_y - 3, floor_y + 2):
			if float(water.depth_at(Vector3i(column.x, y, column.y))) > 0.0: wet = true
		if not wet: return []
		span.append(column)
		column += step
	return []


## How many columns of shelf a dwarf could walk from `start`, counted up to `limit`: a far bank
## is more than an islet.
func _shelf_size(start: Vector2i, limit: int) -> int:
	if not nav.is_walkable(Vector3i(start.x, floor_y, start.y)): return 0
	var queue: Array[Vector2i] = [start]
	var seen := {start: true}
	var read := 0
	while read < queue.size() and queue.size() < limit:
		var column := queue[read]
		read += 1
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := column + step
			if seen.has(next) or not nav.is_walkable(Vector3i(next.x, floor_y, next.y)): continue
			seen[next] = true
			queue.append(next)
	return queue.size()


## A dwarf can walk from the mouth over the crossing to the far bank.
func _check_crossing() -> void:
	if not report.has("crossing"): return
	var far: Array = report.crossing.far
	var start := _column(-1, mouth_rows[0])
	if nav.find_path(Vector3i(start.x, floor_y, start.y), Vector3i(int(far[0]), int(far[1]), int(far[2])), 60000).is_empty():
		_problem("no way from the mouth over the crossing to the far bank at %s" % [far])


# ── Goods ─────────────────────────────────────────────────────────────────────

## Puts the plan's goods in their stores, as a load puts saved goods back.
func _fill_stores() -> void:
	var slots_used := {}   # a piece -> its next free place
	var totals := {}
	for entry: Dictionary in plan.get("goods", []):
		var key := I + String(entry.item)
		var item: Dictionary = drops.get_item_def(key)
		var store: Dictionary = stores.get(String(entry.get("in", "")), {})
		if item.is_empty() or store.is_empty():
			_problem("goods: %s" % ("the game has no item %s" % key if item.is_empty() else "no store is named \"%s\" (for %s)" % [entry.get("in", ""), entry.item]))
			continue
		var make := M + String(entry.get("wood", wood)) if String(item.get("material_group", "")) == "wood" else ""
		var left := int(entry.count)
		if store.has("zone"):
			var zone = store.zone
			if not zone.accepts_key(key):
				_problem("goods: the %s zone does not take %s" % [entry["in"], entry.item])
				continue
			for cell: Vector3i in zone.tile_cells:
				if left <= 0: break
				if zone.cell_stacks.has(cell): continue
				var count := mini(left, int(drops.item_capacity(key)))
				zone.cell_stacks[cell] = {"item": key, "count": count, "disallowed": false, "material_id": make}
				drops.restore_stored_item(key, cell, count, "", false, make, 0.0)
				left -= count
		else:
			for piece in store.pieces:
				var storage = piece.storage
				if not storage.accepts_key(key): continue
				var capacity: int = storage._slot_capacity(key)
				var stacks: Array = []
				var slot := int(slots_used.get(piece, 0))
				while left > 0 and slot < int(storage.capacity):
					var count := mini(left, capacity)
					stacks.append({"slot": slot, "item": key, "count": count, "material_id": make})
					left -= count
					slot += 1
				slots_used[piece] = slot
				if not stacks.is_empty(): storage.restore({"stacks": stacks})
				if left <= 0: break
		if left > 0: _problem("goods: %d of %d %s do not fit in \"%s\"" % [left, int(entry.count), entry.item, entry["in"]])
		totals[entry.item] = int(totals.get(entry.item, 0)) + int(entry.count) - left
	stockpiles.rebuild_totals()
	report["goods"] = totals


# ── The colony ────────────────────────────────────────────────────────────────

## Plants the flag, which founds the settlement and brings the first dwarves and the cat; the
## rest of the plan's dwarves arrive at once after.
func _found() -> void:
	var place := Vector2i(0, -9999)
	var flag_key := F + "settlement_flag"
	for entry: Dictionary in plan.get("camp", []):
		if not entry.has("flag"): continue
		var fits := func(at: Vector2i) -> bool:
			return _open_ground(at, 1, 1, 1) and String(furniture._floor_placement_reason(defs[flag_key], _floor(at.x, at.y), 0)).is_empty()
		place = _nearest(entry.at, fits)
	if place.y <= -9999:
		_problem("the camp needs a flag, on open ground")
		return
	flag_cell = _floor(place.x, place.y)
	_take_ground(place, 1, 1, 1, "Flag")
	_print_camp()
	flag._place_flag(flag_cell, true, String(plan.get("settlement_name", "")))
	if not flag.is_founded():
		_problem("the flag was not planted at %s" % [flag_cell])
		return
	var wanted: int = plan.dwarves.size()
	var missing: int = wanted - director.get_roster().size()
	if missing > 0: director.spawn_squad_at(flag_cell.x, flag_cell.z, missing)
	var roster: Array = director.get_roster()
	if roster.size() != wanted:
		_problem("the plan has %d dwarves and %d arrived (founding.json brings %d)" % [wanted, roster.size(), int(flag.founding_dwarves())])
		return
	# Beds in the order the map draws them, along its rows.
	for i in mini(beds.size(), roster.size()):
		if not furniture.assign_bed(int(beds[i].installed_id), int(roster[i].dwarf_id)):
			_problem("%s could not be given the bed at %s" % [roster[i].dwarf_name, beds[i].origin_cell])
	if beds.size() < roster.size(): _problem("the map has %d beds for %d dwarves" % [beds.size(), roster.size()])
	report["settlement"] = {"name": String(flag.settlement_name), "flag": _pack(flag_cell), "beds": beds.size()}


## Each dwarf takes its trade as in play: its tool lies by the flag, and it collects it.
func _give_trades() -> void:
	var roster: Array = director.get_roster()
	var wanted := {}
	var lay := 0
	for i in roster.size():
		var trade := P + String(plan.dwarves[i])
		if not assets.profession_enabled(trade):
			_problem("the plan's trade %s is not one the game has" % trade)
			continue
		if trade == String(roster[i].profession): continue
		wanted[roster[i]] = trade
		var tool: String = assets.profession_tool(trade)
		if tool.is_empty(): continue
		# One tool to a cell, on free ground beside the flag.
		var spot := NOWHERE
		while spot == NOWHERE and lay < 80:
			var cell := flag_cell + Vector3i((lay % 9) - 4, 0, 2 + lay / 9)
			lay += 1
			if nav.is_walkable(cell) and ground.has(Vector2i(cell.x, cell.z)) and not taken.has(Vector2i(cell.x, cell.z)): spot = cell
		if spot == NOWHERE:
			_problem("no ground by the flag to lay the %s on" % tool)
			continue
		drops.spawn_drop(tool, 1, spot + Vector3i.UP, M + wood if String(drops.get_item_def(tool).get("material_group", "")) == "wood" else "")
	if not problems.is_empty(): return
	clock.set_speed(1)
	clock.set_paused(false)
	var asked := {}
	var waited := 0.0
	var done := false
	while waited < 240.0 and not done:
		done = true
		for dwarf in wanted:
			if String(dwarf.profession) == String(wanted[dwarf]) and not dwarf.promotion_pending(): continue
			done = false
			if not asked.has(dwarf) and dwarf.change_profession(String(wanted[dwarf])): asked[dwarf] = true
		if not done:
			await _seconds(0.25)
			waited += 0.25
	clock.set_paused(true)
	var people: Array = []
	for i in roster.size():
		var dwarf = roster[i]
		people.append({"name": String(dwarf.dwarf_name), "trade": String(dwarf.profession).get_slice(":", 2), "bed": _pack(beds[i].origin_cell) if i < beds.size() else []})
		if wanted.has(dwarf) and String(dwarf.profession) != String(wanted[dwarf]):
			_problem("%s did not become a %s in %.0f s: %s" % [dwarf.dwarf_name, String(wanted[dwarf]).get_slice(":", 2), waited, String(dwarf.get_equipment().message)])
	report["dwarves"] = people
	print("StarterSettlement: every dwarf has its trade after %.0f s." % waited)


# ── Checks ────────────────────────────────────────────────────────────────────

func _rooms_settled() -> void:
	var waited := 0.0
	await _seconds(1.0)
	while rooms.is_updating() and waited < 60.0:
		await _seconds(0.25)
		waited += 0.25


## Each room the plan names is sealed and of the type it says ("" for a plain room).
func _check_rooms() -> void:
	var found: Array = []
	for entry: Dictionary in plan.get("rooms", []):
		var cell := _floor(int(entry.at[0]), int(entry.at[1])) + Vector3i.UP
		var room: Dictionary = rooms.get_room_at(cell)
		var room_name := String(entry.get("name", "room"))
		if room.is_empty():
			_problem("the %s at %s is not a sealed room" % [room_name, cell])
			continue
		var kind := String(rooms.room_kind(room).get("id", ""))
		found.append({"name": room_name, "is": kind, "temperature": snappedf(float(room.get("temp_c", 0.0)), 0.1), "cells": int(room.cells.size())})
		if kind != String(entry.get("is", "")):
			_problem("the %s is %s, not %s (it holds %s, at %.1f°C)" % [room_name, kind if not kind.is_empty() else "a plain room",
				entry.get("is", "") if not String(entry.get("is", "")).is_empty() else "a plain room", rooms.room_counts(room), float(room.get("temp_c", 0.0))])
	report["rooms"] = found


## Nothing of the plan's goods lies loose: every good went into its store.
func _check_loose() -> void:
	var loose := {}
	for node in drops.loose_items():
		if is_instance_valid(node): loose[String(drops.item_key_of(node))] = int(loose.get(String(drops.item_key_of(node)), 0)) + int(drops.quantity_of(node))
	if not loose.is_empty(): _problem("goods lie loose that should be in store or in hand: %s" % [loose])


func _pack(cell: Vector3i) -> Array:
	return [cell.x, cell.y, cell.z]


# ── The view and the save ─────────────────────────────────────────────────────

func _set_view() -> void:
	var view: Dictionary = plan.get("view", {})
	if not view.is_empty():
		var at := _floor(int(view.at[0]), int(view.at[1]))
		scene.get_node("CameraRig").restore_state({"target_position": [at.x + 0.5, at.y + 1.0, at.z + 0.5],
			"zoom": float(view.get("zoom", 80.0)), "pitch": float(view.get("pitch", -50.0)), "orbit_y": float(view.get("orbit_y", 0.0)) + 90.0 * turns})
	var slice_node: Node = scene.get_node("SliceController")
	if plan.has("slice"): slice_node.show_at_height(floor_y + int(plan.slice))
	else: slice_node.deactivate_if_active()


func _save() -> bool:
	var result: Array = [null]
	var on_done := func(success: bool) -> void: result[0] = success
	saves.save_finished.connect(on_done, CONNECT_ONE_SHOT)
	if not saves.request_save_as(_save_name()):
		_fail("the save was refused")
		return false
	var waited := 0.0
	while result[0] == null and waited < 120.0:
		await _seconds(0.1)
		waited += 0.1
	if result[0] != true:
		_fail("the save did not finish")
		return false
	for slot: Dictionary in saves.save_slots():
		if bool(slot.get("named", false)) and String(slot.get("name", "")) == _save_name(): report["save"] = {"id": String(slot.id), "name": String(slot.name)}
	return true


## The save's name is the game's to give: the title screen offers the save of this name
## (data/ui/title_screen.json, `starter_save`).
func _save_name() -> String:
	return String(root.get_node("UIRegistry").get_title_screen().get("starter_save", "Starter settlement"))


func _write_report() -> void:
	report["seed"] = int(generator.world_seed)
	report["clock"] = clock.serialize_state()
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()


# ── Loading it again ──────────────────────────────────────────────────────────

## Loads the save as the game does at startup, checks the colony came back whole and lets it
## live for a while: every room still of its type, every dwarf with its trade, a way from the
## flag to every room, and work under way.
func _check() -> void:
	var built: Dictionary = JsonData.read_dict(REPORT_PATH)
	if built.is_empty():
		_fail("there is no build to check in this profile")
		return
	if not await _start_world(0): return
	anchor = Vector2i(int(built.site.anchor[0]), int(built.site.anchor[2]))
	turns = ["west", "south", "east", "north"].find(String(built.site.faces))
	into = _turn(Vector2i(1, 0), turns)
	along = _turn(Vector2i(0, 1), turns)
	if int(generator.world_seed) != int(plan.world_seed) or String(flag.settlement_name) != String(built.settlement.name):
		_fail("the save that loaded is not the starter settlement (seed %d, \"%s\")" % [int(generator.world_seed), String(flag.settlement_name)])
		return
	flag_cell = flag.flag_cell()
	var roster: Array = director.get_roster()
	if roster.size() != plan.dwarves.size(): _problem("%d dwarves loaded, the plan has %d" % [roster.size(), plan.dwarves.size()])
	for i in mini(roster.size(), plan.dwarves.size()):
		if String(roster[i].profession) != P + String(plan.dwarves[i]):
			_problem("%s loaded as a %s, not a %s" % [roster[i].dwarf_name, String(roster[i].profession).get_slice(":", 2), plan.dwarves[i]])
	var owned := 0
	for piece in furniture.get_installed_pieces():
		if piece.def.has("sleep_surface") and int(piece.assigned_dwarf_id) >= 0: owned += 1
	if owned != roster.size(): _problem("%d beds have an owner, for %d dwarves" % [owned, roster.size()])
	for item: String in built.goods:
		var held := int(stockpiles.get_total(I + item))
		if held != int(built.goods[item]): _problem("the stores hold %d %s after the load, %d were laid in" % [held, item, int(built.goods[item])])
	await _rooms_settled()
	_check_rooms()
	# A way from the flag into every room the plan names.
	for entry: Dictionary in plan.get("rooms", []):
		var goal := _floor(int(entry.at[0]), int(entry.at[1]))
		if not nav.is_walkable(goal): continue   # the plan's cell holds a piece
		var path: Array = nav.find_path(flag_cell + _step_off_flag(), goal, 60000)
		if path.is_empty(): _problem("no way from the flag to the %s" % entry.get("name", "room"))
	# And over the crossing to the far bank.
	if built.has("crossing"):
		var far: Array = built.crossing.far
		if nav.find_path(flag_cell + _step_off_flag(), Vector3i(int(far[0]), int(far[1]), int(far[2])), 60000).is_empty():
			_problem("no way from the flag over the crossing to the far bank at %s" % [far])
	if _stopped("the loaded colony"): return
	var tasks: Node = root.get_node("TaskManager")
	var completed: Array = [0]
	tasks.task_completed.connect(func(_task) -> void: completed[0] += 1)
	clock.set_paused(false)
	clock.set_speed(3)
	var seconds := float(plan.get("check_seconds", 45))
	var waited := 0.0
	while waited < seconds:
		await _seconds(0.5)
		waited += 0.5
		for dwarf in director.get_roster():
			var at: Vector3 = dwarf.global_position
			if is_nan(at.x) or is_nan(at.y) or is_nan(at.z) or at.y < 3.0: _problem("%s is at %s" % [dwarf.dwarf_name, at])
		if not problems.is_empty(): break
	clock.set_paused(true)
	if _stopped("the colony at play"): return
	await _rooms_settled()
	problems.clear()
	_check_rooms()
	if _stopped("the rooms after play"): return
	var doing: Array = []
	for dwarf in director.get_roster():
		doing.append("%s (%s)%s" % [dwarf.dwarf_name, String(dwarf.profession).get_slice(":", 2), " asleep" if dwarf.is_sleeping() else " eating" if dwarf.is_eating() else " walking" if dwarf.is_walking() else ""])
	print("STARTER_SETTLEMENT_OK ", JSON.stringify({"played_game_hours": snappedf(seconds * 3.0 / 30.0, 0.1), "tasks_completed": completed[0], "dwarves": doing, "rooms": report.get("rooms", [])}))
	generator.prepare_for_world_reload()
	quit(0)


## A walkable cell beside the flag, as an offset from it: the flag's own cell is taken.
func _step_off_flag() -> Vector3i:
	for step: Vector3i in [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD]:
		if nav.is_walkable(flag_cell + step): return step
	return Vector3i.RIGHT


# ── Pictures ──────────────────────────────────────────────────────────────────

## Draws the loaded colony into `folder`: the whole of it from above with the roof cut away,
## the rooms closer, and the camp before the entrance.
func _draw(folder: String) -> void:
	var built: Dictionary = JsonData.read_dict(REPORT_PATH)
	if built.is_empty():
		_fail("there is no build to draw in this profile")
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(PICTURE_SIZE)
	if not await _start_world(0): return
	anchor = Vector2i(int(built.site.anchor[0]), int(built.site.anchor[2]))
	turns = ["west", "south", "east", "north"].find(String(built.site.faces))
	into = _turn(Vector2i(1, 0), turns)
	along = _turn(Vector2i(0, 1), turns)
	DirAccess.make_dir_recursive_absolute(folder)
	clock.set_paused(true)
	clock.hour = 14.0
	root.get_node("SkyController").rebind_to_current_scene()
	root.get_node("WeatherManager").set_weather("base:weather:clear")
	for node: Node in scene.find_children("WeatherPrecipitation", "", true, false): node.set("visible", false)
	scene.get_node("SliceController").show_at_height(floor_y + dig_height)
	await _seconds(4.0)
	var middle := Vector3(_floor(width / 2, rows.size() / 2)) + Vector3(0.5, 1.0, 0.5)
	var inward := Vector3(into.x, 0, into.y)
	var sideways := Vector3(along.x, 0, along.y)
	# As the save opens: the game's own camera and interface.
	await RenderingServer.frame_post_draw
	var opened := root.get_texture().get_image()
	opened.convert(Image.FORMAT_RGBA8)
	opened.save_png(folder.path_join("0_as_it_opens.png"))
	await _picture(folder.path_join("1_whole.png"), middle - inward * 12.0 + Vector3(0, 78, 0) + sideways * 34.0, middle - inward * 12.0, 48.0)
	await _picture(folder.path_join("2_front_rooms.png"), Vector3(_floor(19, 10)) + Vector3(0, 36, 0) + sideways * 7.0, Vector3(_floor(19, 10)), 48.0)
	await _picture(folder.path_join("3_bedrooms.png"), Vector3(_floor(51, 10)) + Vector3(0, 32, 0) + sideways * 6.0, Vector3(_floor(51, 10)), 48.0)
	scene.get_node("SliceController").deactivate_if_active()
	await _seconds(3.0)
	var door := Vector3(_floor(0, mouth_rows[0] + 1)) + Vector3(0.5, 1.0, 0.5)
	await _picture(folder.path_join("4_camp.png"), door - inward * 30.0 + Vector3(0, 52, 0), door - inward * 8.0, 50.0)
	print("STARTER_SETTLEMENT_DRAWN ", folder)
	generator.prepare_for_world_reload()
	quit(0)


func _picture(path: String, eye: Vector3, target: Vector3, fov: float) -> void:
	var view := SubViewport.new()
	view.size = PICTURE_SIZE
	view.world_3d = root.world_3d
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.fov = fov
	camera.near = 0.1
	camera.far = 900.0
	view.add_child(camera)
	camera.position = eye
	camera.look_at(target)
	camera.current = true
	await _frames(12)
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	image.save_png(path)
	view.queue_free()
