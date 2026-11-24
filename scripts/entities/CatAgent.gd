extends "res://scripts/entities/GrazerAgent.gd"
## The colony's cat (doc 321, step 1). It comes with the flag, lives about the camp and can be
## selected, and it is saved with its name and its look (one of cat.json's `looks`: a tabby, a ginger
## or a black cat, each its own models, joints and picture). It never flees. It grows hungry and eats (step 2): hungry,
## it takes a fish from storage; famished, it fishes for itself and then hunts; nothing hurts it. Dwarves
## play with it (step 3) and grow fond of it (step 4): `bonds` keeps how well each dwarf knows it, and it
## sleeps beside the bed of its person. It is a pet: WildlifeManager counts it in no wild population,
## never names it prey for a wolf and never removes it (`is_pet`).
##
## What it does is a priority list of small behaviour components (`behaviors`, in
## scripts/components/Cat*.gd; see CatBehavior). Each frame, in order, each is asked to `tick`;
## the first to answer true has the cat for that frame. The last, CatWander, always does. To add a
## behaviour, write its component and add one line to `_make_behaviors`. Behaviours move and rest
## the cat only through the public functions below; the shared grazer's hops, support and falls
## carry on under them.
const Wander = preload("res://scripts/components/CatWander.gd")
const Feeding = preload("res://scripts/components/CatFeeding.gd")
## The appetite's codes from fed to famished (words in animal_words.json); cat.json's feeding gives
## the hunger each begins at.
const APPETITES: Array[String] = ["fed", "hungry", "famished"]
const Company = preload("res://scripts/components/CatCompany.gd")
const SleepBeside = preload("res://scripts/components/CatSleepBeside.gd")
const Bonds = preload("res://scripts/components/CatBonds.gd")

## The cat's company (doc 321, step 3): a dwarf that comes to play with the cat tells it through this, and
## asks it whether the cat still has it (DwarfPetPlay). It is in `behaviors` too, above the wander. Made with
## the cat, which a play's bond points go to.
var company: RefCounted
## How well each dwarf knows the cat (doc 321, step 4; CatBonds): kept here so a second pet could keep its own.
var bonds: RefCounted

## The name the player gave it at the founding (the world's first suggestion when they left it).
var pet_name := ""
## Which of the cat's looks it is, a key of cat.json's `looks`. Its maker (WildlifeManager.add_cat) sets
## it before `configure`; it never changes, and it is saved.
var look := ""
## What the cat does, most urgent first.
var behaviors: Array = []
var tail: Node3D
## The wildlife owner that made it, whose prey rules and captures its hunt goes by (null for a cat
## made another way, which then cannot hunt).
var wildlife: Node


func configure(data: Dictionary, id: String, origin: Vector3i, seed_value: int, models: Dictionary) -> void:
	super.configure(data, id, origin, seed_value, models)
	# It arrives fed and rested.
	hunger = 0.0
	fatigue = 0.0
	bonds = Bonds.new(definition.bond)
	behaviors = _make_behaviors()
	_pose()


## The cat's behaviours, most urgent first: the one place the list is made. A hungry cat goes to its dinner, a
## cat a dwarf is playing with stays for the play, and only then does it lie beside its person's bed or wander.
func _make_behaviors() -> Array:
	company = Company.new(self)
	return [Feeding.new(), company, SleepBeside.new(), Wander.new()]


func _build_visual(models: Dictionary) -> void:
	# Rig numbers live in cat.json, each look's own (its visual_pose); parts keep standing coordinates.
	var pose: Dictionary = look_definition().visual_pose
	visual.add_child((models.body as PackedScene).instantiate())
	head = Node3D.new()
	head.position = _point(pose.head)
	visual.add_child(head)
	var face := (models.head as PackedScene).instantiate() as Node3D
	head.add_child(face)
	face.position = -head.position
	tail = Node3D.new()
	tail.position = _point(pose.tail)
	visual.add_child(tail)
	var brush := (models.tail as PackedScene).instantiate() as Node3D
	tail.add_child(brush)
	brush.position = -tail.position


## A cat flees nothing: the threats are not passed on (the shared grazer's flight reads them),
## and each behaviour in turn may take the frame before the shared movement carries on.
func advance(seconds: float, hours: float, _threats: Array) -> void:
	if seconds <= 0: return
	for behavior in behaviors:
		if behavior.tick(self, seconds, hours): break
	super.advance(seconds, hours, [])


## The behaviours decide in `advance`; a timer that runs out leaves the cat as it is until its
## next frame.
func _decide(_threat: Vector3, _threat_distance: float) -> void:
	pass


# ── What a behaviour may ask of the cat ──────────────────────────────────────────────────────

## Whether the cat is between things: not mid-hop and not holding an activity. A behaviour that
## chooses what it does next acts only when it is.
func is_free() -> bool:
	return hop_progress >= 1.0 and timer <= 0.0


## Whether the cat is free, or only napping, which business of its own may end: a hungry cat does
## not sleep through its dinner. (A sit is short and the company's hold ends when the cat wants none.)
func is_at_ease() -> bool:
	return hop_progress >= 1.0 and (timer <= 0.0 or activity == "napping")


## The cat stays where it is under `activity_code` (a code with words in animal_words.json) for
## `seconds`.
func hold(activity_code: String, seconds: float) -> void:
	activity = activity_code
	timer = seconds


## The cells the cat can hop to from here.
func hop_cells() -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for next in Navigation.neighbors(cell, int(definition.navigation.clearance), footprint):
		if _can_enter(next): cells.append(next)
	return cells


## Starts a hop to `next` (one of hop_cells) under `activity_code`, then waits `pause` seconds. A
## `stride` over 0 is the seconds the hop takes in place of the species' own (a hunt's quick steps).
func hop_to(next: Vector3i, activity_code: String, pause := 0.0, stride := 0.0) -> void:
	activity = activity_code
	_hop(next)
	if stride > 0.0: hop_seconds = _hop_duration(stride)
	timer = pause


## One hop on the way to `goal`, a point on the cat's own level: the first step of a bounded
## search that routes round walls and through doorways (an animal knows nothing of rooms; a
## door piece has no collision), ending where the goal is in sight within `reach`. False when
## the cat is already there or the search (at most `budget` cells) finds no way. `stride` is hop_to's.
func step_toward(goal: Vector3, activity_code: String, reach := 1.0, budget := 64, stride := 0.0) -> bool:
	var next := Navigation.approach(cell, goal, int(definition.navigation.clearance), footprint, budget, reach)
	if next == cell or not _can_enter(next): return false
	hop_to(next, activity_code, 0.0, stride)
	return true


## Turns the cat to face `point`, a place in the world, as far as `seconds` allow: at most `turn_rate` radians a
## second (`company` in cat.json). It faces -Z, as a hop's direction sets it.
func turn_toward(point: Vector3, seconds: float) -> void:
	var toward := point - global_position
	if Vector2(toward.x, toward.z).length_squared() < 0.01: return
	var step := float(definition.company.turn_rate) * seconds
	rotation.y += clampf(wrapf(atan2(-toward.x, -toward.z) - rotation.y, -PI, PI), -step, step)


## The way the cat faces, as a step on the ground.
func heading() -> Vector3i:
	return Vector3i(roundi(-sin(rotation.y)), 0, roundi(-cos(rotation.y)))


## Whether it is the hours when the cat naps most (`rest_hours` in cat.json, which each animal
## keeps up to an hour from).
func is_rest_time() -> bool:
	return _rest_time()


## Whether the cat is in the mood for a dwarf's company: it is unless it has business of its own, a
## meal under way or a hunger it has not met (a hungry cat does not play). A dwarf who would play
## with it asks first.
func wants_company() -> bool:
	for behavior in behaviors:
		if behavior.is_busy(self): return false
	return true


## How hungry the cat is, as a code with words in animal_words.json (`appetite`): fed, hungry from
## `hungry_at` and famished from `famished_at` (cat.json's feeding).
func appetite() -> String:
	var feeding: Dictionary = definition.feeding
	if hunger >= float(feeding.famished_at): return APPETITES[2]
	return APPETITES[1] if hunger >= float(feeding.hungry_at) else APPETITES[0]


## Whether the cat is at least as hungry as `code`, one of the appetite codes.
func appetite_reaches(code: String) -> bool:
	return APPETITES.find(appetite()) >= APPETITES.find(code)


## The cat has eaten: `relief` comes off its hunger (never below fed).
func feed(relief: float) -> void:
	hunger = clampf(hunger - relief, 0.0, 1.0)


## The name shown for the cat: the one the player gave it, else its kind.
func shown_name() -> String:
	return pet_name if not pet_name.is_empty() else String(definition.display_name)


## The cat's look as cat.json gives it: its name, its model parts, its joints and its picture.
func look_definition() -> Dictionary:
	return definition.looks[look]


## What kind of cat it is, in the words of its look ("Ginger cat"): shown under its own name on its card.
func kind_name() -> String:
	return String(look_definition().display_name)


## The cat's picture, its head in its own colours: what Events, a chat's bubble and a dwarf's sheet show for it.
func icon() -> String:
	return String(look_definition().icon)


## Whether the cat lies within `blocks` of `point` along the ground, on the same level.
func is_near(point: Vector3, blocks: float) -> bool:
	var gap := global_position - point
	return Vector2(gap.x, gap.z).length() <= blocks and absf(gap.y) < 1.0


## A dwarf has earned points with the cat for `reason`, a key of cat.json's bond.points ("play" or "night"): they
## go to its bond (CatBonds), and a dwarf who thereby becomes a Friend or a Best friend is said in Events, once for
## each rise, with Locate to the dwarf. Gives back the dwarf's tier with the cat after the points, for the thought
## a play leaves.
func add_bond(dwarf_id: int, reason: String) -> int:
	var rose: int = bonds.add(dwarf_id, bonds.points_for(reason))
	var line: String = bonds.rise_line(rose) if rose >= 0 else ""
	var dwarf: Node = TaskManager.get_agent(dwarf_id)
	if not line.is_empty() and dwarf != null:
		EventLog.post("colony", line, {"pet": shown_name(), "name": dwarf.dwarf_name}, {"picture": icon(), "dwarves": [dwarf_id]})
	return bonds.tier(dwarf_id)


# ── Pose ─────────────────────────────────────────────────────────────────────────────────────

func _pose() -> void:
	var moving := hop_progress < 1
	var napping := activity == "napping"
	var sitting := activity == "sitting"
	var petted := activity == "being_petted"
	var purr: Dictionary = definition.company.purr
	var bob := (0.5 + 0.5 * sin(pose_time * float(purr.bob_rate))) * float(purr.bob)
	visual.position.y = sin(hop_progress * PI) * float(definition.navigation.hop_height) if moving else bob if petted else 0.0
	_squash_stretch(hop_progress if moving else 1.0)
	# The head: down on its paws when napping, lifted to the dwarf above it when petted, turning to look about when sitting.
	head.rotation.x = -0.5 + sin(pose_time * 1.5) * 0.02 if napping else float(purr.head_lift) + sin(pose_time * 1.6) * 0.03 if petted else sin(pose_time * 0.9) * 0.05 if sitting else 0.0
	head.rotation.y = sin(pose_time * 0.55) * 0.6 if sitting else 0.0
	# The tail: let down when napping, up and curling to either side when petted, swaying when sitting, swinging a little on the move.
	tail.rotation.x = 0.7 if napping else -float(purr.tail_lift) if petted else 0.0
	tail.rotation.z = sin(pose_time * 2.4) * 0.3 if sitting else sin(pose_time * float(purr.tail_rate)) * float(purr.tail_curl) if petted else sin(pose_time * 5.0) * 0.12 if moving else 0.0
	_meal_pose()


## What a meal changes of the pose, over the base one (doc 321, step 2): eating, head down and bobbing at the
## food with the tail still; fishing, head low over the water, the tail curled and still; stalking (under
## stalking_rabbit, stalking_duck or the code of another prey), head down and the tail's tip twitching.
func _meal_pose() -> void:
	if activity == "eating":
		head.rotation.x = -0.6 + sin(pose_time * 7.0) * 0.08
		tail.rotation.z = sin(pose_time * 1.6) * 0.15
	elif activity == "fishing":
		head.rotation.x = -0.35 + sin(pose_time * 0.8) * 0.03
		head.rotation.y = 0.0
		tail.rotation.x = 0.4
		tail.rotation.z = sin(pose_time * 1.1) * 0.1
	elif is_stalking():
		head.rotation.x = -0.3
		tail.rotation.x = 0.5
		tail.rotation.z = sin(pose_time * 9.0) * 0.3


## Whether the cat is stalking prey: what it is doing is the code its prey's kind gives in cat.json.
func is_stalking() -> bool:
	for kind: Dictionary in definition.feeding.hunting.prey.values():
		if activity == String(kind.stalking): return true
	return false


# ── Saving ───────────────────────────────────────────────────────────────────────────────────

## The shared grazer's state, and `pet`: its name, its look, its bonds and whatever its behaviours keep.
func serialize_state() -> Dictionary:
	var result := super.serialize_state()
	var pet := {"name": pet_name, "look": look}
	pet.merge(bonds.serialize())
	for behavior in behaviors:
		if behavior.has_method("serialize"): pet.merge(behavior.serialize())
	result.pet = pet
	return result


## The look is not read here: a cat is made in it (WildlifeManager.restore_state gives add_cat the saved one).
func restore_state(state: Dictionary) -> void:
	pet_name = String(state.pet.name)
	bonds.restore(state.pet)
	for behavior in behaviors:
		if behavior.has_method("restore"): behavior.restore(state.pet)
	super.restore_state(state)


## A cat that leaves the scene (a load replaces it) lets go of what its behaviours hold: a claim on a
## stored fish is given back at once.
func _exit_tree() -> void:
	for behavior in behaviors: behavior.let_go()
