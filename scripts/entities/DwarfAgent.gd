class_name DwarfAgent
extends CharacterBody3D

## One dwarf colonist (doc 41 / 41b): identity, needs, task dispatch and
## interruption. The work lives in components:
##   - DwarfBodyRig: part assembly, tinting, work/carry rigs, idle bob, cargo.
##   - DwarfMovement: path following, ladder climbing, walk cycle, floor support.
##   - DwarfWorkExecution (+ its base DwarfCarryWork): the job executors.
##   - DwarfFoodBehavior, DwarfRestBehavior, DwarfIdleBehavior, DwarfEquipment…
##
## VISUAL CONTRACT (doc 41, hard rules — see DwarfBodyRig): four detached parts,
## never merged; visual height ~3.3 blocks; LOGICAL height 3 blocks (1x1x3
## footprint) — collision and nav use the logical box, never the visual AABB.

const LOGICAL_HEIGHT := 3.0    # blocks — collision + future nav clearance
const IdleBehavior = preload("res://scripts/components/DwarfIdleBehavior.gd")
const RestBehavior = preload("res://scripts/components/DwarfRestBehavior.gd")
const Equipment = preload("res://scripts/components/DwarfEquipment.gd")
const BodyRig = preload("res://scripts/components/DwarfBodyRig.gd")
const Movement = preload("res://scripts/components/DwarfMovement.gd")
const WorkExecution = preload("res://scripts/components/DwarfWorkExecution.gd")
const Greeting = preload("res://scripts/components/DwarfGreeting.gd")
const CatSleep = preload("res://scripts/components/DwarfCatSleep.gd")
const COLLISION_LAYER_DWARF := 4   # layer bit 3. NOT layer 1 (camera spring arm
								   # collides mask 1, terrain only) and NOT
								   # layer 2 (trees) — see doc 42 Collision Rule.

# ── Identity (set once by setup) ──────────────────────────────────────────────
var dwarf_id: int = -1
var dwarf_name: String = ""
var gender: String = "male"
var appearance: DwarfAppearanceData = null
var proportions: Dictionary = {}
var traits: Array[String] = []
var stats: Dictionary = {}   # stat id -> step, 1 (Poor) to 5 (Excellent); given at birth (doc 41 "Stats")
var profession: String = "base:profession:worker"
var profession_experience: Dictionary = {}
var work_permissions: Dictionary = {}
## A Ranger's catch log (CatchLog.gd, doc 292); saved while it holds anything.
var catch_log: Dictionary = {}
## Company (doc 41, "Company"). `social` is the colony's DwarfSocial, handed over by DwarfDirector;
## a dwarf without one meets nobody. `deeds` is what the dwarf did lately, to talk about: the
## newest of each kind, {kind: {"hour", "fields"}}. Neither is saved.
var social: RefCounted
var deeds: Dictionary = {}
var _greeting: RefCounted

## The claimed task id (id, NOT the Task object — doc 16 §2.2). -1 = idle.
var current_task_id: int = -1
## Body, movement and job execution (built in _init so they exist before setup).
var _rig: BodyRig
var _movement: Movement
var _work_execution: WorkExecution

## Task execution phases. Every task needs a work source with its own executor;
## there is no generic walk-and-wait fallback.
## ZONE_MOVING/ZONE_SWINGING is the MINE-lease executor (doc 16 §2.7): pull a
## block from the zone's destination set, reserve it, path to a stand cell,
## swing it down, commit, pull the next.
## HAUL_TO_ITEM/HAUL_TO_ZONE is the HAUL-lease executor (doc 18 §2.3): pull
## the nearest accepted loose item, reserve it + a deposit cell, walk over,
## pick it up, carry it to the stockpile, deposit, pull the next.
enum TaskPhase { NONE, ZONE_MOVING, ZONE_SWINGING, HAUL_TO_ITEM, HAUL_TO_ZONE,
		FETCH_TO_ITEM, FETCH_TO_GHOST, FETCH_WORKING, UNINSTALL_MOVING, UNINSTALL_WORKING,
		FELL_FINDING, FELL_MOVING, FELL_WORKING,
		HAUL_PICKUP, HAUL_DEPOSIT, FETCH_PICKUP, FETCH_DEPOSIT, FETCH_PLANNING }
## Executor state forwarded for the other components and tests.
var _task_phase: int:
	get: return _work_execution.task_phase
	set(value): _work_execution.task_phase = value
@warning_ignore("unused_private_class_variable") # read by components and tests
var _exec_timer: float:
	get: return _work_execution.exec_timer
	set(value): _work_execution.exec_timer = value
## The cargo in the hands, [[node: Node3D, item_key: String], ...] (DwarfBodyRig).
var _carried_entries: Array:
	get: return _rig.carried_entries
	set(value): _rig.carried_entries = value
## Work and carry rigs, built by DwarfBodyRig in setup().
var _carry_pose: RefCounted
var _felling_pose: RefCounted
var _mining_pose: RefCounted
var _construction_pose: RefCounted

## Sleep-lite (doc 16 §2.8 / Phase 5 — the FIRST interrupt producer).
## Deliberately minimal: ONE stat draining per game hour (doc 41 rate);
## below the threshold the dwarf releases its task through the §2.8 protocol
## and seeks an assigned/free bed or nearby ground shelter for the minimum rest,
## counted in game hours. DwarfMood supplies the personal-bedroom thought; the
## broader hunger/thirst/health needs remain a later milestone.
## RETUNED 2026-08-07 (Alen playtest: "the dwarves are just stuck doing
## nothing" — the whole squad was asleep). The original 0.003/s drain (doc
## 41's old table value) emptied full→threshold in ~250 real s ≈ 4 game
## hours: dwarves spent 60% of their lives asleep, and since the initial
## stagger only spreads first-sleep by ~2 min while a nap lasts 6, the
## entire colony full-stopped for minutes at a time in every session.
## 0.042 per game hour (then 0.0007/s) gives ~17.9 game hours awake per 6-hour
## nap — the 24-hour cycle doc 41 §Biological Limits actually specifies (doc 41
## table updated in sync). It counts game hours, not simulation seconds (doc 281),
## so the cycle holds whatever the calendar's seconds per game hour.
## Per-dwarf drain jitter (±10%, deterministic — set in setup())
## makes the squad's schedules decohere over time instead of staying
## phase-locked off the spawn stagger.
const SLEEP_DRAIN_PER_HOUR := 0.042   # per game hour; doc 41 drain rate
const SLEEP_THRESHOLD := 0.25       # doc 41: sleep taken autonomously below this
const SLEEP_HOURS := 6.0            # doc 41: minimum rest per 24-hour cycle
var sleep: float = 1.0
var _sleep_drain: float = SLEEP_DRAIN_PER_HOUR   # per-dwarf jittered rate (setup())
var _sleeping: bool = false
var _sleep_hours_left: float = 0.0
var _bedtime_fire := {}          # the bedroom fire being lit before bed: {fire, task, hours}
var _bedtime_checked := false    # looked for a fire to light since getting tired
var _mood: RefCounted
var _recreation: RefCounted
var _food: RefCounted
var _tastes: RefCounted
var _health: RefCounted   # DwarfHealth: hit points from Toughness (doc 41 "Health")

## Fired when a walk order finishes (arrived) or fails (no path / cleared).
signal walk_finished(success: bool)

## Movement (step 3b) runs in DwarfMovement, which holds the two gaits (task_config.json `movement`);
## the path state is forwarded for the other components.
# Used only by the components, which the unused-variable check cannot see.
@warning_ignore_start("unused_private_class_variable")
var _move_path: Array[Vector3i]:
	get: return _movement.move_path
	set(value): _movement.move_path = value
var _move_index: int:
	get: return _movement.move_index
	set(value): _movement.move_index = value
var _walk_cycle: float:
	get: return _movement.walk_cycle
	set(value): _movement.walk_cycle = value
var _ladder_path_revision: int:
	get: return _movement.ladder_path_revision
	set(value): _movement.ladder_path_revision = value
@warning_ignore_restore("unused_private_class_variable")

# ── Part nodes (built by DwarfBodyRig; procedural pose targets) ───────────────
var _head: Node3D
var _body: Node3D
var _hand_l: Node3D
var _hand_r: Node3D
var _foot_l: Node3D
var _foot_r: Node3D
var _bob_phase: float = 0.0
var _idle_behavior: RefCounted
var _rest_behavior: RefCounted
var _equipment: RefCounted


func _init() -> void:
	_rig = BodyRig.new(self)
	_movement = Movement.new(self, _rig)
	_work_execution = WorkExecution.new(self, _rig, _movement)


func setup(p_dwarf_id: int, data: Dictionary) -> void:
	dwarf_id = p_dwarf_id
	dwarf_name = String(data.get("name", "Urist"))
	gender = String(data.get("gender", "male"))
	appearance = data.get("appearance") as DwarfAppearanceData
	proportions = DwarfAssets.get_proportions()
	traits.assign(data.get("traits", []))
	# Every stat the game has; one the data lacks is Average (a stand-in built by hand).
	var given: Dictionary = data.get("stats", {})
	stats = {}
	for id: String in DwarfAssets.stat_ids(): stats[id] = int(given.get(id, DwarfAssets.get_stat_data().get("average", 3)))
	profession = String(data.get("profession", "base:profession:worker"))
	profession_experience = data.get("profession_experience", {})
	work_permissions = data.get("work_permissions", {}).duplicate(true)
	catch_log = (data.get("catch_log", {}) as Dictionary).duplicate(true)
	name = "Dwarf_%d_%s" % [dwarf_id, dwarf_name]
	_bob_phase = float(dwarf_id) * 1.7   # desynchronise the squad's idle motion
	# Stagger initial tiredness deterministically (birth-index hash, no randf)
	# so a squad spawned together does not collapse asleep in the same instant
	# (at the retuned drain, this 0.35 spread = ~8 game hours of first-sleep
	# spread), and jitter each dwarf's drain rate ±10% so sleep schedules
	# DECOHERE across days instead of staying phase-locked — identical rates
	# preserve the initial offsets forever, and offsets smaller than a nap
	# still produce a window where the whole colony sleeps at once.
	sleep = 1.0 - fposmod(float(dwarf_id) * 0.191, 0.35)
	_sleep_drain = SLEEP_DRAIN_PER_HOUR * (0.9 + 0.2 * fposmod(float(dwarf_id) * 0.317, 1.0))

	_rig.build()
	_head = _rig.head
	_body = _rig.body
	_hand_l = _rig.hand_l
	_hand_r = _rig.hand_r
	_foot_l = _rig.foot_l
	_foot_r = _rig.foot_r
	_felling_pose = _rig.felling_pose
	_construction_pose = _rig.construction_pose
	_mining_pose = _rig.mining_pose
	_carry_pose = _rig.carry_pose
	_reset_part_offsets()
	walk_finished.connect(_on_walk_finished)
	_idle_behavior = IdleBehavior.new(self)
	_greeting = Greeting.new(self)
	_equipment = Equipment.new(self)
	_rest_behavior = RestBehavior.new(self)
	_mood = preload("res://scripts/components/DwarfMood.gd").new()
	_food = preload("res://scripts/components/DwarfFoodBehavior.gd").new(self)
	_mood.food = _food
	_health = preload("res://scripts/components/DwarfHealth.gd").new()
	_health.setup(stats)
	_mood.health = _health
	_tastes = preload("res://scripts/components/DwarfTastes.gd").new()
	_tastes.setup(data.get("tastes", {}), data.get("found_tastes", []))
	_mood.tastes = _tastes
	preload("res://scripts/components/DwarfReadability.gd").attach(self)
	_movement.configure(TaskManager.get_config_section("movement"))


func _process(delta: float) -> void:
	if WorldClock.paused or WorldClock.speed <= 0.0: return
	_rig.begin_frame()
	_tick(delta)
	# A hello is laid over whatever the tick posed.
	if _greeting != null and _greeting.active(): _greeting.apply(WorldClock.game_seconds(delta))
	_rig.finish_frame(delta * WorldClock.speed)


func _tick(delta: float) -> void:
	_equipment.pass_time(delta * WorldClock.speed)
	_mood.tick(delta * WorldClock.game_hours_per_real_second())
	_food.clock_tick(delta * WorldClock.game_hours_per_real_second())
	_health.clock_tick(delta * WorldClock.game_hours_per_real_second(), _sleeping)
	if _settle_missing_support(): return
	if _ladder_exiting or (current_task_id < 0 and _movement.move_path.is_empty() and needs_ladder_exit()):
		_process_ladder_exit(delta * WorldClock.speed)
		return
	if _sleeping:
		_process_sleeping(delta)
		return
	# Sleep drains in EVERY waking state — idle, walking, working, swinging —
	# so the threshold can interrupt any of them (doc 16 Phase 5 acceptance).
	# Counted in game hours, like sleep recovery and the calendar.
	sleep = maxf(sleep - _sleep_drain * delta * WorldClock.game_hours_per_real_second(), 0.0)
	if _food.active():
		_food.tick(delta * WorldClock.speed)
		return
	if _food.famished() and _food.begin_if_needed(): return
	var lighting_fire := false
	if sleep <= SLEEP_THRESHOLD:
		lighting_fire = _light_fire_before_bed(delta * WorldClock.game_hours_per_real_second())
		if not lighting_fire:
			_begin_sleep()
			return
	if promotion_pending():
		_equipment.tick(delta)
		return
	# Ordinary hunger still waits until the dwarf wakes.
	if not lighting_fire and _food.begin_if_needed(): return
	if is_recreating():
		_recreation.tick_actor(self,delta * WorldClock.speed)
		return
	# With nothing to do, nothing in hand and nowhere to be, a dwarf fetches a better tool of its own
	# kind when one lies free (doc 41, "Swapping up"). It does not break off a walk, a
	# seat or a chat for it: only standing about between them.
	if current_task_id < 0 and _task_phase == TaskPhase.NONE and _carried_entries.is_empty() and _movement.move_path.is_empty() \
			and (_idle_behavior == null or String(_idle_behavior.state) == "waiting") and _equipment.begin_swap_if_due(): return
	if current_task_id < 0 and _task_phase == TaskPhase.NONE and _idle_behavior != null:
		if _idle_behavior.tick(delta * WorldClock.speed): return
	if _work_execution.tick(delta * WorldClock.speed): return
	if _movement.move_path.is_empty():
		_idle_bob()
	else:
		_movement.follow_path(delta * WorldClock.speed)
	if not _rig.climbing and not _carried_entries.is_empty() and _task_phase not in [TaskPhase.HAUL_PICKUP, TaskPhase.FETCH_PICKUP,
			TaskPhase.HAUL_DEPOSIT, TaskPhase.FETCH_DEPOSIT]:
		_carry_pose.hold(_carried_entries, _body.position.y if is_instance_valid(_body) else 0.0)


# ── Task dispatch (doc 16 step 4) ─────────────────────────────────────────────

## Called by TaskManager on assignment. DwarfWorkExecution.start runs the task
## family's executor; a task with no executor fails permanently instead of
## cycling through PENDING. Failure paths use the release protocol — releasing
## is always cheap and legal (doc 16 §2.8).
func receive_task(task_id: int, target_pos: Vector3i, carried_item: Node3D = null) -> void:
	var assignment := TaskManager.get_task(task_id)
	if assignment == null or assignment.attempt == null: return
	_work_execution.bind(assignment)
	# Between jobs is when a dwarf fetches a better tool of its own kind (doc 41, "Swapping up"):
	# a dwarf with work queued is never idle, so it looks as the next job arrives,
	# and gives that job back when it sets out for the tool.
	var swapping: bool = not _sleeping and not promotion_pending() and not is_eating() and not is_recreating() \
		and carried_item == null and _carried_entries.is_empty() and _equipment.begin_swap_if_due()
	if _sleeping or promotion_pending() or is_eating() or is_recreating() or swapping:
		# Race guard (should not happen — sleepers leave the idle pool): an
		# assignment landing in the frame the dwarf fell asleep bounces straight
		# back to PENDING; releasing is always cheap and legal (§2.8).
		_work_execution.release(dwarf_id, Task.ReleaseReason.NEED_INTERRUPT, false)
		return
	if _idle_behavior != null: _idle_behavior.cancel()
	_reset_part_offsets()
	current_task_id = task_id
	_work_execution.start(task_id, TaskManager.get_task(task_id), target_pos, carried_item)


## Detach ownership, not the node: a confirmed placement retains this exact
## cargo while normal haul cancellation safely drops any remaining bundle.
func detach_placement_cargo(item: Node3D) -> bool:
	for index in range(_carried_entries.size()):
		if _carried_entries[index][0] == item:
			_carried_entries.remove_at(index)
			return true
	return false


## Explicit career changes preserve experience and use normal task release.
func change_profession(key: String) -> bool:
	if not DwarfAssets.profession_enabled(key): return false
	if is_eating(): _food.cancel()
	if key == profession:
		if not promotion_pending(): return false
		_equipment.cancel()
		return true
	if not DwarfAssets.profession_tool(key).is_empty(): return _equipment.request(key)
	_equipment.cancel("", false)
	_release_for_assignment_change()
	_equipment.return_tool()
	_complete_profession_change(key)
	_equipment.message = "%s is now a %s." % [dwarf_name, DwarfAssets.profession_definition(key).display_name]
	if not _sleeping: TaskManager.notify_dwarf_idle(dwarf_id)
	return true


func promotion_pending() -> bool:
	return _equipment != null and _equipment.active()


# ── Company (doc 41, "Company") ───────────────────────────────────────────────

## Something this dwarf has just done, kept for a while to talk about. `kind` is a topic in
## data/dwarves/social.json ("made", "felled", "caught"); `fields` say what ({"thing": an id}).
func note_deed(kind: String, fields: Dictionary = {}) -> void:
	deeds[kind] = {"hour": WorldClock.elapsed_days() * WorldClock.hours_per_day(), "fields": fields}


## A block this dwarf has dug out: ore or a gem is something struck, the rest plain digging.
func note_mined(block_id: int) -> void:
	var found := BlockRegistry.get_resource_def(BlockRegistry.get_key(block_id))
	var drops: Array = found.get("drops", [])
	if String(found.get("noise_channel", "")) in ["ore", "gem"] and not drops.is_empty(): note_deed("struck", {"thing": String(drops[0].item)})
	else: note_deed("mined")


## Says hello to `other`: a glance, and a wave or a nod, `delay` game seconds from now.
func greet(other: DwarfAgent, delay: float) -> void:
	if _greeting != null: _greeting.begin(other, delay)


## Nothing in the hands and nothing for them to do: a dwarf that can wave.
func hands_free() -> bool:
	return _carried_entries.is_empty() and _task_phase == TaskPhase.NONE and not is_eating() and not is_recreating() and not promotion_pending()


## Lays a talking, listening or hello pose over this frame's clip (DwarfBodyRig.talk_overlay).
func talk_overlay(pose: Dictionary) -> void:
	_rig.talk_overlay(pose)


## Lays a pet-stroking pose over this frame's clip (DwarfBodyRig.pet_overlay): the crouch of DwarfPetPlay.
func pet_overlay(pose: Dictionary) -> void:
	_rig.pet_overlay(pose)


## Stands breathing and blinking with none of the idle gestures: under a chat's talking pose.
func stand_still_pose() -> void:
	_rig.idle_bob(_bob_phase, true)


func is_eating() -> bool:
	return _food != null and _food.active()


## How fast this dwarf does a kind of work (mining, felling, crafting, building), from the
## stat that speeds it (doc 41 "Stats"); 1 for work no stat speeds.
func work_rate(kind: String) -> float:
	return DwarfAssets.work_rate(kind, stats)


## DEV: takes hit points (never below the minimum); returns what was taken.
func dev_hurt(amount: float) -> float:
	return _health.hurt(amount) if _health != null else 0.0


func dev_make_hungry() -> bool:
	if _food == null or is_sleeping() or is_eating() or promotion_pending(): return false
	_food.value = float(_food.config.hungry_threshold)
	_food.retry_hours = 0.0
	return true


func _complete_profession_change(key: String) -> void:
	var promoted := key != profession and key != "base:profession:worker"
	profession = key
	_rig.wear_hat()   # the trade's hat, or a Worker's bare head (doc 304)
	if not profession_experience.has(key): profession_experience[key] = 0
	TaskManager.work_policy_changed()
	if not promoted: return
	WorkFeedback.play_promotion(global_position)
	# A promotion is colony news in the event log (doc 23), with the profession's icon.
	var definition := DwarfAssets.profession_definition(key)
	var options := {"dwarves": [dwarf_id]}
	if definition.has("icon"): options.picture = String(definition.icon)
	EventLog.post("colony", "promoted", {"name": dwarf_name, "profession": key}, options)


func set_work_permission(key: String, allowed: bool) -> void:
	var known := false
	for entry: Dictionary in DwarfAssets.work_permissions():
		if entry.id == key: known = true
	if not known: return
	work_permissions[key] = allowed
	var task := TaskManager.get_task(current_task_id)
	if task != null and not allows_task(task.type): _release_for_assignment_change()
	TaskManager.work_policy_changed()


func allows_task(type: int) -> bool:
	if work_permissions.is_empty(): return true
	return bool(work_permissions.get(DwarfAssets.work_category(Task.type_name(type)), true))


func _release_for_assignment_change() -> void:
	if is_recreating(): _recreation.cancel()
	if current_task_id < 0: return
	abort_task()
	_work_execution.release(dwarf_id, Task.ReleaseReason.PLAYER, not _sleeping)


## Called by TaskManager when the task is cancelled out from under us.
func abort_task() -> void:
	if is_recreating(): _recreation.cancel(dwarf_id)
	if is_eating(): _food.cancel("Meal interrupted; food is preserved.", false)
	if promotion_pending(): _equipment.cancel()
	if _idle_behavior != null: _idle_behavior.cancel()
	_work_execution.abort()
	current_task_id = -1
	stop_walking()


func _on_walk_finished(success: bool) -> void:
	if is_recreating():
		_recreation.walk_finished(self,success)
		return
	if is_eating():
		_food.walk_finished(success)
		return
	if promotion_pending():
		_equipment.walk_finished(success)
		return
	if current_task_id < 0 and _idle_behavior != null and _idle_behavior.owns_walk():
		_idle_behavior.walk_finished(success)
		return
	_work_execution.walk_finished(success)


## Executors already standing at their goal finish the walk through the same
## dispatch as a completed path.
func finish_walk(success: bool) -> void:
	_on_walk_finished(success)


# ── Sleep-lite (doc 16 §2.8 / Phase 5) ────────────────────────────────────────

## The interrupt: release whatever we hold through the §2.8 protocol and sleep
## beside nearby shelter. Local task state is torn down FIRST (phase to NONE before
## stop_walking, the abort_task ordering) so the synchronous walk_finished(false)
## cannot re-enter the executors. The zone reservation is freed by the
## controller on task_released; zone-level progress (completed set) is never
## touched; partial swing progress is discarded — the block starts again in
## full (swings only commit at zero).
func _begin_sleep() -> void:
	if is_recreating(): _recreation.cancel(dwarf_id)
	if is_eating(): _food.cancel("Meal interrupted for rest.", false)
	if promotion_pending(): _equipment.cancel("Promotion cancelled for sleep. The tool is available again.", false)
	if _idle_behavior != null: _idle_behavior.cancel()
	if not NavGrid.is_walkable(current_cell()) and not NavGrid.ladder_at(current_cell()).is_empty():
		# Needs may interrupt a job immediately, but sleep begins on a real floor.
		force_interrupt()
		_ladder_sleep_pending = true
		_ladder_exiting = true
		TaskManager.notify_dwarf_unavailable(dwarf_id)
		return
	_sleeping = true
	_sleep_hours_left = SLEEP_HOURS
	_mood.begin_sleep()
	_release_task_for_need()
	_rest_behavior.begin()


## Drops the task for a need through the §2.8 protocol, leaving the idle pool.
func _release_task_for_need() -> void:
	var had_task := current_task_id >= 0
	_work_execution.clear_task_state()
	current_task_id = -1
	stop_walking()
	_reset_part_offsets()
	if had_task:
		# requeue_dwarf = false: we re-enter the idle pool only on waking (§2.8).
		_work_execution.release(dwarf_id, Task.ReleaseReason.NEED_INTERRUPT, false)
	else:
		TaskManager.notify_dwarf_unavailable(dwarf_id)


## A tired dwarf whose bed stands in a cold room lights that room's fire first (owner,
## 2026-10-30; doc 34 "Bedtime fires"). It takes the fire's own job: fetch a log, set it
## in and light it. One try per bedtime, for at most `rest.bedtime_fire_hours`. True
## while the job runs; false sends the dwarf to bed.
func _light_fire_before_bed(hours: float) -> bool:
	var furniture := get_tree().get_first_node_in_group("furniture_controller")
	if not _bedtime_fire.is_empty():
		_bedtime_fire.hours = float(_bedtime_fire.hours) + hours
		var holding := current_task_id == int(_bedtime_fire.task)
		if holding and float(_bedtime_fire.hours) < float(TaskManager.get_config_section("rest").get("bedtime_fire_hours", 2.0)): return true
		if holding: _release_task_for_need()
		if furniture != null: furniture.get_fires().end_bedtime(_bedtime_fire.fire)
		_bedtime_fire = {}
		return false
	if _bedtime_checked or furniture == null or not NavGrid.is_walkable(current_cell()): return false
	_bedtime_checked = true
	var beds: Array[InstalledFurnitureComponent] = _rest_behavior.bed_rest.ranked_beds(float(TaskManager.get_config_section("rest").get("bed_search_radius", 48)))
	var fires = furniture.get_fires()
	var fire: InstalledFurnitureComponent = fires.bedroom_fire(beds[0]) if not beds.is_empty() else null
	if fire == null: return false
	var task_id: int = fires.bedtime_job(fire, dwarf_id)
	if task_id < 0: return false
	if current_task_id != task_id:
		if is_recreating(): _recreation.cancel(dwarf_id)
		if promotion_pending(): _equipment.cancel("Promotion cancelled for bed. The tool is available again.", false)
		if _idle_behavior != null: _idle_behavior.cancel()
		_release_task_for_need()
		if not TaskManager.assign_to(task_id, dwarf_id):
			fires.end_bedtime(fire)
			return false
	_bedtime_fire = {"fire": fire, "task": task_id, "hours": 0.0}
	return true


func _process_sleeping(delta: float) -> void:
	# Duration counts in IN-GAME hours: honours clock speed, freezes on pause.
	if _rest_behavior.tick(delta * WorldClock.speed):
		var hours := minf(_sleep_hours_left,delta * WorldClock.game_hours_per_real_second())
		var sleep_cell := current_cell()+Vector3i.UP
		if _rest_behavior.bed_rest.bed!=null: sleep_cell = _rest_behavior.bed_rest.bed.origin_cell+Vector3i.UP
		_mood.record_sleep(hours,_rest_behavior.bed_rest.in_personal_bedroom(),RoomManager.temperature_at(sleep_cell))
		# The meter fills evenly as the dwarf sleeps, full as the rest ends, so a dwarf woken
		# early keeps the sleep it had (owner, 2026-10-30).
		if _sleep_hours_left > 0.0: sleep = minf(1.0, sleep + (1.0 - sleep) * hours / _sleep_hours_left)
		_sleep_hours_left -= hours
		if _sleep_hours_left <= 0.0:
			sleep = 1.0
			# A night in the bed finds the dwarf's taste for it before the room's thought.
			meet_pieces([_rest_behavior.bed_rest.bed])
			_mood.finish_sleep(RoomManager.appeal_at(sleep_cell))
			# The colony's cat curled up beside the bed leaves the morning's thought and the night's bond (doc 321, step 4).
			CatSleep.wake(self)
			_rest_behavior.begin_waking()


## The sleep meter is what the dwarf slept: full after a whole rest, partly filled if woken early.
func _wake_up() -> void:
	_sleeping = false
	_sleep_hours_left = 0.0
	_bedtime_checked = false
	if _rest_behavior != null: _rest_behavior.cancel()
	_reset_part_offsets()
	TaskManager.notify_dwarf_idle(dwarf_id)
	# By day the fire kept burning for sleepers goes out once the last one wakes.
	var furniture := get_tree().get_first_node_in_group("furniture_controller") if is_inside_tree() else null
	if furniture != null: furniture.get_fires().dwarf_woke()


func is_sleeping() -> bool:
	return _sleeping


func is_recreating() -> bool:
	return _recreation != null


func is_resting() -> bool:
	return _sleeping and _rest_behavior != null and _rest_behavior.state == "sleeping"


# ── Read-only views for UI and other systems (the agent's own components use the fields) ──
func get_task_phase() -> int: return _work_execution.task_phase
func get_mood() -> RefCounted: return _mood
func get_food() -> RefCounted: return _food
func get_grill_pose() -> RefCounted: return _rig.grill_pose
## The fire this dwarf sits watching at leisure (doc 290's company at a grill), or -1.
func fire_watched() -> int: return _idle_behavior.fire_watched() if _idle_behavior != null else -1
func get_tastes() -> RefCounted: return _tastes
func get_health() -> RefCounted: return _health
## What this dwarf is saying right now, for the bubble over its head (doc 41, "Company"): {}
## while it has nothing to say, else {"turn", "picture", "tone"}. `turn` changes with every new
## thing said; `picture` is a res:// path or ""; `tone` is "plain", "glad" or "sour".
func speech() -> Dictionary:
	return _idle_behavior.speech() if _idle_behavior != null else {}


## The dwarf uses these pieces (the bed after a night, a seat and table after a meal or a
## game): tastes found for the first time go to the journal (doc 41 "Tastes").
func meet_pieces(pieces: Array) -> void:
	for news: Dictionary in _tastes.meet(pieces):
		ColonyJournal.note_taste(self, String(news.id), String(news.kind))
func get_recreation() -> RefCounted: return _recreation
func get_rest_behavior() -> RefCounted: return _rest_behavior
func get_idle_behavior() -> RefCounted: return _idle_behavior
func get_equipment() -> RefCounted: return _equipment
func get_head() -> Node3D: return _head
func get_body() -> Node3D: return _body
func get_slice_y() -> int: return _slice_y
func get_carried_entries() -> Array: return _rig.carried_entries
func get_move_path() -> Array[Vector3i]: return _movement.move_path
func get_sleep_hours_left() -> float: return _sleep_hours_left
func get_haul_deposit() -> Vector3i: return _work_execution.get_haul_deposit()
func get_zone_block() -> Vector3i: return _work_execution.get_zone_block()
func is_climbing() -> bool: return _rig.climbing
func is_ladder_exiting() -> bool: return _ladder_exiting
## The item the dwarf is walking to pick up: the next haul bundle item, else the fetch item.
func target_item() -> Node3D: return _work_execution.target_item()
## Current step, unit and expected time for TaskManager supervision.
func work_sample() -> Dictionary: return _work_execution.sample()
func haul_source() -> RefCounted: return _work_execution.haul_source()
func fetch_source() -> RefCounted: return _work_execution.fetch_source()
func uninstall_source() -> RefCounted: return _work_execution.uninstall_source()


func serialize_state() -> Dictionary:
	var appearance_state: Dictionary = {}
	var carried_items: Array = []
	for entry in _rig.carried_entries:
		if entry is Array and (entry as Array).size() >= 2:
			var cargo: Node3D = (entry as Array)[0]
			carried_items.append({"item_key": String((entry as Array)[1]),
				"count": int(cargo.get_meta("quantity", 1)) if is_instance_valid(cargo) else 1})
			carried_items.back()["disallowed"] = not preload("res://scripts/components/ItemPermission.gd").allowed(cargo)
			if is_instance_valid(cargo) and cargo.has_meta("instance_id"):
				carried_items.back()["instance_id"] = cargo.get_meta("instance_id")
			carried_items.back()["material_id"] = CraftMaterials.of_item(cargo)
			if ItemDropManager.spoil_of(cargo) > 0.0: carried_items.back()["spoil"] = ItemDropManager.spoil_of(cargo)
	if appearance != null:
		appearance_state = {
			"gender": appearance.gender,
			"age_tier": appearance.age_tier,
			"skin_tone": appearance.skin_tone,
			"eye_color": appearance.eye_color,
			"hair_color": appearance.hair_color,
			"hair_style": appearance.hair_style,
			"eyebrow_style": appearance.eyebrow_style,
			"beard_style": appearance.beard_style,
			"scar": appearance.scar,
			"clothing": appearance.clothing,
		}
	var state := {
		"id": dwarf_id,
		"name": dwarf_name,
		"gender": gender,
		"appearance": appearance_state,
		"traits": traits.duplicate(),
		"tastes": _tastes.tastes.duplicate(),
		"found_tastes": _tastes.found.keys(),
		"stats": stats.duplicate(),
		"profession": profession,
		"profession_experience": profession_experience.duplicate(true),
		"work_permissions": work_permissions.duplicate(true),
		"position": SaveManager.pack_v3(position),
		"rotation_y": rotation.y,
		"sleep": sleep,
		"sleeping": _sleeping,
		"sleep_hours_left": _sleep_hours_left,
		"mood": _mood.serialize(),
		"food": _food.serialize(),
		"carried_items": carried_items,
		"equipment": _equipment.serialize() if _equipment != null else {},
	}
	# Health saves only while the dwarf is hurt; a full dwarf has nothing to keep.
	if _health.saved_points() >= 0.0: state["health"] = _health.saved_points()
	# Nor does a dwarf who has never landed or dried a fish keep a catch log.
	if not catch_log.is_empty(): state["catch_log"] = catch_log.duplicate(true)
	return state

func restore_saved_runtime(state: Dictionary) -> void:
	if is_recreating(): _recreation.cancel(dwarf_id)
	if is_eating(): _food.cancel("", false)
	if _idle_behavior != null: _idle_behavior.cancel()
	if _rest_behavior != null: _rest_behavior.cancel()
	sleep = clampf(float(state.sleep), 0.0, 1.0)
	_sleeping = bool(state.sleeping)
	_sleep_hours_left = maxf(float(state.sleep_hours_left), 0.0)
	_mood.restore(state.mood)
	_food.restore(state.food)
	_health.setup(stats, float(state.get("health", -1.0)))
	current_task_id = -1
	_task_phase = TaskPhase.NONE
	stop_walking()
	_reset_part_offsets()
	_equipment.restore(state.get("equipment", {}))
	if _sleeping: _rest_behavior.begin(true)

# ── Interruption ──────────────────────────────────────────────────────────────

## Instant deterministic interruption: cancel recreation, a meal or a pending
## promotion, or force-release the current task with reason PLAYER and return
## to the idle pool immediately. Returns false if there was nothing to interrupt.
func force_interrupt() -> bool:
	if is_recreating():
		_recreation.cancel()
		return true
	if is_eating():
		_food.cancel()
		return true
	if promotion_pending():
		_equipment.cancel()
		return true
	if current_task_id < 0:
		return false
	_work_execution.clear_task_state()
	current_task_id = -1
	stop_walking()
	_reset_part_offsets()
	_work_execution.release(dwarf_id, Task.ReleaseReason.PLAYER)
	return true

# ── DEV helpers (Dwarves window buttons) ──────────────────────────────────────

## Drops the sleep stat to the threshold so the ORGANIC interrupt path fires on
## the next frame — tests release + sleep + wake + resume without waiting out most
## of a game day's drain. Returns false if the dwarf is already asleep.
func dev_make_tired() -> bool:
	if _sleeping:
		return false
	sleep = SLEEP_THRESHOLD
	return true

# ── Physical support ──────────────────────────────────────────────────────────

## Every state needs physical support, including idle/sleeping dwarves and old
## saved positions. Terrain edits can remove support or raise it into our feet.
## Recover before doing work or asking navigation for a path.
func _settle_missing_support() -> bool:
	if not _movement.lift_from_raised_floor() and not _movement.snap_to_floor(): return false
	# Move first so interruption drops cargo at the actual landing. Normal
	# cleanup releases source/seat/tool claims and reports a failed walk once.
	abort_task()
	if _sleeping and _rest_behavior != null: _rest_behavior.begin()
	_work_execution.release(dwarf_id,Task.ReleaseReason.PATH_INVALID,not _sleeping)
	return true


## The item's floor cell, distinct from the adjacent worker's stand cell.
func item_floor_cell(node: Node3D) -> Vector3i:
	if node.has_meta("floor_cell"): return node.get_meta("floor_cell")   # a handoff marker (StorageComponent)
	return Vector3i(
		floori(node.position.x),
		int(round(node.position.y)) - 1,
		floori(node.position.z))


## Hard Rule 12 cargo drop (DwarfCarryWork), for the meal and promotion components.
func _drop_carried_at_feet() -> void:
	_work_execution.drop_carried_at_feet()


# ── Movement (doc 16 step 3b; path following lives in DwarfMovement) ──────────

## Current FLOOR cell (the block under the feet). Standing height is
## floor_y + 1, so the floor is one below the rounded position.
func current_cell() -> Vector3i:
	return Vector3i(
		floori(global_position.x),
		int(round(global_position.y)) - 1,
		floori(global_position.z))


var _ladder_exiting := false
var _ladder_sleep_pending := false


func needs_ladder_exit() -> bool:
	return _ladder_exiting or (not NavGrid.ladder_at(current_cell()).is_empty() and not NavGrid.is_walkable(current_cell()))

func _process_ladder_exit(delta: float) -> void:
	TaskManager.notify_dwarf_unavailable(dwarf_id)
	if _movement.ladder_fall_target.x >= 0:
		var target := Vector3(_movement.ladder_fall_target) + Vector3(.5, 1, .5)
		global_position = global_position.move_toward(target, travel_speed() * delta)
		if global_position.is_equal_approx(target):
			_movement.ladder_fall_target = Vector3i(-1,-1,-1)
			_movement.clear_path()
		return
	if not _ladder_exiting or _movement.move_path.is_empty():
		var route := NavGrid.ladder_at(current_cell())
		if route.is_empty() or NavGrid.is_walkable(current_cell()):
			_ladder_exiting = false
			if _ladder_sleep_pending:
				_ladder_sleep_pending = false
				_begin_sleep()
			else: TaskManager.notify_dwarf_idle(dwarf_id)
			return
		_ladder_exiting = true
		# If mining removed the foot support, continue down to the next real floor.
		var base: Vector3i = route.base
		if not NavGrid.is_walkable(base):
			base = NavGrid.walkable_floor_at(base.x, base.z, base.y, base.y - 1)
			if base.x >= 0:
				# Support destruction settles the actor down its clear column;
				# it does not create traversable rungs beneath the installed route.
				_movement.ladder_fall_target = base
				_movement.clear_path()
				return
		if not walk_to(base): return
	_movement.follow_path(delta)


## Orders a walk to a goal floor cell. Returns true if a path was found and
## the walk began; emits walk_finished(success) when it ends either way.
func walk_to(goal_cell: Vector3i) -> bool:
	if is_recreating(): _recreation.cancel()
	if is_eating(): _food.cancel("Meal interrupted by movement.")
	if promotion_pending(): _equipment.cancel("Promotion cancelled by movement.")
	if _idle_behavior != null and _idle_behavior.active(): _idle_behavior.cancel()
	return _movement.walk_to(goal_cell)


## Leisure uses only short, fully checked flat segments. No global A* search
## or ladder route is needed, and normal work can replace this path immediately.
func walk_nearby(goal_cell: Vector3i) -> void:
	if is_recreating(): _recreation.cancel()
	if is_eating(): _food.cancel("Meal interrupted by movement.")
	if promotion_pending(): _equipment.cancel("Promotion cancelled by movement.")
	_movement.walk_nearby(goal_cell)


func stop_walking() -> void:
	_movement.stop_walking()


## Starts a walk along a route a component has already searched: a meal, foraging, a game, a
## promotion's tool. The body leaves its work spot first, as for walk_to. `private_walk`: the
## route keeps to rooms the dwarf may use (a meal's seat, a game), and so do its replans.
func start_route(path: Array, private_walk := false) -> void:
	_movement.start_route(path, private_walk)


func stop_short_of(contact: Vector3, reach: float) -> void:
	_movement.stop_short_of(contact, reach)


func is_walking() -> bool:
	return _movement.is_walking()


## Whether the walk in hand is for its own sake (doc 41, "Pace"): a stroll, a visit, a seat, the cat, a
## game. Such a walk goes at the walking pace. Every other one hurries: a job, a meal, a bed, an order.
func strolling() -> bool:
	if is_recreating(): return true
	if current_task_id >= 0 or _sleeping or is_eating() or promotion_pending(): return false
	return _idle_behavior != null and _idle_behavior.owns_walk() and not _idle_behavior.routed_walk()


## Looking for its way back to the settlement, or walking it (DwarfIdleBehavior; doc 41, "Going home").
func heading_home() -> bool:
	return _idle_behavior != null and _idle_behavior.heading_home()


## A meal search found nothing from here: leisure looks for the way home at once, if home is far.
func ask_home() -> void:
	if _idle_behavior != null: _idle_behavior.ask_home()


## Blocks a second this dwarf covers on open ground now: its pace under its load.
func travel_speed() -> float:
	return _movement.travel_speed()


# Thin forwarders for the other dwarf components (DwarfMovement / DwarfBodyRig).
func _clear_path() -> void: _movement.clear_path()
func _follow_path(delta: float) -> void: _movement.follow_path(delta)
func _reset_part_offsets() -> void: _rig.reset_part_offsets()
func blend_pose() -> void: _rig.blend_pose()
func _idle_bob() -> void: _rig.idle_bob(_bob_phase)


func set_name_label_visible(show_label: bool) -> void:
	var label := get_node_or_null("NameLabel")
	if label != null:
		(label as Label3D).visible = show_label


func _exit_tree() -> void:
	if is_recreating(): _recreation.cancel(dwarf_id)
	if _food != null: _food.release_reservation()
	if _rest_behavior != null: _rest_behavior.cancel()
	if _idle_behavior != null: _idle_behavior.cancel()
	if _equipment != null: _equipment.release_reservation()


# ── Slice culling: director selects the cut; movement refreshes visibility ───

var _slice_y := SliceController.MAX_SLICE_Y

func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		set_notify_transform(true)
	elif what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
		# Stair/ladder travel can cross the slice without changing the slice
		# control. Refresh before rendering, including restored/paused moves.
		_update_slice_visibility()

func apply_slice(slice_y: int) -> void:
	_slice_y = slice_y
	_update_slice_visibility()

func _update_slice_visibility() -> void:
	var within_slice := floori(global_position.y) <= _slice_y
	if visible != within_slice: visible = within_slice
