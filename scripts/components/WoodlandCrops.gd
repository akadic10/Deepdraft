extends RefCounted

## Woodland food (doc 42): wild crops that come up near old trees and go again. Morels and
## penny buns come up on their season's first day and on the day after rain; wild garlic on
## spring's first day; and the season's crops once more when a settlement is founded.
## SurfaceDetailManager owns each plant's record, visual and picking; this decides when and
## where they come up and when they go.
##
## Nothing is left to chance: which trees carry a crop, and on which tile, is a hash of the world
## seed, the day and the tree, tried against the world as it stands that day. What came up is
## saved, so a load never chooses again.
const Placement = preload("res://scripts/components/SurfaceDetailPlacement.gd")
const Pictures = preload("res://scripts/components/Pictures.gd")
const OLD := ["mature", "ancient"]
## Tiles tried about one tree before it carries nothing that day.
const TRIES := 6
## What the Events lines of a founding begin with (event_log.json: founded, founded_with,
## founded_with_cat).
const FOUNDED := "founded"

var owner: Node              # SurfaceDetailManager
var flora: Node              # SurfaceFloraSpawner
## Plant id -> the day it came up, in whole days since the calendar began.
var born: Dictionary = {}
## Rain or a storm has been seen since the day began.
var wet := false
var _came: Dictionary = {}   # definition key -> the day it last came up; never saved
var _wild: Array = []        # the world's wild old trees, read once: {id, species, origin, footprint}
var _trunks: Dictionary = {} # column -> the id of the wild old tree whose trunk stands on it
var _wild_seed := -1


func setup(manager: Node, trees: Node) -> void:
	owner = manager
	flora = trees
	WorldClock.hour_changed.connect(_on_hour)
	WorldClock.day_changed.connect(_on_day)
	WorldClock.season_changed.connect(_on_season)
	EventLog.entry_added.connect(_on_event)


static func today() -> int:
	return floori(WorldClock.elapsed_days())


static func keys() -> Array[String]:
	var result: Array[String] = []
	for key: String in SurfaceDetailRegistry.definitions:
		if SurfaceDetailRegistry.definitions[key].get("kind") == "woodland": result.append(key)
	result.sort()
	return result


func _raining() -> bool:
	return WorldClock.season != "winter" and bool(WeatherManager.current_definition().get("temperature", {}).get("wet", false))


func _on_hour(_hour: int) -> void:
	if WorldClock.restoring_state: return
	if _raining(): wet = true
	expire()


## A new day: what has stood its days goes, and the crops that follow rain come up if the day
## before was wet. The day's own weather is read through the hours, whichever of the clock's
## listeners hears the day first.
func _on_day(_day: int) -> void:
	if WorldClock.restoring_state or flora == null: return
	expire()
	if wet:
		for key: String in keys():
			var definition := SurfaceDetailRegistry.get_definition(key)
			if String(definition.comes_up) == "after_rain" and WorldClock.season in definition.seasons: come_up(key, String(definition.rain_line))
	wet = false


## A season's first day brings up every crop of that season.
func _on_season(season: String) -> void:
	if WorldClock.restoring_state or flora == null: return
	expire()
	for key: String in keys():
		var definition := SurfaceDetailRegistry.get_definition(key)
		if season in definition.seasons: come_up(key, String(definition.season_line))


## A settlement is founded: its season's crops come up as on the season's first day (owner,
## 2026-11-26). A new world begins on spring's first day, which no season turns into, so a new
## colony's first spring had no wild garlic, and morels only after rain.
##
## The founding is heard as Events tells it. The flag's controller posts one of its `founded`
## lines once in a world's life, when the flag is first planted and its dwarves have arrived
## (FlagPlacementController._place_flag). A load posts nothing, and neither does a flag packed
## and set up again, so nothing about the founding is kept here.
func _on_event(entry: Dictionary) -> void:
	if String(entry.line).begins_with(FOUNDED): _on_season(WorldClock.season)


## Brings `key` up near its share of the old trees that stand today, once a day at most, and
## says so in Events with `line`. Returns how many plants came up.
func come_up(key: String, line := "") -> int:
	var definition := SurfaceDetailRegistry.get_definition(key)
	var day := today()
	if definition.get("kind") != "woodland" or int(_came.get(key, -1)) == day: return 0
	_came[key] = day
	var count := 0
	var home := _home()
	var nearest := Vector3i(-1, -1, -1)
	for tree: Dictionary in hosts(definition):
		var salt := int(definition.salt) + day * 31
		if float(Placement.hash_cell(WorldGenerator.world_seed, tree.id.x, tree.id.y, salt)) / 2147483647.0 >= float(definition.share): continue
		var id := "%s:%d:%d:%d:%d" % [definition.category, WorldGenerator.world_seed, day, tree.id.x, tree.id.y]
		if not owner.get_record(id).is_empty(): continue
		for attempt in range(TRIES):
			var roll := Placement.hash_cell(WorldGenerator.world_seed, tree.id.x, tree.id.y, salt + attempt + 1)
			var side := int(tree.footprint) + int(definition.reach) * 2
			var cell := Vector3i(int(tree.origin.x) - int(definition.reach) + roll % side, int(tree.origin.y),
				int(tree.origin.z) - int(definition.reach) + floori(float(roll) / side) % side)
			# Never inside a trunk, its own tree's or a neighbour's, whether or not that tree has been drawn yet.
			if cell.x >= int(tree.origin.x) and cell.x < int(tree.origin.x) + int(tree.footprint) \
					and cell.z >= int(tree.origin.z) and cell.z < int(tree.origin.z) + int(tree.footprint): continue
			if in_trunk(cell) or not open_ground(definition, cell): continue
			owner.register_record({"id": id, "definition": key, "origin": cell, "yaw": roll % 4, "variant": 0, "wild_crop": true})
			if bool(owner.get_change(id).get("removed", false)): owner.forget(id)
			else:
				born[id] = day
				count += 1
				if nearest.x < 0 or Vector3(cell).distance_squared_to(home) < Vector3(nearest).distance_squared_to(home): nearest = cell
			break
	if count > 0 and not line.is_empty():
		# Events shows the way to the plant nearest the colony.
		var options := {"picture": Pictures.item(String(definition.item))}
		if home.x >= 0.0: options["place"] = nearest
		EventLog.post("colony", line, {}, options)
	return count


## Where the colony's dwarves are, taken together; x below zero while there are none.
func _home() -> Vector3:
	var agents: Array = TaskManager.get_agents()
	if agents.is_empty(): return Vector3(-1, -1, -1)
	var middle := Vector3.ZERO
	for agent: Node3D in agents: middle += agent.global_position / agents.size()
	return middle


## The old trees a crop may come up near today: the world's wild ones still standing, and trees
## grown from seed once their waiting years have passed.
func hosts(definition: Dictionary) -> Array:
	read_forest()
	var result: Array = []
	for tree: Dictionary in _wild:
		var change: Dictionary = flora.get_tree_change(tree.id)
		if tree.species in definition.hosts and not bool(change.get("felled", false)) and not bool(change.get("planted", false)):
			result.append(tree)
	var live: Dictionary = flora.get_trees()
	for id: Vector2i in live:
		var change: Dictionary = flora.get_tree_change(id)
		if not bool(change.get("planted", false)) or bool(change.get("felled", false)): continue
		var tree: Dictionary = live[id]
		if String(tree.name) not in definition.hosts or String(tree.stage) not in OLD: continue
		if WorldClock.year - int(WorldClock.date_at(float(change.get("planted_at", 0.0))).year) < int(definition.planted_wait_years): continue
		var species: Dictionary = ContentRegistry.tree_species("base:flora:%s_tree" % String(tree.name))
		result.append({"id": id, "species": String(tree.name), "origin": tree.cell,
			"footprint": int(species.placement.footprint[String(tree.stage)])})
	return result


## The generator's own trees, whether or not their part of the world has been drawn yet. Read
## once for a world, while it loads, so the first crop to come up does not wait for it.
func read_forest() -> void:
	if flora == null or _wild_seed == WorldGenerator.world_seed: return
	# A world whose maps are not whole (a test's patch of ground) has no forest to read.
	if WorldGenerator.domain_map.size() < WorldData.WORLD_SIZE_X * WorldData.WORLD_SIZE_Z: return
	_wild_seed = WorldGenerator.world_seed
	_wild.clear()
	_trunks.clear()
	var size := int(flora.get("scatter_cell_size"))
	for cell_x in range(ceili(float(WorldData.WORLD_SIZE_X) / size)):
		for cell_z in range(ceili(float(WorldData.WORLD_SIZE_Z) / size)):
			var tree: Dictionary = flora.generated_tree_candidate(cell_x, cell_z, size)
			if tree.is_empty() or String(tree.stage) not in OLD: continue
			var origin: Vector3i = tree.origin
			_wild.append({"id": Vector2i(origin.x, origin.z), "species": String(tree.species.name), "origin": origin,
				"footprint": int(tree.footprint)})
			for x in range(origin.x, origin.x + int(tree.footprint)):
				for z in range(origin.z, origin.z + int(tree.footprint)): _trunks[Vector2i(x, z)] = Vector2i(origin.x, origin.z)


## Whether a wild old tree's trunk stands on this column, whether or not the tree has been drawn
## yet. Only a drawn trunk takes up room in the world, and it takes whatever stands on its tiles
## as it is drawn: without this, a plant near two old trees could come up in the other's trunk
## and be gone once the camera came near, so the camera would decide what stood.
func in_trunk(cell: Vector3i) -> bool:
	var column := Vector2i(cell.x, cell.z)
	if not _trunks.has(column): return false
	var change: Dictionary = flora.get_tree_change(_trunks[column])
	return not bool(change.get("felled", false)) and not bool(change.get("planted", false))


## Level ground of the crop's kind with open air over it, nothing standing on it and no other
## plant or stone in its column.
func open_ground(definition: Dictionary, cell: Vector3i) -> bool:
	if cell.x < 1 or cell.z < 1 or cell.x >= WorldData.WORLD_SIZE_X - 1 or cell.z >= WorldData.WORLD_SIZE_Z - 1: return false
	if cell.y < 1 or cell.y + int(definition.height) >= WorldData.WORLD_SIZE_Y: return false
	if WorldGenerator.is_pass_column(cell.x, cell.z): return false # a cliff pass stays open (doc 43)
	var ground := String(BlockRegistry.get_key(WorldData.get_live_block(cell.x, cell.y, cell.z)))
	if ground in definition.not_on or String(BlockRegistry.get_def(ground).get("kind", "")) not in definition.ground_kinds: return false
	for y in range(cell.y + 1, cell.y + int(definition.height) + 1):
		if WorldData.get_live_block(cell.x, y, cell.z) != BlockRegistry.AIR_ID or PlacedEntityRegistry.occupies(Vector3i(cell.x, y, cell.z)): return false
	for id: String in owner.ids_in_column(Vector2i(cell.x, cell.z)):
		if not bool(owner.get_change(id).get("removed", false)): return false
	return true


## What has been picked or lost, has stood its days, or has outlived its season, is gone.
func expire() -> void:
	var day := today()
	for id: String in born.keys():
		var record: Dictionary = owner.get_record(id)
		if not record.is_empty():
			var definition := SurfaceDetailRegistry.get_definition(String(record.definition))
			var stand := int(definition.stand_days)
			if not bool(owner.get_change(id).get("removed", false)) and WorldClock.season in definition.seasons \
					and (stand <= 0 or day - int(born[id]) < stand): continue
			owner.forget(id)
		born.erase(id)


## Which of its days a plant is standing in: 1 on the day it came up.
func day_of(id: String) -> int:
	return today() - int(born.get(id, today())) + 1


func forgotten(id: String) -> void:
	born.erase(id)


func serialize() -> Dictionary:
	var plants: Array = []
	for id: String in born:
		var record: Dictionary = owner.get_record(id)
		if record.is_empty() or bool(owner.get_change(id).get("removed", false)): continue
		plants.append({"id": id, "definition": String(record.definition), "origin": SaveManager.pack_v3i(record.origin),
			"yaw": int(record.yaw), "day": int(born[id])})
	plants.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	return {"wet": wet, "plants": plants}


## The plants a save holds, for the manager to register after its own layout.
func restore(saved: Dictionary) -> void:
	born.clear()
	_came.clear()
	wet = bool(saved.get("wet", false))
	for raw in saved.get("plants", []):
		if not raw is Dictionary: continue
		var key := String(raw.get("definition", ""))
		var definition := SurfaceDetailRegistry.get_definition(key)
		var id := String(raw.get("id", ""))
		if definition.get("kind") != "woodland" or not id.begins_with("%s:%d:" % [definition.category, WorldGenerator.world_seed]): continue
		owner.register_record({"id": id, "definition": key, "origin": SaveManager.unpack_v3i(raw.get("origin", [])),
			"yaw": int(raw.get("yaw", 0)), "variant": 0, "wild_crop": true})
		born[id] = int(raw.get("day", 0))
