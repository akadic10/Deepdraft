extends Node3D
## Sole animal-definition loader, seeded population owner and save/inspector
## provider. Small populations keep full simulation, even outside the camera.
const Rabbit = preload("res://scripts/entities/RabbitAgent.gd")
const Deer = preload("res://scripts/entities/DeerAgent.gd")
const Wolf = preload("res://scripts/entities/WolfAgent.gd")
const Duck = preload("res://scripts/entities/DuckAgent.gd")
const Cat = preload("res://scripts/entities/CatAgent.gd")
const Navigation = preload("res://scripts/components/AnimalNavigation.gd")
const Picking = preload("res://scripts/components/ObjectPicking.gd")
const ArrivalPlanner = preload("res://scripts/components/EdgeArrivalPlanner.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const SettlementName = preload("res://scripts/components/SettlementName.gd")
## One "<species>.json" per animal; each species also has its own agent script.
const ANIMAL_DIR := "res://data/animals/"
## The words for what an animal is doing and where its arrival stands, by their codes.
const WORDS_PATH := "res://data/animals/animal_words.json"
## The names the world's seed suggests for the colony's cat (doc 321). Not a species file either.
const NAMES_PATH := "res://data/animals/cat_names.json"
## The group the manager joins; `find` looks it up.
const WILDLIFE_GROUP := "wildlife"

@export var slice_controller_path: NodePath
@export var camera_path: NodePath
var definition: Dictionary = {}
var animals: Array[Node3D] = []
var initialized := false
var deer_initialized := false
var deer_definition: Dictionary = {}
var wolf_initialized := false
var wolf_definition: Dictionary = {}
var duck_definition: Dictionary = {}
var duck_initialized := false
## The colony's cat (doc 321): a pet, so it is in no population and has no initialized flag; it comes with the flag.
var cat_definition: Dictionary = {}
var duck_navigation := preload("res://scripts/components/DuckNavigation.gd").new()
var duck_population := preload("res://scripts/components/DuckPopulation.gd").new()
var _duck_models: Dictionary = {}
## The cat's models by look (doc 321): look -> part -> scene.
var _cat_models: Dictionary = {}
## cat_names.json: `names` for any cat, `look_names` for one look alone.
var _cat_names: Dictionary = {}
var _wolf_models: Dictionary = {}
var _deer_models: Dictionary = {}
var _models: Dictionary = {}
var _words: Dictionary = {}
var _picking := Picking.new()
var _slice_y := SliceController.MAX_SLICE_Y
var _camera: Node3D
## Opt-in diagnostic; no timers or extra saved state during normal play.
var profile_updates := false
var last_update_ms: Dictionary = {}

## The scene's wildlife owner, or null when there is none (tests, the title screen).
static func find(tree: SceneTree) -> Node:
	return tree.get_first_node_in_group(WILDLIFE_GROUP)


func _ready() -> void:
	add_to_group(WILDLIFE_GROUP)
	add_to_group("arrival_provider")
	add_to_group("object_explorer_provider")
	add_to_group(SaveManager.OWNER_GROUP)
	const JsonData = preload("res://scripts/registries/JsonData.gd")
	_words = JsonData.read_dict(WORDS_PATH)
	_cat_names = JsonData.read_dict(NAMES_PATH)
	var by_species := {}
	var apart := [WORDS_PATH.get_file(), NAMES_PATH.get_file()]
	for file_name in DirAccess.get_files_at(ANIMAL_DIR):
		if file_name.ends_with(".json") and not file_name in apart:
			by_species[file_name.get_basename()] = JsonData.read_dict(ANIMAL_DIR + file_name)
	definition = by_species.get("rabbit", {})
	deer_definition = by_species.get("deer", {})
	wolf_definition = by_species.get("wolf", {})
	duck_definition = by_species.get("duck", {})
	cat_definition = by_species.get("cat", {})
	for pair: Array in [[definition, _models], [deer_definition, _deer_models], [wolf_definition, _wolf_models], [duck_definition, _duck_models]]:
		for part: String in pair[0].model_parts: pair[1][part] = load(pair[0].model_parts[part])
	# Each of the cat's looks has its own three parts.
	for look: String in cat_definition.looks:
		var parts: Dictionary = cat_definition.looks[look].model_parts
		_cat_models[look] = {}
		for part: String in parts: _cat_models[look][part] = load(parts[part])
	duck_navigation.config = duck_definition.navigation
	duck_population.owner = self
	_camera = get_node_or_null(camera_path) as Node3D if not camera_path.is_empty() else null
	var slice := get_node_or_null(slice_controller_path) if not slice_controller_path.is_empty() else null
	if slice != null:
		slice.slice_changed.connect(apply_slice)
		_slice_y = int(slice.get_slice_y())

func _process(delta: float) -> void:
	if not initialized or not deer_initialized or not wolf_initialized or not duck_initialized:
		var details := get_tree().get_first_node_in_group("surface_details")
		if not WorldGenerator.get_streaming_stats().get("maps_ready", false) or details == null or not details.is_initialized(): return
		initialize_population()
	duck_navigation.flora = get_tree().get_first_node_in_group("surface_flora")
	var threats: Array[Vector3] = []
	var director := get_tree().get_first_node_in_group("dwarf_director")
	if director != null:
		for dwarf: Node3D in director.get_roster(): threats.append(dwarf.global_position)
	advance(delta, threats)

func is_loading_complete() -> bool:
	return initialized and deer_initialized and wolf_initialized and duck_initialized


func advance(delta: float, threats: Array) -> void:
	if WorldClock.paused or WorldClock.speed <= 0: return
	if profile_updates: last_update_ms.clear()
	duck_navigation.begin_update()
	var prey_threats := threats.duplicate()
	for animal in animals:
		if animal is Wolf: prey_threats.append(animal.position)
	for animal in animals.duplicate():
		if not animal in animals: continue
		var started := Time.get_ticks_usec() if profile_updates else 0
		if animal is Deer: _update_herd_context(animal)
		if animal is Duck: _update_flock_context(animal)
		if animal is Wolf: _update_wolf_target(animal)
		var animal_definition: Dictionary = animal.definition
		var feeding_activity := "eating" if animal is Wolf else "grazing"
		var was_grazing: bool = animal.activity == feeding_activity
		var previous_timer: float = animal.timer
		animal.advance(delta * WorldClock.speed, delta * WorldClock.game_hours_per_real_second(), threats if animal is Wolf else prey_threats)
		if animal is Wolf: _try_capture(animal)
		animal.visible = _visible_at(animal.position)
		if animal is Duck: animal.update_effect_visibility()
		# Crossings are derived from existing meal progress: no sound timers/RNG
		# in saves, no missed-cue backlog after panning, pausing or restoring.
		if was_grazing and animal.activity == feeding_activity and animal.visible and animal.hop_progress >= 1:
			var duration := float(animal_definition.hunting.eat_seconds if animal is Wolf else animal_definition.behavior.graze_seconds)
			var cues: Array = animal_definition.feedback.eating_cues if animal is Wolf else animal_definition.feedback.grazing_cues
			for fraction: float in cues:
				var crossing := duration * (1.0 - fraction)
				if previous_timer > crossing and animal.timer <= crossing:
					WorkFeedback.play_animal(animal_definition.feedback.eating_sound if animal is Wolf else animal_definition.feedback.grazing_sound, animal)
					break # A stalled frame never bursts through skipped sounds.
		if profile_updates:
			var species: String = animal.definition.id
			last_update_ms[species] = float(last_update_ms.get(species,0.0)) + (Time.get_ticks_usec()-started)/1000.0

	duck_navigation.end_update()

func initial_cells(seed_value: int) -> Array[Vector3i]:
	var random := RandomNumberGenerator.new()
	random.seed = seed_value + int(definition.population.salt)
	var result: Array[Vector3i] = []
	for attempt in range(int(definition.population.attempts)):
		if result.size() >= int(definition.population.count): break
		var x := random.randi_range(8, WorldData.WORLD_SIZE_X - 9)
		var z := random.randi_range(8, WorldData.WORLD_SIZE_Z - 9)
		var y := WorldGenerator.get_surface_y(x, z)
		if y > int(definition.population.max_ground_y): continue
		var cell := Vector3i(x, y + 1, z)
		var key := BlockRegistry.get_key(Navigation.block_at(cell + Vector3i.DOWN))
		if BlockRegistry.get_def(key).get("kind", "") != "grass": continue
		if not Navigation.standable(cell, int(definition.navigation.clearance)): continue
		if Navigation.neighbors(cell, int(definition.navigation.clearance)).size() < 2: continue
		var crowded := false
		for other in result:
			if Vector2(cell.x-other.x, cell.z-other.z).length() < float(definition.population.min_spacing):
				crowded = true
				break
		if not crowded: result.append(cell)
	return result

func initialize_population() -> void:
	var before := [initialized, deer_initialized, wolf_initialized, duck_initialized]
	if not initialized:
		for cell in initial_cells(WorldGenerator.world_seed):
			var id := "rabbit:%d:%d:%d" % [WorldGenerator.world_seed, cell.x, cell.z]
			add_rabbit(id, cell, WorldGenerator.world_seed + cell.x * 1009 + cell.z * 9176)
		initialized = true
	if not deer_initialized:
		for group: Dictionary in initial_deer_groups(WorldGenerator.world_seed):
			for cell: Vector3i in group.cells:
				var id := "deer:%d:%d:%d" % [WorldGenerator.world_seed,cell.x,cell.z]
				var animal := add_deer(id,cell,WorldGenerator.world_seed + cell.x * 701 + cell.z * 2141,group.id)
				animal.home = group.home
		deer_initialized = true
	if not wolf_initialized:
		for cell in initial_wolf_cells(WorldGenerator.world_seed):
			add_wolf("wolf:%d:%d:%d" % [WorldGenerator.world_seed,cell.x,cell.z],cell,WorldGenerator.world_seed+cell.x*3253+cell.z*9781)
		wolf_initialized = true
	if not duck_initialized and WaterManager.initialized:
		for group: Dictionary in duck_population.groups(WorldGenerator.world_seed):
			for cell: Vector3i in group.cells:
				var duck := add_duck("duck:%d:%d:%d" % [WorldGenerator.world_seed,cell.x,cell.z],cell,WorldGenerator.world_seed+cell.x*3251+cell.z*421,group.id)
				duck.home = group.home
		duck_initialized = true
	# Said when a kind arrives, not every frame while the ducks wait for the water.
	if before != [initialized, deer_initialized, wolf_initialized, duck_initialized]:
		print("Wildlife: %d rabbits, %d deer, %d wolves, %d ducks." % [animals_of_species("rabbit").size(),animals_of_species("deer").size(),animals_of_species("wolf").size(),animals_of_species("duck").size()])

func initial_wolf_cells(seed_value: int) -> Array[Vector3i]:
	var random := RandomNumberGenerator.new()
	var p: Dictionary = wolf_definition.population
	var height := int(wolf_definition.navigation.clearance)
	var width := int(wolf_definition.navigation.footprint)
	random.seed = seed_value+int(p.salt)
	# Use original seed-derived habitat, not the surviving/moving prey records.
	# Thus migration and reload cannot change wolf identities after predation.
	var prey_cells := initial_cells(seed_value)
	for group: Dictionary in initial_deer_groups(seed_value): prey_cells.append_array(group.cells)
	var result: Array[Vector3i] = []
	if prey_cells.is_empty(): return result
	for attempt in range(int(p.attempts)):
		if result.size() >= int(p.count): break
		var nearby := prey_cells[random.randi_range(0,prey_cells.size()-1)]
		var x := nearby.x+random.randi_range(-int(p.prey_max_distance),int(p.prey_max_distance))
		var z := nearby.z+random.randi_range(-int(p.prey_max_distance),int(p.prey_max_distance))
		if x < 2 or z < 2 or x+width >= WorldData.WORLD_SIZE_X or z+width >= WorldData.WORLD_SIZE_Z: continue
		var cell := Vector3i(x,WorldGenerator.get_surface_y(x,z)+1,z)
		if cell.y-1 > int(p.max_ground_y) or not Navigation.standable(cell,height,width): continue
		var key := BlockRegistry.get_key(Navigation.block_at(cell+Vector3i.DOWN))
		if BlockRegistry.get_def(key).get("kind","") != "grass" or Navigation.neighbors(cell,height,width).size() < 2: continue
		var distance := INF
		for prey_cell in prey_cells: distance = minf(distance,Vector3(cell-prey_cell).length())
		if distance < float(p.prey_min_distance) or distance > float(p.prey_max_distance): continue
		var crowded := false
		for other in result:
			if Vector2(cell.x-other.x,cell.z-other.z).length() < float(p.min_spacing): crowded = true
		if not crowded: result.append(cell)
	return result

func initial_deer_groups(seed_value: int) -> Array[Dictionary]:
	var random := RandomNumberGenerator.new()
	random.seed = seed_value + int(deer_definition.population.salt)
	var groups: Array[Dictionary] = []
	var p: Dictionary = deer_definition.population
	var height := int(deer_definition.navigation.clearance)
	var width := int(deer_definition.navigation.footprint)
	for attempt in range(int(p.attempts)):
		if groups.size() * int(p.group_size) >= int(p.count): break
		var x := random.randi_range(12,WorldData.WORLD_SIZE_X-13)
		var z := random.randi_range(12,WorldData.WORLD_SIZE_Z-13)
		var origin := Vector3i(x,WorldGenerator.get_surface_y(x,z)+1,z)
		if not _deer_habitat(origin): continue
		var crowded := false
		for group in groups:
			if Vector2(x-group.home.x,z-group.home.z).length() < float(p.min_spacing): crowded = true
		if crowded: continue
		# All herd members start on one connected local patch, not across water
		# or a cliff. Two-cell strides match their complete support footprint.
		var queue: Array[Vector3i] = [origin]
		var seen := {origin:true}
		var cells: Array[Vector3i] = [origin]
		var cursor := 0
		while cursor < queue.size() and cells.size() < int(p.group_size):
			var current := queue[cursor]
			cursor += 1
			for next in Navigation.neighbors(current,height,width):
				if seen.has(next) or Vector2(next.x-x,next.z-z).length() > float(p.group_radius): continue
				seen[next] = true
				if not _deer_habitat(next): continue
				queue.append(next)
				var spaced := true
				for other in cells:
					if Vector2(next.x-other.x,next.z-other.z).length() < float(p.member_spacing): spaced = false
				if spaced and cells.size() < int(p.group_size): cells.append(next)
		if cells.size() == int(p.group_size):
			groups.append({"id":"herd:%d:%d:%d" % [seed_value,x,z],"home":origin,"cells":cells})
	return groups

func _deer_habitat(cell: Vector3i) -> bool:
	if cell.y-1 > int(deer_definition.population.max_ground_y): return false
	var height := int(deer_definition.navigation.clearance)
	var width := int(deer_definition.navigation.footprint)
	if not Navigation.standable(cell,height,width): return false
	for x in range(width):
		for z in range(width):
			var key := BlockRegistry.get_key(Navigation.block_at(cell+Vector3i(x,-1,z)))
			if BlockRegistry.get_def(key).get("kind","") != "grass": return false
	return Navigation.neighbors(cell,height,width).size() >= 2

func animals_of_species(species: String) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for animal in animals:
		if animal.definition.id == "base:animal:"+species: result.append(animal)
	return result

func _update_herd_context(animal: Node3D) -> void:
	var centre := animal.position
	var count := 1
	animal.peer_spaces.clear()
	for other in animals:
		if other == animal or not other is Deer: continue
		animal.peer_spaces.append(other.position)
		if other.hop_progress < 1: animal.peer_spaces.append(Navigation.centre(other.target,other.footprint))
		if not animal.herd_id.is_empty() and other.herd_id == animal.herd_id:
			centre += other.position
			count += 1
	animal.herd_centre = centre / count
	animal.herd_members = count

func add_rabbit(id: String, cell: Vector3i, seed_value: int) -> Node3D:
	var animal := Rabbit.new()
	add_child(animal)
	animal.configure(definition, id, cell, seed_value, _models)
	animals.append(animal)
	animal.visible = _visible_at(animal.position)
	return animal

func add_deer(id: String, cell: Vector3i, seed_value: int, herd_id := "") -> Node3D:
	var animal := Deer.new()
	add_child(animal)
	animal.configure(deer_definition,id,cell,seed_value,_deer_models)
	animal.herd_id = herd_id
	animals.append(animal)
	animal.visible = _visible_at(animal.position)
	return animal

func add_wolf(id: String, cell: Vector3i, seed_value: int) -> Node3D:
	var animal := Wolf.new()
	add_child(animal)
	animal.configure(wolf_definition,id,cell,seed_value,_wolf_models)
	animals.append(animal)
	animal.visible = _visible_at(animal.position)
	return animal

func _eligible_prey(prey: Node3D) -> bool:
	return prey_allowed(prey, wolf_definition.hunting.prey)

## Whether `prey` may be taken by a hunter whose species' prey table is `table` (kind -> {minimum_population,
## meal_relief, satisfied_hours}, a wolf's `hunting.prey` or the cat's): a live animal of a kind the table
## names that a hunter on foot can catch now, and only while more of its kind live than the table's reserve
## (`minimum_population`), so no hunter thins a kind out. The colony's cat is nobody's prey (doc 321).
func prey_allowed(prey: Node3D, table: Dictionary) -> bool:
	if not is_instance_valid(prey) or not prey in animals or prey.is_queued_for_deletion(): return false
	if prey.is_pet() or not prey.can_be_caught_afoot(): return false
	var kind: String = prey.definition.id
	var food: Dictionary = table.get(kind,{})
	if food.is_empty(): return false
	var count := 0
	for other in animals:
		if other.definition.id == kind: count += 1
	return count > int(food.minimum_population)

## The nearest prey of `table` within `radius` of `from` that is in plain sight, other than the animals
## in `claimed` (by animal id), or null: the wolf's search for a target, and the cat's.
func nearest_prey(from: Vector3, table: Dictionary, radius: float, claimed := {}) -> Node3D:
	var best: Node3D
	var distance := radius
	for animal in animals:
		if claimed.has(animal.animal_id) or not prey_allowed(animal, table): continue
		var candidate: float = from.distance_to(animal.position)
		if candidate < distance and Navigation.sight_clear(from,animal.position):
			best = animal
			distance = candidate
	return best

## The one place a catch is committed (doc 45; the cat, doc 321): if `prey` may be taken by a hunter with
## `table` and `from` is within `reach` of it in plain contact, it is removed as predation (never
## hunting pressure) and the meal it gives the hunter, its entry in `table`, is returned; {} when it may not
## be taken. A caught animal is gone: no corpse, no loot, no second hunter eating the same one.
func capture_prey(prey: Node3D, table: Dictionary, from: Vector3, reach: float) -> Dictionary:
	if not prey_allowed(prey, table) or not Navigation.contact_clear(from,prey.position,reach): return {}
	var food: Dictionary = table[prey.definition.id]
	remove_animal(prey, "predation")
	return food

func add_duck(id: String, cell: Vector3i, seed_value: int, flock_id := "") -> Node3D:
	var animal := Duck.new()
	animal.navigation = duck_navigation
	add_child(animal)
	animal.configure(duck_definition,id,cell,seed_value,_duck_models)
	animal.flock_id = flock_id
	animals.append(animal)
	animal.visible = _visible_at(animal.position)
	return animal

## A cat of `look` (a key of cat.json's looks), which it keeps for good; with none given, or one the game
## has not, it is the look the world's seed gives its first cat.
func add_cat(id: String, cell: Vector3i, seed_value: int, pet_name := "", look := "") -> Node3D:
	var animal := Cat.new()
	animal.wildlife = self   # what it hunts by: this owner's prey rules and captures
	animal.look = look if cat_definition.looks.has(look) else pet_look(WorldGenerator.world_seed)
	add_child(animal)
	animal.configure(cat_definition, id, cell, seed_value, _cat_models[animal.look])
	animal.pet_name = pet_name
	animals.append(animal)
	animal.visible = _visible_at(animal.position)
	return animal


## The colony's cat (doc 321), or null before the founding. The colony has one.
func pet() -> Node3D:
	for animal in animals:
		if animal.is_pet(): return animal
	return null


## Every pet the colony has, in the order they came, the cat that came with the flag first: what Colony dwarves'
## Pets section lists (doc 322). One today; a second, when trade or an event brings it, is listed with no more work.
func pets() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for animal in animals:
		if animal.is_pet(): found.append(animal)
	return found


## The cat comes with the flag: placed where it can stand nearest `near` (the flag's surface
## cell), in the look the world's seed gives (`pet_look`), named `pet_name` (the world's first
## suggestion for that look when empty) and given `seed_value` for its own random numbers. The
## colony has one cat: a second call changes nothing and returns the cat it has. Null when there
## is nowhere near `near` for it to stand.
func spawn_pet(near: Vector3i, pet_name: String, seed_value: int) -> Node3D:
	var existing := pet()
	if existing != null: return existing
	var spot := pet_spot(near)
	if spot.x < 0: return null
	var look := pet_look(WorldGenerator.world_seed)
	return add_cat("cat:%d" % seed_value, spot, seed_value, pet_name if not pet_name.is_empty() else suggest_pet_name(WorldGenerator.world_seed, 0, look), look)


## Where the cat can stand nearest `near` (a surface cell, as the flag's is), within the species'
## `settle` radius: the feet cell on the ground of the nearest column it fits in, or
## (-1, -1, -1) when none does.
func pet_spot(near: Vector3i) -> Vector3i:
	var clearance := int(cat_definition.navigation.clearance)
	var radius := int(cat_definition.settle.spot_radius)
	var best := Vector3i(-1, -1, -1)
	var best_distance := INF
	for dx in range(-radius, radius + 1):
		for dz in range(-radius, radius + 1):
			var distance := float(dx * dx + dz * dz)
			if distance > radius * radius or distance >= best_distance: continue
			var x := near.x + dx
			var z := near.z + dz
			if x < 0 or z < 0 or x >= WorldData.WORLD_SIZE_X or z >= WorldData.WORLD_SIZE_Z: continue
			var feet := Vector3i(x, WorldGenerator.get_surface_y(x, z) + 1, z)
			if Navigation.standable(feet, clearance):
				best = feet
				best_distance = distance
	return best


## The cat's home follows the flag: it wanders about the standing place nearest `near`.
func set_pet_home(near: Vector3i) -> void:
	var cat := pet()
	if cat == null: return
	var spot := pet_spot(near)
	if spot.x >= 0: cat.home = spot


## The `index`th look the world `world_seed` gives a cat, a key of cat.json's looks: the cat that
## comes with the flag has the first, so a new world brings one of the looks as its seed falls. The
## same world gives the same looks in the same order, and none comes twice before all have.
func pet_look(world_seed: int, index := 0) -> String:
	var looks: Array = cat_definition.looks.keys()
	looks.sort()   # the draw does not depend on the order the file lists them in
	return String(_seeded_draw(looks, "%d:cat_look" % world_seed, index))


## The picture of a cat of `look` (its head, in its own colours), for the founding card, which shows
## the cat that is coming; "" for a look the game has not. A cat gives its own with `icon()`.
func pet_picture(look: String) -> String:
	return String(cat_definition.looks.get(look, {}).get("icon", ""))


## The `index`th name the world `world_seed` suggests for a cat of `look`, from cat_names.json: the
## names any cat may have and those of its own look (a ginger is not suggested Soot; with no look,
## only the names any cat may have). The same world suggests the same names in the same order, and
## none repeats before all have been drawn.
func suggest_pet_name(world_seed: int, index := 0, look := "") -> String:
	var pool: Array = _cat_names.get("names", []) + _cat_names.get("look_names", {}).get(look, [])
	return String(_seeded_draw(pool, "%d:cat:%s" % [world_seed, look], index)) if not pool.is_empty() else ""


## The `index`th of `values` in the order `salt` shuffles them into: the same salt, the same order,
## coming back round to the first after the last.
func _seeded_draw(values: Array, salt: String, index: int) -> Variant:
	var order := range(values.size())
	var random := RandomNumberGenerator.new()
	random.seed = hash(salt)
	for i in range(order.size() - 1, 0, -1):
		var j := random.randi_range(0, i)
		var swap: int = order[i]
		order[i] = order[j]
		order[j] = swap
	return values[order[posmod(index, order.size())]]


func _update_flock_context(duck: Node3D) -> void:
	var centre: Vector3 = duck.position
	var count := 1
	duck.peers.clear()
	for other in animals:
		if other==duck or not other is Duck: continue
		duck.peers.append(other.position)
		if other.hop_progress<1: duck.peers.append(Vector3(other.target)+Vector3(.5,0,.5))
		if other.flock_id==duck.flock_id and other.mode!="air":
			centre += other.position
			count += 1
	duck.flock_centre = centre/count
	duck.flock_members = count

func _update_wolf_target(wolf: Node3D) -> void:
	wolf.prey = null
	if not wolf.hunt_target_id.is_empty():
		for animal in animals:
			if animal.animal_id == wolf.hunt_target_id and _eligible_prey(animal): wolf.prey = animal
		if wolf.prey == null or not wolf.wants_hunt(): wolf.abandon_hunt()
		else: return
	if not wolf.wants_hunt(): return
	var claimed := {}
	for other in animals:
		if other is Wolf and other != wolf and not other.hunt_target_id.is_empty(): claimed[other.hunt_target_id] = true
	var best := nearest_prey(wolf.position,wolf_definition.hunting.prey,float(wolf_definition.hunting.search_radius),claimed)
	if best != null: wolf.begin_hunt(best)
	else: wolf.retry_hours = float(wolf_definition.hunting.retry_hours)

func _try_capture(wolf: Node3D) -> bool:
	if WorldClock.paused or WorldClock.speed <= 0 or wolf.activity != "hunting" or wolf.hop_progress < 1 or not wolf.wants_hunt(): return false
	var prey: Node3D = wolf.prey
	if not is_instance_valid(prey) or prey.animal_id != wolf.hunt_target_id: return false
	# One owner commits both removal and meal (capture_prey). No corpse items, loot, replayed
	# kill on restore, or second wolf consuming the same animal.
	var food := capture_prey(prey,wolf_definition.hunting.prey,wolf.position,float(wolf_definition.hunting.capture_radius))
	if food.is_empty(): return false
	wolf.begin_meal(food)
	return true

func remove_animal(animal: Node3D, cause: String) -> bool:
	if not is_instance_valid(animal) or not animal in animals: return false
	# The colony's cat is never removed, by any cause, and never counts as hunting (doc 321).
	if animal.is_pet(): return false
	if cause == "player_hunt":
		var events := get_tree().get_first_node_in_group("world_events")
		if events != null: events.record_player_hunt(animal.cell)
	animals.erase(animal)
	remove_child(animal)
	animal.queue_free()
	return true

func arrival_provider_key() -> String:
	return "wildlife"

## Wildlife counts its days from the moment it is scheduled, at the usual pace (WorldEventDirector._pace).
func arrival_pace(_event: Dictionary) -> Dictionary:
	return {"base": WorldClock.elapsed_days(), "scale": 1.0}

func arrival_ready() -> bool:
	if not initialized or not deer_initialized or not wolf_initialized: return false
	# Whole-map trees install trunk occupancy over several startup frames. Do
	# not validate a distant corridor against a forest that is still loading.
	var flora := get_tree().get_first_node_in_group("surface_flora")
	if flora != null and flora.cover_whole_map:
		var stats: Dictionary = flora.get_spawn_stats()
		if int(stats.loaded_columns) == 0 or int(stats.pending_columns) > 0: return false
	return true

func arrival_definition(species: String) -> Dictionary:
	return {"rabbit": definition, "deer": deer_definition, "wolf": wolf_definition,"duck":duck_definition}.get(species, {})

func _wolf_arrival_capacity(event: Dictionary) -> int:
	# Only prey above the existing protected reserves can support new wolves.
	# All living wolves count, including members still travelling inland.
	var surplus := 0
	for kind: String in wolf_definition.hunting.prey:
		var count := animals_of_species(kind.trim_prefix("base:animal:")).size()
		surplus += maxi(0, count-int(wolf_definition.hunting.prey[kind].minimum_population))
	return maxi(0, floori(float(surplus)/float(event.surplus_prey_per_wolf))-animals_of_species("wolf").size())

func _wolf_arrival_has_prey(at: Vector3i, event: Dictionary) -> bool:
	var count := 0
	for animal in animals:
		if animal.position.distance_to(Navigation.centre(at, 2)) <= float(event.local_prey_radius) and _eligible_prey(animal): count += 1
	return count >= int(event.local_prey_minimum)

func prepare_arrival(event: Dictionary, plan: Dictionary, events: Node, deadline_usec: int = 0) -> Dictionary:
	if event.species=="duck": return duck_population.prepare_arrival(event,plan,events,deadline_usec)
	var data := arrival_definition(event.species)
	if data.is_empty() or event.entry != "wilderness": return {"status": "blocked", "reason": "unsupported"}
	var room := int(event.population_cap)-animals_of_species(event.species).size()
	if room <= 0: return {"status": "blocked", "reason": "population cap"}
	if event.species == "wolf":
		room = mini(room, _wolf_arrival_capacity(event))
		if room <= 0: return {"status": "blocked", "reason": "scarce prey"}
	var result := ArrivalPlanner.probe(event, plan, data, _arrival_cell_allowed.bind(event, events))
	if result.is_empty(): return result
	result.count = mini(int(plan.count), room)
	var routes: Array = [result.route]
	if event.has("member_spacing"):
		routes = ArrivalPlanner.group_routes(result.route, int(result.count), event, data, _arrival_cell_allowed.bind(event, events))
		if routes.is_empty(): return {}
		result.member_routes = routes
	for route: Array in routes:
		var home_cell := SaveManager.unpack_v3i(route.back())
		for animal in animals_of_species(event.species):
			if Vector3(animal.home-home_cell).length() < float(event.settlement_spacing): return {}
		if event.species == "wolf" and not _wolf_arrival_has_prey(home_cell, event): return {}
	return result

func _arrival_cell_allowed(at: Vector3i, event: Dictionary, events: Node) -> bool:
	if not events.safe_arrival_cell(at): return false
	var dwarves := get_tree().get_first_node_in_group("dwarf_director")
	if dwarves != null:
		for dwarf: Node3D in dwarves.get_roster():
			if dwarf.global_position.distance_to(Vector3(at)) < float(event.dwarf_distance): return false
	return true

func cancel_arrival_preparation(event_id: String) -> void:
	if event_id=="duck_arrival": duck_population.cancel_arrival_preparation()

func spawn_arrival_member(event: Dictionary, batch: Dictionary, events: Node) -> String:
	if event.species=="duck": return duck_population.spawn_member(event,batch,events)
	var data := arrival_definition(event.species)
	if data.is_empty() or event.entry != "wilderness": return "unsupported"
	if animals_of_species(event.species).size() >= int(event.population_cap): return "population cap"
	if event.species == "wolf" and _wolf_arrival_capacity(event) <= 0: return "scarce prey"
	var route: Array = batch.member_routes[int(batch.issued)] if batch.has("member_routes") else batch.route
	if route.size() < 2: return "blocked"
	var width := int(data.navigation.get("footprint", 1))
	# Recheck the complete corridor before each member enters. A new wall, mine,
	# building or dangerous area cancels the rest; it never teleports them inland.
	for i in range(route.size()):
		var at := SaveManager.unpack_v3i(route[i])
		if not _arrival_cell_allowed(at, event, events): return "unsafe"
		if i > 0 and not Navigation.can_hop(SaveManager.unpack_v3i(route[i-1]), at, int(data.navigation.clearance), width): return "blocked"
	var home_cell := SaveManager.unpack_v3i(route.back())
	if not ArrivalPlanner.habitat(home_cell, data): return "habitat lost"
	if event.species == "wolf" and not _wolf_arrival_has_prey(home_cell, event): return "prey moved away"
	var entry := SaveManager.unpack_v3i(route[0])
	if not _arrival_entry_free(entry, data): return "wait"
	var id := "%s:member:%d" % [batch.id, int(batch.issued)]
	# A consumed member's ordinal is never reused. This guard also avoids an
	# accidental duplicate if a future caller replays a member command.
	for animal in animals:
		if animal.animal_id == id: return "spawned"
	var seed_value := int(String(batch.seed))+int(batch.issued)*7919
	var animal: Node3D
	match String(event.species):
		"rabbit": animal = add_rabbit(id, entry, seed_value)
		"deer": animal = add_deer(id, entry, seed_value, "herd:"+String(batch.id))
		"wolf":
			animal = add_wolf(id, entry, seed_value)
			animal.hunger = float(event.initial_hunger)
	animal.begin_arrival(String(batch.id), route, float(event.blocked_seconds))
	return "spawned"

func _arrival_entry_free(entry: Vector3i, data: Dictionary) -> bool:
	var width := int(data.navigation.get("footprint", 1))
	var bounds := AABB(Vector3(entry), Vector3(width, int(data.navigation.clearance), width))
	for animal in animals:
		var size := Vector3(animal.footprint, int(animal.definition.navigation.clearance), animal.footprint)
		var offset := Vector3(animal.footprint*.5, 0, animal.footprint*.5)
		if bounds.intersects(AABB(animal.position-offset, size)): return false
		if animal.hop_progress < 1 and bounds.intersects(AABB(Vector3(animal.target), size)): return false
		# Retain the rabbit pilot's two-block breathing room at the entry.
		if animal.position.distance_to(Navigation.centre(entry, width)) < 2.0: return false
	return true

func apply_slice(y: int) -> void:
	_slice_y = y
	for animal in animals:
		animal.visible = _visible_at(animal.position)
		if animal is Duck: animal.update_effect_visibility()

func _visible_at(at: Vector3) -> bool:
	# Full-world view includes birds flying above the terrain's top layer.
	if _slice_y<WorldData.WORLD_SIZE_Y-1 and floori(at.y)>_slice_y: return false
	var cave_id := WorldGenerator.get_cave_id(Vector3i(at.floor()))
	return cave_id < 0 or InteriorTracker.is_cave_discovered(cave_id)

func _inspectable(id: Variant) -> bool:
	return is_instance_valid(id) and id is Node3D and id in animals and id.is_visible_in_tree() and not id.is_queued_for_deletion()

## Whether an animal can be selected and located as things stand: it is in the world and the slice shows it. A
## list asks before it offers either (Colony dwarves' Pets section).
func can_inspect(id: Variant) -> bool:
	return _inspectable(id)

func pick_explorer_object(start: Vector3, end: Vector3) -> Dictionary:
	var nearest := INF
	var selected: Node3D
	for animal in animals:
		if not _inspectable(animal): continue
		if Picking.visible_world_bounds(animal).intersects_segment(start, end) == null: continue
		var distance := _picking.hit_distance(animal, start, end)
		if distance < nearest:
			nearest = distance
			selected = animal
	return {"id": selected, "distance": nearest} if selected != null else {}

func get_explorer_bounds(id: Variant) -> AABB:
	return Picking.visible_world_bounds(id) if _inspectable(id) else AABB()

func get_explorer_data(id: Variant) -> Dictionary:
	if not _inspectable(id): return {}
	if id.is_pet(): return _pet_data(id)
	var data: Dictionary = id.definition
	var doing := words_of("activity", String(id.activity))
	var arriving := words_of("arrival", String(id.arrival.status)) if not id.arrival.is_empty() else ""
	var rows: Array = [["Activity", doing], ["Appetite", "Looking for a nibble" if id.hunger >= float(data.behavior.hungry_threshold) else "Content"],
		["Rest", "Sleepy" if id.fatigue >= float(data.behavior.sleep_threshold) else "Rested"], ["Diet", "Ground vegetation"]]
	if not id.arrival.is_empty(): rows.append(["Arrival", arriving])
	var company := ""   # the species' own row that the compact panel's line repeats
	if id is Deer:
		var count := 0
		for other in animals:
			if other is Deer and other.herd_id == id.herd_id: count += 1
		company = "%d deer" % count if not id.herd_id.is_empty() else "Solitary"
		rows.append(["Herd", company])
	if id is Wolf:
		rows[3] = ["Diet","Rabbits and deer"]
		company = "Settling in" if not id.arrival.is_empty() and not id.arrival.route.is_empty() else "Satisfied after a meal" if id.satisfied_hours > 0 else "Pursuing prey" if not id.hunt_target_id.is_empty() else "Resting between attempts" if id.retry_hours > 0 else "Ready when hungry"
		rows.append(["Hunting", company])
	if id is Duck:
		rows[3] = ["Diet","Water plants and shore forage"]
		rows.append(["Plumage",String(id.sex).capitalize()])
		var count := 0
		for other in animals:
			if other is Duck and other.flock_id==id.flock_id: count += 1
		company = "%d ducks" % count
		rows.append(["Flock", company])
	# The compact panel (doc 260): the animal itself, and what it is doing or where its
	# arrival stands. Follow stays lit while the camera follows.
	var line := arriving if not id.arrival.is_empty() else doing
	if not company.is_empty(): line += " · %s" % company.to_lower()
	# Hit points (doc 45): the heart on the panel's badge. Nothing hurts an animal yet; the
	# Ranger's blows will wear them down once hunting comes.
	var hit_points := int(data.get("hit_points", 0))
	var badge := {}
	if hit_points > 0:
		rows.insert(4, ["Health", "Healthy · %d hit points" % hit_points])   # after Diet, before the species' own rows
		badge = {"icon": "res://assets/ui/icons/health.png", "value": str(hit_points), "tooltip": "Healthy · %d hit points" % hit_points}
	return {"title": data.display_name, "family": "work", "subject": id, "portrait": id,
		"status": {"text": line, "tone": "fine"}, "badge": badge,
		"rows": rows, "details": data.description, "actions": _follow_actions(id)}


## The pet's card (doc 321): its own name for the title and, under it, what kind of cat it is (its look's name,
## "Ginger cat") with who it knows best (it likes its person best; before it has one, it is getting to know the
## dwarf it knows best), what it is doing in words, how hungry it is (a hungry cat will not play), who its person
## is and who it knows (its bonds, step 4; the full list of who it knows is on the line's hover). Follow, Locate
## and Rename.
func _pet_data(cat: Node3D) -> Dictionary:
	var data: Dictionary = cat.definition
	var pet := pet_summary(cat)
	var known: Array[Dictionary] = _bond_entries(cat)
	var lines := _bond_lines(cat, known)
	var knows := ", ".join(lines) if not lines.is_empty() else words_of("bond", "knows_none")
	var flavour: String = cat.kind_name()
	if not known.is_empty():
		flavour = words_of("bond", "likes" if int(known[0].dwarf) == cat.bonds.person() else "learning", {"species": cat.kind_name(), "name": known[0].name})
	var details: String = data.description
	if not lines.is_empty(): details += "\n\n" + words_of("bond", "knows_line", {"list": knows})
	return {"title": cat.shown_name(), "flavour": flavour, "pet": pet,
		"family": "work", "subject": cat, "portrait": cat, "status": {"text": pet.activity, "tone": "fine"},
		"rows": [["Activity", pet.activity], ["Appetite", pet.appetite], ["Its person", pet.person], ["Knows", knows]],
		"details": details, "actions": _follow_actions(cat) + [{"id": "rename", "text": "Rename…"}]}


## A pet as Colony dwarves' Pets section shows it (doc 322), in the pet's own words: its name ("title"), what
## "kind" it is, its picture ("icon"), what it is doing ("activity"), how hungry it is ("appetite", in the tag tone
## "appetite_tone"), its "person" ("None yet" before it has one) with a "person_note" under the name (how well they
## know each other, or who it is getting to know), a "line" for who it likes best, and each dwarf it "knows" the
## colony still has, its person first, as {"name", "tier", "tone", "line"}: the line is "Hema · Best friend" and the
## tone its tag's. Its own card carries this too, as "pet".
func pet_summary(cat: Node3D) -> Dictionary:
	var known: Array[Dictionary] = _bond_entries(cat)
	var knows: Array[Dictionary] = []
	for entry: Dictionary in known:
		var code: String = cat.bonds.code_of(int(entry.tier))
		var tier := words_of("bond", code)
		knows.append({"name": entry.name, "tier": tier, "tone": words_of("bond_tone", code), "line": words_of("bond", "knows", {"name": entry.name, "tier": tier})})
	var person := _dwarf_name(cat.bonds.person())
	var line := words_of("bond", "alone_line")
	var note := ""
	if not known.is_empty():
		var learning := words_of("bond", "learning_line", {"name": known[0].name})
		line = words_of("bond", "likes_line", {"name": person}) if not person.is_empty() else learning
		note = String(knows[0].tier) if not person.is_empty() else learning
	return {"title": cat.shown_name(), "kind": cat.kind_name(), "icon": cat.icon(),
		"activity": words_of("activity", String(cat.activity)),
		"appetite": words_of("appetite", cat.appetite()), "appetite_tone": words_of("appetite_tone", cat.appetite()),
		"person": person if not person.is_empty() else words_of("bond", "person_none"), "person_note": note,
		"line": line, "knows": knows}


## The name of the dwarf with this id, or "" when the colony has no such dwarf (a bond is kept on the cat, so it can
## outlast one).
func _dwarf_name(dwarf_id: int) -> String:
	var dwarf: Node = TaskManager.get_agent(dwarf_id)
	return String(dwarf.dwarf_name) if dwarf != null else ""


## Each dwarf the cat knows that the colony still has, as {"dwarf", "name", "tier"}: its person first, then the Friends
## before the Acquaintances.
func _bond_entries(cat: Node3D) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry: Dictionary in cat.bonds.known():
		var who := _dwarf_name(int(entry.dwarf))
		if not who.is_empty(): entries.append({"dwarf": int(entry.dwarf), "name": who, "tier": int(entry.tier)})
	return entries


## Those dwarves as "Hema · Best friend".
func _bond_lines(cat: Node3D, entries: Array[Dictionary]) -> Array[String]:
	var lines: Array[String] = []
	for entry: Dictionary in entries: lines.append(words_of("bond", "knows", {"name": entry.name, "tier": words_of("bond", cat.bonds.code_of(int(entry.tier)))}))
	return lines


## How the dwarf stands with the colony's cat, for the dwarf's sheet (DwarfInspection): {} while they have no bond
## with it, else {"line": "Biscuit: Friend", "picture": the cat's own picture}.
func bond_with(dwarf_id: int) -> Dictionary:
	var cat := pet()
	if cat == null or cat.bonds.points(dwarf_id) <= 0: return {}
	var tier := words_of("bond", cat.bonds.code_of(cat.bonds.tier(dwarf_id)))
	return {"line": words_of("bond", "stands", {"pet": cat.shown_name(), "tier": tier}), "picture": cat.icon()}


## The cat takes the name `new_name` when it is one in the settlement's rules (Rename on its card): cleaned as the
## settlement's is, and nothing else changes. Events keep the name they were written with.
func rename_pet(cat: Node3D, new_name: String) -> bool:
	if not is_instance_valid(cat) or not cat.is_pet() or not SettlementName.is_valid(new_name): return false
	cat.pet_name = SettlementName.clean(new_name)
	return true


## Follow stays lit while the camera follows; Locate always.
func _follow_actions(id: Variant) -> Array:
	var following := is_following(id)
	return [{"id":"stop_follow" if following else "follow", "text":"Stop following" if following else "Follow", "active": following}, {"id":"locate", "text":"Locate"}]


## The words shown for a code (doc 45): what an animal is doing ("activity": "grazing" is
## "Grazing") or where its "arrival" stands. Animals, saves and tests hold the code; this is
## the one place that words it, from animal_words.json.
func words_of(table: String, code: String, fields := {}) -> String:
	return Wording.of(_words.get(table, {}), code, fields)

func is_following(id: Variant) -> bool:
	return is_instance_valid(_camera) and _camera.is_following(id)

func perform_explorer_action(id: Variant, action: String) -> void:
	if not _inspectable(id): return
	if action == "rename":
		_ask_name(id)
		return
	if not is_instance_valid(_camera): return
	if action == "follow": _camera.follow_subject(id)
	elif action == "locate": _camera.locate_subject(id)
	elif action == "stop_follow": _camera.stop_following()

## Rename on the pet's card: the explorer asks for the name in a small window, and the cat takes it.
func _ask_name(cat: Node3D) -> void:
	var explorer := get_tree().get_first_node_in_group("object_explorer")
	if explorer != null and cat.is_pet(): explorer.ask_name("Rename %s" % cat.shown_name(), cat.pet_name, func(new_name: String) -> void: rename_pet(cat, new_name))


func clear_explorer_selection(id: Variant) -> void:
	if is_following(id): _camera.stop_following()

func on_explorer_selected(id: Variant) -> void:
	if not _inspectable(id): return
	# A species with no recordings yet (the cat) is silent.
	var sound := String(id.definition.feedback.get("selection_sound", ""))
	if not sound.is_empty(): WorkFeedback.play_animal(sound, id)

func save_section_key() -> String:
	return "wildlife"

func save_restore_priority() -> int:
	return 65

func serialize_state() -> Dictionary:
	var records: Array = []
	var deer: Array = []
	var wolves: Array = []
	var ducks: Array = []
	var cats: Array = []
	for animal in animals:
		if animal is Duck: ducks.append(animal.serialize_state())
		elif animal is Wolf: wolves.append(animal.serialize_state())
		elif animal is Deer: deer.append(animal.serialize_state())
		elif animal.is_pet(): cats.append(animal.serialize_state())
		else: records.append(animal.serialize_state())
	return {"initialized": initialized, "rabbits": records,"deer_initialized":deer_initialized,"deer":deer,"wolf_initialized":wolf_initialized,"wolves":wolves,"duck_initialized":duck_initialized,"ducks":ducks,"cats":cats}

func restore_state(state: Dictionary) -> void:
	duck_population.cancel_arrival_preparation()
	for animal in animals:
		remove_child(animal)
		animal.queue_free()
	animals.clear()
	initialized = bool(state.initialized)
	deer_initialized = bool(state.deer_initialized)
	wolf_initialized = bool(state.wolf_initialized)
	duck_initialized = bool(state.duck_initialized)
	var seen := {}
	for raw: Dictionary in state.get("rabbits", []):
		var id := String(raw.get("id", ""))
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var origin := SaveManager.unpack_v3i(raw.get("cell", []))
		if not Navigation.inside(origin): continue
		var animal := add_rabbit(id, origin, 1)
		animal.restore_state(raw)
	for raw: Dictionary in state.get("deer",[]):
		var id := String(raw.get("id",""))
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var origin := SaveManager.unpack_v3i(raw.get("cell",[]))
		if not Navigation.inside(origin): continue
		var animal := add_deer(id,origin,1)
		animal.restore_state(raw)
	for raw: Dictionary in state.get("wolves",[]):
		var id := String(raw.get("id",""))
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var origin := SaveManager.unpack_v3i(raw.get("cell",[]))
		if not Navigation.inside(origin): continue
		var animal := add_wolf(id,origin,1)
		animal.restore_state(raw)
	for raw: Dictionary in state.get("ducks",[]):
		if seen.has(raw.id): continue
		seen[raw.id] = true
		var animal := add_duck(raw.id,SaveManager.unpack_v3i(raw.cell),1,raw.flock_id)
		animal.restore_state(raw)
	for raw: Dictionary in state.cats:
		var id := String(raw.get("id", ""))
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var origin := SaveManager.unpack_v3i(raw.get("cell", []))
		if not Navigation.inside(origin): continue
		var animal := add_cat(id, origin, 1, "", String(raw.pet.look))
		animal.restore_state(raw)
	apply_slice(_slice_y)
