extends RefCounted

## Low-cost, interruptible leisure. The dwarf stays in the scheduler's idle
## pool. No tasks, goods or needs are created by wandering or using a chair.
const Seating = preload("res://scripts/components/FurnitureSeating.gd")
const Privacy = preload("DwarfPrivacy.gd")
const PetPlay = preload("res://scripts/components/DwarfPetPlay.gd")
const Route = preload("res://scripts/components/WorkRouteProbe.gd")
const Travel = preload("DwarfForaging.gd")
## How many of the nearest things built a dwarf looks for a short walk to (doc 41, "Going home").
const HOME_THINGS := 24
var _privacy := Privacy.new()
var agent: DwarfAgent
var config: Dictionary
var state := "waiting"
var home := Vector3i(-1,-1,-1)
var goal := Vector3i(-1,-1,-1)
var timer := 0.0
var elapsed := 0.0
var seat: InstalledFurnitureComponent
var _furniture: Node
var _rng := RandomNumberGenerator.new()
var _chairs: Array = []
var _chair_index := 0
var _sitting_blend := 0.0
var _seat_check_revision := -1
var _focus_fire_id := -1
var _relax_hands: Array[Vector3] = []
var _relax_elapsed := 0.0
## The chat this dwarf is part of (DwarfSocial.Chat; doc 41, "Company"): it walks over
## ("to_chat"), talks on its feet ("chatting") or talks from its seat ("sitting"). cancel() leaves it.
var chat: RefCounted
## This dwarf's part in playing with the colony's cat (DwarfPetPlay; doc 41, "Company"): it walks over
## ("to_pet") and pets the cat on its feet ("petting"). cancel() leaves it.
var pet_play: RefCounted
## Going home (doc 41, "Going home"): the search for a way back to the settlement, kept from frame to
## frame while the dwarf stands and looks ("finding_way"), the cell beside the flag it leads to, and
## the wait before the dwarf next asks whether it is far from home. Then it walks ("going_home").
var _way_home := {}
var _way_cells := 0
var _home_goal := Vector3i(-1,-1,-1)
var _home_timer := 0.0
## The look that comes first: is something the colony built a short walk off? The search, the cells
## it may end on (beside the nearest things built) and the first of them, which names the search.
var _near := {}
var _near_goals := {}
var _near_goal := Vector3i(-1,-1,-1)
var _near_cells := 0
var _home_asked := false   # a meal search failed: look for the way at once (DwarfFoodBehavior)

func _init(owner: DwarfAgent) -> void:
	agent = owner
	pet_play = PetPlay.new(self)
	config = TaskManager.get_config_section("idle")
	_rng.seed = hash([WorldGenerator.world_seed, agent.dwarf_id, "leisure"])

func owns_walk() -> bool:
	return state in ["strolling","to_seat","leaving_room","stepping_up","to_chat","to_pet","going_home"]

## The one leisure walk along a searched route, not a short straight line: the walk home. It hurries,
## and a step that is no longer clear is walked round (DwarfMovement).
func routed_walk() -> bool:
	return state == "going_home"

## Looking for the way back to the settlement or walking it. Hunger waits for the walk's end: the
## food is that way (DwarfFoodBehavior.begin_if_needed).
func heading_home() -> bool:
	return state in ["finding_way","going_home"]

## A meal search found no food from where the dwarf stands. If that is far from the settlement, the
## next look for the way home does not wait out `home_delay_seconds`.
func ask_home() -> void:
	_home_asked = true

func active() -> bool:
	return home.x >= 0

func cancel() -> void:
	var walking := owns_walk()
	state = "waiting" # Clear before stop_walking emits its synchronous callback.
	var talk := chat
	chat = null
	if talk != null: talk.leave(agent)
	pet_play.leave()
	_release_seat()
	home = Vector3i(-1,-1,-1)
	goal = home
	_chairs = []
	_way_home = {}
	_near = {}
	_near_goals = {}
	_privacy.reset()
	_sitting_blend = 0.0
	_relax_hands.clear()
	if walking: agent.stop_walking()
	agent._reset_part_offsets()

## Dining already owns this chair and is fully seated. Keep the claim, pose and
## any fire it faces while returning to interruptible idle rest, then lower the
## empty hands.
func continue_seated(occupied: InstalledFurnitureComponent, controller: Node, access: Vector3i, fire_id := -1) -> void:
	seat = occupied
	_furniture = controller
	home = agent.current_cell()
	goal = access
	state = "sitting"
	timer = _range("sit_min_seconds","sit_max_seconds")
	elapsed = 0.0
	_chairs = []
	_privacy.reset()
	_sitting_blend = 1.0
	_seat_check_revision = -1
	_focus_fire_id = fire_id
	_relax_hands.assign([agent._hand_l.position,agent._hand_r.position])
	_relax_elapsed = 0.0
	agent._reset_part_offsets()
	_pose()

## The fire a seated dwarf faces, or -1 (doc 290: company for a dwarf grilling there).
func fire_watched() -> int:
	return _focus_fire_id if state == "sitting" and seat != null else -1

func _release_seat() -> void:
	if seat != null and seat.idle_seat_owner == agent.dwarf_id:
		seat.idle_seat_owner = -1
		seat.idle_seat_yaw_steps = -1
	seat = null
	_focus_fire_id = -1

func tick(delta: float) -> bool:
	# External/DEV walks retain control. Sleep, ladders and tasks are handled
	# before this method; cargo must never be taken on a leisure walk.
	if not agent._carried_entries.is_empty() or (agent.is_walking() and not owns_walk()): return false
	# Planning retains stationary leisure, but furniture removal, changed
	# access and privacy still invalidate the chair immediately.
	if state in ["to_seat","sitting","standing_up"] and not _seat_valid():
		cancel()
		return true
	# A chat on its feet talks on while a job is planned for one of the two.
	if state == "chatting":
		elapsed += delta
		if chat == null: _pause()
		else: _talk_standing(delta)
		return true
	# So does a play with the cat on its feet.
	if state == "petting":
		elapsed += delta
		if pet_play.active(): pet_play.tick(delta)
		else: _pause()
		return true
	if TaskManager.planning_held(agent.dwarf_id) and Privacy.allowed(agent.current_cell(),agent.dwarf_id):
		if chat != null and state == "sitting": _talk_seated()
		return true
	if home.x < 0:
		home = agent.current_cell()
		timer = _range("start_delay_min_seconds","start_delay_max_seconds")
		_home_timer = 0.0 if _home_asked else float(config.get("home_delay_seconds",20.0))
		_home_asked = false
		state = "waiting"
	elapsed += delta
	if state=="leaving_room":
		if not _privacy.leave(agent,delta): cancel()
		return true
	if not Privacy.allowed(agent.current_cell(),agent.dwarf_id):
		cancel()
		home = agent.current_cell()
		state = "leaving_room"
		_privacy.leave(agent,delta)
		return true
	# A step up stays on checked ground. The walk home follows its searched route, and the walker
	# checks each step of it.
	if state in ["stepping_up","going_home"]:
		if state=="stepping_up" and (not NavGrid.is_walkable(goal) or not Privacy.segment(agent.current_cell(),goal,agent.dwarf_id)):
			cancel()
			return true
		agent._follow_path(delta)
		return true
	if owns_walk():
		# Straight local routes cannot acquire a distant detour or use ladders.
		if (state=="strolling" and not _clear_stop(goal)) or not Privacy.segment(agent.current_cell(),goal,agent.dwarf_id) or not NavGrid.line_walkable_flat_from(agent.global_position,goal):
			cancel()
			return true
		agent._follow_path(delta)
		return true
	if state in ["sitting","standing_up"]:
		var step := delta / maxf(.05,float(config.get("seat_transition_seconds",.5)))
		_sitting_blend = move_toward(_sitting_blend,0.0 if state=="standing_up" else 1.0,step)
		_relax_elapsed += delta
		if chat != null and state == "sitting":
			_talk_seated()
			timer = maxf(timer,1.0)   # the two sit until the talk ends
		else: _pose()
		timer -= delta
		if state=="sitting" and timer <= 0: state = "standing_up"
		if state=="standing_up" and _sitting_blend <= 0:
			_release_seat()
			agent._reset_part_offsets()
			_pause()
		return true
	_look_around()
	if state=="looking_for_seat":
		_find_seat_step()
		return true
	if state=="finding_way":
		_find_way_home()
		return true
	if _far_from_home(delta): return true
	timer -= delta
	if timer > 0: return true
	# Company first: another idle dwarf near enough to walk over to (DwarfSocial).
	if agent.social != null and agent.social.start_chat(agent): return true
	# Then the cat, company's second kind (DwarfPetPlay).
	if pet_play.start(): return true
	if _rng.randf() < float(config.get("seat_chance",.6)):
		_furniture = agent.get_tree().get_first_node_in_group("furniture_controller")
		if is_instance_valid(_furniture):
			_chairs = _furniture.get_installed_pieces()
			_chair_index = 0
			state = "looking_for_seat"
			return true
	_wander()
	return true

## Going home (doc 41): a dwarf with nothing to do beyond the settlement goes back to it. Asked
## every `home_check_seconds` of standing about, after `home_delay_seconds` in which work nearby may
## still come. True while the dwarf looks for something built near by and once it has begun to look
## for the way home.
func _far_from_home(delta: float) -> bool:
	if not _near_goals.is_empty(): return _look_near()
	_home_timer -= delta
	if _home_timer > 0.0: return false
	_home_timer = float(config.get("home_check_seconds",10.0))
	var director := agent.get_tree().get_first_node_in_group("dwarf_director")
	if director == null or director.settlement_anchor.y < 0: return false
	var here := agent.current_cell()
	if not NavGrid.is_walkable(here): return false
	_home_goal = director.camp_goal()
	if _home_goal.x < 0: return false
	_near_goals = _built_near(here, director.settlement_anchor)
	if _near_goals.is_empty(): return _set_off()
	_near = {}
	_near_cells = 0
	_near_goal = _near_goals.keys()[0]
	return _look_near()

## The settlement is what the colony has made of it (owner, 2026-11-25): the flag, every installed
## piece of furniture, every storage zone and every field. These are the cells beside the nearest of
## them, `HOME_THINGS` at most, that lie within `settlement_walk` blocks in a straight line; a walk
## that short can end nowhere farther off. Empty: nothing built is near.
func _built_near(here: Vector3i, flag: Vector3i) -> Dictionary:
	var reach := float(config.get("settlement_walk",64))
	var things: Array = []
	_note_built(things,here,flag,reach)
	var furniture := agent.get_tree().get_first_node_in_group("furniture_controller")
	if furniture != null:
		for piece: InstalledFurnitureComponent in furniture.get_installed_pieces():
			if not piece.flagged_uninstall: _note_built(things,here,piece.origin_cell,reach)
	# A store or a field is one thing, as near as its nearest tile.
	for zone: StockpileZoneComponent in StockpileManager.get_zones():
		_note_built(things,here,_nearest_of(here,zone.tile_cells),reach)
	var farming := agent.get_tree().get_first_node_in_group("farming_system")
	if farming != null: _note_built(things,here,_nearest_of(here,farming.field_cells()),reach)
	var goals := {}
	for thing: Array in things:
		for x in [-1,0,1]:
			for z in [-1,0,1]: goals[(thing[1] as Vector3i)+Vector3i(x,0,z)] = true
	return goals

func _nearest_of(here: Vector3i, cells: Array) -> Vector3i:
	var best := Vector3i(-1,-1,-1)
	var least := INF
	for cell: Vector3i in cells:
		var distance := Vector3(cell-here).length_squared()
		if distance < least:
			least = distance
			best = cell
	return best

## Keeps `things` to the `HOME_THINGS` nearest: [distance, cell] each.
func _note_built(things: Array, here: Vector3i, cell: Vector3i, reach: float) -> void:
	if cell.y < 0: return
	var distance := Vector3(cell-here).length()
	if distance > reach: return
	if things.size() < HOME_THINGS:
		things.append([distance,cell])
		return
	var farthest := 0
	for i in range(1,things.size()):
		if float(things[i][0]) > float(things[farthest][0]): farthest = i
	if distance < float(things[farthest][0]): things[farthest] = [distance,cell]

## One slice of the look for something built a short walk off: a walk's own search, to any of the
## cells beside the nearest things built. Near is a way of `settlement_walk` blocks or less, as a
## meal's seat is near by its walk (DwarfDining). A tower's top is near by its stair, and the foot of
## a cliff is far by the way round, however near either lies in a straight line. The dwarf stands
## about meanwhile as before. True while it looks and once it sets off; false when it is at home.
func _look_near() -> bool:
	var here := agent.current_cell()
	var before := int(_near.get("expanded",0))
	var result := NavGrid.advance_reachability(_near,here,_near_goal,int(config.get("home_nodes",64)),
		Time.get_ticks_usec()+int(config.get("home_budget_usec",250)),false,_near_goals)
	# Every cell opened counts, also by a search the changing ground made begin again, so the look ends.
	var opened := int(_near.get("expanded",0))
	_near_cells += opened-before if opened >= before else opened
	if result == NavGrid.ProbeResult.SEARCHING and _near_cells < 2*NavGrid.DEFAULT_MAX_NODES: return true
	var near := result == NavGrid.ProbeResult.REACHABLE \
		and Travel.path_length(here,_near.get("path",[])) <= float(config.get("settlement_walk",64))
	_near = {}
	_near_goals = {}
	if not near: return _set_off()
	_home_timer = float(config.get("home_retry_seconds",240.0))
	return false

func _set_off() -> bool:
	_near = {}
	_near_goals = {}
	_way_home = {}
	_way_cells = 0
	state = "finding_way"
	return true

## One slice of the search for the way to the flag, under the same ceiling as a job's (WorkRouteProbe).
## The dwarf stands and looks about meanwhile and takes work as ever. No way found: it stays, and
## asks again after `home_retry_seconds`.
func _find_way_home() -> void:
	var deadline := Time.get_ticks_usec()+int(config.get("home_budget_usec",250))
	var before := int(_way_home.get("expanded",0))
	var result := Route.advance_walk(_way_home,agent.current_cell(),_home_goal,int(config.get("home_nodes",64)),deadline)
	# Every cell opened counts, also by a search the changing ground made begin again, so the look ends.
	var opened := int(_way_home.get("expanded",0))
	_way_cells += opened-before if opened >= before else opened
	if result == NavGrid.ProbeResult.SEARCHING:
		if _way_cells < 2*int(TaskManager.get_config_section("supervision").get("maximum_search_nodes",24000)): return
		result = NavGrid.ProbeResult.BUDGET_EXHAUSTED
	var path: Array = _way_home.get("path",[])
	_way_home = {}
	if result != NavGrid.ProbeResult.REACHABLE or path.size() < 2:
		_home_timer = float(config.get("home_retry_seconds",240.0))
		_pause()
		return
	goal = path.back()
	state = "going_home"
	agent.start_route(path)

func _range(lo: String, hi: String) -> float:
	return _rng.randf_range(float(config.get(lo,5.0)),float(config.get(hi,10.0)))

func _pause() -> void:
	state = "waiting"
	goal = Vector3i(-1,-1,-1)
	timer = _range("pause_min_seconds","pause_max_seconds")

func _wander() -> void:
	var from := agent.current_cell()
	var radius := int(config.get("walk_radius",5))
	for attempt in range(int(config.get("candidate_attempts",12))):
		var cell := from+Vector3i(_rng.randi_range(-radius,radius),0,_rng.randi_range(-radius,radius))
		if Vector2(cell.x-from.x,cell.z-from.z).length() < 2.0: continue
		if not _local(cell) or not _uncrowded(cell) or not _clear_stop(cell): continue
		if not Privacy.segment(from,cell,agent.dwarf_id) or not NavGrid.line_walkable_flat(from,cell): continue
		goal = cell
		state = "strolling"
		agent.walk_nearby(cell)
		return
	if _step_up(): return
	_pause() # A boxed-in dwarf waits; no search loop and no forced teleport.

## A floor preview leaves occupied tiles unfinished. Flat-only wandering could
## strand an idle dwarf in that shallow hole forever. Try one adjacent step up
## using ordinary movement, clearance and privacy rules; never jump a wall.
func _step_up() -> bool:
	var from := agent.current_cell()
	if not NavGrid.is_walkable(from): return false
	for offset: Vector3i in [Vector3i.LEFT,Vector3i.RIGHT,Vector3i.FORWARD,Vector3i.BACK]:
		var cell := from+offset+Vector3i.UP
		if Vector2(cell.x-home.x,cell.z-home.z).length()>float(config.get("home_radius",9)): continue
		if not NavGrid.is_walkable(cell) or not Privacy.segment(from,cell,agent.dwarf_id): continue
		var previous_home := home
		# walk_to clears leisure first; give it ownership only after success.
		if not agent.walk_to(cell):
			home = previous_home
			continue
		home = Vector3i(previous_home.x,cell.y,previous_home.z)
		goal = cell
		state = "stepping_up"
		return true
	return false

func _local(cell: Vector3i) -> bool:
	return cell.y == home.y and Vector2(cell.x-home.x,cell.z-home.z).length() <= float(config.get("home_radius",9))

## `company`: the dwarf this one is walking over to talk to, who may stand nearer than the spacing.
func _uncrowded(cell: Vector3i, company: DwarfAgent = null) -> bool:
	var point := Vector3(cell)+Vector3(.5,1,.5)
	var spacing := float(config.get("spacing",2.4))
	for other: DwarfAgent in TaskManager.get_agents():
		if other == agent or other == company or not is_instance_valid(other): continue
		if point.distance_to(other.global_position) < spacing: return false
		if other.get_idle_behavior() != null and other.get_idle_behavior().goal.x >= 0:
			if Vector3(cell-other.get_idle_behavior().goal).length() < spacing: return false
	return true

func _clear_stop(cell: Vector3i) -> bool:
	if not Privacy.allowed(cell,agent.dwarf_id) or RoomManager.is_door_cell(cell): return false
	if not NavGrid.is_walkable(cell): return false
	for offset: Vector3i in [Vector3i.ZERO,Vector3i.LEFT,Vector3i.RIGHT,Vector3i.FORWARD,Vector3i.BACK]:
		if not NavGrid.ladder_at(cell+offset).is_empty(): return false
	for zone in StockpileManager.get_zones():
		if cell in zone.tile_cells: return false
	var furniture := agent.get_tree().get_first_node_in_group("furniture_controller")
	if furniture != null:
		if furniture.get_ghost_at(cell) != null: return false
		for offset: Vector3i in [Vector3i.LEFT,Vector3i.RIGHT,Vector3i.FORWARD,Vector3i.BACK]:
			if furniture.get_installed_at(cell+offset) != null: return false
	return true

## One furniture candidate per frame; no full-colony pathfinding burst.
func _find_seat_step() -> void:
	if _chair_index >= _chairs.size():
		_chairs = []
		_wander()
		return
	var candidate: InstalledFurnitureComponent = _chairs[_chair_index]
	_chair_index += 1
	if _furniture.get_seating().is_recreation_seat(candidate): return
	if candidate.flagged_uninstall or candidate.idle_seat_owner >= 0 or not is_instance_valid(candidate.node): return
	if not Seating.is_chair(candidate.def) or not candidate.def.seating_chair.has("rest_pose"): return
	if not Privacy.allowed(candidate.origin_cell,agent.dwarf_id): return
	if Vector3(candidate.origin_cell-agent.current_cell()).length() > float(config.get("seat_radius",9)): return
	# Picked once per visit: a stool turns to a table or a burning fire if it fits.
	var facing: Dictionary = _furniture.get_seating().facing(candidate,float(config.get("seat_focus_radius",6)))
	if facing.is_empty(): return
	var access := Seating.access_cells(candidate.def,candidate.origin_cell,candidate.yaw_steps)
	var from := agent.current_cell()
	access.sort_custom(func(a: Vector3i,b: Vector3i): return Vector3(a-from).length_squared() < Vector3(b-from).length_squared())
	for cell in access:
		if not _local(cell) or not _uncrowded(cell) or not NavGrid.is_walkable(cell): continue
		if not Privacy.segment(from,cell,agent.dwarf_id) or not NavGrid.line_walkable_flat(from,cell): continue
		seat = candidate
		seat.idle_seat_owner = agent.dwarf_id
		seat.idle_seat_yaw_steps = int(facing.yaw)
		_focus_fire_id = int(facing.get("fire_id",-1))
		_seat_check_revision = -1
		goal = cell
		state = "to_seat"
		_chairs = []
		agent.walk_nearby(cell)
		return

func _seat_valid() -> bool:
	if seat == null or not is_instance_valid(_furniture) or not is_instance_valid(seat.node): return false
	if not Privacy.allowed(seat.origin_cell,agent.dwarf_id): return false
	if _furniture.get_installed(seat.installed_id) != seat or seat.flagged_uninstall: return false
	if seat.idle_seat_owner != agent.dwarf_id or not NavGrid.is_walkable(goal): return false
	for cell in seat.cells:
		if not BlockRegistry.is_solid(WorldData.get_live_block(cell.x,cell.y,cell.z)): return false
	if _seat_check_revision != NavGrid.navigation_revision:
		if not _furniture.get_seating().placement_reason(seat.def,seat.origin_cell,Seating.clearance_yaw(seat),seat).is_empty(): return false
		_seat_check_revision = NavGrid.navigation_revision
	return true

func walk_finished(success: bool) -> void:
	if state=="leaving_room": return
	if not owns_walk(): return
	if state=="to_chat":
		if success and chat != null and agent.current_cell() == goal:
			state = "chatting"
			chat.arrived()
		else:
			var talk := chat
			chat = null
			if talk != null: talk.leave(agent)
			_pause()
		return
	if state=="to_pet":
		if success and agent.current_cell() == goal and pet_play.arrived():
			state = "petting"
			agent.blend_pose()
		else:
			pet_play.leave()
			_pause()
		return
	if state=="going_home":
		# Home ground from here: the next strolls stay round this spot. A walk that lost its way
		# leaves the dwarf where it stopped, to ask again later.
		home = agent.current_cell()
		if not success: _home_timer = float(config.get("home_retry_seconds",240.0))
		_pause()
		return
	if success and state=="to_seat" and _seat_valid():
		state = "sitting"
		_sitting_blend = 0.0
		timer = _range("sit_min_seconds","sit_max_seconds")
		agent.rotation.y = float(seat.idle_seat_yaw_steps)*PI*.5
	else:
		_release_seat()
		_pause()

func _look_around() -> void:
	agent._idle_bob()
	if is_instance_valid(agent.get_head()): agent.get_head().rotation.y += sin(elapsed*.45+agent._bob_phase)*.16

func _vector(values: Array) -> Vector3:
	return Vector3(float(values[0]),float(values[1]),float(values[2]))

## Keep the logical actor on the proven access tile. Seating only offsets its
## visual parts into the chair, so interruption/load never starts inside solid
## furniture. Each seat definition supplies its supported torso and resting limbs.
func _pose() -> void:
	var base := agent.to_local(seat.node.global_position)
	# Art viewers also supply a lightweight owner for the existing rest pose.
	var settings: Dictionary = _furniture.get_seating().chair_settings(seat) if _furniture is FurniturePlacementController else seat.def.seating_chair
	var pose: Dictionary = settings.rest_pose
	var parts := {"body":agent.get_body(),"left_hand":agent._hand_l,"right_hand":agent._hand_r,
		"left_foot":agent._foot_l,"right_foot":agent._foot_r}
	# Sitting, the feet step to the chair and then the body lowers, leaning into it. Getting up runs it
	# backward: the body pushes up from the planted feet, then they step clear.
	var feet := smoothstep(0.0,.45,_sitting_blend)
	var settle := smoothstep(.25,1.0,_sitting_blend)
	var lean := sin(settle*PI)*.22
	for key: String in parts:
		if not is_instance_valid(parts[key]): continue
		var foot: bool = key.ends_with("foot")
		parts[key].position = (base+_vector(pose[key]))*(feet if foot else settle)
		if foot: parts[key].position.y += sin(feet*PI)*.14
	if is_instance_valid(agent.get_body()):
		agent.get_body().rotation.x = lean
		var center := Vector3(0,1.15,0)
		agent.get_body().position += center-agent.get_body().basis*center
	if not _relax_hands.is_empty():
		var blend := smoothstep(0.0,maxf(.05,float(config.get("seat_transition_seconds",.5))),_relax_elapsed)
		agent._hand_l.position = _relax_hands[0].lerp(agent._hand_l.position,blend)
		agent._hand_r.position = _relax_hands[1].lerp(agent._hand_r.position,blend)
		if blend >= 1.0: _relax_hands.clear()
	if is_instance_valid(agent.get_head()):
		agent.get_head().position = (base+_vector(pose.get("head",pose.body))+Vector3(0,sin(elapsed*1.8)*.012,0))*settle
		agent.get_head().position.z += lean*.9   # the head leads the lean
		var look := 0.0
		# In a chat the head turns to the other dwarf instead (talk_overlay), not to the fire as well.
		var fire = _furniture.get_installed(_focus_fire_id) if chat == null else null
		if fire != null and not fire.flagged_uninstall and is_instance_valid(fire.node):
			var direction: Vector3 = fire.node.global_position-seat.node.global_position
			look = clampf(wrapf(atan2(direction.x,direction.z)-agent.rotation.y,-PI,PI),-PI*.25,PI*.25)
		agent.get_head().rotation.y = (look+sin(elapsed*.7+agent._bob_phase)*.025)*settle

# ── Company (doc 41, "Company") ───────────────────────────────────────────────

## Standing where it is, neither walking nor seated: a dwarf another may walk up to.
func standing_still() -> bool:
	return state == "waiting" and not agent.is_walking()

## Settled on a seat with its meal done: a dwarf that may talk from where it sits.
func seated() -> bool:
	return state == "sitting" and seat != null and _sitting_blend >= 1.0 and is_instance_valid(seat.node)

## Where the dwarf's head is for a chat: over its seat when it sits, else where it stands.
func chat_spot() -> Vector3:
	return seat.node.global_position if seated() else agent.global_position

## A place to stand and talk with `other`: `apart` blocks off it (heads are two blocks wide, so
## three leaves a block between them for the hands), the nearest to here that this dwarf may stop
## on, with a clear level line from here to it and from it to `other`. (-1,-1,-1) if none.
func chat_stop(other: DwarfAgent, apart: int) -> Vector3i:
	return stop_beside(other.current_cell(),apart,other)

## The same for any floor cell `at` (the colony's cat stands on one): a place `apart` blocks off it, the
## nearest to here that this dwarf may stop on, with a clear level line from here to it and from it to `at`.
## `company` is the dwarf stood beside, if it is one, who may be nearer than the spacing. (-1,-1,-1) if none.
func stop_beside(at: Vector3i, apart: int, company: DwarfAgent = null) -> Vector3i:
	var from := agent.current_cell()
	var best := Vector3i(-1,-1,-1)
	var nearest := INF
	for x in range(-apart,apart+1):
		for z in range(-apart,apart+1):
			if maxi(absi(x),absi(z)) != apart: continue
			var cell := at+Vector3i(x,0,z)
			var cost := Vector3(cell-from).length_squared()
			if cost >= nearest or not _clear_stop(cell) or not _uncrowded(cell,company): continue
			if cell != from and (not Privacy.segment(from,cell,agent.dwarf_id) or not NavGrid.line_walkable_flat(from,cell)): continue
			if not NavGrid.line_walkable_flat(cell,at): continue
			best = cell
			nearest = cost
	return best

## This dwarf had the idea: it walks to `stop` and the talk begins when it arrives.
func go_to_chat(talk: RefCounted, stop: Vector3i) -> void:
	chat = talk
	# A dwarf whose leisure had not begun (the DEV button) begins it here, or the next tick would.
	if home.x < 0: home = agent.current_cell()
	goal = stop
	if stop == agent.current_cell():
		state = "chatting"
		agent.blend_pose()
		talk.arrived()
		return
	state = "to_chat"
	agent.walk_nearby(stop)

## This dwarf has had the idea of the cat (DwarfPetPlay.start): it walks to `stop` and the play begins when it
## is there. Beside the cat already, it begins at once.
func go_to_pet(stop: Vector3i) -> void:
	# A dwarf whose leisure had not begun begins it here, or the next tick would.
	if home.x < 0: home = agent.current_cell()
	goal = stop
	if stop == agent.current_cell():
		if pet_play.arrived():
			state = "petting"
			agent.blend_pose()
		else: _pause()
		return
	state = "to_pet"
	agent.walk_nearby(stop)

## The play with the cat has ended where the dwarf stands, and not by its own leaving: it idles on.
func pet_over() -> void:
	agent.blend_pose()
	_pause()

## Another dwarf is coming over, or the two sit near each other: this one waits and turns to it.
func join_chat(talk: RefCounted) -> void:
	chat = talk
	if state == "sitting": return
	if home.x < 0: home = agent.current_cell()
	goal = agent.current_cell()
	state = "chatting"
	agent.blend_pose()

## The chat has ended, and not by this dwarf's own leaving: it idles on where it is.
func chat_over() -> void:
	chat = null
	if state == "sitting": return
	var walking := state == "to_chat"
	state = "waiting" # Clear before stop_walking emits its synchronous callback.
	if walking: agent.stop_walking()
	agent.blend_pose()
	_pause()

## On its feet: it turns to the other dwarf and holds the chat's pose over a quiet stand.
func _talk_standing(delta: float) -> void:
	var toward: Vector3 = chat.partner_of(agent).global_position-agent.global_position
	if Vector2(toward.x,toward.z).length_squared() > .01:
		agent.rotation.y = lerp_angle(agent.rotation.y,atan2(toward.x,toward.z),minf(1.0,delta*8.0))
	agent.stand_still_pose()
	agent.talk_overlay(chat.pose_of(agent))

## On its seat: the seated pose, with the head turned to the other dwarf and the hands talking.
func _talk_seated() -> void:
	_pose()
	agent.talk_overlay(chat.pose_of(agent))

## What the dwarf is saying in a chat, for the bubble over its head (DwarfAgent.speech).
func speech() -> Dictionary:
	return chat.speech_of(agent) if chat != null else {}

func describe() -> Dictionary:
	if chat != null:
		var lines: Dictionary = chat.describe(agent)
		return {"activity":lines.activity, "explanation":lines.explanation, "destination":goal if state=="to_chat" else Vector3i(-1,-1,-1)}
	var play: Dictionary = pet_play.describe()
	if not play.is_empty():
		return {"activity":play.activity, "explanation":play.explanation, "destination":goal if state=="to_pet" else Vector3i(-1,-1,-1)}
	match state:
		"stepping_up": return {"activity":"Stepping up", "explanation":"Climbing onto nearby ground; available for work.", "destination":goal}
		"finding_way": return {"activity":"Looking for the way home", "explanation":"Far from the settlement with nothing to do; available for work.", "destination":_home_goal}
		"going_home": return {"activity":"Heading home", "explanation":"Walking back to the settlement; available for work.", "destination":goal}
		"leaving_room": return {"activity":"Leaving bedroom", "explanation":"Giving the bedroom its privacy; available for work.", "destination":goal}
		"strolling": return {"activity":"Strolling nearby", "explanation":"Taking a short walk while available for work.", "destination":goal}
		"to_seat": return {"activity":"Going to sit", "explanation":"Heading to a nearby free chair; available for work.", "destination":goal}
		"sitting","standing_up": return {"activity":"Sitting" if state=="sitting" else "Getting up", "explanation":"Taking a seat while available for work.", "destination":goal}
	return {"activity":"Looking around", "explanation":"Taking a breather while available for work.", "destination":Vector3i(-1,-1,-1)}
