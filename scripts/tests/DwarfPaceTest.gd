extends "res://scripts/tests/HaulingAnimationTest.gd"

## A dwarf's pace (doc 41, "Pace"): it hurries on every walk but one for its own sake, a heavy load and a
## ladder multiply the pace in hand, and the drawn stride follows the ground covered with no foot sliding.
const STEP := 1.0/60.0
const LADDER_ID := 901
var nav
var walk: Dictionary
var hurry: Dictionary

func _run() -> void:
	create_timer(90).timeout.connect(func(): push_error("Dwarf pace test timed out"); quit(1))
	await _setup_fixture()
	nav = root.get_node("NavGrid")
	tasks.reset_runtime_state()
	stockpiles.reset_runtime_state()
	tasks.register_dwarf(worker)
	for item in drops._loose.keys(): drops.take(item); item.free()
	var gaits: Dictionary = tasks.get_config_section("movement")
	walk = gaits.walk
	hurry = gaits.hurry
	_expect(float(hurry.speed) > float(walk.speed)*1.25,"the standard pace is well above the walk (%.1f against %.1f)" % [hurry.speed,walk.speed])
	_which_walks_stroll()
	_a_stroll_walks()
	_an_order_hurries()
	_a_load_and_a_ladder()
	_the_stride()
	for failure in failures: push_error(failure)
	print("DWARF_PACE_OK" if failures.is_empty() else "DWARF_PACE_FAIL")
	quit(0 if failures.is_empty() else 1)

## Ground covered in `seconds` of a walk under way, in frames as the game takes them.
func _covered(seconds: float) -> float:
	var from: Vector3 = worker.position
	for i in roundi(seconds/STEP): worker._process(STEP)
	return worker.position.distance_to(from)

func _which_walks_stroll() -> void:
	var idle = worker._idle_behavior
	_expect(not worker.strolling(),"a dwarf standing about has no stroll in hand")
	for state: String in ["strolling","to_seat","to_chat","to_pet","stepping_up","leaving_room"]:
		idle.state = state
		_expect(worker.strolling(),"leisure's own walk strolls: "+state)
		worker.current_task_id = 7
		_expect(not worker.strolling(),"a job in hand hurries whatever leisure was up to: "+state)
		worker.current_task_id = -1
	worker._sleeping = true
	_expect(not worker.strolling(),"the way to bed is not a stroll")
	worker._sleeping = false
	idle.state = "waiting"
	worker._recreation = RefCounted.new()
	_expect(worker.strolling(),"the way to a game strolls")
	worker._recreation = null
	idle.state = "strolling"
	worker.get_food().state = "to_food"
	_expect(worker.is_eating() and not worker.strolling(),"the way to a meal is not a stroll")
	worker.get_food().state = ""
	idle.state = "waiting"

## Leisure itself, started as the game starts it: the dwarf waits, then strolls at the walk.
func _a_stroll_walks() -> void:
	worker.position = Vector3(48.5,21,50.5)
	var idle = worker._idle_behavior
	for i in 60*40:
		if idle.state == "strolling" and worker.is_walking(): break
		worker._process(STEP)
	_expect(idle.state == "strolling","with nothing to do the dwarf strolls (%s)" % idle.state)
	_expect(worker.strolling(),"and the stroll is at the walk")
	worker._process(STEP)   # the route's first cell is the one it stands on
	var covered := _covered(.3)
	_expect(absf(covered-float(walk.speed)*.3) < .02,"a stroll covers the walk's %.1f blocks a second (%.2f in .3 s)" % [walk.speed,covered])
	_expect(is_equal_approx(worker._movement.stride(),float(walk.stride_length)),"with the walk's own stride")

## An order breaks the stroll off, and the dwarf hurries from its next step.
func _an_order_hurries() -> void:
	_expect(worker.walk_to(Vector3i(60,20,50)),"a route exists for the order")
	_expect(not worker.strolling(),"an ordered walk is no stroll")
	worker._process(STEP)
	var covered := _covered(.5)
	_expect(absf(covered-float(hurry.speed)*.5) < .03,"an ordered walk covers the hurry's %.1f blocks a second (%.2f in .5 s)" % [hurry.speed,covered])
	_expect(is_equal_approx(worker._movement.stride(),float(hurry.stride_length)),"with the hurry's longer stride")
	worker.stop_walking()

func _a_load_and_a_ladder() -> void:
	var mover = worker._movement
	worker.position = Vector3(40.5,21,50.5)
	_expect(worker.walk_to(Vector3i(58,20,50)),"a route exists under a load")
	mover.carry_speed_mult = .7
	worker._process(STEP)
	var covered := _covered(.5)
	_expect(absf(covered-float(hurry.speed)*.7*.5) < .03,"a heavy load multiplies the pace in hand (%.2f in .5 s)" % covered)
	var laden: float = mover.stride()
	_expect(laden > float(walk.stride_length)+.01 and laden < float(hurry.stride_length)-.01,"and shortens the hurry's stride with it (%.2f)" % laden)
	worker.stop_walking()
	mover.carry_speed_mult = 1.0
	# A ladder's own multiplier applies to the pace in hand too, so its cost in a route stays true.
	nav.set_ladder(LADDER_ID,Vector3i(30,20,30),8,Vector3i.LEFT,.45)
	worker.position = Vector3(30.5,27,30.5)
	_expect(worker.walk_to(Vector3i(40,20,36)),"a route leads down the ladder")
	worker._process(STEP)
	var top: float = worker.position.y
	for i in 12: worker._process(STEP)
	_expect(worker.is_climbing(),"the dwarf is on the rungs")
	_expect(absf((top-worker.position.y)-float(hurry.speed)*.45*.2) < .03,"a ladder multiplies the pace in hand (%.2f blocks down in .2 s)" % (top-worker.position.y))
	worker.stop_walking()
	nav.remove_ladder(LADDER_ID)
	worker.position = Vector3(40.5,21,39.5)
	worker._reset_part_offsets()

## How far a planted foot slips over the ground in `blocks` of walking, and whether both feet were ever
## in the air at once. The actor faces +Z, so a foot's place on the ground is the ground covered plus
## its own offset.
func _gait(blocks: float) -> Dictionary:
	var mover = worker._movement
	var rig = worker._rig
	mover.walk_cycle = 0.0
	var at := 0.0
	var slip := 0.0
	var flight := false
	var reach := 0.0
	var landed := {}
	while at < blocks:
		at += .01
		mover.walk_bob(.01)
		var up := 0
		for foot: Node3D in [rig.foot_l,rig.foot_r]:
			reach = maxf(reach,absf(foot.position.z))
			if foot.position.y > 0.0:
				landed.erase(foot)
				up += 1
				continue
			var ground: float = at+foot.position.z
			if landed.has(foot): slip = maxf(slip,absf(ground-float(landed[foot])))
			else: landed[foot] = ground
		flight = flight or up == 2
	worker._reset_part_offsets()
	return {"slip":slip,"flight":flight,"reach":reach}

func _the_stride() -> void:
	var mover = worker._movement
	var idle = worker._idle_behavior
	idle.state = "strolling"
	var strolled := _gait(8.0)
	_expect(strolled.slip < .002,"a walking foot stays where it landed (slips %.4f)" % strolled.slip)
	_expect(not strolled.flight,"a walk always has a foot on the ground")
	idle.state = "waiting"
	var hurried := _gait(8.0)
	_expect(hurried.slip < .002,"a hurrying foot stays where it landed (slips %.4f)" % hurried.slip)
	_expect(hurried.flight,"a hurry has both feet in the air between steps")
	_expect(hurried.reach < .8,"a hurrying foot stays near the dwarf (%.2f blocks out)" % hurried.reach)
	mover.carry_speed_mult = .7
	var laden := _gait(8.0)
	_expect(laden.slip < .002,"a laden foot stays where it landed (slips %.4f)" % laden.slip)
	mover.carry_speed_mult = 1.0
	# Steps to the block: fewer in a hurry, so the faster pace does not blur the feet or crowd the footsteps.
	var walk_steps: float = float(walk.speed)/float(walk.stride_length)
	var hurry_steps: float = float(hurry.speed)/float(hurry.stride_length)
	_expect(hurry_steps < walk_steps*1.25,"a hurry takes longer steps, not many more of them (%.2f a second against %.2f)" % [hurry_steps,walk_steps])
