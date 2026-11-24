extends RefCounted

## Company (doc 41, "Company"): the hello two dwarves give in passing, and the chats of idle and
## seated dwarves. One for the colony, owned by DwarfDirector and handed to each dwarf it spawns
## (DwarfAgent.social). It keeps who may greet or chat again and the chats under way; none of that
## is saved. A chat is leisure: both dwarves stay in the idle pool, DwarfIdleBehavior holds each
## one's part of it, and that script's cancel() is the one way out. The colony's cat is company's
## second kind and has its own part (DwarfPetPlay), which asks `free_for_company` and takes this one's
## rolls (`rng`) and clock (`now`).
const Picking = preload("res://scripts/components/ObjectPicking.gd")
const Pictures = preload("res://scripts/components/Pictures.gd")
const TalkPose = preload("res://scripts/components/DwarfTalkPose.gd")
const Tastes = preload("res://scripts/components/DwarfTastes.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const EYES := Vector3(0,2.5,0)
const STEP := 1.2          # two dwarves a step apart in height still meet
const SEAT_TURN := 2.0     # two sitters talk when neither would have to turn further than this
const UNHEARD := .5        # seconds a voice waits when its clip could not be heard

var config: Dictionary     # task_config.json, "social"
var company: Dictionary    # the two thoughts' numbers (mood.company)
var words: Dictionary      # data/dwarves/social.json
var now := 0.0             # game seconds this has run
var chats: Array = []
var _cursor := 0
var _looks := 0.0
var turns := 0             # how many things have been said: each takes the next number
var _hello_pairs := {}     # two dwarves -> the game second they may greet again
var _hello_ready := {}     # dwarf id -> the game second it may greet again
var _chat_pairs := {}
var _chat_ready := {}
var _told := {}            # speaker id -> {listener id -> {deed -> the hour of the one it has told}}
var rng := RandomNumberGenerator.new()   # company's own rolls, apart from leisure's


func _init() -> void:
	config = TaskManager.get_config_section("social")
	company = TaskManager.get_config_section("mood").get("company", {})
	words = DwarfAssets.get_social_data()
	for code: String in words.get("topics", {}):
		if not String(words.topics[code].get("mime", "")) in TalkPose.MIMES:
			push_error("DwarfSocial: the topic '%s' names a mime DwarfTalkPose lacks." % code)
	reset()


## A new colony, or a load: nobody has met anybody yet.
func reset() -> void:
	for chat: Chat in chats.duplicate(): chat.end()
	chats.clear()
	_hello_pairs.clear()
	_hello_ready.clear()
	_chat_pairs.clear()
	_chat_ready.clear()
	_told.clear()
	now = 0.0
	rng.seed = hash([WorldGenerator.world_seed, "company"])


func tick(delta: float) -> void:
	var seconds := WorldClock.game_seconds(delta)
	if seconds <= 0.0 or SaveManager.is_loading(): return
	now += seconds
	for chat: Chat in chats.duplicate(): chat.tick(seconds)
	var roster := _roster()
	if roster.size() < 2: return
	# One dwarf a frame looks round at the others, more at higher speeds, so two who pass are not missed.
	_looks += maxf(1.0, WorldClock.speed)
	while _looks >= 1.0:
		_looks -= 1.0
		_cursor = (_cursor + 1) % roster.size()
		_look_round(roster[_cursor], roster)


func _roster() -> Array[DwarfAgent]:
	var roster: Array[DwarfAgent] = []
	for agent: DwarfAgent in TaskManager.get_agents():
		if agent.social == self and agent.is_inside_tree() and not agent.is_queued_for_deletion(): roster.append(agent)
	return roster


func _look_round(dwarf: DwarfAgent, roster: Array[DwarfAgent]) -> void:
	if not _awake(dwarf): return
	for other: DwarfAgent in roster:
		if other == dwarf or not _awake(other): continue
		var gap := other.global_position - dwarf.global_position
		if absf(gap.y) > STEP: continue
		var apart := Vector2(gap.x, gap.z).length()
		if _seats_together(dwarf, other):
			_begin(dwarf, other, true)
		elif apart <= float(config.hello.distance) and _may_greet(dwarf, other) and in_sight(dwarf, other):
			greeted(dwarf, other)
			dwarf.greet(other, 0.0)
			other.greet(dwarf, float(config.hello.answer_seconds))


# ── A hello ────────────────────────────────────────────────────────────────────

func _awake(agent: DwarfAgent) -> bool:
	return is_instance_valid(agent) and agent.is_inside_tree() and not agent.is_queued_for_deletion() \
		and not agent.is_sleeping() and not agent.is_climbing() and not agent.is_ladder_exiting()


func _may_greet(first: DwarfAgent, second: DwarfAgent) -> bool:
	if now < float(_hello_ready.get(first.dwarf_id, 0.0)) or now < float(_hello_ready.get(second.dwarf_id, 0.0)): return false
	if now < float(_hello_pairs.get(_pair(first, second), 0.0)): return false
	var talk: RefCounted = first.get_idle_behavior().chat if first.get_idle_behavior() != null else null
	return talk == null or second.get_idle_behavior() == null or second.get_idle_behavior().chat != talk


## Two dwarves have said hello, in passing or as their chat begins: each has the thought, and
## neither greets again for a while.
func greeted(first: DwarfAgent, second: DwarfAgent) -> void:
	_hello_pairs[_pair(first, second)] = now + _seconds(float(config.hello.pair_hours))
	for dwarf: DwarfAgent in [first, second]:
		_hello_ready[dwarf.dwarf_id] = now + float(config.hello.dwarf_seconds)
		if not _has(dwarf, "shy_trait"): dwarf.get_mood().record_hello()


## Whether no ground stands between two dwarves' heads.
func in_sight(first: DwarfAgent, second: DwarfAgent) -> bool:
	var from := first.global_position + EYES
	var line := second.global_position + EYES - from
	return line.length() < .01 or Picking.terrain_hit(from, line.normalized(), WorldData.WORLD_SIZE_Y - 1, line.length()).is_empty()


# ── A chat ─────────────────────────────────────────────────────────────────────

## An idle dwarf whose wait has ended looks for company before it strolls or sits: the nearest
## idle dwarf standing within reach, with a place to stand a few blocks off it. True when the two
## now have a chat (the dwarf is walking over, or already there). `forced` is the DEV button:
## no roll and no waits.
func start_chat(dwarf: DwarfAgent, forced := false) -> bool:
	if not free_for_company(dwarf): return false
	if not forced and (_has(dwarf, "shy_trait") or now < float(_chat_ready.get(dwarf.dwarf_id, 0.0))): return false
	var here := dwarf.global_position
	var best: DwarfAgent = null
	var best_stop := Vector3i(-1,-1,-1)
	var nearest := float(config.chat.radius)
	for other: DwarfAgent in _roster():
		if other == dwarf or not free_for_company(other) or not other.get_idle_behavior().standing_still(): continue
		if not forced and not _due(dwarf, other): continue
		var gap := other.global_position - here
		if not is_zero_approx(gap.y) or Vector2(gap.x, gap.z).length() > nearest: continue
		var stop: Vector3i = dwarf.get_idle_behavior().chat_stop(other, int(config.chat.stand_apart))
		if stop.x < 0: continue
		best = other
		best_stop = stop
		nearest = Vector2(gap.x, gap.z).length()
	if best == null: return false
	# Half the time it goes; a keen dwarf twice as often.
	if not forced and rng.randf() >= float(config.chat.chance) * (2.0 if _has(dwarf, "keen_trait") else 1.0): return false
	_begin(dwarf, best, false, best_stop)
	return true


## DEV: the dwarf chats with the nearest free dwarf at once, whatever the waits. Says what happened.
func dev_chat(dwarf: DwarfAgent) -> String:
	if dwarf.get_idle_behavior() == null or not _awake(dwarf) or dwarf.current_task_id >= 0: return "%s is busy." % dwarf.dwarf_name
	dwarf.get_idle_behavior().cancel()
	for other: DwarfAgent in _roster():
		if other != dwarf and free_for_company(other) and not other.get_idle_behavior().standing_still(): other.get_idle_behavior().cancel()
	if not start_chat(dwarf, true): return "%s found nobody idle to talk to within %d blocks on its level." % [dwarf.dwarf_name, int(config.chat.radius)]
	return "%s is off to chat with %s." % [dwarf.dwarf_name, dwarf.get_idle_behavior().chat.partner_of(dwarf).dwarf_name]


## Whether a dwarf may keep company now, with another dwarf or with the colony's cat (DwarfPetPlay asks it
## too): awake, with no job, nothing in its hands and nothing it is waiting on, neither hungry nor tired.
func free_for_company(agent: DwarfAgent) -> bool:
	if not _awake(agent) or agent.get_idle_behavior() == null or agent.get_idle_behavior().chat != null: return false
	if agent.current_task_id >= 0 or agent.get_task_phase() != DwarfAgent.TaskPhase.NONE: return false
	if agent.is_eating() or agent.is_recreating() or agent.promotion_pending(): return false
	if agent.sleep <= DwarfAgent.SLEEP_THRESHOLD or agent.get_food().hungry(): return false
	if not agent.get_carried_entries().is_empty() or agent.needs_ladder_exit(): return false
	return NavGrid.is_walkable(agent.current_cell())


## Neither has chatted lately, nor the two with each other.
func _due(first: DwarfAgent, second: DwarfAgent) -> bool:
	return now >= float(_chat_ready.get(first.dwarf_id, 0.0)) and now >= float(_chat_ready.get(second.dwarf_id, 0.0)) \
		and now >= float(_chat_pairs.get(_pair(first, second), 0.0))


## Two dwarves sitting where they can talk: on seats that face one fire, or seats near enough (one
## table's are), each within a head's turn of the other.
func _seats_together(first: DwarfAgent, second: DwarfAgent) -> bool:
	if first.get_idle_behavior() == null or second.get_idle_behavior() == null: return false
	if not first.get_idle_behavior().seated() or not second.get_idle_behavior().seated(): return false
	if not free_for_company(first) or not free_for_company(second) or not _due(first, second): return false
	var fire: int = first.fire_watched()
	var between: Vector3 = second.get_idle_behavior().chat_spot() - first.get_idle_behavior().chat_spot()
	if Vector2(between.x, between.z).length() > float(config.chat.seat_distance) and (fire < 0 or fire != second.fire_watched()): return false
	return absf(bearing(first, second)) <= SEAT_TURN and absf(bearing(second, first)) <= SEAT_TURN and in_sight(first, second)


func _begin(first: DwarfAgent, second: DwarfAgent, seated: bool, stop := Vector3i(-1,-1,-1)) -> void:
	var chat := Chat.new(self, first, second, seated)
	chats.append(chat)
	second.get_idle_behavior().join_chat(chat)
	if seated:
		first.get_idle_behavior().join_chat(chat)
		chat.arrived()
	else:
		first.get_idle_behavior().go_to_chat(chat, stop)


## A chat is over. One that lasted gives both its thought, and neither chats again for a while;
## one cut short may be tried again soon.
func chat_ended(chat: Chat, earned: bool) -> void:
	chats.erase(chat)
	var first: DwarfAgent = chat.members[0]
	var second: DwarfAgent = chat.members[1]
	var again := now + (_seconds(float(config.chat.cooldown_hours)) if earned else float(config.chat.retry_seconds))
	for dwarf: DwarfAgent in [first, second]:
		if is_instance_valid(dwarf): _chat_ready[dwarf.dwarf_id] = again
	if not earned or not is_instance_valid(first) or not is_instance_valid(second): return
	_chat_pairs[_pair(first, second)] = now + _seconds(float(config.chat.pair_hours))
	first.get_mood().record_chat(second.dwarf_name, chat_points(first, second))
	second.get_mood().record_chat(first.dwarf_name, chat_points(second, first))


## What a chat with `other` gives `dwarf`, as a share of happiness: more from a charming talker
## and for a keen dwarf, and one small amount for a shy one whoever it talks to.
func chat_points(dwarf: DwarfAgent, other: DwarfAgent) -> float:
	if _has(dwarf, "shy_trait"): return float(company.shy_chat)
	var average := int(DwarfAssets.get_stat_data().get("average", 3))
	return talker_points(int(other.stats.get(String(company.stat), average))) + (float(company.keen_bonus) if _has(dwarf, "keen_trait") else 0.0)


## What a chat with a talker of this Charisma step gives the other dwarf, before that dwarf's own
## traits: the sheet's Charisma line says it.
static func talker_points(step: int) -> float:
	var numbers: Dictionary = TaskManager.get_config_section("mood").get("company", {})
	var average := int(DwarfAssets.get_stat_data().get("average", 3))
	return maxf(float(numbers.chat_bonus) + float(step - average) * float(numbers.charisma_step), float(numbers.chat_least))


## Which way `from` would have to turn to face `to`, in radians: 0 ahead, positive to its left.
func bearing(from: DwarfAgent, to: DwarfAgent) -> float:
	var toward: Vector3 = (to.get_idle_behavior().chat_spot() - from.get_idle_behavior().chat_spot()).rotated(Vector3.UP, -from.rotation.y)
	return atan2(toward.x, toward.z)


## A dwarf's place in the voices' range, 0 the lowest to 1 the highest: its own for life.
static func voice_of(agent: DwarfAgent) -> float:
	return (0.0 if agent.gender == "male" else .5) + .5 * fposmod(float(agent.dwarf_id) * .618, 1.0)


func _has(dwarf: DwarfAgent, key: String) -> bool:
	return String(config.get(key, "")) in dwarf.traits


static func _pair(first: DwarfAgent, second: DwarfAgent) -> int:
	return mini(first.dwarf_id, second.dwarf_id) * 100000 + maxi(first.dwarf_id, second.dwarf_id)


## Game hours as game seconds.
func _seconds(hours: float) -> float:
	return hours * WorldClock.get_real_seconds_per_game_hour()


# ── What they talk about ───────────────────────────────────────────────────────

## What `speaker` says to `listener` this turn: {code, picture, tone, mime, telling}. An Unhappy
## dwarf leads with what is wrong. Then the newest thing it did that this listener has not
## heard, then itself (its bed, its last meal, a taste it has found), then the weather.
## `said` holds the chat's topics so far, so none comes twice.
func pick_topic(speaker: DwarfAgent, listener: DwarfAgent, said: Dictionary) -> Dictionary:
	if not said.has("complaint") and speaker.get_mood().unhappy():
		var worst := {}
		for thought: Dictionary in speaker.get_mood().thoughts():
			if int(thought.points) < int(worst.get("points", 0)): worst = thought
		if not worst.is_empty(): return _topic("complaint", listener, {"thought": String(worst.text), "thought_id": String(worst.id)})
	var told: Dictionary = (_told.get_or_add(speaker.dwarf_id, {}) as Dictionary).get_or_add(listener.dwarf_id, {})
	var hour := WorldClock.elapsed_days() * WorldClock.hours_per_day()
	var newest := ""
	for kind: String in speaker.deeds:
		var deed: Dictionary = speaker.deeds[kind]
		if said.has(kind) or hour - float(deed.hour) > float(config.deed_hours): continue
		if is_equal_approx(float(told.get(kind, -1.0)), float(deed.hour)): continue
		if newest.is_empty() or float(deed.hour) > float(speaker.deeds[newest].hour): newest = kind
	if not newest.is_empty():
		told[newest] = float(speaker.deeds[newest].hour)
		return _topic(newest, listener, speaker.deeds[newest].fields)
	var own: Array[Dictionary] = _own_topics(speaker).filter(func(topic: Dictionary) -> bool: return not said.has(topic.code))
	if not own.is_empty():
		var choice: Dictionary = own[rng.randi_range(0, own.size() - 1)]
		return _topic(String(choice.code), listener, choice.fields)
	if not said.has("weather"): return _topic("weather", listener, {"weather_id": WeatherManager.current_weather_id()})
	return _topic("small_talk", listener, {})


## What a dwarf can say of itself: its own bed, in the tone of the room as it feels it; its
## last meal; and each taste it has found.
func _own_topics(speaker: DwarfAgent) -> Array[Dictionary]:
	var topics: Array[Dictionary] = []
	var furniture := speaker.get_tree().get_first_node_in_group("furniture_controller")
	if furniture != null:
		for piece: InstalledFurnitureComponent in furniture.get_installed_pieces():
			if not piece.def.has("sleep_surface") or piece.assigned_dwarf_id != speaker.dwarf_id: continue
			var appeal: Dictionary = RoomManager.appeal_at(piece.origin_cell + Vector3i.UP)
			var points := float((speaker.get_tastes().felt(appeal).word as Dictionary).get("points", 0.0)) if not appeal.is_empty() else 0.0
			topics.append({"code": "bedroom_good" if points > 0.0 else "bedroom_bad" if points < 0.0 else "bedroom", "fields": {"thing": piece.furniture_key}})
			break
	var meal := String(speaker.get_food().last_meal)
	if not meal.is_empty(): topics.append({"code": "meal", "fields": {"thing": meal}})
	var tastes: RefCounted = speaker.get_tastes()
	for thing: String in tastes.found:
		topics.append({"code": "taste_" + String(tastes.tastes[thing]), "fields": {"thing": thing}})
	return topics


func _topic(code: String, listener: DwarfAgent, fields: Dictionary) -> Dictionary:
	var topics: Dictionary = words.get("topics", {})
	if not topics.has(code):
		push_error("DwarfSocial: no topic '%s' in data/dwarves/social.json." % code)
		code = "small_talk"
	var entry: Dictionary = topics[code]
	var filled := {"name": listener.dwarf_name}
	var picture := String(entry.get("picture", ""))
	var tone := String(entry.get("tone", "plain"))
	var thing := String(fields.get("thing", ""))
	if not thing.is_empty(): filled.thing = thing_name(thing)
	if fields.has("pet"): filled.pet = String(fields.pet)   # the cat's name, as the player gave it
	match picture:
		"thing":
			picture = thing_picture(thing) if not thing.is_empty() else ""
		"weather":
			var sky: Dictionary = words.get("weather", {}).get(String(fields.get("weather_id", "")), {})
			picture = String(sky.get("picture", ""))
			tone = String(sky.get("tone", tone))
			filled.weather = String(sky.get("words", "weather"))
		"complaint":
			var pictures: Dictionary = words.get("complaint_pictures", {})
			picture = String(pictures.get(String(fields.get("thought_id", "")), pictures.get("default", "")))
			filled.thought = String(fields.get("thought", ""))
		"pet":
			picture = String(fields.get("pet_picture", ""))   # the cat's own picture, in its look
	return {"code": code, "picture": picture, "tone": tone, "mime": String(entry.get("mime", "talk")),
		"telling": Wording.fill(entry.get("telling", ""), filled)}


## A thing's name in a sentence, in lower case: a good's, a piece of furniture's or a wood's.
static func thing_name(id: String) -> String:
	var item := ContentRegistry.item_def(id)
	return String(item.get("display_name", id)).to_lower() if not item.is_empty() else Tastes.named(id)


## A thing's picture: the one its taste tile shows when it has one (a wood has no other), else
## its own among the goods or the furniture.
static func thing_picture(id: String) -> String:
	var taste: Dictionary = (DwarfAssets.get_taste_data().get("things", {}) as Dictionary).get(id, {})
	return String(taste.get("picture", Pictures.of(id)))


## One chat between two dwarves. `members` holds the one who came over, then the one who waited.
## It gathers (one walks over), greets (both wave) and then talks in turns until its length is up.
class Chat extends RefCounted:
	var social: RefCounted
	var members: Array[DwarfAgent] = []
	var seated := false
	var phase := "gathering"
	var elapsed := 0.0     # game seconds in this phase
	var talked := 0.0
	var length := 0.0
	var speaker := 1
	var turn := 0          # a number of its own for each thing said (DwarfAgent.speech)
	var turn_time := 0.0
	var turn_left := 0.0
	var topic := {}
	var said := {}
	var ended := false
	var _voice_at := 0     # real msec: when the speaker may next be heard

	func _init(owner: RefCounted, first: DwarfAgent, second: DwarfAgent, on_seats: bool) -> void:
		social = owner
		members = [first, second]
		seated = on_seats
		length = social.rng.randf_range(float(social.config.chat.min_seconds), float(social.config.chat.max_seconds))

	func partner_of(agent: DwarfAgent) -> DwarfAgent:
		return members[1] if members[0] == agent else members[0]

	func tick(seconds: float) -> void:
		if ended: return
		for member: DwarfAgent in members:
			if not is_instance_valid(member) or member.get_idle_behavior() == null or member.get_idle_behavior().chat != self:
				end()
				return
		elapsed += seconds
		match phase:
			"gathering":
				if elapsed > float(social.config.chat.wait_seconds): end()
			"greeting":
				if elapsed >= float(social.config.chat.greeting_seconds):
					phase = "talking"
					_next_turn()
			"talking":
				talked += seconds
				turn_time += seconds
				turn_left -= seconds
				_voice()
				if turn_left > 0.0: return
				if talked >= length: end()
				else: _next_turn()

	## The two are in place: they wave, then talk.
	func arrived() -> void:
		if ended or phase != "gathering": return
		phase = "greeting"
		elapsed = 0.0
		social.greeted(members[0], members[1])
		members[0].greet(members[1], 0.0)
		members[1].greet(members[0], float(social.config.hello.answer_seconds))

	func _next_turn() -> void:
		speaker = 1 - speaker
		social.turns += 1
		turn = social.turns
		turn_time = 0.0
		var shortest := float(social.config.chat.turn_min_seconds)
		turn_left = minf(social.rng.randf_range(shortest, float(social.config.chat.turn_max_seconds)), maxf(length - talked, shortest))
		topic = social.pick_topic(members[speaker], members[1 - speaker], said)
		said[topic.code] = true

	## The speaker's voice: one clip after another, with a breath between, for as long as it has the turn.
	func _voice() -> void:
		var msec := Time.get_ticks_msec()
		if msec < _voice_at or turn_left < .5: return
		var heard := WorkFeedback.play_voice("chatter", members[speaker], social.voice_of(members[speaker]))
		_voice_at = msec + int((heard if heard > 0.0 else UNHEARD) * 1000.0) + social.rng.randi_range(60, 260)

	## How the dwarf holds itself now, to lay over its standing or seated pose (DwarfTalkPose).
	func pose_of(agent: DwarfAgent) -> Dictionary:
		var index := members.find(agent)
		var pose: Dictionary = TalkPose.still()
		if phase == "talking":
			pose = TalkPose.speaking(turn_time, turn_left, agent.dwarf_id, String(topic.get("mime", "talk"))) if index == speaker \
				else TalkPose.listening(talked, agent.dwarf_id)
		pose.yaw += clampf(social.bearing(agent, members[1 - index]), -TalkPose.HEAD_REACH, TalkPose.HEAD_REACH)
		return pose

	## What the dwarf is saying, for the bubble over its head; {} while the other has the turn.
	func speech_of(agent: DwarfAgent) -> Dictionary:
		if ended or phase != "talking" or members[speaker] != agent: return {}
		return {"turn": turn, "picture": String(topic.get("picture", "")), "tone": String(topic.get("tone", "plain"))}

	## The panel's two lines for this dwarf: what it is doing, and what it is saying or hearing.
	func describe(agent: DwarfAgent) -> Dictionary:
		var fields := {"name": partner_of(agent).dwarf_name}
		var doing: Dictionary = social.words.get("activity", {})
		if phase == "talking":
			return {"activity": Wording.of(doing, "chatting", fields),
				"explanation": String(topic.get("telling", "")) if members[speaker] == agent else Wording.fill(social.words.get("listening", ""), fields)}
		var step := phase
		if phase == "gathering": step = "to_chat" if agent.get_idle_behavior().state == "to_chat" else "waiting"
		return {"activity": Wording.of(doing, step, fields), "explanation": Wording.of(social.words.get("explanation", {}), step, fields)}

	## A dwarf has left (work, a need, a walk order): the chat is over for the other too.
	func leave(agent: DwarfAgent) -> void:
		end(agent)

	func end(leaver: DwarfAgent = null) -> void:
		if ended: return
		ended = true
		social.chat_ended(self, talked >= float(social.config.chat.earn_seconds))
		for member: DwarfAgent in members:
			if member == leaver or not is_instance_valid(member) or member.get_idle_behavior() == null: continue
			if member.get_idle_behavior().chat == self: member.get_idle_behavior().chat_over()
