extends RefCounted

## A dwarf's part in playing with the colony's cat (doc 41, "Company"; doc 321, step 3): company's second kind,
## through the same door as a chat. After its chat attempt, an idle dwarf whose wait has ended asks `start`: if
## the cat is near and in the mood the dwarf walks over (the idle behaviour's state "to_pet", its walk),
## crouches beside the cat and pets it (state "petting", DwarfPetPose) for a few seconds. A play of
## `earn_seconds` or more leaves "Played with Biscuit" (DwarfMood.record_pet) and something to talk of; one cut
## short leaves nothing and may be tried again soon. The cat is the dwarf's partner and is never claimed:
## nothing is reserved and nobody is stopped. The cat's own part is CatCompany, reached through the cat's
## `company`. DwarfIdleBehavior.cancel() is the one way out, as for every leisure; it calls `leave`.
## Held beside the chat by DwarfIdleBehavior (`pet_play`). Nothing here is saved but the thought, which the
## mood keeps. Tuning is `social.pet` in task_config.json.
const PetPose = preload("res://scripts/components/DwarfPetPose.gd")
const Wildlife = preload("res://scripts/systems/WildlifeManager.gd")
const Wording = preload("res://scripts/components/Wording.gd")

var idle: RefCounted       # the DwarfIdleBehavior that holds this
var agent: DwarfAgent
var phase := ""            # "", "coming" (walking over) or "playing"
var played := 0.0          # game seconds of play so far
var _cat: WeakRef
var _cat_name := ""        # the cat's name, kept for the panel and the thought
var _cat_picture := ""     # its picture, for the bubble of the dwarf who tells of the play
var _length := 0.0         # how long this play lasts
var _retry_at := 0.0       # when a play cut short may be tried again (DwarfSocial.now)


func _init(owner: RefCounted) -> void:
	idle = owner
	agent = owner.agent


func active() -> bool:
	return phase != ""


## An idle dwarf whose wait has ended looks for the cat before it strolls or sits: it goes when the cat is within
## reach on its level and in the mood, there is a place to stand beside it that a stroll could reach, and a roll
## says so. True when the dwarf is off to play (or already beside the cat). A dwarf with no DwarfSocial, as in a
## test's bare fixture, or in a scene with no cat, meets nobody.
func start() -> bool:
	var social: RefCounted = agent.social
	if social == null or not agent.is_inside_tree() or social.now < _retry_at or agent.get_mood().pet_retry_hours > 0.0: return false
	if not social.free_for_company(agent): return false
	var cat := _find_cat()
	if cat == null or not cat.wants_company(): return false
	var settings: Dictionary = social.config.pet
	var at: Vector3i = cat.cell + Vector3i.DOWN
	var here := agent.current_cell()
	if at.y != here.y or Vector2(at.x - here.x, at.z - here.z).length() > float(settings.radius): return false
	var stop: Vector3i = idle.stop_beside(at, int(settings.stand_apart))
	if stop.x < 0 or social.rng.randf() >= float(settings.chance): return false
	_cat = weakref(cat)
	_cat_name = cat.shown_name()
	_cat_picture = cat.icon()
	_length = social.rng.randf_range(float(settings.min_seconds), float(settings.max_seconds))
	played = 0.0
	phase = "coming"
	cat.company.welcome(agent)
	idle.go_to_pet(stop)
	return true


## The dwarf stands where it set out for. False, and nothing kept, when the cat has gone off or has business of
## its own: the dwarf idles on.
func arrived() -> bool:
	var cat := _cat_node()
	if cat == null or not cat.wants_company() or not _near(cat):
		_finish()
		return false
	phase = "playing"
	cat.company.begin_play(agent)
	return true


## One frame of the play, in game seconds: the dwarf turns to the cat and crouches over it, and the play ends when
## its time is up, or at once when the cat has gone off.
func tick(delta: float) -> void:
	var cat := _cat_node()
	if cat == null or not cat.wants_company() or not cat.company.is_with(agent.dwarf_id) or not _near(cat):
		_finish()
		idle.pet_over()
		return
	played += delta
	var toward: Vector3 = cat.global_position - agent.global_position
	var bearing := atan2(toward.x, toward.z)
	if Vector2(toward.x, toward.z).length_squared() > .01:
		agent.rotation.y = lerp_angle(agent.rotation.y, bearing, minf(1.0, delta * 8.0))
	agent.stand_still_pose()
	agent.pet_overlay(PetPose.stroking(played, _length, agent.dwarf_id, wrapf(bearing - agent.rotation.y, -PI, PI), Vector2(toward.x, toward.z).length()))
	if played >= _length:
		_finish()
		idle.pet_over()


## The dwarf is called away (DwarfIdleBehavior.cancel): a play that had lasted long enough still counts.
func leave() -> void:
	if phase != "": _finish()


## The play is over, whichever way: one that lasted gives the thought and a topic of talk, and the dwarf waits
## `mood.pet.cooldown_hours` before the next; one cut short gives nothing and waits only `retry_seconds`.
func _finish() -> void:
	var social: RefCounted = agent.social
	var cat := _cat_node()
	var earned := phase == "playing" and played >= float(social.config.pet.earn_seconds)
	phase = ""
	_cat = null
	if earned and cat != null:
		var tier: int = cat.company.finish_play(agent.dwarf_id, played)
		agent.get_mood().record_pet(_cat_name, tier)
		agent.note_deed("played_with_cat", {"pet": _cat_name, "pet_picture": _cat_picture})
		return
	if cat != null: cat.company.release(agent.dwarf_id)
	_retry_at = social.now + float(social.config.pet.retry_seconds)


## The panel's two lines for this dwarf: what it is doing, and why. {} when it is not off to the cat.
func describe() -> Dictionary:
	if phase == "": return {}
	var step := "petting" if phase == "playing" else "to_pet"
	var fields := {"name": _cat_name}
	return {"activity": Wording.of(agent.social.words.activity, step, fields), "explanation": Wording.of(agent.social.words.explanation, step, fields)}


func _find_cat() -> Node3D:
	var wildlife: Node = Wildlife.find(agent.get_tree())
	return wildlife.pet() if wildlife != null else null


func _cat_node() -> Node3D:
	return _cat.get_ref() as Node3D if _cat != null else null


## Whether the cat is where a dwarf can reach it: on the dwarf's level and within `reach` blocks. It stands still
## for a visitor, but a hop in flight when the dwarf set out may have taken it a cell off.
func _near(cat: Node3D) -> bool:
	var gap: Vector3 = cat.global_position - agent.global_position
	return cat.cell.y - 1 == agent.current_cell().y and Vector2(gap.x, gap.z).length() <= float(agent.social.config.pet.reach)
