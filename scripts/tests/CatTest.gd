extends "res://scripts/tests/ObjectExplorerTest.gd"

## The colony's cat (doc 321, step 1): the species file, its three looks and its words; the world's
## seed picks the look of the cat that comes; it arrives with the flag
## under the name the player gave (or the world's suggestion); it wanders near home, sits and
## naps for a good while, and never flees a dwarf walking at it or a wolf beside it; it walks into
## a room through a doorway (a real door piece has no collision); it is protected (never prey,
## never removed, never hunting pressure, in no wild population); it saves as JSON in the
## wildlife section and resumes the same; it is selectable and its card shows its name; and the
## founding card's second field names it. Real terrain, models, flag controller, wildlife owner,
## furniture controller, inspector and Events; only the squad and the furniture of the flag are
## stand-ins.
const CELL := Vector3i(40, 20, 40)         # where the flag is planted: the surface block
const HOME := Vector3i(50, 21, 50)
const DOOR := "base:furniture:door_2"
const FLAG := "base:furniture:settlement_flag"
var wildlife
var cat
var clock_node
var events_log
var events_probe
var flag
var furniture_probe
var Navigation
var SettlementName
var stats := {}   # what the runs measured, for the OK line


class FurnitureProbe extends Node:
	signal furniture_installed(key: String, cell: Vector3i)
	func install_now(key: String, cell: Vector3i, _yaw: int) -> void: furniture_installed.emit(key, cell)
	func get_catalog_location(_key: String) -> Dictionary: return {}


class FoundingProbe extends Node:
	var squads := 0
	func set_settlement_anchor(_cell: Vector3i) -> void: pass
	func spawn_squad_at(_x: int, _z: int, count: int) -> int:
		squads += 1
		return count


## World events as the wildlife owner calls them: counts the hunting pressure it is told of.
class EventsProbe extends Node:
	var hunts := 0
	func record_player_hunt(_cell: Vector3i) -> void: hunts += 1


func _run() -> void:
	create_timer(120).timeout.connect(func(): push_error("CatTest timed out"); quit(1))
	Navigation = load("res://scripts/components/AnimalNavigation.gd")
	SettlementName = load("res://scripts/components/SettlementName.gd")
	for service in ["SaveManager", "TaskManager", "RoomManager", "WorldClock"]: root.get_node(service).set_process(false)
	clock_node = root.get_node("WorldClock")
	clock_node.set_paused(false)
	clock_node.set_speed(1)
	clock_node.hour = 8.0
	events_log = root.get_node("EventLog")
	events_log.set_process(false)
	events_log.clear_runtime_state()
	var generator = root.get_node("WorldGenerator")
	generator.world_seed = 1234
	generator._maps_ready = true
	generator.heightmap.resize(1024 * 1024)
	generator.heightmap.fill(20)
	generator.waterline_map.resize(1024 * 1024)
	generator.waterline_map.fill(-1)
	generator._build_noise_instances()
	generator._cache_block_ids()
	world = root.get_node("WorldData")
	blocks = root.get_node("BlockRegistry")
	_build_floor()
	var grass: int = blocks.get_id("base:terrain:surface:grass")
	for x in range(20, 100):
		for z in range(20, 100): world.set_block(x, 20, z, grass)
	scene = Node3D.new()
	root.add_child(scene)
	current_scene = scene
	wildlife = load("res://scripts/systems/WildlifeManager.gd").new()
	scene.add_child(wildlife)
	wildlife.set_process(false)
	wildlife.initialized = true
	wildlife.deer_initialized = true
	wildlife.wolf_initialized = true
	wildlife.duck_initialized = true
	events_probe = EventsProbe.new()
	events_probe.add_to_group("world_events")
	scene.add_child(events_probe)
	_test_data()
	_test_names()
	_test_looks()
	_test_species()
	_test_behaviour()
	_test_never_flees()
	_test_protected()
	_test_doorway()
	_test_save()
	await _test_founding()
	_test_card()
	await _test_inspector()
	for failure in failures: push_error(failure)
	print("CAT_OK: %s" % [stats] if failures.is_empty() else "CAT_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── The data ─────────────────────────────────────────────────────────────────────────────────

## The species file is a pet's, with the cat's three looks (each its three parts, its joints, its
## name and its picture), its squash and its tuning; the words for
## each activity it names are there; the manager keeps the species file apart from the others.
func _test_data() -> void:
	var data: Dictionary = wildlife.cat_definition
	_expect(data.get("id", "") == "base:animal:cat" and data.get("display_name", "") == "Cat" and bool(data.get("pet", false)),
		"cat.json is the pet species 'Cat': %s" % data.get("id", ""))
	_expect(data.looks.keys() == ["tabby", "ginger", "black"] and not data.has("model_parts") and not data.has("icon"),
		"the cat has three looks, and its models and its picture are each look's own: %s" % [data.looks.keys()])
	for look: String in data.looks:
		var entry: Dictionary = data.looks[look]
		for part: String in ["body", "head", "tail"]:
			_expect(entry.model_parts.has(part) and ResourceLoader.exists(String(entry.model_parts[part])) and wildlife._cat_models[look].has(part)
				and String(entry.model_parts[part]).get_file() == "%s_%s.glb" % [look, part],
				"the %s cat's %s model is installed, loaded and named for its look" % [look, part])
		_expect(entry.visual_pose.has("head") and entry.visual_pose.has("tail") and String(entry.display_name) == look.capitalize() + " cat",
			"the %s cat has its own joints and its name: %s" % [look, entry.display_name])
		_expect(ResourceLoader.exists(String(entry.icon)) and String(entry.icon).get_file() == "cat_%s.png" % look and wildlife.pet_picture(look) == String(entry.icon),
			"and its own picture: %s" % entry.icon)
	_expect(float(data.visual_pose.squash) > 0.0 and wildlife.pet_picture("tortoiseshell").is_empty(), "the squash is every look's, and a look the game has not has no picture")
	_expect(int(data.navigation.clearance) == 2 and int(data.navigation.get("footprint", 1)) == 1, "a cat needs a one-block footprint and two cells of clearance")
	_expect(float(data.behavior.hunger_per_hour) == 0.03 and float(data.behavior.fatigue_per_hour) == 0.0 and float(data.behavior.threat_radius) == 0.0,
		"its hunger rises slowly (CatFeedingTest has the meals), its fatigue stands still and it fears nothing")
	_expect(data.feedback.is_empty() and not data.has("hit_points"), "the cat makes no sounds yet and has no hit points: nothing hurts it")
	for key: String in ["stay_within", "home_pull", "keep_heading", "stroll_continue", "step_pause_seconds", "sit_seconds", "nap_seconds", "sit_chance", "nap_chance", "nap_chance_resting"]:
		_expect(data.wander.has(key), "the wander tuning has %s" % key)
	for code: String in ["wandering", "sitting", "napping"]:
		_expect(wildlife.words_of("activity", code) != code and not wildlife.words_of("activity", code).is_empty(), "the activity '%s' has its words: %s" % [code, wildlife.words_of("activity", code)])
	_expect(wildlife.definition.id == "base:animal:rabbit" and wildlife.deer_definition.id == "base:animal:deer",
		"the other species are still read, and the names file is not taken for one")


## cat_names.json: enough friendly names, in the rules, some for any cat and some for one look alone; the
## world's seed suggests a cat the names its look may have, in an order of its own.
func _test_names() -> void:
	var names: Array = wildlife._cat_names.names
	var own: Dictionary = wildlife._cat_names.look_names
	var looks: Array = wildlife.cat_definition.looks.keys()
	_expect(names.size() >= 30 and own.keys().all(func(look: String) -> bool: return look in looks), "thirty names and more any cat may have, and names for the looks the game has: %d, %s" % [names.size(), own.keys()])
	for look: String in looks:
		_expect(names.size() + own.get(look, []).size() >= 40, "a %s cat has forty names and more to be suggested: %d" % [look, names.size() + own.get(look, []).size()])
	var seen := {}
	for name: String in names:
		_expect(SettlementName.is_valid(name) and not seen.has(name) and name == name.capitalize(), "a name in the rules, once, in sentence case: %s" % name)
		seen[name] = true
	for look: String in own:
		var of_look := {}
		for name: String in own[look]:
			_expect(SettlementName.is_valid(name) and not seen.has(name) and not of_look.has(name) and name == name.capitalize(),
				"a %s cat's own name is in the rules, once, and not among the names any cat may have: %s" % [look, name])
			of_look[name] = true
	_expect(wildlife.suggest_pet_name(1234, 0, "ginger") == wildlife.suggest_pet_name(1234, 0, "ginger") and wildlife.suggest_pet_name(1234) == wildlife.suggest_pet_name(1234, 0),
		"the same world suggests the same name, and index 0 is the default")
	for look: String in looks:
		var pool: Array = names + own.get(look, [])
		var drawn := {}
		for index in range(pool.size()): drawn[wildlife.suggest_pet_name(1234, index, look)] = true
		_expect(drawn.size() == pool.size() and drawn.keys().all(func(name: String) -> bool: return name in pool),
			"a %s cat is suggested every name it may have once before any repeats, and none of another look's: %d of %d" % [look, drawn.size(), pool.size()])
		_expect(wildlife.suggest_pet_name(1234, pool.size(), look) == wildlife.suggest_pet_name(1234, 0, look), "the draws come back round to the first")
	var shared := {}
	for index in range(names.size()): shared[wildlife.suggest_pet_name(1234, index)] = true
	_expect(shared.size() == names.size() and shared.keys().all(func(name: String) -> bool: return name in names), "with no look only the names any cat may have are suggested")
	_expect("Soot" in own.black and "Marmalade" in own.ginger and not "Soot" in names and not "Marmalade" in names, "a ginger is not suggested Soot, nor a black cat Marmalade")
	var firsts := {}
	for seed in range(1, 11): firsts[wildlife.suggest_pet_name(seed * 7919, 0, "tabby")] = true
	_expect(firsts.size() >= 5, "other worlds suggest other names: %s" % [firsts.keys()])


# ── The looks ────────────────────────────────────────────────────────────────────────────────

## The world's seed picks the cat: the same world the same look, another world another, each look about
## as often as the others. A cat is made in the look it is given (its own models on its own joints, its
## name and its picture), keeps it, and without one takes the world's.
func _test_looks() -> void:
	var looks: Array = wildlife.cat_definition.looks.keys()
	_expect(wildlife.pet_look(1234) == wildlife.pet_look(1234, 0) and wildlife.pet_look(1234) in looks, "the same world gives the same look, one of the three: %s" % wildlife.pet_look(1234))
	var cycle := {}
	for index in range(looks.size()): cycle[wildlife.pet_look(1234, index)] = true
	_expect(cycle.size() == looks.size() and wildlife.pet_look(1234, looks.size()) == wildlife.pet_look(1234, 0), "a world gives every look once before any comes again: %s" % [cycle.keys()])
	var counts := {}
	for seed in range(1, 601): counts[wildlife.pet_look(seed * 7919)] = int(counts.get(wildlife.pet_look(seed * 7919), 0)) + 1
	stats.looks_of_600_worlds = counts
	_expect(counts.size() == looks.size() and counts.values().min() >= 150, "over 600 worlds each look comes to about a third of them: %s" % [counts])
	for look: String in looks:
		var entry: Dictionary = wildlife.cat_definition.looks[look]
		var one: Node3D = wildlife.add_cat("cat:look:" + look, HOME, 5, "", look)
		_expect(one.look == look and one.kind_name() == String(entry.display_name) and one.icon() == String(entry.icon), "a cat made %s is %s, with its name and its picture: %s" % [look, look, one.kind_name()])
		_expect(one.head.position.is_equal_approx(one._point(entry.visual_pose.head)) and one.tail.position.is_equal_approx(one._point(entry.visual_pose.tail)),
			"its head and its tail turn on its look's own joints: %s %s" % [one.head.position, one.tail.position])
		var meshes := 0
		for part: String in ["body", "head", "tail"]:
			var scene_path: String = wildlife._cat_models[look][part].resource_path
			_expect(scene_path == String(entry.model_parts[part]), "its %s is the look's own model: %s" % [part, scene_path.get_file()])
		for node: Node in one.visual.find_children("*", "MeshInstance3D", true, false):
			if node.visible: meshes += 1
		_expect(meshes >= 3, "it is built of its three parts: %d meshes" % meshes)
		# Its body and its head keep the one-block footprint it walks by; only the tail hangs past the back.
		var block := AABB(Vector3(HOME), Vector3.ONE)
		var core: AABB = _mesh_bounds(one.visual.get_child(0)).merge(_mesh_bounds(one.head))
		var whole: AABB = core.merge(_mesh_bounds(one.tail))
		_expect(is_equal_approx(core.position.y, 21.0) and block.grow(0.001).encloses(core), "the %s cat's body and head stand on the ground inside its one block: %s" % [look, core])
		_expect(whole.position.z >= block.position.z - 0.001 and whole.end.z <= block.end.z + 0.5 and whole.size.x <= 1.0 and whole.size.y <= 1.25,
			"its tail hangs no more than half a block past its back, and it is no taller than a block and a quarter: %s" % whole)
		wildlife.animals.erase(one)
		one.free()
	for given: String in ["", "tortoiseshell"]:
		var plain: Node3D = wildlife.add_cat("cat:look:plain", HOME, 5, "", given)
		_expect(plain.look == wildlife.pet_look(1234), "a cat made with %s takes the look the world's seed gives: %s" % ["no look" if given.is_empty() else "a look the game has not", plain.look])
		wildlife.animals.erase(plain)
		plain.free()


## The box round the meshes under `node` that are drawn (a model's shadow stand-in is not), in the world.
func _mesh_bounds(node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for mesh: MeshInstance3D in load("res://scripts/components/VoxelShadowSetup.gd").visual_meshes(node):
		var box: AABB = mesh.global_transform * mesh.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


# ── The species ──────────────────────────────────────────────────────────────────────────────

func _test_species() -> void:
	cat = wildlife.add_cat("cat:fixture", HOME, 21, "Biscuit")
	_expect(wildlife.pet() == cat and cat.is_pet() and cat.pet_name == "Biscuit", "the manager knows its pet by name")
	_expect(cat.hunger == 0.0 and cat.fatigue == 0.0, "it starts fed and rested")
	var bounds: AABB = wildlife.get_explorer_bounds(cat)
	_expect(is_equal_approx(bounds.position.y, 21.0) and bounds.size.x <= 1.0 and bounds.size.z <= 1.5 and bounds.size.y < 1.5,
		"the cat stands on the ground, no wider than a block, its tail no more than half a block past it: %s" % bounds)
	var behaviours: Array = cat.behaviors
	_expect(behaviours.size() >= 4 and behaviours.front().get_script().resource_path.ends_with("CatFeeding.gd") and behaviours.back().get_script().resource_path.ends_with("CatWander.gd")
		and behaviours.find(cat.company) == 1 and behaviours[2].get_script().resource_path.ends_with("CatSleepBeside.gd"),
		"its behaviours are a list: eating first, the company (which dwarves play through), the lying beside its person's bed, and the wander last")
	_run_for(60.0, [])
	_settle_cat()
	_expect(cat.hunger > 0.0 and cat.hunger < 0.1 and cat.appetite() == "fed" and cat.fatigue == 0.0, "a minute on, two game hours, it is a little hungrier, not yet hungry, and no more tired: %.3f" % cat.hunger)
	_expect(wildlife.animals_of_species("rabbit").is_empty() and wildlife.animals_of_species("cat").size() == 1, "it is its own kind, in no other population")
	# One step of a walk goes where a hop can, onto the ground the cat can stand on.
	var steps: Array[Vector3i] = cat.hop_cells()
	_expect(steps.size() == 4 and steps.all(func(step: Vector3i) -> bool: return Navigation.can_hop(cat.cell, step, 2, 1)), "on open ground the cat can hop four ways")


## The cat where it is counted to stand, between hops and holding nothing.
func _settle_cat() -> void:
	cat.hop_progress = 1.0
	cat.target = cat.cell
	cat.position = Navigation.centre(cat.cell)
	cat.timer = 0.0


## A game's time passes in steps of 0.1 s of the clock at its speed; `threats` are where dwarves stand.
func _run_for(seconds: float, threats: Array) -> void:
	for step in range(roundi(seconds / 0.1)): wildlife.advance(0.1, threats)


# ── What it does ─────────────────────────────────────────────────────────────────────────────

## It wanders about its home, never far, and sits; at the hours it rests it curls up for a long nap.
func _test_behaviour() -> void:
	cat.home = HOME
	_settle_cat()
	clock_node.hour = 8.0   # outside the hours it naps most
	var cells := {}
	var seen := {}
	var farthest := 0.0
	var far_steps := 0
	for step in range(6000):
		wildlife.advance(0.1, [])
		cells[cat.cell] = true
		seen[cat.activity] = true
		var away := Vector2(cat.cell.x - HOME.x, cat.cell.z - HOME.z).length()
		farthest = maxf(farthest, away)
		if away > 8.0: far_steps += 1
	stats.beyond_eight_share = snappedf(float(far_steps) / 6000.0, 0.01)
	stats.cells = cells.size()
	stats.farthest = snappedf(farthest, 0.1)
	_expect(cells.size() >= 8, "it wanders: it stood on %d different cells in ten minutes" % cells.size())
	var settled: float = float(wildlife.cat_definition.wander.stay_within) + 4.0
	_expect(farthest <= settled and settled < float(wildlife.cat_definition.navigation.home_radius), "it stays near home: at most %.1f blocks away, of the %.0f it strolls freely and the home radius it is called back from" % [farthest, wildlife.cat_definition.wander.stay_within])
	_expect(farthest >= 2.0, "and does leave its spot: %.1f blocks" % farthest)
	_expect(seen.has("wandering") and seen.has("sitting"), "it strolls and it sits: %s" % [seen.keys()])
	for code: String in seen:
		_expect(code in ["idle", "wandering", "sitting", "napping"] and wildlife.words_of("activity", code) != code, "everything it does has words: %s" % code)
	# In the rest hours it naps, for the long stretch the data says.
	clock_node.hour = 13.0
	var nap_steps := 0
	var longest := 0
	var naps := 0
	for step in range(4000):
		wildlife.advance(0.1, [])
		if cat.activity == "napping":
			nap_steps += 1
			longest = maxi(longest, nap_steps)
		else:
			if nap_steps > 0: naps += 1
			nap_steps = 0
	stats.naps = naps
	stats.longest_nap_seconds = snappedf(float(longest) * 0.1, 0.1)
	var shortest_nap: float = float(wildlife.cat_definition.wander.nap_seconds[0])
	_expect(naps >= 1 and float(longest) * 0.1 >= shortest_nap - 0.5, "in the rest hours it naps, for a good while: %d naps, longest %.1f s (at least %.0f s)" % [naps, float(longest) * 0.1, shortest_nap])
	# A nap holds the cat still, with its head down and its tail let down; a sit turns its head.
	cat.hold("napping", 20.0)
	cat.pose_time = 1.0
	cat._pose()
	var napping_head: float = cat.head.rotation.x
	cat.hold("sitting", 20.0)
	cat.pose_time = 0.5
	cat._pose()
	var turn_a: float = cat.head.rotation.y
	cat.pose_time = 2.5
	cat._pose()
	_expect(napping_head < -0.3 and not is_equal_approx(turn_a, cat.head.rotation.y), "a napping head is down, and a sitting one turns: %.2f, %.2f vs %.2f" % [napping_head, turn_a, cat.head.rotation.y])
	cat.hold("wandering", 0.0)
	cat.hop_progress = 0.5
	cat.pose_time = 0.3
	cat._pose()
	var tail_a: float = cat.tail.rotation.z
	cat.pose_time = 0.5
	cat._pose()
	_expect(cat.visual.position.y > 0.0 and is_equal_approx(cat.visual.scale.x, cat.visual.scale.z) and not is_equal_approx(tail_a, cat.tail.rotation.z), "on the move it bobs and squashes, and swings its tail")
	_settle_cat()
	cat._pose()
	# Nothing it does breaks a rule the others keep: it only ever hops where a hop is legal.
	_expect(Navigation.standable(cat.cell, 2, 1), "it ends where a cat can stand")


## It flees nothing: a dwarf walks straight at it, and a wolf stands beside it. A rabbit shown the
## same dwarf does flee, so the threats do reach the animals.
func _test_never_flees() -> void:
	var rabbit = wildlife.add_rabbit("rabbit:control", Vector3i(70, 21, 70), 5)
	rabbit.timer = 0
	_settle_cat()
	cat.hold("sitting", 12.0)
	var fled := false
	var rabbit_fled := false
	var closest := INF
	var dwarf: Vector3 = cat.position + Vector3(10, 0, 0)
	for step in range(220):
		dwarf = dwarf.move_toward(cat.position, 0.15)
		var rabbit_dwarf: Vector3 = rabbit.position + Vector3(4, 0, 0)
		wildlife.advance(0.1, [dwarf, rabbit_dwarf])
		closest = minf(closest, dwarf.distance_to(cat.position))
		fled = fled or cat.activity in ["fleeing", "alert"] or cat.calm_left > 0.0
		rabbit_fled = rabbit_fled or rabbit.activity == "fleeing"
	_expect(rabbit_fled, "control: a rabbit with a dwarf four blocks off flees")
	stats.dwarf_came_within = snappedf(closest, 0.1)
	_expect(not fled and closest < 1.0, "the cat never flees a dwarf walking straight at it, and sits on while it comes within %.1f blocks" % closest)
	# A hungry wolf beside it, with the cat even named in its prey: it is never hunted.
	_settle_cat()
	var wolf = wildlife.add_wolf("wolf:near", Vector3i(cat.cell.x + 5, 21, cat.cell.z), 9)
	wolf.hunger = 0.95
	wolf.timer = 0
	wildlife.wolf_definition.hunting.prey["base:animal:cat"] = {"minimum_population": 0, "meal_relief": 1.0, "satisfied_hours": 24}
	_expect(not wildlife._eligible_prey(cat), "a wolf may not take the cat for prey, whatever the prey table says")
	var wolf_fled := false
	for step in range(300):
		wildlife.advance(0.1, [])
		wolf_fled = wolf_fled or cat.activity in ["fleeing", "alert"]
	_expect(wolf.hunt_target_id != cat.animal_id and cat in wildlife.animals and not wolf_fled, "the wolf never hunts it, and it never runs from the wolf")
	wildlife.wolf_definition.hunting.prey.erase("base:animal:cat")
	wildlife.remove_animal(wolf, "test")
	wildlife.remove_animal(rabbit, "test")


# ── Protection ───────────────────────────────────────────────────────────────────────────────

## The cat is nobody's quarry: not removed by any cause, not hunting pressure, not counted by any
## wild population or save array but its own.
func _test_protected() -> void:
	var rabbit = wildlife.add_rabbit("rabbit:quarry", Vector3i(60, 21, 40), 6)
	_expect(wildlife.remove_animal(rabbit, "player_hunt") and events_probe.hunts == 1, "control: a hunted rabbit is removed and counts as hunting pressure")
	for cause: String in ["player_hunt", "predation", "test"]:
		_expect(not wildlife.remove_animal(cat, cause) and cat in wildlife.animals and wildlife.pet() == cat, "removing the cat for '%s' is refused" % cause)
	_expect(events_probe.hunts == 1, "and a refused hunt adds no hunting pressure")
	_expect(wildlife.spawn_pet(HOME, "Another", 3) == cat and wildlife.animals.size() == 1 and cat.pet_name == "Biscuit",
		"the colony has one cat: a second call returns it and changes nothing")
	var saved: Dictionary = wildlife.serialize_state()
	_expect(saved.cats.size() == 1 and saved.rabbits.is_empty() and saved.deer.is_empty() and saved.wolves.is_empty() and saved.ducks.is_empty(),
		"it is saved in its own array and in no other species'")
	for species: String in ["rabbit", "deer", "wolf", "duck"]:
		_expect(cat not in wildlife.animals_of_species(species), "the %s population does not count it" % species)


# ── Rooms ────────────────────────────────────────────────────────────────────────────────────

## A room of block walls under a roof, with a real door piece in a gap in its south wall: a door
## has no collision, an animal knows nothing of rooms, and a cat walks in by it.
func _test_doorway() -> void:
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	var drops = load("res://scripts/systems/ItemDropManager.gd").new()
	scene.add_child(drops)
	var doors = load("res://scripts/systems/FurniturePlacementController.gd").new()
	doors.name = "Doors"
	scene.add_child(doors)
	doors.set_process(false)
	doors.install_now(DOOR, Vector3i(60, 21, 56), 0)
	var piece = doors.get_installed_pieces()[0]
	_expect(piece.furniture_key == DOOR and piece.cells.size() == 2 and piece.cells.all(func(c: Vector3i) -> bool: return c.z == 56 and c.x in [60, 61]),
		"a real door piece stands in the doorway: %s" % [piece.cells])
	for y in range(21, 25):
		for x in [60, 61]:
			_expect(not root.get_node("PlacedEntityRegistry").occupies(Vector3i(x, y, 56)), "the door piece blocks no cell for an animal: %d %d" % [x, y])
	for x in range(56, 65):
		for z in range(56, 65):
			world.set_block(x, 24, z, stone)   # the roof
			var edge := x == 56 or x == 64 or z == 56 or z == 64
			if not edge: continue
			for y in range(21, 24):
				if z == 56 and (x == 60 or x == 61): continue   # the doorway
				world.set_block(x, y, z, stone)
	# The cat, outside at the corner, goes to the far inside corner of the room.
	cat.restore_state(cat.serialize_state())
	cat.position = Navigation.centre(Vector3i(65, 21, 53))
	cat.cell = Vector3i(65, 21, 53)
	cat.target = cat.cell
	cat.timer = 0
	cat.hop_progress = 1.0
	var goal: Vector3 = Navigation.centre(Vector3i(58, 21, 62))
	var through := false
	var inside := false
	for step in range(1500):
		if cat.is_free(): cat.step_toward(goal, "wandering", 1.2, 192)
		wildlife.advance(0.1, [])
		if cat.cell.z == 56 and cat.cell.x in [60, 61]: through = true
		if cat.cell.x > 56 and cat.cell.x < 64 and cat.cell.z > 56 and cat.cell.z < 64:
			inside = true
			break
	stats.doorway_cell = cat.cell
	_expect(through and inside, "the cat walks through the doorway into the closed room: through %s, inside %s, at %s" % [through, inside, cat.cell])
	# Shut: with the gap filled it cannot, and the search says so rather than hopping through a wall.
	for x in [60, 61]:
		for y in range(21, 24): world.set_block(x, y, 56, stone)
	cat.cell = Vector3i(65, 21, 53)
	cat.target = cat.cell
	cat.position = Navigation.centre(cat.cell)
	var entered := false
	for step in range(400):
		if cat.is_free(): cat.step_toward(goal, "wandering", 1.2, 192)
		wildlife.advance(0.1, [])
		if cat.cell.x > 56 and cat.cell.x < 64 and cat.cell.z > 56 and cat.cell.z < 64: entered = true
	_expect(not entered, "a room with its doorway walled up stays shut to the cat")
	doors.free()
	drops.free()
	for x in range(56, 65):
		for z in range(56, 65):
			for y in range(21, 25): world.set_block(x, y, z, blocks.AIR_ID)


# ── Saving ───────────────────────────────────────────────────────────────────────────────────

## The wildlife section as JSON holds the cat and its name, passes the save check, restores the
## same cat and carries on as the unsaved one would; a bad cat or a missing array is refused.
func _test_save() -> void:
	cat.restore_state(cat.serialize_state())
	cat.home = HOME
	cat.cell = HOME
	cat.target = HOME
	cat.position = Navigation.centre(HOME)
	cat.hold("napping", 50.0)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(wildlife.serialize_state()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var section: Dictionary = validator.get_script_constant_map()["SCENE"]["wildlife"]
	_expect(saved.cats.size() == 1 and saved.cats[0].pet.name == "Biscuit" and saved.cats[0].pet.look == cat.look and saved.cats[0].activity == "napping" and saved.cats[0].id == "cat:fixture",
		"the cat is saved with its name, its look and what it is doing: %s" % [saved.cats[0].pet if not saved.cats.is_empty() else "no cats"])
	_expect(validator._validate(saved, section, "wildlife", {}).is_empty(), "the section passes the save check: %s" % validator._validate(saved, section, "wildlife", {}))
	var old: Node3D = cat
	wildlife.restore_state(saved)
	cat = wildlife.pet()
	_expect(cat != old and not wildlife._inspectable(old) and wildlife.animals.size() == 1, "loading replaces the cat rather than adding another")
	_expect(cat.pet_name == "Biscuit" and cat.cell == HOME and cat.home == HOME and cat.activity == "napping" and is_equal_approx(cat.timer, 50.0),
		"it comes back by name, where it was, napping: %s %s %s %.1f" % [cat.pet_name, cat.cell, cat.activity, cat.timer])
	var clone: Dictionary = cat.serialize_state()
	_run_for(30.0, [])
	var future: Dictionary = cat.serialize_state()
	cat.restore_state(clone)
	_run_for(30.0, [])
	_expect(cat.serialize_state() == future, "a restored cat carries on as the unsaved one would")
	# The save check refuses what is wrong with a cat, and a section with no cats.
	var bad: Dictionary = saved.duplicate(true)
	bad.cats[0].pet.name = "X1"
	_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a cat named outside the rules is refused")
	bad = saved.duplicate(true)
	bad.cats[0].erase("pet")
	_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a cat with no pet record is refused")
	bad = saved.duplicate(true)
	bad.cats[0].activity = "Napping"
	_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a cat's activity is a code, not the words shown")
	bad = saved.duplicate(true)
	bad.erase("cats")
	_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a section with no cats array is refused")
	# Its look is saved with it, and it comes back in it whatever the world's seed would give.
	for look: String in wildlife.cat_definition.looks:
		var one: Dictionary = saved.duplicate(true)
		one.cats[0].pet.look = look
		_expect(validator._validate(one, section, "wildlife", {}).is_empty(), "a %s cat passes the save check" % look)
		wildlife.restore_state(one)
		var back: Node3D = wildlife.pet()
		_expect(back != null and back.look == look and back.serialize_state().pet.look == look and back.icon() == wildlife.pet_picture(look) and back.pet_name == "Biscuit",
			"a cat saved %s comes back %s" % [look, look])
	for wrong: Variant in ["", 3]:
		bad = saved.duplicate(true)
		bad.cats[0].pet.look = wrong
		_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a cat whose look is %s is refused" % [var_to_str(wrong)])
	bad = saved.duplicate(true)
	bad.cats[0].pet.erase("look")
	_expect(not validator._validate(bad, section, "wildlife", {}).is_empty(), "a cat with no look is refused")
	bad = saved.duplicate(true)
	bad.cats[0].pet.look = "tortoiseshell"
	wildlife.restore_state(bad)
	_expect(wildlife.pet() != null and wildlife.pet().look == wildlife.pet_look(1234), "a cat saved in a look the game no longer has comes back in the world's own")
	wildlife.restore_state({"initialized": true, "rabbits": [], "deer_initialized": true, "deer": [], "wolf_initialized": true, "wolves": [],
		"duck_initialized": true, "ducks": [], "cats": []})
	_expect(wildlife.pet() == null and wildlife.animals.is_empty(), "a save with no cat restores none, and none is made up")


# ── The founding ─────────────────────────────────────────────────────────────────────────────

## The flag brings the cat after the Workers, beside it, under the name given or the world's first
## suggestion; Events says so; the cat's home follows the flag when it moves; no standing room, no cat.
func _test_founding() -> void:
	furniture_probe = FurnitureProbe.new()
	furniture_probe.add_to_group("furniture_controller")
	scene.add_child(furniture_probe)
	var founder := FoundingProbe.new()
	founder.name = "Founder"
	scene.add_child(founder)
	flag = load("res://scripts/systems/FlagPlacementController.gd").new()
	flag.dwarf_director_path = NodePath("../Founder")
	scene.add_child(flag)
	flag.set_process(false)
	var coming: String = wildlife.pet_look(1234)
	_expect(wildlife.pet() == null and flag.pet_suggestion(0) == wildlife.suggest_pet_name(1234, 0, coming) and flag.pet_suggestion(3) == wildlife.suggest_pet_name(1234, 3, coming),
		"before the founding there is no cat, and the flag offers the world's suggestions for the cat that is coming")
	flag._place_flag(CELL, true, "Ost's Hollow", "  Biscuit ")
	await process_frame
	cat = wildlife.pet()
	_expect(cat != null and cat.pet_name == "Biscuit" and founder.squads == 1, "the flag brings the cat, named as the player typed it")
	_expect(cat != null and cat.look == coming and cat.icon() == flag.pet_picture(), "it is the cat the world's seed gives, the one the founding card showed: %s" % [cat.look if cat != null else "no cat"])
	_expect(cat != null and Vector2(cat.cell.x - CELL.x, cat.cell.z - CELL.z).length() <= 4.5 and Navigation.standable(cat.cell, 2, 1) and cat.cell.y == CELL.y + 1,
		"it stands beside the flag, on ground it can stand on: %s for a flag at %s" % [cat.cell if cat != null else "nowhere", CELL])
	_expect(cat != null and cat.home == cat.cell, "its home is where it was set down, at the flag")
	var entry: Dictionary = events_log.entries()[0] if not events_log.entries().is_empty() else {}
	var count: int = flag.founding_dwarves()
	_expect(entry.get("line", "") == "founded_with_cat" and entry.get("fields", {}) == {"name": "Ost's Hollow", "count": count, "pet": "Biscuit"},
		"Events says who came: %s" % [entry.get("fields", {})])
	_expect(entry.get("text", "") == "Ost's Hollow is founded." and entry.get("detail", "") == "%d dwarves and Biscuit the cat have arrived with the flag." % count
		and entry.get("picture", "") == flag.picture() and entry.get("place", []) == [CELL.x, CELL.y, CELL.z],
		"in words, with the colony's picture and the flag's place: %s | %s" % [entry.get("text", ""), entry.get("detail", "")])
	events_log.post("colony", "founded_with_cat", {"name": "Brunhald", "count": 1, "pet": "Soot"})
	_expect(events_log.entries()[0].detail == "1 dwarf and Soot the cat have arrived with the flag.", "one dwarf is singular, and the cat's name is a field: %s" % events_log.entries()[0].detail)
	# A flag that moves takes the cat's home with it.
	furniture_probe.furniture_installed.emit(FLAG, Vector3i(80, 20, 80))
	_expect(Vector2(cat.home.x - 80, cat.home.z - 80).length() <= 4.5 and Navigation.standable(cat.home, 2, 1), "the cat's home follows a moved flag: %s" % cat.home)
	flag._place_flag(Vector3i(30, 20, 30))
	_expect(wildlife.animals.size() == 1, "one founding per world, so no second cat")
	# With no name given the world's first suggestion is the cat's; a name outside the rules is refused.
	wildlife.restore_state({"initialized": true, "rabbits": [], "deer_initialized": true, "deer": [], "wolf_initialized": true, "wolves": [],
		"duck_initialized": true, "ducks": [], "cats": []})
	var second = load("res://scripts/systems/FlagPlacementController.gd").new()
	second.dwarf_director_path = NodePath("../Founder")
	scene.add_child(second)
	second.set_process(false)
	second._naming_cell = Vector3i(50, 20, 80)
	_expect(not second.found("Kolgund", "X1") and wildlife.pet() == null and second.is_naming(), "a cat's name outside the rules stops the founding")
	_expect(second.found("Kolgund", "") and wildlife.pet() != null and wildlife.pet().pet_name == wildlife.suggest_pet_name(1234, 0, coming),
		"with no name the cat takes the world's first suggestion for its look: %s" % [wildlife.pet().pet_name if wildlife.pet() != null else "no cat"])
	# No standing room near the flag: no cat, and Events says only who else came.
	wildlife.restore_state({"initialized": true, "rabbits": [], "deer_initialized": true, "deer": [], "wolf_initialized": true, "wolves": [],
		"duck_initialized": true, "ducks": [], "cats": []})
	var stone: int = blocks.get_id("base:terrain:rock:rock01")
	for x in range(23, 38):
		for z in range(23, 38):
			for y in [21, 22]: world.set_block(x, y, z, stone)
	_expect(wildlife.pet_spot(Vector3i(30, 20, 30)).x < 0 and wildlife.spawn_pet(Vector3i(30, 20, 30), "Nobody", 4) == null, "buried ground has nowhere for a cat to stand")
	var third = load("res://scripts/systems/FlagPlacementController.gd").new()
	third.dwarf_director_path = NodePath("../Founder")
	scene.add_child(third)
	third.set_process(false)
	third._place_flag(Vector3i(30, 20, 30), true, "Stonehollow", "Pebble")
	var buried: Dictionary = events_log.entries()[0]
	_expect(wildlife.pet() == null and buried.line == "founded_with" and not buried.fields.has("pet"), "no standing room, no cat: Events names only the dwarves: %s" % [buried.fields])
	for x in range(23, 38):
		for z in range(23, 38):
			for y in [21, 22]: world.set_block(x, y, z, blocks.AIR_ID)
	events_log.clear_runtime_state()


## The founding card's second field: it starts on the world's suggestion, an empty field keeps it,
## a typed name is cleaned and kept, a name outside the rules stops Found, shows red and is told
## the rules, Enter founds, and Esc cancels as in the settlement's field.
func _test_card() -> void:
	var card = load("res://scripts/ui/FoundingCard.gd").new()
	card.names = flag
	root.size = Vector2i(1280, 720)
	scene.add_child(card)
	var got := []
	card.found_requested.connect(func(settlement: String, pet: String): got.append([settlement, pet]))
	var cancelled := [0]
	card.cancelled.connect(func(): cancelled[0] += 1)
	card.begin()
	var suggestion: String = flag.pet_suggestion(0)
	_expect(not suggestion.is_empty() and card._pet_field.text == suggestion and card._pet_field.placeholder_text == suggestion and card._pet_ask.text == "Name your cat",
		"the cat's field starts on the world's first suggestion: %s" % card._pet_field.text)
	_expect(card._field.text == flag.suggestion(0) and card._note.text == card.NOTE and not card._found.disabled, "the settlement's field is as it was")
	var coming: String = wildlife.pet_look(1234)
	_expect(flag.pet_look() == coming and flag.pet_picture() == wildlife.pet_picture(coming) and suggestion == wildlife.suggest_pet_name(1234, 0, coming),
		"the flag answers for the cat that is coming: its look, its picture and a name its look may have: %s, %s" % [coming, suggestion])
	_expect(card._pet_icon.visible and card._pet_icon.texture != null and card._pet_icon.texture.resource_path == wildlife.pet_picture(coming),
		"its picture is the cat that is coming, in the look the world's seed gives: %s" % wildlife.pet_picture(coming))
	card._found.pressed.emit()
	_expect(got == [[flag.suggestion(0), suggestion]], "Found carries both names: %s" % [got])
	got.clear()
	card._pet_field.text = ""
	card._pet_field.text_changed.emit("")
	_expect(not card._found.disabled, "an empty cat field is allowed")
	card._found.pressed.emit()
	_expect(got == [[flag.suggestion(0), suggestion]], "and takes the suggestion: %s" % [got])
	got.clear()
	card._pet_field.text = "  Mittens "
	card._pet_field.text_changed.emit(card._pet_field.text)
	card._pet_field.text_submitted.emit(card._pet_field.text)
	_expect(got == [[flag.suggestion(0), "Mittens"]], "a typed name is cleaned and kept, and Enter founds: %s" % [got])
	got.clear()
	card._pet_field.text = "X1"
	card._pet_field.text_changed.emit("X1")
	_expect(card._found.disabled and card._note.text == SettlementName.RULE and card._pet_field.get_theme_color("font_color") == UITheme.TAG_TONES.blocked[1]
		and card._found.text == "Found " + flag.suggestion(0),
		"a cat's name outside the rules keeps Found off, shows red and has the rules said under it, while Found still names the settlement")
	card._submit()
	_expect(got.is_empty(), "and nothing is founded: %s" % [got])
	card._pet_field.text = ""
	card._field.text = "X1"
	card._field.text_changed.emit("X1")
	_expect(card._found.disabled and card._note.text == SettlementName.RULE and card._found.text == "Found the settlement"
		and card._pet_field.get_theme_color("font_color") == UITheme.CARD_TITLE and card._pet_ask.text == "Name your cat",
		"the settlement's name keeps its own rules and message, and an empty cat field is not red")
	card._field.text = flag.suggestion(0)
	card._field.text_changed.emit(card._field.text)
	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	card._on_field_input(escape, card._pet_field)
	card._on_field_input(escape, card._field)
	_expect(cancelled[0] == 2, "Esc in either field cancels the card: %d" % cancelled[0])
	card.names = null
	card.begin()
	_expect(card._pet_field.text.is_empty() and card._field.text.is_empty(), "with nothing to suggest the fields start empty")
	wildlife.remove_from_group(wildlife.WILDLIFE_GROUP)
	card.begin()
	_expect(not card._pet_icon.visible and card._pet_icon.texture == null, "with no wildlife owner in the scene the card shows no picture of the cat")
	wildlife.add_to_group(wildlife.WILDLIFE_GROUP)
	card.free()


# ── The card ─────────────────────────────────────────────────────────────────────────────────

## It can be picked and selected like any animal, its card is titled with its name, says what kind of
## cat it is under it (its look's name) and its activity in words, and its selection is silent (no recordings yet).
func _test_inspector() -> void:
	cat = wildlife.add_cat("cat:card", HOME, 33, "Biscuit", "black")
	cat.hold("sitting", 30.0)
	manager = load("res://scripts/ui/UIWindowManager.gd").new()
	manager.name = "Windows"
	scene.add_child(manager)
	manager._layout_loaded = false
	explorer = load("res://scripts/ui/ObjectExplorerController.gd").new()
	explorer.window_manager_path = NodePath("../Windows")
	scene.add_child(explorer)
	camera = Camera3D.new()
	scene.add_child(camera)
	camera.current = true
	root.size = Vector2i(1280, 800)
	_aim_above(cat.position)
	await process_frame
	var bounds: AABB = wildlife.get_explorer_bounds(cat)
	var hit: Dictionary = wildlife.pick_explorer_object(bounds.get_center() + Vector3.UP * 10, bounds.get_center() - Vector3.UP * 2)
	_expect(hit.get("id") == cat, "the cat can be picked in the world")
	var sounds: Array = []
	var feedback := root.get_node("WorkFeedback")
	feedback.sound_started.connect(func(kind, _position, _variant): sounds.append(kind))
	_expect(explorer.select_object(wildlife, cat), "the shared inspector accepts the cat")
	var panel = explorer.get_compact_panel()
	_expect(panel.get_title() == "Biscuit" and panel._flavour.text == "Black cat" and panel._status.text == "Sitting",
		"its card is titled with its name, says what kind of cat it is under it and what it does: %s | %s | %s" % [panel.get_title(), panel._flavour.text, panel._status.text])
	_expect(sounds.is_empty(), "selecting it makes no sound yet: %s" % [sounds])
	var data: Dictionary = wildlife.get_explorer_data(cat)
	_expect(data.rows == [["Activity", "Sitting"], ["Appetite", "Fed"], ["Its person", "None yet"], ["Knows", "Nobody yet"]] and data.status.text == "Sitting" and data.title == "Biscuit" and data.flavour == "Black cat",
		"the card's rows are the cat's own: %s" % [data.rows])
	var actions: Array = data.actions.map(func(action: Dictionary) -> String: return action.id)
	_expect(actions == ["follow", "locate", "rename"], "Follow and Locate work for it as for any animal, and it can be renamed (CatBondTest has the rows and Rename): %s" % [actions])
	cat.hold("napping", 30.0)
	_expect(wildlife.get_explorer_data(cat).status.text == "Napping", "the card follows what it does")
	wildlife.apply_slice(20)
	_expect(wildlife.get_explorer_data(cat).is_empty(), "a cat under the slice cannot be inspected, like any animal")
	wildlife.apply_slice(127)
