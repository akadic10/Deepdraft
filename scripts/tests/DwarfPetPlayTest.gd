extends "res://scripts/tests/ObjectExplorerTest.gd"

## Playing with the colony's cat (doc 321, step 3; doc 41, "Company"): an idle dwarf near the cat that is not
## busy, hungry, tired or carrying walks over, crouches beside it and pets it for six to ten seconds, and a
## play that lasted gives "Played with Biscuit" (+3 for 8 game hours, renewed and never stacked, the dwarf
## plays again after 3), something to talk of, and a line in the journal; a play cut short gives nothing and
## may be tried again after twenty seconds. The cat sits and faces the dwarf while it comes, holds still and
## purrs in motion while it is played with, and lets go when the play ends, the dwarf is called away or the
## cat has business of its own. Nothing is claimed. The thought saves with the mood. Real terrain, real dwarves
## and idle behaviour, real wildlife owner and cat (a cat that can be made busy); the squad is not needed.
const HOME := Vector3i(50, 21, 50)         # the cat's feet cell; its floor is y 20
const FLOOR := Vector3i(50, 20, 50)
const STONE := "base:terrain:rock:rock01"
const CAT_SOURCE := "extends \"res://scripts/entities/CatAgent.gd\"\nvar busy := false\nfunc wants_company() -> bool:\n\treturn not busy and super.wants_company()\n"
var wildlife
var cat
var social
var tasks
var clock_node
var pose
var talk_pose
var dwarves: Array = []
var worker
var other
var stats := {}


func _run() -> void:
	create_timer(140).timeout.connect(func(): push_error("DwarfPetPlayTest timed out"); quit(1))
	for service in ["SaveManager", "TaskManager", "RoomManager", "WorldClock"]: root.get_node(service).set_process(false)
	tasks = root.get_node("TaskManager")
	clock_node = root.get_node("WorldClock")
	clock_node.set_paused(false)
	clock_node.set_speed(1)
	clock_node.hour = 8.0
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
	pose = load("res://scripts/components/DwarfPetPose.gd")
	talk_pose = load("res://scripts/components/DwarfTalkPose.gd")
	social = load("res://scripts/components/DwarfSocial.gd").new()
	social.config = social.config.duplicate(true)
	social.config.pet.chance = 1.0
	social.config.chat.chance = 0.0   # on their feet the dwarves keep to the cat: this is about the cat
	cat = _make_cat()
	worker = _spawn(701, Vector3i(44, 20, 50))
	other = _spawn(702, Vector3i(90, 20, 90))
	_test_data()
	_test_pose()
	await _test_play()
	await _test_rules()
	await _test_cut_short()
	await _test_two_dwarves()
	await _test_cat_busy()
	_test_thought()
	_test_saves()
	_test_words()
	for failure in failures: push_error(failure)
	print("DWARF_PET_PLAY_OK: %s" % [stats] if failures.is_empty() else "DWARF_PET_PLAY_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── The fixture ──────────────────────────────────────────────────────────────────────────────

## The colony's cat as the wildlife owner makes one, from a script that lets a test make it busy.
func _make_cat() -> Node3D:
	var script := GDScript.new()
	script.source_code = CAT_SOURCE
	script.reload()
	var animal: Node3D = script.new()
	animal.look = "ginger"   # a cat is made in its look, before it is built (WildlifeManager.add_cat)
	wildlife.add_child(animal)
	animal.configure(wildlife.cat_definition, "cat:play", HOME, 21, wildlife._cat_models[animal.look])
	animal.pet_name = "Biscuit"
	wildlife.animals.append(animal)
	return animal


func _spawn(id: int, cell: Vector3i):
	var factory = load("res://scripts/entities/DwarfFactory.gd").new()
	var agent = factory.spawn(factory.generate(id, {}), id)
	scene.add_child(agent)
	agent.position = Vector3(cell) + Vector3(.5, 1, .5)
	agent.set_process(false)
	tasks.register_dwarf(agent)
	agent.social = social
	agent.traits.clear()
	agent.sleep = 1.0
	agent._food.value = 1.0
	_patient(agent)
	dwarves.append(agent)
	tasks.notify_dwarf_idle(agent.dwarf_id)
	return agent


## A dwarf that stands where it is for the whole test unless something sends it off.
func _patient(agent) -> void:
	var config: Dictionary = tasks.get_config_section("idle").duplicate(true)
	config.start_delay_min_seconds = 500.0
	config.start_delay_max_seconds = 500.0
	config.pause_min_seconds = 500.0
	config.pause_max_seconds = 500.0
	config.seat_chance = 0.0
	config.walk_radius = 0   # it never strolls off: this is about the cat
	agent._idle_behavior.config = config


## A dwarf whose wait ends at once, so it looks for company, the cat or a stroll.
func _eager(agent) -> void:
	agent._idle_behavior.config.start_delay_min_seconds = .1
	agent._idle_behavior.config.start_delay_max_seconds = .1
	agent._idle_behavior.config.pause_min_seconds = .1
	agent._idle_behavior.config.pause_max_seconds = .1
	agent._idle_behavior.timer = .1


func _place(agent, cell: Vector3i) -> void:
	agent._idle_behavior.cancel()
	agent.stop_walking()
	agent.position = Vector3(cell) + Vector3(.5, 1, .5)
	_patient(agent)


## The cat settled on `cell` (its feet cell) and asleep for a long while, with nobody about it.
func _settle_cat(cell := HOME) -> void:
	cat.company.restore({})
	cat.busy = false
	cat.cell = cell
	cat.home = cell
	cat.target = cell
	cat.hop_progress = 1.0
	cat.position = load("res://scripts/components/AnimalNavigation.gd").centre(cell)
	cat.hold("napping", 600.0)
	cat.rotation.y = 0.0


func _fresh(agent) -> void:
	agent._mood.pet_hours = 0.0
	agent._mood.pet_bonus = 0.0
	agent._mood.pet_with = ""
	agent._mood.pet_retry_hours = 0.0
	agent._mood.hello_hours = 0.0
	agent._mood.chat_hours = 0.0
	agent._mood.chat_bonus = 0.0
	agent.deeds.clear()


func _step(count := 1) -> void:
	for i in count:
		social.tick(.05)
		for agent in dwarves: agent._process(.05)
		wildlife.advance(.05, [])
	await process_frame


func _wait_for(test: Callable, seconds := 30.0) -> bool:
	for i in int(seconds / .1):
		await _step(2)
		if test.call(): return true
	return false


func _thought(agent, id := "played_with_cat") -> Dictionary:
	for thought: Dictionary in agent._mood.thoughts():
		if thought.id == id: return thought
	return {}


func _play() -> RefCounted:
	return worker._idle_behavior.pet_play


## The twenty seconds a play cut short waits are over (the wait itself is `_test_cut_short`'s).
func _ready_again() -> void:
	_play()._retry_at = 0.0


# ── The data ─────────────────────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var words: Dictionary = social.words
	for code: String in ["to_pet", "petting"]:
		_expect(String(words.activity.get(code, "")).contains("{name}") and String(words.explanation.get(code, "")).contains("{name}"), "the panel has words for '%s', naming the cat" % code)
	var topic: Dictionary = words.topics.get("played_with_cat", {})
	_expect(not topic.is_empty() and topic.mime in talk_pose.MIMES and String(topic.picture) == "pet" and topic.tone == "glad" and String(topic.telling).contains("{pet}"),
		"a play is something a dwarf can tell, with the cat's picture, a mime of the hands and the cat's name: %s" % [topic])
	var mood: Dictionary = tasks.get_config_section("mood").pet
	_expect(is_equal_approx(float(mood.bonus), .03) and is_equal_approx(float(mood.duration_hours), 8.0) and is_equal_approx(float(mood.cooldown_hours), 3.0), "the thought is +3 for 8 game hours, with 3 before the next play: %s" % [mood])
	var settings: Dictionary = tasks.get_config_section("social").pet
	_expect(float(settings.radius) == 12.0 and float(settings.chance) == .5 and float(settings.min_seconds) == 6.0 and float(settings.max_seconds) == 10.0
		and float(settings.earn_seconds) == 6.0 and float(settings.retry_seconds) == 20.0, "the cat is looked for within 12 blocks, half the time, for 6 to 10 seconds, and 6 earn it: %s" % [settings])
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var rule: Dictionary = validator.get_script_constant_map()["SCENE"]["dwarves"]["roster"][0]["mood"]
	for key: String in ["?pet_hours", "?pet_bonus", "?pet_with", "?pet_retry_hours"]: _expect(rule.has(key), "the save check knows the mood's optional %s" % key)
	var rows: Array = []
	for topic_data: Dictionary in root.get_node("UIRegistry").get_how_to_play().topics:
		if topic_data.id == "dwarves": rows = topic_data.rows.filter(func(row: Dictionary) -> bool: return row.title == "The cat")
	_expect(rows.size() == 1 and String(rows[0].title).length() <= 29 and String(rows[0].text).length() in range(20, 281), "How to play has one row for the cat in the Dwarves topic, within the limits")
	var tips: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/guide/tips.json")).tips.filter(func(tip: Dictionary) -> bool: return tip.id == "pet_cat")
	_expect(tips.size() == 1 and tips[0].when.size() == 1 and tips[0].when[0].fact == "pet_played" and int(tips[0].when[0].min) == 1 and not tips[0].has("points") and tips[0].ring == false
		and String(tips[0].text).contains("pet the cat"), "the tip waits for a first play, names no button and has no ring")
	var steps: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/guide/first_steps.json")).get("chapters", [])
	_expect(steps.all(func(chapter: Dictionary) -> bool: return not chapter.get("tips", []).has("pet_cat")), "no chapter of the first steps says it too, so the tip is not quiet while the card shows")


# ── The pose ─────────────────────────────────────────────────────────────────────────────────

func _test_pose() -> void:
	var still: Dictionary = pose.still()
	var low: Dictionary = pose.stroking(0.0, 8.0, 701, .4)
	var end: Dictionary = pose.stroking(8.0, 8.0, 701, .4)
	_expect(low.keys() == still.keys() and low.left == Vector3.ZERO and low.right == Vector3.ZERO and is_zero_approx(low.drop) and is_zero_approx(end.drop) and end.right == Vector3.ZERO,
		"the crouch eases in from standing and out to it")
	var mid: Dictionary = pose.stroking(4.0, 8.0, 701, 3.0)
	_expect(mid.drop > .5 and absf(mid.lean) < .2 and mid.nod > .1 and absf(mid.yaw) <= pose.HEAD_REACH + .001,
		"halfway through the dwarf is down, upright rather than stooping over, its head tipped and turned no further than it turns")
	_expect(mid.shift.x > .5 and mid.shift.z < -.3 and mid.shift == low.shift and mid.shift == end.shift,
		"it is drawn off to its left and back from the cat, beside it and not over it, and the crossfade (not the pose) takes it there")
	_expect(mid.right.z > .9 and mid.left.z < .5 and mid.left != Vector3.ZERO, "the right hand reaches out to the cat and the left rests nearer, on a knee")
	_expect(pose.stroking(4.0, 8.0, 701, 0.0, 1.41).right.z > mid.right.z + .3, "the reach is as long as the cat is far: a cat on the diagonal is reached too")
	var strokes := {}
	for t in [3.0, 3.3, 3.6, 3.9, 4.2]: strokes[snappedf(float(pose.stroking(t, 8.0, 701, 0.0).right.z), .001)] = true
	_expect(strokes.size() >= 4, "the stroking hand moves back and forth along the cat")
	# The overlay is laid over the clip and taken off again, as a hello's is, and the dwarf stays where it is.
	var rig = worker._rig
	rig.begin_frame()
	var body: Transform3D = worker._body.transform
	var head: Transform3D = worker._head.transform
	var hand: Transform3D = worker._hand_r.transform
	var foot: Transform3D = worker._foot_l.transform
	var cell: Vector3i = worker.current_cell()
	rig.pet_overlay(mid)
	_expect(worker._body.position.y < body.origin.y - .4 and not worker._head.transform.is_equal_approx(head) and not worker._hand_r.transform.is_equal_approx(hand),
		"the overlay sinks the body and moves the head and the hands")
	_expect((worker._head.transform * Vector3(0, 2.45, 0)).y < (head * Vector3(0, 2.45, 0)).y - .4, "the head goes down with the body")
	var drawn := Vector3(worker._body.position.x - body.origin.x, 0, worker._body.position.z - body.origin.z)
	_expect(drawn.x > .9 and absf((worker._foot_l.position.x - foot.origin.x) - drawn.x) < .01, "the whole dwarf is drawn off to the side, feet too: %s" % [drawn])
	var free_hand: Vector3 = worker._hand_r.position
	var free_back: float = worker._body.position.z
	rig.begin_frame()
	_expect(worker._body.transform.is_equal_approx(body) and worker._head.transform.is_equal_approx(head) and worker._hand_r.transform.is_equal_approx(hand) and worker._foot_l.transform.is_equal_approx(foot),
		"the next frame starts from the clip's own pose")
	_expect(worker.current_cell() == cell, "it is only how the dwarf is drawn: its cell is where it was")
	# A wall in the way: the body is not drawn into it, and the stroking hand still goes to the cat.
	var rock: int = blocks.get_id(STONE)
	var left: Vector3 = worker.global_position + worker.global_basis * Vector3(mid.shift.x + 1.0, 0, 0)
	var behind: Vector3 = worker.global_position + worker.global_basis * Vector3(0, 0, mid.shift.z - .6)
	for at: Vector3 in [left]:
		for y in [22, 23]: world.set_block(floori(at.x), y, floori(at.z), rock)
	rig.pet_overlay(mid)
	_expect(absf(worker._body.position.x - body.origin.x) < .05 and worker._body.position.z < body.origin.z - .2, "a wall at its side keeps the body where it is, not drawn into the wall")
	_expect(worker._hand_r.position.is_equal_approx(free_hand), "but the stroking hand still reaches the cat: %s, not %s" % [worker._hand_r.position, free_hand])
	rig.begin_frame()
	for y in [22, 23]: world.set_block(floori(left.x), y, floori(left.z), blocks.AIR_ID)
	for y in [22, 23]: world.set_block(floori(behind.x), y, floori(behind.z), rock)
	rig.pet_overlay(mid)
	_expect(worker._body.position.z > free_back + .35 and worker._body.position.x - body.origin.x > .9, "a wall behind it keeps the body from stepping back into it, and it still stands off to its side")
	rig.begin_frame()
	for y in [22, 23]: world.set_block(floori(behind.x), y, floori(behind.z), blocks.AIR_ID)


# ── A play, end to end ───────────────────────────────────────────────────────────────────────

func _test_play() -> void:
	_settle_cat()
	_fresh(worker)
	_fresh(other)
	_place(worker, Vector3i(44, 20, 50))
	await _step(4)
	var before: float = worker._mood.value()
	var spot: Vector3 = cat.position
	_eager(worker)
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "to_pet", 4.0), "an idle dwarf with the cat six blocks off walks over to it")
	var play = _play()
	_expect(play.phase == "coming" and cat.company.is_with(worker.dwarf_id) and cat.company.guest_count() == 1, "the cat is told, and has the dwarf for a guest: nothing is claimed")
	_expect(not worker._idle_behavior.chat and worker.dwarf_id in tasks._idle_dwarves and worker.current_task_id < 0, "the dwarf is still in the idle pool, with no job")
	var stop: Vector3i = worker._idle_behavior.goal
	_expect(stop.y == FLOOR.y and maxi(absi(stop.x - FLOOR.x), absi(stop.z - FLOOR.z)) == 1, "it walks to a place beside the cat, not onto it: %s for a cat on %s" % [stop, FLOOR])
	var inspection = load("res://scripts/components/DwarfInspection.gd")
	_expect(inspection.describe(worker).activity == "Going to pet Biscuit" and inspection.describe(worker).explanation.contains("Biscuit"), "the panel says it is going to the cat, by name: %s" % inspection.describe(worker).activity)
	await _step(6)
	_expect(cat.activity == "sitting" and cat.cell == HOME and cat.position.is_equal_approx(spot), "the cat sits where it was while the dwarf comes over")
	var toward: Vector3 = worker.global_position - cat.global_position
	_expect(absf(wrapf(cat.rotation.y - atan2(-toward.x, -toward.z), -PI, PI)) < .6, "and turns to face the dwarf")
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "petting", 12.0), "the dwarf arrives and begins to pet it")
	_expect(play.phase == "playing" and worker.current_cell() == stop and not worker.is_walking(), "it stands beside the cat, still")
	_expect(await _wait_for(func(): return cat.activity == "being_petted", 2.0), "the cat is being petted")
	_expect(inspection.describe(worker).activity == "Petting Biscuit" and inspection.describe(worker).explanation.contains("behind the ears"), "the panel says so: %s" % inspection.describe(worker).activity)
	var logical: Vector3 = worker.global_position
	var lowest := 0.0
	var tail_up := 0.0
	var head_up := 0.0
	var bobbed := 0.0
	var faced := PI
	var reach := -10.0
	var hands := {}
	var steady := true     # the cat stays on its place, under the one activity, all the while
	var still := true      # and so does the dwarf
	for i in 80:
		await _step(2)
		if worker._idle_behavior.state != "petting": break
		lowest = minf(lowest, worker._body.position.y)
		tail_up = minf(tail_up, cat.tail.rotation.x)
		head_up = maxf(head_up, cat.head.rotation.x)
		bobbed = maxf(bobbed, cat.visual.position.y)
		var gap: Vector3 = worker.global_position - cat.global_position
		faced = minf(faced, absf(wrapf(cat.rotation.y - atan2(-gap.x, -gap.z), -PI, PI)))
		var hand_z := maxf(worker._hand_l.position.z, worker._hand_r.position.z)
		reach = maxf(reach, hand_z)
		hands[snappedf(hand_z, .01)] = true
		steady = steady and cat.cell == HOME and cat.position.is_equal_approx(spot) and cat.activity == "being_petted"
		still = still and worker.global_position.is_equal_approx(logical) and worker.current_cell() == stop and not worker.is_walking()
	stats.crouch = snappedf(lowest, .01)
	_expect(lowest < -.4, "the dwarf crouches over the cat: its body sank %.2f" % lowest)
	_expect(hands.size() >= 6 and reach > .6, "and a hand strokes: %d places, out to %.2f" % [hands.size(), reach])
	_expect(still, "the dwarf's own place does not change")
	_expect(steady, "the cat holds still where it is, under one activity")
	_expect(faced < .3 and head_up > .1 and tail_up < -.3 and bobbed > .005, "and faces the dwarf, lifts its head, raises its tail and bobs: faced %.2f, head %.2f, tail %.2f, bob %.3f" % [faced, head_up, tail_up, bobbed])
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "waiting", 12.0), "the play ends by itself")
	var thought := _thought(worker)
	_expect(not thought.is_empty() and thought.points == 3 and thought.text == "Played with Biscuit" and thought.fields.name == "Biscuit" and absf(float(thought.hours) - 8.0) < .1,
		"a play that lasted leaves 'Played with Biscuit', +3 for 8 game hours: %s" % [thought])
	_expect(is_equal_approx(worker._mood.value(), before + .03), "and the dwarf's mood is three points up")
	_expect(play.played >= 6.0 and play.played < 10.2 and not play.active(), "it lasted six to ten seconds: %.1f" % play.played)
	_expect(worker._mood.pet_retry_hours > 2.9 and worker._mood.pet_retry_hours <= 3.0, "the same dwarf may play again in three game hours")
	await _step(4)
	_expect(cat.company.guest_count() == 0 and cat.activity != "being_petted", "the cat lets go, and is its own again")
	var told: Dictionary = worker.deeds.get("played_with_cat", {})
	_expect(told.get("fields", {}).get("pet", "") == "Biscuit", "the dwarf has something to tell: it played with the cat")
	var topic: Dictionary = social.pick_topic(worker, other, {})
	_expect(topic.code == "played_with_cat" and topic.telling == "Telling %s about Biscuit." % other.dwarf_name and topic.mime == "stroke" and topic.tone == "glad" and topic.picture == cat.icon() and ResourceLoader.exists(topic.picture),
		"and in a chat it tells of it, with the cat's own picture: %s" % [topic])
	_expect(social.pick_topic(worker, other, {}).code != "played_with_cat", "once to the same listener")
	_expect(worker._idle_behavior.state == "waiting" and not worker._idle_behavior.pet_play.active(), "the dwarf idles on")
	# Not again at once, whatever it looks for.
	_eager(worker)
	await _step(60)
	_expect(worker._idle_behavior.state != "to_pet" and cat.company.guest_count() == 0, "inside the three hours it does not go back to the cat")
	_patient(worker)


# ── Who may, and when not ────────────────────────────────────────────────────────────────────

func _test_rules() -> void:
	_settle_cat()
	_fresh(worker)
	_place(worker, Vector3i(44, 20, 50))
	await _step(2)
	social.rng.seed = 7
	var play = _play()
	_expect(play.start() and play.phase == "coming", "control: a dwarf with nothing to do and the cat near goes")
	worker._idle_behavior.cancel()
	_fresh(worker)
	_place(worker, Vector3i(44, 20, 50))
	social.now = 0.0
	play._retry_at = 0.0
	# Busy, hungry, tired, carrying, working or asleep: left to it.
	worker._food.value = .1
	_expect(not play.start(), "a hungry dwarf is left to its meal")
	worker._food.value = 1.0
	worker.sleep = .1
	_expect(not play.start(), "a tired dwarf is left to its bed")
	worker.sleep = 1.0
	var load_node := Node3D.new()
	worker._rig.carried_entries.append([load_node, "base:item:pine_log"])
	_expect(not play.start(), "a dwarf carrying something does not go")
	worker._rig.carried_entries.clear()
	load_node.free()
	worker.current_task_id = 4242
	_expect(not play.start(), "a dwarf with a job does not go")
	worker.current_task_id = -1
	worker._sleeping = true
	_expect(not play.start(), "a sleeper does not go")
	worker._sleeping = false
	# The cat: too far, on another level, busy, none at all.
	var elsewhere := Vector3i(70, 20, 50)
	_place(worker, elsewhere)
	_expect(not play.start(), "the cat is looked for within twelve blocks: this one is twenty away")
	_place(worker, Vector3i(44, 20, 50))
	worker.position.y += 1.0
	_expect(not play.start(), "and on the dwarf's own level")
	worker.position.y -= 1.0
	cat.busy = true
	_expect(not play.start() and cat.company.guest_count() == 0, "a cat with business of its own is left alone")
	cat.busy = false
	cat.hunger = .9   # the cat's own hunger (step 2): a hungry cat does not play
	_expect(not cat.wants_company() and not play.start() and cat.company.guest_count() == 0, "a hungry cat is left alone")
	cat.hunger = 0.0
	_expect(cat.wants_company(), "and a fed one is in the mood again")
	var no_social = worker.social
	worker.social = null
	_expect(not play.start(), "a dwarf without company's owner, as in a bare fixture, meets nobody")
	worker.social = no_social
	wildlife.animals.erase(cat)
	_expect(not play.start(), "in a scene with no cat nobody goes looking")
	wildlife.animals.append(cat)
	wildlife.remove_from_group("wildlife")
	_expect(not play.start(), "and in a scene with no wildlife owner at all")
	wildlife.add_to_group("wildlife")
	# No place to stand beside it: walled in.
	var rock: int = blocks.get_id(STONE)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if dx == 0 and dz == 0: continue
			for y in range(21, 25): world.set_block(FLOOR.x + dx, y, FLOOR.z + dz, rock)
	await _step(2)   # the navigation grid hears of a changed block at the end of the frame
	_expect(not play.start(), "with no clear place to stand beside the cat nobody goes")
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if dx == 0 and dz == 0: continue
			for y in range(21, 25): world.set_block(FLOOR.x + dx, y, FLOOR.z + dz, blocks.AIR_ID)
	await _step(2)
	_expect(play.start(), "and with it open again the dwarf goes")
	worker._idle_behavior.cancel()
	_ready_again()
	# Half the time, by the roll.
	social.config.pet.chance = 0.0
	_place(worker, Vector3i(44, 20, 50))
	_expect(not play.start() and cat.company.guest_count() == 0, "a roll that says no leaves the cat as it was")
	social.config.pet.chance = 1.0
	# A dwarf already beside it plays at once, a step later on the way.
	_place(worker, Vector3i(51, 20, 50))
	_expect(play.start() and worker._idle_behavior.state == "petting" and play.phase == "playing", "a dwarf already standing beside the cat does not walk")
	worker._idle_behavior.cancel()
	_fresh(worker)
	await _step(2)


# ── A play cut short ─────────────────────────────────────────────────────────────────────────

func _test_cut_short() -> void:
	_settle_cat()
	_fresh(worker)
	_place(worker, Vector3i(44, 20, 50))
	social.now = 100.0
	_play()._retry_at = 0.0
	# Called away on the walk over.
	_eager(worker)
	await _wait_for(func(): return worker._idle_behavior.state == "to_pet", 4.0)
	_expect(worker._idle_behavior.state == "to_pet" and cat.company.guest_count() == 1, "off to the cat")
	worker.walk_to(Vector3i(44, 20, 54))
	_expect(not _play().active() and cat.company.guest_count() == 0 and worker._idle_behavior.state == "waiting", "a walk order on the way over lets the cat go, and the dwarf is not stuck")
	await _wait_for(func(): return not worker.is_walking(), 6.0)
	_expect(_thought(worker).is_empty(), "a play that never began leaves nothing")
	_ready_again()
	# A few seconds in: too short to count, and may be tried again after twenty seconds.
	_settle_cat()
	_place(worker, Vector3i(44, 20, 50))
	_eager(worker)
	await _wait_for(func(): return worker._idle_behavior.state == "petting", 14.0)
	await _step(40)
	_expect(worker._idle_behavior.state == "petting" and _play().played > 1.5 and _play().played < 5.0 and cat.activity == "being_petted", "two seconds into the play")
	var retry_from: float = social.now
	worker._idle_behavior.cancel()
	_expect(_thought(worker).is_empty() and worker._mood.pet_retry_hours == 0.0, "a play cut short earlier leaves nothing and no three-hour wait")
	_expect(cat.company.guest_count() == 0, "and the cat lets go at once")
	await _step(2)
	_expect(cat.activity != "being_petted", "so the cat is not left posed")
	_place(worker, Vector3i(44, 20, 50))
	_eager(worker)
	await _step(200)
	_expect(worker._idle_behavior.state != "to_pet" and not _play().active() and social.now - retry_from < 20.0, "inside twenty seconds the dwarf does not try again")
	social.now = retry_from + 20.5
	await _step(6)
	_expect(worker._idle_behavior.state == "to_pet", "after twenty it does")
	worker._idle_behavior.cancel()
	_ready_again()
	# Past six seconds the play counts, however it ends.
	_settle_cat()
	_fresh(worker)
	_place(worker, Vector3i(44, 20, 50))
	social.now += 30.0
	_eager(worker)
	await _wait_for(func(): return worker._idle_behavior.state == "petting", 14.0)
	_play()._length = 10.0   # still running when it is cut
	await _wait_for(func(): return _play().played > 6.5, 12.0)
	var length: float = _play().played
	var asleep: bool = worker.dev_make_tired()
	await _step(2)
	_expect(asleep and worker.is_sleeping() and not _play().active() and cat.company.guest_count() == 0, "sleep ends a play as it ends any leisure")
	_expect(length > 6.0 and not _thought(worker).is_empty() and _thought(worker).points == 3, "a play of six seconds and more counts for +3, however it ends: %.1f s" % length)
	worker.sleep = 1.0
	worker._wake_up()
	_patient(worker)


# ── Nobody is claimed ────────────────────────────────────────────────────────────────────────

func _test_two_dwarves() -> void:
	_settle_cat()
	_fresh(worker)
	_fresh(other)
	social.now += 60.0
	_place(worker, Vector3i(44, 20, 50))
	_place(other, Vector3i(56, 20, 52))
	# Heads are two blocks wide: the one place to stand on each side of a cat is room for two when the spacing allows it.
	for agent in [worker, other]: agent._idle_behavior.config.spacing = 1.5
	_eager(worker)
	_eager(other)
	var most := [0]
	var both := await _wait_for(func():
		most[0] = maxi(most[0], cat.company.guest_count())
		return most[0] == 2 and worker._idle_behavior.state == "petting" and other._idle_behavior.state == "petting", 20.0)
	_expect(both, "two dwarves may play with the cat at once: nothing is reserved and nobody is stopped")
	_expect(cat.activity == "being_petted" and cat.cell == HOME, "and the cat stays for both")
	var stops: Array = [worker._idle_behavior.goal, other._idle_behavior.goal]
	_expect(stops[0] != stops[1], "each stands in a place of its own: %s" % [stops])
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "waiting" and other._idle_behavior.state == "waiting", 14.0), "both finish")
	_expect(not _thought(worker).is_empty() and not _thought(other).is_empty() and cat.company.guest_count() == 0, "each has the thought, and the cat has nobody")
	_place(other, Vector3i(90, 20, 90))
	_fresh(other)
	other._idle_behavior.config.spacing = 2.4


# ── The cat's own needs ──────────────────────────────────────────────────────────────────────

func _test_cat_busy() -> void:
	_settle_cat()
	_fresh(worker)
	_place(worker, Vector3i(44, 20, 50))
	social.now += 60.0
	_eager(worker)
	await _wait_for(func(): return worker._idle_behavior.state == "petting", 14.0)
	await _step(20)
	_expect(cat.activity == "being_petted", "the cat is played with")
	cat.busy = true   # it has business of its own: it lets the dwarf go
	await _step(2)
	_expect(cat.company.guest_count() == 0 and not _play().active() and worker._idle_behavior.state == "waiting" and cat.activity != "being_petted",
		"when the cat has business of its own it lets go, and the dwarf idles on")
	_expect(_thought(worker).is_empty(), "a play cut short that early leaves nothing")
	cat.busy = false
	worker._mood.pet_retry_hours = 0.0
	_patient(worker)


# ── The thought ──────────────────────────────────────────────────────────────────────────────

func _test_thought() -> void:
	var mood = worker._mood
	_fresh(worker)
	var base: float = mood.value()
	mood.record_pet("Biscuit")
	_expect(is_equal_approx(mood.value(), base + .03) and _thought(worker).points == 3 and mood.pet_retry_hours == 3.0, "a play is +3, and three hours' wait")
	var sheet: Dictionary = load("res://scripts/components/DwarfInspection.gd").describe(worker).mood
	_expect(sheet.thoughts.any(func(row: Dictionary) -> bool: return row.id == "played_with_cat" and row.text == "Played with Biscuit" and row.points == 3 and row.hours > 7.9),
		"the Mood tab lists it like any thought")
	mood.tick(4.0)
	var aged: float = _thought(worker).hours
	_expect(is_equal_approx(aged, 4.0) and mood.pet_retry_hours == 0.0, "the thought fades by game hours, and the wait is over after three")
	mood.record_pet("Biscuit")
	var rows: Array = mood.thoughts().filter(func(row: Dictionary) -> bool: return row.id == "played_with_cat")
	_expect(rows.size() == 1 and is_equal_approx(float(rows[0].hours), 8.0) and is_equal_approx(mood.value(), base + .03), "the next play renews it and never stacks")
	mood.record_chat("Birna", .03)
	_expect(is_equal_approx(mood.value(), base + .06), "it counts beside a chat: they are other company")
	mood.chat_hours = 0.0
	mood.chat_bonus = 0.0
	_expect(is_equal_approx(mood.pet_points(0), .03) and is_equal_approx(mood.pet_points(1), .04) and is_equal_approx(mood.pet_points(2), .05),
		"the bonus is a function of the bond's tier (CatBondTest has the bond itself): +3, and a point more for each step")
	mood.record_pet("Biscuit", 2)
	_expect(_thought(worker).points == 5, "a tier carries into the thought: %s" % [_thought(worker)])
	mood.tick(8.5)
	_expect(_thought(worker).is_empty() and is_equal_approx(mood.value(), base), "and it fades when its eight hours are up")
	var facts = load("res://scripts/components/GuideFacts.gd").new(self)
	facts.begin_tick()
	var none: int = facts.value("pet_played", "")
	mood.record_pet("Biscuit")
	facts.begin_tick()
	_expect(none == 0 and facts.value("pet_played", "") == 1 and load("res://scripts/components/FirstStepRules.gd").FACTS.has("pet_played"),
		"the guide counts the dwarves who have played with the cat lately: the tip's moment")
	_fresh(worker)


func _test_saves() -> void:
	var mood = worker._mood
	_fresh(worker)
	var saved: Dictionary = mood.serialize()
	_expect(not saved.has("pet_hours") and not saved.has("pet_bonus") and not saved.has("pet_with") and not saved.has("pet_retry_hours"), "a dwarf who has not played keeps nothing of it")
	mood.record_pet("Biscuit", 1)
	saved = JSON.parse_string(JSON.stringify(mood.serialize()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var rule: Dictionary = validator.get_script_constant_map()["SCENE"]["dwarves"]["roster"][0]["mood"]
	_expect(saved.has("pet_hours") and saved.pet_with == "Biscuit" and is_equal_approx(float(saved.pet_bonus), .04) and is_equal_approx(float(saved.pet_retry_hours), 3.0), "a play's hours, what it gave, whom it was with and the wait are kept while they last")
	_expect(validator._validate(saved, rule, "mood", {}).is_empty(), "the save check accepts them: %s" % validator._validate(saved, rule, "mood", {}))
	_fresh(worker)
	mood.restore(saved)
	var thought := _thought(worker)
	_expect(not thought.is_empty() and thought.points == 4 and thought.text == "Played with Biscuit" and is_equal_approx(float(thought.hours), 8.0) and is_equal_approx(mood.pet_retry_hours, 3.0),
		"they come back from a save: %s" % [thought])
	saved.erase("pet_hours")
	saved.erase("pet_bonus")
	saved.erase("pet_with")
	saved.erase("pet_retry_hours")
	mood.restore(saved)
	_expect(_thought(worker).is_empty() and mood.pet_retry_hours == 0.0 and mood.pet_with == "", "a save from before the cat loads with none of it")
	var odd: Dictionary = JSON.parse_string(JSON.stringify(mood.serialize()))
	odd.pet_hours = 99.0
	odd.pet_retry_hours = 99.0
	mood.restore(odd)
	_expect(mood.pet_hours == 8.0 and mood.pet_retry_hours == 3.0, "hours past what a thought lasts are clamped")
	_fresh(worker)


# ── What is said about it ────────────────────────────────────────────────────────────────────

func _test_words() -> void:
	var journal = root.get_node("ColonyJournal")
	var mood = worker._mood
	_expect(journal.line_codes().has("played_with_cat") and journal.config.lines.played_with_cat.size() >= 3, "the journal has lines for the thought, three or four")
	_expect(mood.thought_text("played_with_cat", {"name": "Biscuit"}) == "Played with Biscuit", "the thought's words fill the cat's name")
	journal.clear_runtime_state()
	_fresh(worker)
	mood.record_pet("Biscuit")
	journal.note(worker, _thought(worker))
	var line: Dictionary = journal.lines()[0]
	_expect(line.text == "Played with Biscuit" and line.tone == "praise" and not String(line.words).is_empty() and not String(line.words).contains("{"), "a journal line names the cat and leaves no field unfilled: %s" % line.words)
	var named := 0
	for words: String in journal.config.lines.played_with_cat:
		if words.contains("{name}"): named += 1
	_expect(named >= 2, "the lines speak of the cat by name")
	journal.clear_runtime_state()
	_fresh(worker)
