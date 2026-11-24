extends "res://scripts/tests/DwarfPetPlayTest.gd"

## The bond (doc 321, step 4; doc 41, "Company"; doc 45): each dwarf has 0 to 100 points with the colony's cat,
## kept on the cat and never falling; 5 for a play that lasted (a cut-short one gives nothing), 2 for a night
## with the cat curled up beside the bed; Friend from 20 and Best friend from 60; the cat's person is the Friend or
## better with the most points, the first to get there on a tie. A play is thanked by the tier AFTER its points (3,
## 4 and 5 happiness), and a rise is said once in Events with Locate to the dwarf. While its person is lying down the
## cat goes beside their bed, through a bedroom's doorway if it must, curls up and stays until they wake; eating and a
## dwarf's company come first, and a person who is not its person does not draw it. A night that ends with the cat
## within 2.5 blocks leaves "Slept near Biscuit" (+3 for 12 game hours, never stacked) and 2 bond points; a wake with
## the cat out of reach leaves nothing. The card says who it likes best and who it knows, a dwarf's sheet how they
## stand with it, and Rename on its card names it anew in the settlement's rules. Bonds, the thought and the cat's
## place round-trip a save. Real terrain, real dwarves (the real sleep from the first step to the last), real
## wildlife owner, furniture (a bed, a door and a bedroom), Events, the explorer and its windows.
const BED := "base:furniture:log_bed"
const DOOR := "base:furniture:door_2"
const BED_AT := Vector3i(62, 20, 64)       # a 4 by 3 bed: cells x 62..65, z 64..66
const DOOR_AT := Vector3i(63, 20, 60)      # a doorway two wide, x 63 and 64, in the bedroom's south wall z 60
const ROOM := Rect2i(60, 60, 10, 10)       # x 60..69, z 60..69: walls on the edge, a roof at y 25
const ASLEEP_AT := Vector3(63.5, 21.0, 62.5)
var events_log
var drops
var rooms
var bonds_script
var third
var bed_piece
var door_piece
var seen := {}


func _run() -> void:
	create_timer(170).timeout.connect(func(): push_error("CatBondTest timed out"); quit(1))
	for service in ["SaveManager", "TaskManager", "RoomManager", "WorldClock"]: root.get_node(service).set_process(false)
	tasks = root.get_node("TaskManager")
	rooms = root.get_node("RoomManager")
	clock_node = root.get_node("WorldClock")
	clock_node.set_paused(false)
	clock_node.set_speed(1)
	clock_node.hour = 8.0
	events_log = root.get_node("EventLog")
	events_log.set_process(false)
	events_log.clear_runtime_state()
	bonds_script = load("res://scripts/components/CatBonds.gd")
	pose = load("res://scripts/components/DwarfPetPose.gd")
	talk_pose = load("res://scripts/components/DwarfTalkPose.gd")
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
	social = load("res://scripts/components/DwarfSocial.gd").new()
	social.config = social.config.duplicate(true)
	social.config.pet.chance = 1.0
	social.config.chat.chance = 0.0
	cat = _make_cat()
	worker = _spawn(701, Vector3i(44, 20, 50))
	other = _spawn(702, Vector3i(90, 20, 90))
	third = _spawn(703, Vector3i(90, 20, 40))
	_test_data()
	_test_bonds()
	_test_tiers_and_thoughts()
	await _test_a_play()
	_test_events()
	await _build_bedroom()
	await _test_a_night()
	await _test_yielding()
	await _test_no_person()
	await _test_out_of_reach()
	_test_thought()
	_test_deed_and_journal()
	_test_card()
	await _test_sheet()
	await _test_rename()
	await _test_saves()
	for failure in failures: push_error(failure)
	print("CAT_BOND_OK: %s" % [stats] if failures.is_empty() else "CAT_BOND_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── Helpers ──────────────────────────────────────────────────────────────────────────────────

## The cat with no bonds, and the dwarves with no thoughts of it.
func _clean() -> void:
	cat.bonds.restore({})
	for agent in dwarves: _fresh(agent)
	for agent in dwarves:
		agent._mood.cat_sleep_hours = 0.0
		agent._mood.cat_sleep_with = ""
	events_log.clear_runtime_state()


## Game steps of a twentieth of a second, noting every cell the cat stood in, until `done` says so or `seconds` pass.
func _until(done: Callable, seconds: float) -> bool:
	for i in int(seconds / .1):
		await _step(2)
		seen[cat.cell] = true
		if done.call(): return true
	return false


## The cells within `reach` blocks of the bed's cells along the ground, that the cat could not be standing in when it
## lies beside the bed (the bed itself).
func _gap_to_bed(cell: Vector3i) -> float:
	var nearest := INF
	for bed_cell: Vector3i in bed_piece.cells: nearest = minf(nearest, Vector2(cell.x - bed_cell.x, cell.z - bed_cell.z).length())
	return nearest


func _lying_stand() -> Vector3i:
	return worker._rest_behavior.lying_place().stand


func _event(code: String) -> Array:
	return events_log.entries().filter(func(entry: Dictionary) -> bool: return entry.line == code)


# ── The data ─────────────────────────────────────────────────────────────────────────────────

func _test_data() -> void:
	var bond: Dictionary = wildlife.cat_definition.bond
	_expect(int(bond.max_points) == 100 and int(bond.points.play) == 5 and int(bond.points.night) == 2 and int(bond.person_tier) == 1,
		"a bond is 0 to 100, 5 a play and 2 a night: %s" % [bond])
	_expect(bond.tiers.map(func(tier: Dictionary) -> Array: return [tier.code, int(tier.from)]) == [["acquaintance", 0], ["friend", 20], ["best_friend", 60]],
		"three tiers, Friend from 20 and Best friend from 60: %s" % [bond.tiers])
	for tier: Dictionary in bond.tiers:
		_expect(wildlife.words_of("bond", tier.code) != tier.code and not wildlife.words_of("bond", tier.code).is_empty(), "the tier '%s' has its words, which are data: %s" % [tier.code, wildlife.words_of("bond", tier.code)])
		var line := String(tier.get("rise", ""))
		_expect(line.is_empty() or events_log.line_codes().has(line), "a rise to '%s' has its line in Events: %s" % [tier.code, line])
	_expect(wildlife.words_of("bond", "friend") == "Friend" and wildlife.words_of("bond", "best_friend") == "Best friend" and wildlife.words_of("bond", "acquaintance") == "Acquaintance", "the tiers' words")
	_expect(wildlife.words_of("activity", "going_to_bed") == "Going to bed", "the trip to the bed has its words")
	var sleep: Dictionary = wildlife.cat_definition.sleep
	_expect(float(sleep.within) == 2.0 and float(sleep.near) == 2.0 and int(sleep.radius) == 40 and sleep.route.has("nodes"), "the cat lies within 2 blocks of the bed, looking for the way within 40: %s" % [sleep])
	var mood: Dictionary = tasks.get_config_section("mood").cat_sleep
	_expect(is_equal_approx(float(mood.bonus), .03) and is_equal_approx(float(mood.duration_hours), 12.0) and is_equal_approx(float(mood.near_blocks), 2.5),
		"waking with the cat near is +3 for 12 game hours, near being 2.5 blocks: %s" % [mood])
	_expect(is_equal_approx(float(tasks.get_config_section("mood").pet.tier_step), .01), "a play's thought grows a point with each tier")
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var pet_rule: Dictionary = validator.get_script_constant_map()["CAT"]["pet"]
	_expect(pet_rule.has("?bonds"), "the save check knows the cat's optional bonds")
	var mood_rule: Dictionary = validator.get_script_constant_map()["SCENE"]["dwarves"]["roster"][0]["mood"]
	for key: String in ["?cat_sleep_hours", "?cat_sleep_with"]: _expect(mood_rule.has(key), "the save check knows the mood's optional %s" % key)
	var journal = root.get_node("ColonyJournal")
	_expect(journal.line_codes().has("slept_near_cat") and journal.config.lines.slept_near_cat.size() >= 3 and journal.config.lines.slept_near_cat.any(func(line: String) -> bool: return line.contains("{name}")),
		"the journal has lines for the morning thought, some naming the cat")
	var topic: Dictionary = social.words.topics.get("slept_near_cat", {})
	_expect(not topic.is_empty() and topic.mime in talk_pose.MIMES and String(topic.picture) == "pet" and String(topic.telling).contains("{pet}"), "waking beside the cat is something a dwarf can tell, with the cat's own picture: %s" % [topic])
	var rows: Array = []
	for row_topic: Dictionary in root.get_node("UIRegistry").get_how_to_play().topics:
		if row_topic.id == "dwarves": rows = row_topic.rows.filter(func(row: Dictionary) -> bool: return row.title == "The cat")
	_expect(rows.size() == 1 and String(rows[0].text).length() in range(20, 281) and String(rows[0].text).contains("better friends") and String(rows[0].text).contains("bed"),
		"How to play says the bond and the bed in the cat's row, within the limits: %s" % [rows[0].text.length() if not rows.is_empty() else "no row"])
	var note: String = load("res://scripts/ui/FoundingCard.gd").NOTE
	_expect(note.contains("settlement") and note.contains("Colony") and note.contains("cat") and note.contains("card"), "the founding card's note is true of both names: %s" % note)
	var tips: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/guide/tips.json")).tips.filter(func(tip: Dictionary) -> bool: return tip.id == "pet_cat")
	_expect(tips.size() == 1 and String(tips[0].text).contains("who it likes best"), "the tip still promises who it likes best, which the card now says")


# ── CatBonds on its own ──────────────────────────────────────────────────────────────────────

func _test_bonds() -> void:
	var bonds = bonds_script.new(wildlife.cat_definition.bond)
	_expect(bonds.points(1) == 0 and bonds.tier(1) == 0 and bonds.person() == -1 and bonds.known().is_empty() and bonds.serialize().is_empty(),
		"a dwarf the cat does not know has no points, is an Acquaintance, and there is no person and nothing to save")
	for points in [0, 19]: _expect(bonds.tier_of(points) == 0, "%d points is an Acquaintance" % points)
	for points in [20, 59]: _expect(bonds.tier_of(points) == 1, "%d points is a Friend" % points)
	for points in [60, 100]: _expect(bonds.tier_of(points) == 2, "%d points is a Best friend" % points)
	_expect(bonds.code_of(0) == "acquaintance" and bonds.code_of(1) == "friend" and bonds.code_of(2) == "best_friend" and bonds.rise_line(0).is_empty()
		and bonds.rise_line(1) == "cat_friend" and bonds.rise_line(2) == "cat_best_friend", "the tiers' codes and the lines a rise says")
	_expect(bonds.add(1, 5) == -1 and bonds.points(1) == 5, "five points is no rise")
	for step in 2: bonds.add(1, 5)
	_expect(bonds.points(1) == 15 and bonds.add(1, 4) == -1 and bonds.points(1) == 19, "up to 19 it is no rise")
	_expect(bonds.add(1, 1) == 1 and bonds.tier(1) == 1 and bonds.points(1) == 20, "the point that makes 20 is a rise to Friend, and says which tier")
	_expect(bonds.add(1, 5) == -1 and bonds.points(1) == 25, "within a tier there is no rise")
	_expect(bonds.add(1, 40) == 2 and bonds.points(1) == 65 and bonds.tier(1) == 2, "a rise to Best friend says so")
	_expect(bonds.add(1, 500) == -1 and bonds.points(1) == 100 and bonds.add(1, 5) == -1 and bonds.points(1) == 100, "a bond never holds more than 100")
	_expect(bonds.add(1, -5) == -1 and bonds.add(1, 0) == -1 and bonds.points(1) == 100, "nothing takes points away: a bond never falls")
	_expect(bonds.add(2, 0) == -1 and bonds.points(2) == 0 and bonds.known().size() == 1, "no points is no bond")
	# The person: the most points, a Friend or better; the first to get there on a tie.
	bonds = bonds_script.new(wildlife.cat_definition.bond)
	bonds.add(10, 15)
	_expect(bonds.person() == -1, "an Acquaintance is nobody's person: the cat has none yet")
	bonds.add(20, 20)
	bonds.add(10, 5)
	_expect(bonds.person() == 20, "of two Friends on 20 points the one who got there first is its person: 20 before 10")
	bonds.add(10, 5)
	_expect(bonds.person() == 10, "the one with more points is: 10 has 25")
	bonds.add(20, 5)
	_expect(bonds.person() == 10 and bonds.points(10) == bonds.points(20), "a dwarf who draws level does not take the place: 10 got to 25 first")
	bonds.add(20, 2)
	_expect(bonds.person() == 20, "and one who passes does")
	_expect(bonds.known().map(func(entry: Dictionary) -> int: return entry.dwarf) == [20, 10] and bonds.known()[0].tier == 1, "known lists its person first")
	bonds.add(30, 5)
	bonds.add(40, 10)
	_expect(bonds.known().map(func(entry: Dictionary) -> int: return entry.dwarf) == [20, 10, 40, 30], "then the rest by their points, so the Friends come before the Acquaintances")
	# Saving: the order a tie is decided by survives, and what is wrong in a save does no harm.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(bonds.serialize()))
	_expect(saved.bonds.map(func(entry: Dictionary) -> Array: return [int(entry.dwarf), int(entry.points)]) == [[10, 25], [20, 27], [30, 5], [40, 10]],
		"the bonds are kept in the order each last gained points, so a tie goes the same way after a load: %s" % [saved])
	var again = bonds_script.new(wildlife.cat_definition.bond)
	again.restore(saved)
	_expect(again.known() == bonds.known() and again.person() == 20, "they come back from a save as they were")
	again.add(10, 2)
	_expect(again.person() == 20 and again.points(10) == 27, "and a tie after a load goes the way it would have gone: 20 got to 27 first")
	again.restore({"bonds": [{"dwarf": 5, "points": 500}, {"dwarf": 5, "points": 7}, {"dwarf": -2, "points": 7}, {"dwarf": 6, "points": 0}, {"dwarf": 7, "points": -3}, {"dwarf": 8, "points": 9}]})
	_expect(again.points(5) == 100 and again.points(8) == 9 and again.known().size() == 2 and again.points(-2) == 0 and again.points(7) == 0 and again.points(6) == 0,
		"too many points are held at 100, a dwarf listed twice keeps its first entry and what is not a bond is left out")
	again.restore({})
	_expect(again.known().is_empty() and again.person() == -1, "a save from before the bond restores none")


# ── Tiers and thoughts ───────────────────────────────────────────────────────────────────────

## A play is thanked by the tier AFTER its points: 3, 4 and 5 happiness for an Acquaintance, a Friend and a Best friend.
func _test_tiers_and_thoughts() -> void:
	_clean()
	_settle_cat()
	cat.bonds.add(worker.dwarf_id, 15)
	cat.bonds.add(other.dwarf_id, 55)
	var results := []
	for agent in [third, worker, other]:
		cat.company.welcome(agent)
		var tier: int = cat.company.finish_play(agent.dwarf_id, 8.0)
		agent._mood.record_pet("Biscuit", tier)
		results.append([tier, cat.bonds.points(agent.dwarf_id), _thought(agent).points, cat.company.is_with(agent.dwarf_id)])
	_expect(results == [[0, 5, 3, false], [1, 20, 4, false], [2, 60, 5, false]],
		"a play adds 5 and lets the dwarf go, and the thought is of the tier it makes: 0, 1 and 2 give +3, +4 and +5: %s" % [results])
	cat.company.welcome(third)
	cat.company.release(third.dwarf_id)
	_expect(cat.bonds.points(third.dwarf_id) == 5 and not cat.company.is_with(third.dwarf_id), "a play cut short (release) adds nothing")
	var before: int = cat.bonds.points(other.dwarf_id)
	cat.company.finish_play(other.dwarf_id, 8.0)
	_expect(cat.bonds.points(other.dwarf_id) == mini(100, before + 5), "each play adds five more")
	_clean()


## A play through the real idle behaviour: the dwarf walks over, pets the cat and is a Friend, and is thanked as one.
func _test_a_play() -> void:
	_clean()
	_settle_cat()
	social.now += 60.0
	cat.bonds.add(worker.dwarf_id, 15)
	_place(worker, Vector3i(44, 20, 50))
	_eager(worker)
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "petting", 14.0), "a dwarf with the cat near goes to pet it")
	_expect(cat.bonds.points(worker.dwarf_id) == 15, "the bond waits for the play to end")
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "waiting" and not _play().active(), 14.0), "the play ends")
	var thought := _thought(worker)
	_expect(cat.bonds.points(worker.dwarf_id) == 20 and cat.bonds.tier(worker.dwarf_id) == 1 and thought.points == 4 and thought.text == "Played with Biscuit",
		"a play that lasted adds 5 (15 to 20 makes a Friend) and the dwarf is thanked as one, +4: %s points %d" % [thought, cat.bonds.points(worker.dwarf_id)])
	_patient(worker)
	social.now += 30.0
	_play()._retry_at = 0.0
	worker._mood.pet_retry_hours = 0.0
	_settle_cat()
	_place(worker, Vector3i(44, 20, 50))
	_eager(worker)
	await _wait_for(func(): return worker._idle_behavior.state == "petting", 14.0)
	await _step(40)
	worker._idle_behavior.cancel()
	_expect(cat.bonds.points(worker.dwarf_id) == 20, "a play cut short on the way gives the bond nothing")
	_patient(worker)
	worker._mood.pet_retry_hours = 0.0
	stats.play_points = cat.bonds.points(worker.dwarf_id)


# ── A rise is an event ───────────────────────────────────────────────────────────────────────

func _test_events() -> void:
	_clean()
	cat.bonds.add(worker.dwarf_id, 15)
	events_log.clear_runtime_state()
	cat.add_bond(worker.dwarf_id, "play")
	var friends := _event("cat_friend")
	_expect(friends.size() == 1 and friends[0].kind == "colony" and friends[0].fields == {"pet": "Biscuit", "name": worker.dwarf_name} and friends[0].picture == cat.icon()
		and friends[0].dwarves == [worker.dwarf_id], "Events says the dwarf and the cat are friends, with the cat's icon and Locate to the dwarf: %s" % [friends])
	_expect(friends[0].text == "Biscuit and %s are friends now." % worker.dwarf_name and not friends[0].has("place"), "in words: %s" % friends[0].text)
	_expect(tasks.get_agent(int(friends[0].dwarves[0])) == worker, "and Locate finds the dwarf in the colony")
	cat.add_bond(worker.dwarf_id, "play")
	cat.add_bond(worker.dwarf_id, "night")
	_expect(_event("cat_friend").size() == 1 and _event("cat_best_friend").is_empty(), "within the tier it says nothing more: once for each rise")
	for step in 9: cat.add_bond(worker.dwarf_id, "play")
	var best := _event("cat_best_friend")
	_expect(cat.bonds.points(worker.dwarf_id) == 72 and best.size() == 1 and _event("cat_friend").size() == 1 and best[0].text == "Biscuit and %s are best friends now." % worker.dwarf_name
		and best[0].dwarves == [worker.dwarf_id], "the rise to Best friend is said too, once: %s" % [best.map(func(entry: Dictionary) -> String: return entry.text)])
	cat.add_bond(other.dwarf_id, "play")
	_expect(events_log.entries().size() == 2, "an Acquaintance's first points are no news")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(events_log.serialize_state()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var rule: Dictionary = validator.get_script_constant_map()["SCENE"]["events"]
	_expect(validator._validate(saved, rule, "events", {"event_lines": events_log.line_codes()}).is_empty(), "the entries pass the save check: %s" % validator._validate(saved, rule, "events", {"event_lines": events_log.line_codes()}))
	cat.bonds.restore({})
	cat.bonds.add(worker.dwarf_id, 15)
	tasks.deregister_dwarf(worker.dwarf_id)
	events_log.clear_runtime_state()
	cat.add_bond(worker.dwarf_id, "play")
	_expect(events_log.entries().is_empty() and cat.bonds.tier(worker.dwarf_id) == 1, "a dwarf the colony no longer has is kept in the bond and said nothing of")
	tasks.register_dwarf(worker)
	_clean()


# ── The bedroom ──────────────────────────────────────────────────────────────────────────────

func _build_bedroom() -> void:
	var stone: int = blocks.get_id(STONE)
	for x in range(ROOM.position.x, ROOM.end.x):
		for z in range(ROOM.position.y, ROOM.end.y):
			for y in range(21, 26):
				if x in [63, 64] and z == 60 and y < 25: continue
				if x in [60, 69] or z in [60, 69] or y == 25: world.set_block(x, y, z, stone)
	drops = load("res://scripts/systems/ItemDropManager.gd").new()
	scene.add_child(drops)
	furniture = load("res://scripts/systems/FurniturePlacementController.gd").new()
	furniture.name = "Furniture"
	scene.add_child(furniture)
	furniture.set_process(false)
	furniture.install_now(DOOR, DOOR_AT, 0)
	furniture.install_now(BED, BED_AT, 0)
	for piece in furniture.get_installed_pieces():
		if piece.furniture_key == BED: bed_piece = piece
		else: door_piece = piece
	rooms._rebuild_all_rooms()
	await process_frame
	await process_frame
	_expect(bed_piece != null and door_piece != null and bed_piece.cells.size() == 12 and rooms.is_door_cell(Vector3i(63, 20, 60)) and rooms.is_door_cell(Vector3i(64, 20, 60)),
		"a bedroom with a bed in it and a doorway two wide: %s %s" % [bed_piece.cells.size() if bed_piece != null else "no bed", rooms.is_door_cell(Vector3i(63, 20, 60))])


# ── A night ──────────────────────────────────────────────────────────────────────────────────

## The cat's person lies down in a bed in a bedroom it must go through a doorway to reach: the cat comes (leaving a nap),
## goes round the room to a cell beside the bed, curls up there and stays; the dwarf wakes with it near and is glad of
## it, and the cat gets on with its day.
func _test_a_night() -> void:
	_clean()
	_settle_cat()   # napping at its home for a long while, ten blocks from the door
	cat.bonds.add(worker.dwarf_id, 25)
	cat.bonds.add(other.dwarf_id, 10)
	_expect(cat.bonds.person() == worker.dwarf_id, "the worker is its person")
	await _step(10)
	_expect(cat.activity == "napping" and cat.cell == HOME, "the cat naps at home while its person is up")
	worker.position = ASLEEP_AT
	worker._begin_sleep()
	_expect(await _until(func(): return worker.is_resting() and worker._rest_behavior.bed_rest.bed == bed_piece, 30.0), "the worker goes to the bed and sleeps in it")
	var place: Dictionary = worker._rest_behavior.lying_place()
	var stand: Vector3i = place.stand
	_expect(place.cells == bed_piece.cells and stand.y == 20 and not stand in bed_piece.cells, "the sleeper's place is the bed's cells and the cell it wakes on: %s" % [stand])
	seen.clear()
	_expect(await _until(func(): return cat.activity == "going_to_bed", 8.0), "the sleeping person draws the cat: it sets off, leaving its nap (%s)" % cat.activity)
	_expect(wildlife.words_of("activity", cat.activity) == "Going to bed", "the card says it is going to bed")
	var beside: bool = await _until(func(): return cat.activity == "napping" and _gap_to_bed(cat.cell + Vector3i.DOWN) <= 2.0, 60.0)
	var cell: Vector3i = cat.cell
	var floor_cell := cell + Vector3i.DOWN
	_expect(beside, "the cat curls up within two blocks of the bed: %s, bed at %s (%.1f)" % [cell, BED_AT, _gap_to_bed(floor_cell)])
	_expect(seen.has(Vector3i(63, 21, 60)) or seen.has(Vector3i(64, 21, 60)), "it went through the doorway to get there")
	_expect(not floor_cell in bed_piece.cells and floor_cell != stand and not rooms.is_door_cell(floor_cell) and cell.y == 21, "on its own cell: not the bed, not the dwarf's, not a doorway")
	_expect(Vector2(floor_cell.x - stand.x, floor_cell.z - stand.z).length() <= 2.0 and cat.is_near(worker.global_position, 2.5), "and within two blocks of where the dwarf wakes, so near it when it does: %.2f" % Vector2(floor_cell.x - stand.x, floor_cell.z - stand.z).length())
	_expect(floor_cell.x in range(60, 70) and floor_cell.z in range(60, 70), "inside the bedroom: %s" % [floor_cell])
	stats.night_cell = cell
	# It stays while they sleep.
	var stayed := true
	for i in 100:
		await _step(2)
		stayed = stayed and cat.cell == cell and cat.activity == "napping"
	_expect(stayed and worker.is_sleeping(), "it stays curled up there while the dwarf sleeps")
	# Waking, with the cat near: the thought, the night's two points and something to talk of.
	var points: int = cat.bonds.points(worker.dwarf_id)
	_expect(_thought(worker, "slept_near_cat").is_empty(), "no morning thought yet")
	worker._sleep_hours_left = 0.02
	_expect(await _until(func(): return not worker.is_sleeping(), 12.0), "the dwarf's night ends and it wakes")
	var morning := _thought(worker, "slept_near_cat")
	_expect(not morning.is_empty() and morning.points == 3 and morning.text == "Slept near Biscuit" and morning.fields == {"name": "Biscuit"} and absf(float(morning.hours) - 12.0) < .2,
		"it wakes with 'Slept near Biscuit', +3 for 12 game hours: %s" % [morning])
	_expect(cat.bonds.points(worker.dwarf_id) == points + 2, "and the night is two points more of the bond: %d" % cat.bonds.points(worker.dwarf_id))
	_expect(worker.deeds.has("slept_near_cat") and worker.deeds.slept_near_cat.fields == {"pet": "Biscuit", "pet_picture": cat.icon()}, "the dwarf has something to tell")
	var topic: Dictionary = social.pick_topic(worker, other, {})
	_expect(topic.code == "slept_near_cat" and topic.telling == "Telling %s how Biscuit slept by their bed." % other.dwarf_name and topic.mime == "sleep" and topic.tone == "glad" and topic.picture == cat.icon(), "and in a chat it tells of it, with the cat's own picture: %s" % [topic])
	# The cat goes on with its day once they are up.
	_expect(await _until(func(): return cat.activity != "napping" or cat.cell != cell, 8.0), "once the dwarf is up the cat goes on with its day: %s" % cat.activity)
	_expect(not worker.is_sleeping() and worker._mood.value() > .5 + .029, "the dwarf's mood is lifted by it")
	stats.morning = morning.points
	# It is not kept in the bedroom: its wander drifts it home and out through the doorway (slowly: two minutes of play
	# took it to the wall's far side, twelve blocks from home).
	_expect(await _until(func(): return not ROOM.has_point(Vector2i(cat.cell.x, cat.cell.z)), 150.0), "once its person is up the cat finds its own way out of the bedroom: %s (%s)" % [cat.cell, cat.activity])
	stats.out_of_the_room = cat.cell
	worker.sleep = 1.0
	_patient(worker)


## A hungry cat and a cat a dwarf is playing with are not drawn from what they are doing; they go when they are free.
func _test_yielding() -> void:
	_clean()
	_settle_cat()
	cat.bonds.add(worker.dwarf_id, 25)
	var order: Array = cat.behaviors.map(func(behavior) -> String: return behavior.get_script().resource_path.get_file())
	_expect(order == ["CatFeeding.gd", "CatCompany.gd", "CatSleepBeside.gd", "CatWander.gd"], "the cat's order is eating, company, lying beside its person's bed, then the wander: %s" % [order])
	# A meal (a stand-in way that holds the cat as a meal does) comes first.
	var script := GDScript.new()
	script.source_code = "extends \"res://scripts/components/CatBehavior.gd\"\nvar frames := 0\nfunc tick(cat: Node3D, _seconds: float, _hours: float) -> bool:\n\tif frames <= 0: return false\n\tframes -= 1\n\tcat.hold(\"eating\", 1.0)\n\treturn true\n"
	script.reload()
	var meal = script.new()
	cat.behaviors.insert(0, meal)
	meal.frames = 80   # eight seconds
	var spot: Vector3i = cat.cell
	worker.position = ASLEEP_AT
	worker._begin_sleep()
	_expect(await _until(func(): return worker.is_resting(), 30.0), "the person lies down")
	var went := false
	for i in 30:
		await _step(2)
		went = went or cat.activity == "going_to_bed" or cat.cell != spot
	_expect(not went and cat.activity == "eating", "a cat at its meal does not go: it is left to eat (%s)" % cat.activity)
	_expect(await _until(func(): return cat.activity == "going_to_bed" or cat.activity == "napping" and cat.cell != spot, 12.0), "and when the meal is over it goes (%s)" % cat.activity)
	cat.behaviors.erase(meal)
	# A guest comes first too: the cat sits for a dwarf that has set out to play, and goes when it lets go.
	worker._wake_up()
	worker._rest_behavior.cancel()
	_settle_cat()
	cat.company.welcome(third)
	await _step(4)
	worker.position = ASLEEP_AT
	worker._begin_sleep()
	_expect(await _until(func(): return worker.is_resting(), 30.0), "the person lies down again")
	spot = cat.cell
	var moved := false
	for i in 40:
		await _step(2)
		cat.company.begin_play(third)   # the dwarf is playing: the cat is held for it
		moved = moved or cat.cell != spot
	_expect(not moved and cat.activity == "being_petted", "a cat being played with stays for the play, and is not drawn away (%s)" % cat.activity)
	cat.company.release(third.dwarf_id)
	_expect(await _until(func(): return cat.activity == "napping" and cat.cell != spot, 60.0), "and goes beside the bed when the dwarf lets go (%s)" % cat.activity)
	# Hungry with no way to eat (no fish in store, no water, nothing to hunt): it still goes, there being nothing else to do.
	cat.hunger = .6
	_expect(cat.appetite() == "hungry" and not cat.wants_company(), "a hungry cat is not in the mood for company")
	cat.hunger = 0.0
	worker._wake_up()
	worker._rest_behavior.cancel()
	_clean()


## Only its person draws it: a dwarf it knows as a Friend and no more, or a Friend who is not the one it likes best, does not.
func _test_no_person() -> void:
	_clean()
	_settle_cat()
	cat.bonds.add(worker.dwarf_id, 15)
	_expect(cat.bonds.person() == -1, "an Acquaintance is not its person")
	worker.position = ASLEEP_AT
	worker._begin_sleep()
	_expect(await _until(func(): return worker.is_resting(), 30.0), "the worker lies down")
	var drawn := false
	for i in 60:
		await _step(2)
		drawn = drawn or cat.activity == "going_to_bed"
	_expect(not drawn and cat.cell == HOME, "a dwarf that is only an Acquaintance does not draw the cat (%s at %s)" % [cat.activity, cat.cell])
	cat.bonds.add(other.dwarf_id, 40)
	cat.bonds.add(worker.dwarf_id, 10)
	_expect(cat.bonds.person() == other.dwarf_id and cat.bonds.tier(worker.dwarf_id) == 1, "a Friend who is not the one it likes best is not its person")
	for i in 60:
		await _step(2)
		drawn = drawn or cat.activity == "going_to_bed"
	_expect(not drawn and cat.cell == HOME, "and does not draw it either")
	worker._wake_up()
	worker._rest_behavior.cancel()
	_clean()


## The way to the bed shut: the cat cannot come, waits and looks again later, and the dwarf wakes with no cat near: no
## thought, no points, nothing said, and no harm to the cat.
func _test_out_of_reach() -> void:
	_clean()
	_settle_cat()
	cat.bonds.add(worker.dwarf_id, 25)
	var stone: int = blocks.get_id(STONE)
	for x in [63, 64]:
		for y in range(21, 25): world.set_block(x, y, 60, stone)
	furniture._teardown_installed(door_piece.installed_id, false)
	await _step(4)
	worker.position = ASLEEP_AT
	worker._begin_sleep()
	_expect(await _until(func(): return worker.is_resting(), 30.0), "the worker lies down in the shut room")
	var came := false
	for i in 150:
		await _step(2)
		came = came or cat.activity == "napping" and _gap_to_bed(cat.cell + Vector3i.DOWN) <= 2.0
	_expect(not came and cat.cell.x < 60, "a cat that cannot get in does not come, and stays outside: %s %s" % [cat.cell, cat.activity])
	var sleep_behavior = cat.behaviors[2]
	_expect(sleep_behavior._wait > 0.0 and sleep_behavior._route == null, "it waits to look again later")
	var points: int = cat.bonds.points(worker.dwarf_id)
	events_log.clear_runtime_state()
	worker._sleep_hours_left = 0.02
	_expect(await _until(func(): return not worker.is_sleeping(), 12.0), "the dwarf wakes")
	_expect(_thought(worker, "slept_near_cat").is_empty() and cat.bonds.points(worker.dwarf_id) == points and not worker.deeds.has("slept_near_cat") and events_log.entries().is_empty(),
		"with no cat near, a wake gives nothing and costs nothing")
	# Open again, the next night it comes.
	for x in [63, 64]:
		for y in range(21, 25): world.set_block(x, y, 60, blocks.AIR_ID)
	furniture.install_now(DOOR, DOOR_AT, 0)
	for piece in furniture.get_installed_pieces():
		if piece.furniture_key == DOOR: door_piece = piece
	rooms._rebuild_all_rooms()
	await _step(4)
	worker.sleep = 1.0
	_clean()


# ── The thought ──────────────────────────────────────────────────────────────────────────────

func _test_thought() -> void:
	_clean()
	var mood = worker._mood
	var base: float = mood.value()
	mood.record_cat_sleep("Biscuit")
	_expect(is_equal_approx(mood.value(), base + .03) and _thought(worker, "slept_near_cat").points == 3 and mood.cat_sleep_hours == 12.0, "a morning with the cat is +3 for twelve hours")
	var sheet: Dictionary = load("res://scripts/components/DwarfInspection.gd").describe(worker).mood
	_expect(sheet.thoughts.any(func(row: Dictionary) -> bool: return row.id == "slept_near_cat" and row.text == "Slept near Biscuit" and row.points == 3 and row.hours > 11.9), "the Mood tab lists it like any thought")
	mood.tick(5.0)
	_expect(is_equal_approx(_thought(worker, "slept_near_cat").hours, 7.0), "it fades by game hours")
	mood.record_cat_sleep("Biscuit")
	var rows: Array = mood.thoughts().filter(func(row: Dictionary) -> bool: return row.id == "slept_near_cat")
	_expect(rows.size() == 1 and is_equal_approx(float(rows[0].hours), 12.0) and is_equal_approx(mood.value(), base + .03), "the next one renews it and never stacks")
	mood.record_pet("Biscuit", 1)
	_expect(is_equal_approx(mood.value(), base + .03 + .04), "it counts beside a play with the cat: they are other thoughts")
	mood.pet_hours = 0.0
	mood.pet_bonus = 0.0
	mood.pet_retry_hours = 0.0
	mood.bedroom_memory_hours = 24.0
	_expect(is_equal_approx(mood.value(), base + .03 + float(tasks.get_config_section("mood").personal_bedroom.bonus)), "and beside the bedroom's")
	mood.bedroom_memory_hours = 0.0
	# Saving: written while it lasts, optional, restored and clamped; the validator takes them.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(mood.serialize()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var rule: Dictionary = validator.get_script_constant_map()["SCENE"]["dwarves"]["roster"][0]["mood"]
	_expect(is_equal_approx(float(saved.cat_sleep_hours), 12.0) and saved.cat_sleep_with == "Biscuit" and validator._validate(saved, rule, "mood", {}).is_empty(), "the thought and the cat's name are saved and pass the save check: %s" % validator._validate(saved, rule, "mood", {}))
	mood.cat_sleep_hours = 0.0
	mood.cat_sleep_with = ""
	mood.restore(saved)
	_expect(_thought(worker, "slept_near_cat").hours > 11.9 and _thought(worker, "slept_near_cat").text == "Slept near Biscuit", "it comes back from a save")
	saved.erase("cat_sleep_hours")
	saved.erase("cat_sleep_with")
	mood.restore(saved)
	_expect(_thought(worker, "slept_near_cat").is_empty() and mood.cat_sleep_with == "" and not mood.serialize().has("cat_sleep_hours"), "a save from before the bond loads with none of it, and a dwarf without it keeps nothing")
	var odd: Dictionary = JSON.parse_string(JSON.stringify(mood.serialize()))
	odd.cat_sleep_hours = 99.0
	odd.cat_sleep_with = "Biscuit"
	mood.restore(odd)
	_expect(mood.cat_sleep_hours == 12.0, "hours past what a thought lasts are clamped")
	for bad in [{"cat_sleep_hours": "long"}, {"cat_sleep_with": 3}]:
		var broken: Dictionary = JSON.parse_string(JSON.stringify(mood.serialize()))
		broken.merge(bad, true)
		_expect(not validator._validate(broken, rule, "mood", {}).is_empty(), "the save check refuses a bad value: %s" % [bad])
	_clean()


func _test_deed_and_journal() -> void:
	_clean()
	var journal = root.get_node("ColonyJournal")
	journal.clear_runtime_state()
	var mood = worker._mood
	_expect(mood.thought_text("slept_near_cat", {"name": "Biscuit"}) == "Slept near Biscuit", "the thought's words fill the cat's name")
	mood.record_cat_sleep("Biscuit")
	journal.note(worker, _thought(worker, "slept_near_cat"))
	var line: Dictionary = journal.lines()[0]
	_expect(line.text == "Slept near Biscuit" and line.tone == "praise" and not String(line.words).is_empty() and not String(line.words).contains("{"), "a journal line names the cat and leaves no field unfilled: %s" % line.words)
	journal.clear_runtime_state()
	_clean()


# ── What the player sees ─────────────────────────────────────────────────────────────────────

## The card: who its person is, who it knows, in order and in words, and on the line under its name who it likes best.
func _test_card() -> void:
	_clean()
	cat.hold("napping", 30.0)
	var rows: Array = wildlife.get_explorer_data(cat).rows
	_expect(rows.slice(2) == [["Its person", "None yet"], ["Knows", "Nobody yet"]] and rows[0][0] == "Activity" and rows[1][0] == "Appetite", "with no bonds the card says none yet and nobody yet: %s" % [rows])
	cat.bonds.add(third.dwarf_id, 5)
	var data: Dictionary = wildlife.get_explorer_data(cat)
	_expect(data.rows[2] == ["Its person", "None yet"] and data.rows[3] == ["Knows", "%s · Acquaintance" % third.dwarf_name] and data.flavour == "Ginger cat · getting to know %s" % third.dwarf_name,
		"an Acquaintance is not its person, but it is known, and the card says it is getting to know them: %s | %s" % [data.rows.slice(2), data.flavour])
	cat.bonds.add(other.dwarf_id, 20)
	cat.bonds.add(worker.dwarf_id, 60)
	data = wildlife.get_explorer_data(cat)
	_expect(data.rows[2] == ["Its person", worker.dwarf_name] and data.title == "Biscuit",
		"its person is the one it likes best: %s" % [data.rows[2]])
	_expect(data.rows[3] == ["Knows", "%s · Best friend, %s · Friend, %s · Acquaintance" % [worker.dwarf_name, other.dwarf_name, third.dwarf_name]],
		"it knows them: the person first, the Friends, then the Acquaintances: %s" % [data.rows[3]])
	_expect(data.flavour == "Ginger cat · likes %s best" % worker.dwarf_name and String(data.details).begins_with(String(wildlife.cat_definition.description)) and String(data.details).ends_with("Knows: %s" % data.rows[3][1]),
		"the line under its name says who it likes best, and the hover who it knows: %s | %s" % [data.flavour, data.details])
	var actions: Array = data.actions.map(func(action: Dictionary) -> String: return action.id)
	_expect(actions == ["follow", "locate", "rename"] and data.actions[2].text == "Rename…", "Follow, Locate and Rename: %s" % [actions])
	_expect(wildlife.bond_with(worker.dwarf_id).line == "Biscuit: Best friend" and wildlife.bond_with(other.dwarf_id).line == "Biscuit: Friend" and wildlife.bond_with(third.dwarf_id).line == "Biscuit: Acquaintance"
		and wildlife.bond_with(1234567).is_empty(), "how a dwarf stands with it, and nothing for one it does not know")
	tasks.deregister_dwarf(third.dwarf_id)
	data = wildlife.get_explorer_data(cat)
	_expect(data.rows[3][1] == "%s · Best friend, %s · Friend" % [worker.dwarf_name, other.dwarf_name], "a dwarf the colony no longer has is left off the card: %s" % [data.rows[3]])
	tasks.register_dwarf(third)
	cat.pet_name = "Pip"
	_expect(wildlife.get_explorer_data(cat).title == "Pip" and wildlife.bond_with(worker.dwarf_id).line == "Pip: Best friend", "the card and the sheet follow its name")
	cat.pet_name = "Biscuit"
	_clean()


## A dwarf's character sheet: a row once they have a bond, with the cat's picture, none before.
func _test_sheet() -> void:
	_clean()
	var inspection = load("res://scripts/components/DwarfInspection.gd")
	_expect(inspection.describe(worker).cat_bond.is_empty() and inspection.describe(worker).has("cat_bond"), "a dwarf who does not know the cat has no row")
	var inspector = load("res://scripts/ui/DwarfInspectorPanel.gd").new()
	var layer := CanvasLayer.new()
	scene.add_child(layer)
	layer.add_child(inspector)
	inspector.position = Vector2(20, 20)
	root.size = Vector2i(1280, 800)
	inspector.show_data(inspection.describe(worker), false)
	await process_frame
	await process_frame
	_expect(not inspector._bond_row.visible, "and the sheet shows none")
	cat.bonds.add(worker.dwarf_id, 25)
	var bond: Dictionary = inspection.describe(worker).cat_bond
	_expect(bond.line == "Biscuit: Friend" and bond.picture == cat.icon(), "once they have one it says how they stand: %s" % [bond])
	inspector.show_data(inspection.describe(worker), false)
	await process_frame
	await process_frame
	_expect(inspector._bond_row.visible and inspector._bond_line.text == "Biscuit: Friend" and inspector._bond_icon.texture != null, "the sheet's Overview shows it with the cat's picture")
	cat.bonds.add(worker.dwarf_id, 40)
	inspector.show_data(inspection.describe(worker), false)
	_expect(inspector._bond_line.text == "Biscuit: Best friend", "and follows the bond")
	var elsewhere = inspection.describe(other)
	_expect(elsewhere.cat_bond.is_empty(), "another dwarf's sheet is its own")
	wildlife.remove_from_group(wildlife.WILDLIFE_GROUP)
	_expect(inspection.describe(worker).cat_bond.is_empty(), "in a scene with no wildlife owner there is no row")
	wildlife.add_to_group(wildlife.WILDLIFE_GROUP)
	layer.free()
	_clean()


## Rename on the card: a small window with a field in the settlement's rules; Done names the cat and nothing else; Esc,
## Cancel and a name outside the rules leave it as it was.
func _test_rename() -> void:
	_clean()
	cat.bonds.add(worker.dwarf_id, 25)
	cat.hunger = .3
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
	_expect(explorer.select_object(wildlife, cat), "the cat's card opens")
	var panel = explorer.get_compact_panel()
	var button: Button = panel.get_action_button("rename")
	_expect(button != null and button.text == "Rename…" and button.icon == null and panel.get_action_button("follow") != null and panel.get_action_button("locate") != null,
		"the card has a Rename button, with its words on a tan button, beside Follow and Locate")
	_expect(panel._flavour.text == "Ginger cat · likes %s best" % worker.dwarf_name and panel._flavour.tooltip_text.contains("Knows: %s · Friend" % worker.dwarf_name),
		"the card shows who it likes best on the line under its name, and who it knows on that line's hover: %s | %s" % [panel._flavour.text, panel._flavour.tooltip_text])
	button.pressed.emit()
	await process_frame
	await process_frame
	var window: UIWindow = explorer._name_window
	var body = explorer._name_body
	_expect(window != null and window.visible and manager.is_open("rename") and body._field.text == "Biscuit" and body._field.max_length == 24, "Rename opens a small window with the field on its name")
	_expect(body._done.disabled == false and body._note.text == "Use 3 to 24 letters, spaces, hyphens or apostrophes.", "Done is ready, and the rules are under the field")
	# A name outside the rules keeps Done off and shows the rules in red; nothing is named.
	body._field.text = "X1"
	body._field.text_changed.emit("X1")
	_expect(body._done.disabled and body._note.get_theme_color("font_color") == UITheme.TAG_TONES.blocked[1] and body._field.get_theme_color("font_color") == UITheme.TAG_TONES.blocked[1], "a name outside the rules turns the field and the rules red and keeps Done off")
	var named := []
	body.chosen.connect(func(new_name: String): named.append(new_name))
	body._submit()
	body._field.text_submitted.emit("X1")
	_expect(named.is_empty() and cat.pet_name == "Biscuit" and window.visible, "and Enter does nothing: %s" % [named])
	_expect(not wildlife.rename_pet(cat, "X1") and not wildlife.rename_pet(cat, "ab") and not wildlife.rename_pet(cat, "") and cat.pet_name == "Biscuit", "the cat refuses a name outside the rules")
	# Esc leaves it as it was.
	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	body._on_field_input(escape)
	_expect(not window.visible and cat.pet_name == "Biscuit", "Esc leaves the name as it was and closes the window")
	button.pressed.emit()
	await process_frame
	body._cancel.pressed.emit()
	_expect(not window.visible and cat.pet_name == "Biscuit", "so does Cancel")
	button.pressed.emit()
	await process_frame
	_expect(window.visible and explorer.cancel_selection() and not window.visible and cat.pet_name == "Biscuit" and explorer.is_object_selected(wildlife, cat),
		"and Esc when the field has no focus: the window goes first and the cat stays selected")
	# A name in the rules: cleaned, kept, and nothing else changes.
	var before := {"hunger": cat.hunger, "bonds": cat.bonds.serialize(), "cell": cat.cell, "person": cat.bonds.person(), "activity": cat.activity, "id": cat.animal_id}
	events_log.clear_runtime_state()
	button.pressed.emit()
	await process_frame
	await process_frame
	body._field.text = "  Pip  of   the Hall "
	body._field.text_changed.emit(body._field.text)
	_expect(not body._done.disabled, "a name in the rules (spaces trimmed) turns Done on")
	body._done.pressed.emit()
	await process_frame
	await process_frame
	_expect(named == ["Pip of the Hall"] and cat.pet_name == "Pip of the Hall" and not window.visible, "Done names the cat, cleaned as the settlement's name is, and closes the window: %s" % cat.pet_name)
	var after := {"hunger": cat.hunger, "bonds": cat.bonds.serialize(), "cell": cat.cell, "person": cat.bonds.person(), "activity": cat.activity, "id": cat.animal_id}
	_expect(after == before and events_log.entries().is_empty(), "and nothing else changes: its bonds, hunger and place are as they were, and Events say nothing")
	await _step(4)
	explorer._refresh_selected()
	_expect(panel.get_title() == "Pip of the Hall" and wildlife.get_explorer_data(cat).title == "Pip of the Hall" and cat.shown_name() == "Pip of the Hall", "the card shows the new name")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(wildlife.serialize_state()))
	_expect(saved.cats[0].pet.name == "Pip of the Hall", "and it is saved with the name")
	cat.pet_name = "Biscuit"
	cat.hunger = 0.0
	explorer.clear_selection()


# ── Saving ───────────────────────────────────────────────────────────────────────────────────

## Bonds, the thought and the cat's place round-trip a save, and a cat curled up beside a sleeping person goes on lying there.
func _test_saves() -> void:
	_clean()
	_settle_cat()
	cat.bonds.add(worker.dwarf_id, 30)
	cat.bonds.add(other.dwarf_id, 30)
	cat.bonds.add(third.dwarf_id, 12)
	worker.position = ASLEEP_AT
	worker._begin_sleep()
	_expect(await _until(func(): return worker.is_resting(), 30.0), "the person lies down")
	_expect(await _until(func(): return cat.activity == "napping" and _gap_to_bed(cat.cell + Vector3i.DOWN) <= 2.0, 60.0), "the cat comes and curls up beside the bed")
	var cell: Vector3i = cat.cell
	var saved: Dictionary = JSON.parse_string(JSON.stringify(wildlife.serialize_state()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var section: Dictionary = validator.get_script_constant_map()["SCENE"]["wildlife"]
	_expect(saved.cats[0].pet.bonds.size() == 3 and validator._validate(saved, section, "wildlife", {}).is_empty(), "the cat's bonds are saved with it and pass the save check: %s" % [saved.cats[0].pet])
	_expect(saved.cats[0].activity == "napping" and saved.cats[0].cell.map(func(value: Variant) -> int: return int(value)) == [cell.x, cell.y, cell.z], "with where it lies")
	var old: Node3D = cat
	wildlife.restore_state(saved)
	cat = wildlife.pet()
	_expect(cat != old and cat.bonds.points(worker.dwarf_id) == 30 and cat.bonds.points(other.dwarf_id) == 30 and cat.bonds.points(third.dwarf_id) == 12 and cat.bonds.person() == worker.dwarf_id and cat.cell == cell and cat.activity == "napping",
		"it comes back knowing who it did, with the same person, where it lay and curled up")
	for i in 60: await _step(2)
	_expect(cat.cell == cell and cat.activity == "napping", "and goes on lying there while its person sleeps: %s %s" % [cat.cell, cat.activity])
	var clone: Dictionary = cat.serialize_state()
	_expect(clone.pet.bonds == saved.cats[0].pet.bonds.map(func(entry: Dictionary) -> Dictionary: return {"dwarf": int(entry.dwarf), "points": int(entry.points)}), "a second save of it is the first's bonds: %s" % [clone.pet.bonds])
	# Bad values are refused, and a save with no bonds is fine.
	for change in [[["pet", "bonds"], "many"], [["pet", "bonds"], [3]], [["pet", "bonds", 0, "points"], "lots"], [["pet", "bonds", 0, "dwarf"], 1.5], [["pet", "bonds", 0, "dwarf"], -1], [["pet", "bonds", 0, "points"], -5], [["pet", "bonds", 0], {}]]:
		var broken: Dictionary = saved.duplicate(true)
		var target: Variant = broken.cats[0]
		var path: Array = change[0]
		for index in range(path.size() - 1): target = target[path[index]]
		target[path.back()] = change[1]
		_expect(not validator._validate(broken, section, "wildlife", {}).is_empty(), "the save check refuses a bad bond: %s" % [change])
	var bare: Dictionary = saved.duplicate(true)
	bare.cats[0].pet.erase("bonds")
	_expect(validator._validate(bare, section, "wildlife", {}).is_empty(), "a cat with no bonds is a good save")
	wildlife.restore_state(bare)
	cat = wildlife.pet()
	_expect(cat.bonds.person() == -1 and cat.bonds.known().is_empty(), "and restores knowing nobody")
	# The thought and the person's night, through a save in the middle.
	var mood: Dictionary = worker._mood.serialize()
	worker._wake_up()
	worker._rest_behavior.cancel()
	_clean()
	_expect(mood.has("personal_sleep_hours"), "the sleeper's mood saves as it did")
