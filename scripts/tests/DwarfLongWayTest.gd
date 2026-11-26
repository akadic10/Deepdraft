extends "res://scripts/tests/DwarfFoodTest.gd"

## Regression for the season run of 2026-11-25 (doc 325): six of seven dwarves stood at the foot of
## a cliff, 51 blocks from the hall in a straight line and 189 steps on foot, and starved beside a
## full larder. This fixture has the same shape: a walled pocket whose only way out lies on the far
## side from the store, so that every way to the store needs more search than one walk's 6,000 cells.
##   1. A hungry dwarf there finds its meal at double speed (the search has no clock).
##   2. A step that is blocked ahead is walked round and the way kept.
##   3. A load there reaches the store although the proof of its way is no longer remembered.
##   4. A log there is carried to a fire at the hall, a fire with logs in store beside it leaves that
##      log alone, and a sleepy dwarf there walks the long way to its own bed.
##   5. A dwarf left idle there walks back to the flag, and one whose meal search fails goes at once.
##      Something built or laid out a short walk off makes the ground home, and it stays: also up a
##      tower's stair. Nine blocks from the store through a wall is a long way round, and it goes.
const NEAR := Vector3i(41,20,53)    # inside the pocket, nine blocks from the store through the wall
const DEEP := Vector3i(60,20,110)   # deep in the pocket, 71 blocks from the flag
const FLAG := Vector3i(46,20,40)
const PINE_LOG := "base:item:pine_log"
const CAMPFIRE := "base:furniture:campfire"
const BED := "base:furniture:log_bed"
const STOOL := "base:furniture:log_stool"
const TICK := .1                    # at double speed: 0.2 game seconds a tick
var nav
var released := 0


## The dwarf director as leisure asks for it: where the flag is and a cell beside it. The fixture's
## dock counts its roster.
class Camp extends Node:
	var settlement_anchor := Vector3i(-1,-1,-1)
	func camp_goal() -> Vector3i:
		return settlement_anchor+Vector3i(2,0,0)
	func get_roster() -> Array:
		return []


## The farming system as leisure asks for it: where the fields lie.
class Fields extends Node:
	var cells: Array = []
	func field_cells() -> Array:
		return cells


func _run() -> void:
	create_timer(150).timeout.connect(func(): push_error("Long way test timed out"); quit(1))
	await _setup_crafting_fixture()
	nav = root.get_node("NavGrid")
	for node in drops._loose.keys(): drops.take(node); node.free()
	_build_pocket()
	await process_frame; await process_frame
	clock_node.set_speed(2)
	# A slice opens its 64 cells whatever the machine is doing, so the counts below are the same on any.
	worker._food.config["search_budget_usec"] = 20000
	worker._idle_behavior.config["home_budget_usec"] = 20000
	worker._rest_behavior.config["bed_way_budget_usec"] = 20000
	tasks._budget_usec = 100000
	tasks.task_released.connect(func(_task, _dwarf_id: int, _reason: int) -> void: released += 1)

	await _far_meal()
	await _blocked_step()
	await _far_haul()
	await _far_fire_log()
	await _fire_takes_the_nearer_log()
	await _tired_dwarf_leaves_a_far_log()
	await _far_bed()
	await _walk_home()
	await _failed_search_goes_home()
	for failure in failures: push_error(failure)
	print("DWARF_LONG_WAY_OK" if failures.is_empty() else "DWARF_LONG_WAY_FAIL: %s" % str(failures))
	quit(0 if failures.is_empty() else 1)


## Walls four high: along z 50 from x 8 to 120 and down both ends to z 120. The pocket inside is
## 111 by 70 blocks and opens only to the south, away from the store at (40, 20, 44). A wall round
## the whole keeps every search off the edge of the fixture's ground, where no terrain is loaded.
func _build_pocket() -> void:
	var rock: int = blocks.get_id("base:terrain:rock:rock01")
	world.begin_edit_batch()
	for y in range(21,25):
		for x in range(8,121): world.set_block(x,y,50,rock)
		for z in range(50,121):
			world.set_block(8,y,z,rock)
			world.set_block(120,y,z,rock)
		for i in range(2,126):
			for cell: Vector2i in [Vector2i(i,2), Vector2i(i,125), Vector2i(2,i), Vector2i(125,i)]:
				world.set_block(cell.x,y,cell.y,rock)
	world.end_edit_batch()


func _place(cell: Vector3i) -> void:
	if worker.is_eating(): worker._food.cancel()
	worker.force_interrupt()
	worker._idle_behavior.cancel()
	worker.stop_walking()
	worker.position = Vector3(cell)+Vector3(.5,1,.5)
	worker.sleep = 1.0
	worker._food.value = 1.0
	worker._food.retry_hours = 0
	worker._food.shortage = false


func _step() -> void:
	worker._process(TICK)
	await process_frame


func _far_meal() -> void:
	_clear_food(); _store(BLUEBERRY,6)
	_place(NEAR)
	_hungry(worker)
	var found := false
	var slices := 0
	for i in 2000:
		if worker._food.state == "walking": found = true; break
		slices += 1
		await _step()
	_expect(found,"a hungry dwarf a long way round from the only food finds its way at double speed")
	# Twelve game seconds were 60 of these ticks at double speed: no such search could end in them.
	_expect(slices > 60,"the search took longer than the old limit of twelve game seconds (%d ticks)" % slices)
	_expect(worker._food._search_cells > 6000,"the way round takes more search than one walk's 6,000 cells (%d)" % worker._food._search_cells)
	_expect(worker._movement.move_path.size() > 150,"the way is a long one (%d steps)" % worker._movement.move_path.size())
	var ate := false
	for i in 1500:
		if worker._food.state == "eating": ate = true; break
		await _step()
	_expect(ate and worker.current_cell().z < 50,"it walks the way round to the store and eats there")
	var before: float = worker._food.value
	await _finish_food()
	_expect(worker._food.value > before+.5 and worker._food.last_meal == BLUEBERRY and not worker._food.shortage,"the meal fills it")


## A rock goes up on the line the dwarf is walking. A search begun afresh from there could not reach
## the store (6,000 cells), so the meal used to be lost: "The route to food changed".
func _blocked_step() -> void:
	_clear_food(); _store(BLUEBERRY,6)
	_place(NEAR)
	_hungry(worker)
	for i in 2000:
		if worker._food.state == "walking": break
		await _step()
	for i in 12: await _step()
	var mover = worker._movement
	var here: Vector3i = worker.current_cell()
	var target: Vector3i = mover.move_path[mini(mover.move_index,mover.move_path.size()-1)]
	var line := Vector3(target-here)
	_expect(worker._food.state == "walking" and line.length() >= 6.0,"the dwarf is on a long straight line of its way (%.1f blocks)" % line.length())
	var block := here+Vector3i((line.normalized()*3.0).round())
	var rock: int = blocks.get_id("base:terrain:rock:rock01")
	for y in range(21,25):
		world.set_block(block.x,y,block.z,rock)
		nav.refresh_mined_block(Vector3i(block.x,y,block.z))
	var kept := true
	var ate := false
	for i in 1500:
		if worker._food.state == "eating": ate = true; break
		if worker._food.state == "": kept = false; break
		await _step()
	_expect(kept,"a step blocked ahead does not lose the walk (%s)" % worker._food.message)
	_expect(ate and worker.current_cell().z < 50,"the dwarf goes round the rock and still reaches its meal")
	await _finish_food()
	for y in range(21,25):
		world.set_block(block.x,y,block.z,blocks.AIR_ID)
		nav.refresh_mined_block(Vector3i(block.x,y,block.z))


## The scheduler proves the way to the load and from it to the store, and remembers both for five
## seconds. The walk to the load takes longer, so the walk back used to be searched afresh, found no
## way in 6,000 cells, and the load was dropped where it was lifted.
func _far_haul() -> void:
	_clear_food()
	_place(Vector3i(40,20,39))
	drops.restore_loose_item(LOG,Vector3(NEAR)+Vector3(.5,1,.5))
	await process_frame
	released = 0
	var lifted := false
	var in_hand := false
	var dropped := false
	var proven := 0
	for i in 4000:
		zone.update_leases()
		tasks._run_scheduler()
		worker._process(TICK)
		worker._food.value = 1.0
		await process_frame
		var task = tasks.get_task(worker.current_task_id) if worker.current_task_id >= 0 else null
		if task != null and proven == 0: proven = (task.payload.get("haul_delivery_path",[]) as Array).size()
		if not lifted and worker._task_phase == worker.TaskPhase.HAUL_PICKUP:
			lifted = true
			nav._path_cache.clear()   # the five seconds are over
		if not worker._carried_entries.is_empty(): in_hand = true
		if in_hand and worker._carried_entries.is_empty() and _loose_units() > 0: dropped = true
		if zone.stored_count() > 0: break
	_expect(proven > 150,"the scheduler hands the haul its proven way to the store (%d steps)" % proven)
	_expect(lifted,"the dwarf walks the long way to the load and lifts it")
	_expect(zone.stored_count() == 1 and _loose_units() == 0,"the load reaches the store")
	_expect(in_hand and not dropped and released == 0,"it is carried there in one go: never dropped, the haul never given up")
	_expect(tasks.lifecycle_errors().is_empty(),"the far haul keeps valid task ownership")


func _install(key: String, origin: Vector3i, yaw := 0):
	furniture._install(key, furniture.get_defs()[key], origin, yaw)
	return furniture._installed[furniture._next_installed_id-1]


func _night(on: bool) -> void:
	clock_node.season = "summer"
	clock_node.day = 1
	clock_node.hour = 23.0 if on else 12.0
	furniture.get_fires().tick()
	furniture.get_fires().update_leases()


## A fetch has the haul's two legs: to the load, and from it to the work. The only log lies in the
## pocket; the fire is at the hall. The second leg used to be searched afresh and the log dropped.
func _far_fire_log() -> void:
	_clear_food()
	_place(Vector3i(40,20,39))
	var fires = furniture.get_fires()
	var fire = _install(CAMPFIRE,Vector3i(47,20,38))
	drops.restore_loose_item(PINE_LOG,Vector3(NEAR)+Vector3(.5,1,.5))
	_night(true)
	released = 0
	var lifted := false
	for i in 4000:
		fires.tick()
		fires.update_leases()
		tasks._run_scheduler()
		worker._process(TICK)
		worker._food.value = 1.0
		worker.sleep = 1.0
		await process_frame
		if not lifted and not worker._carried_entries.is_empty():
			lifted = true
			nav._path_cache.clear()   # the five seconds are over
		if not fire.fire_log.is_empty(): break
	_expect(lifted,"a dwarf walks the long way to the only log and lifts it")
	_expect(fire.fire_log == PINE_LOG and released == 0,"the log is carried the long way back and lights the fire, the job never given up (released %d)" % released)
	_night(false)
	furniture._teardown_installed(fire.installed_id,false)


## A fire's job given straight to a dwarf, as a bedtime fire's is, has no plan. It used to take the
## fire's claim, the nearest loose log however far off, with a store of logs beside the fire.
func _fire_takes_the_nearer_log() -> void:
	_clear_food()
	# A place in the store holds one log.
	for cell: Vector3i in [Vector3i(40,20,44),Vector3i(41,20,44)]:
		zone.cell_stacks[cell] = {"item":PINE_LOG,"count":1}
		drops.restore_stored_item(PINE_LOG,cell,1)
	stockpiles._totals[PINE_LOG] = 2
	_place(Vector3i(40,20,39))
	var fires = furniture.get_fires()
	var fire = _install(CAMPFIRE,Vector3i(47,20,38))
	drops.restore_loose_item(PINE_LOG,Vector3(NEAR)+Vector3(.5,1,.5))
	var far_log: Node3D = drops._loose.keys()[-1]
	_night(true)
	var source = fires.work.get_source(fire.installed_id)
	_expect(source != null and source.claimed_item() == null,"a fire with logs in store beside it claims no log lying a long way off")
	_expect(source != null and tasks.assign_to(source.lease_id(),worker.dwarf_id),"the fire's job goes straight to the dwarf")
	var strayed := false
	for i in 600:
		fires.tick()
		worker._process(TICK)
		worker._food.value = 1.0
		worker.sleep = 1.0
		await process_frame
		strayed = strayed or worker.current_cell().z > 50
		if not fire.fire_log.is_empty(): break
	_expect(fire.fire_log == PINE_LOG and not strayed,"the dwarf lights it with a stored log and never walks out for the far one")
	_expect(is_instance_valid(far_log) and drops.item_floor_cell(far_log) == NEAR,"the far log lies where it lay, free for the haulers")
	_night(false)
	furniture._teardown_installed(fire.installed_id,false)


## A tired dwarf lights its bedroom's fire before bed, and used to walk any distance for the log: in
## the season run of 2026-11-25, 200 steps down a cliff and back, 91 times, lighting nothing. The
## bedtime job is taken only when the nearest log lies a short walk from the fire.
func _tired_dwarf_leaves_a_far_log() -> void:
	_clear_food()
	_night(false)
	_place(Vector3i(40,20,39))
	var fires = furniture.get_fires()
	var fire = _install(CAMPFIRE,Vector3i(47,20,38))
	drops.restore_loose_item(PINE_LOG,Vector3(NEAR)+Vector3(.5,1,.5))
	_expect(Vector3(NEAR-fire.origin_cell).length() < 20.0,"the only log lies under twenty blocks from the fire in a line")
	_expect(fires.bedtime_job(fire,worker.dwarf_id) < 0 and not fires.work.has(fire.installed_id),"but a long way round on foot: the tired dwarf takes no bedtime job, and by day none is left waiting")
	drops.restore_loose_item(PINE_LOG,Vector3(44.5,21,36.5))
	var job: int = fires.bedtime_job(fire,worker.dwarf_id)
	_expect(job >= 0,"with a log a few steps from the fire it takes the job")
	fires.end_bedtime(fire)
	for node in drops._loose.keys():
		if is_instance_valid(node) and drops.item_key_of(node) == PINE_LOG: drops.take(node); node.free()
	furniture._teardown_installed(fire.installed_id,false)


## A dwarf's own bed is tried from anywhere, but by a walk search of 6,000 cells: from the pocket it
## found no way and lay down on the ground.
func _far_bed() -> void:
	_clear_food()
	var bed = _install(BED,Vector3i(46,20,45))
	bed.assigned_dwarf_id = worker.dwarf_id
	_place(NEAR)
	worker.sleep = .2
	worker._begin_sleep()
	var rest = worker._rest_behavior
	var long_way := false
	for i in 2500:
		worker._process(TICK)
		worker._food.value = 1.0
		long_way = long_way or rest._far_bed
		await process_frame
		if rest.state == "sleeping": break
	_expect(long_way,"with no way by a short search, the dwarf looks for the long way to its own bed")
	_expect(rest.state == "sleeping" and rest.bed_rest.bed == bed and worker.current_cell().z < 50,"it walks there and sleeps in its bed, not on the ground where it stood")
	worker._wake_up()
	bed.assigned_dwarf_id = -1
	furniture._teardown_installed(bed.installed_id,false)


## A stair of eight steps up from the pocket's floor to a small platform, a tower in little; or the
## stair taken away again, which leaves the platform standing in the air with no way up.
func _stair(build: bool) -> void:
	var rock: int = blocks.get_id("base:terrain:rock:rock01")
	world.begin_edit_batch()
	for x in range(70,74):
		for z in range(104,107): world.set_block(x,28,z,rock)
	for i in range(1,8):
		for y in range(21,21+i): world.set_block(62+i,y,105,rock if build else blocks.AIR_ID)
	world.end_edit_batch()
	await process_frame; await process_frame


## Stood at `cell` with nothing to do: does the dwarf set off for home? The look begins at once, as
## after a failed meal search, and ends when it sets off or has found something built near by.
func _sets_off(cell: Vector3i) -> bool:
	var idle = worker._idle_behavior
	_place(cell)
	idle.ask_home()
	for i in 260:
		await _step()
		if idle.heading_home(): return true
		if idle._near_goals.is_empty() and idle._home_timer > 100.0: return false
	return false


## Nothing to do, 71 blocks from the flag and from anything built: the dwarf looks for the way and
## walks it. The settlement is what the colony has made of it (owner, 2026-11-25): a piece of
## furniture, a storage zone or a field a short walk off makes the ground home. Near is by the walk,
## not by the line or the level: a tower's top is home by its stair, and ground nine blocks from the
## store through a wall is not.
func _walk_home() -> void:
	_clear_food()
	var camp := Camp.new()
	camp.settlement_anchor = FLAG
	camp.add_to_group("dwarf_director")
	scene.add_child(camp)
	var idle = worker._idle_behavior
	var stool = _install(STOOL,Vector3i(60,20,90))
	_expect(not await _sets_off(DEEP) and worker.current_cell().z > 90,"a stool a 20-block walk off makes the ground home: the dwarf stays")
	furniture._teardown_installed(stool.installed_id,false)
	await _stair(true)
	stool = _install(STOOL,Vector3i(72,28,105))
	_expect(not await _sets_off(DEEP),"a stool eight blocks up a stair is a short walk too: the foot of a tower is home")
	_expect(not await _sets_off(Vector3i(71,28,104)),"and so is its top")
	idle.config["settlement_walk"] = 17
	_expect(await _sets_off(DEEP),"near is by the walk: 15 blocks off in a line and 18 by the stair is not within a walk of 17")
	idle.config["settlement_walk"] = 64
	await _stair(false)
	_expect(await _sets_off(DEEP),"with no way up, the same stool is not near, however short the line to it")
	furniture._teardown_installed(stool.installed_id,false)
	var yard = load("res://scripts/components/StockpileZoneComponent.gd").new()
	var yard_cells: Array[Vector3i] = [Vector3i(70,20,95),Vector3i(71,20,95)]
	yard.setup(992,yard_cells)
	stockpiles.register_zone(yard)
	_expect(not await _sets_off(DEEP),"a storage zone a short walk off makes the ground home")
	stockpiles.deregister_zone(yard)
	var fields := Fields.new()
	fields.cells = [Vector3i(50,20,100)]
	fields.add_to_group("farming_system")
	scene.add_child(fields)
	_expect(not await _sets_off(DEEP),"and so does a field")
	fields.cells = []
	_expect(await _sets_off(NEAR),"nine blocks from the store through the wall is a long way round: not home")
	_place(DEEP)
	var waited := 0
	for i in 400:
		if idle.state == "finding_way": break
		waited += 1
		await _step()
	_expect(idle.state == "finding_way" and waited >= 80,"after a wait in which work might still come, it looks for the way home (%d ticks)" % waited)
	for i in 1500:
		if idle.state == "going_home": break
		await _step()
	_expect(idle.state == "going_home" and worker._movement.move_path.size() > 100,"it finds the long way to the flag")
	_expect(not worker.strolling() and is_equal_approx(worker.travel_speed(),float(worker._movement.hurry.speed)),"the walk home hurries")
	_expect(idle.describe().activity == "Heading home" and tasks.worker_availability(worker) == "available","it is Heading home, and still free for work")
	for i in 1500:
		if idle.state != "going_home": break
		await _step()
	_expect(idle.state == "waiting" and Vector3(worker.current_cell()-FLAG).length() <= 6.0,"it arrives beside the flag and stands about there")
	for i in 300: await _step()
	_expect(not idle.heading_home() and Vector3(worker.current_cell()-FLAG).length() <= 16.0,"and there it stays")


## A meal search that finds nothing far from home sets the warning's flag and sends the dwarf home at
## once. So does one that has opened all the ground it may.
func _failed_search_goes_home() -> void:
	_clear_food()
	var idle = worker._idle_behavior
	_place(DEEP)
	_hungry(worker)
	var asked := -1
	for i in 60:
		await _step()
		if idle.state == "finding_way": asked = i; break
	_expect(worker._food.shortage and worker._food.message.contains("No reachable food"),"no food anywhere is a failed search that the warning counts")
	_expect(asked >= 0,"and the dwarf looks for its way home at once, not after leisure's wait")
	_expect(not worker._food.begin_if_needed(),"hunger waits while it heads home")

	_clear_food(); _store(BLUEBERRY,6)
	worker._food.config["search_cells"] = 500
	nav.forget_ways() # the walk home above left its way; ridden, the meal would be found (KnownWaysTest)
	_place(DEEP)
	_hungry(worker)
	var gave_up := false
	for i in 400:
		await _step()
		if not worker.is_eating() and worker._food.retry_hours > 0: gave_up = true; break
	worker._food.config["search_cells"] = 30000
	_expect(gave_up and worker._food.shortage,"a search that has opened all the ground it may is a failed search too")
