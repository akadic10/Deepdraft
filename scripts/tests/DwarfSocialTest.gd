extends "res://scripts/tests/WorkerCraftingTest.gd"

## Company (doc 41, "Company"): a hello in passing, a chat between two idle dwarves, table talk
## between two sitting ones, what they talk about, what it gives, and that work ends it cleanly.
const STOOL := "base:furniture:log_stool"
const CHARISMA := "base:stat:charisma"
const LONER := "base:trait:loner"
const SOCIAL := "base:trait:social"
const DEEDS := ["made", "felled", "struck", "mined", "built", "placed", "caught", "caught_big", "harvested", "played_with_cat"]
var social
var dwarves: Array = []
var pose
var pictures
var inspection
var wording


func _run() -> void:
	create_timer(150).timeout.connect(func(): push_error("Company timed out"); quit(1))
	await _setup_crafting_fixture()
	pose = load("res://scripts/components/DwarfTalkPose.gd")
	pictures = load("res://scripts/components/Pictures.gd")
	inspection = load("res://scripts/components/DwarfInspection.gd")
	wording = load("res://scripts/components/Wording.gd")
	social = load("res://scripts/components/DwarfSocial.gd").new()
	social.config = social.config.duplicate(true)
	_adopt(worker)
	extra_worker = _spawn(142, Vector3i(60,20,60))
	await _hello()
	await _overlay()
	await _standing_chat()
	await _work_ends_a_chat()
	await _table_talk()
	_topics()
	_character()
	_saves()
	_poses()
	for failure in failures: push_error(failure)
	print("DWARF_SOCIAL_OK: hello in passing, sight and sleepers, the chat's walk, turns, thought and waits, work ending it, table talk, topics, character, saves and poses" if failures.is_empty() else "DWARF_SOCIAL_FAIL")
	quit(0 if failures.is_empty() else 1)


# ── Fixture ────────────────────────────────────────────────────────────────────

func _adopt(agent) -> void:
	agent.social = social
	agent.traits.clear()
	agent.stats[CHARISMA] = 3
	agent.sleep = 1.0
	agent._food.value = 1.0
	_patient(agent)
	dwarves.append(agent)
	tasks.notify_dwarf_idle(agent.dwarf_id)

func _spawn(id: int, cell: Vector3i):
	var factory = load("res://scripts/entities/DwarfFactory.gd").new()
	var agent = factory.spawn(factory.generate(id, {}), id)
	scene.add_child(agent)
	agent.position = Vector3(cell)+Vector3(.5,1,.5)
	agent.set_process(false)
	tasks.register_dwarf(agent)
	_adopt(agent)
	return agent

## A dwarf that stands where it is for the whole test unless something sends it off.
func _patient(agent) -> void:
	var config: Dictionary = tasks.get_config_section("idle").duplicate(true)
	config.start_delay_min_seconds = 500.0
	config.start_delay_max_seconds = 500.0
	config.pause_min_seconds = 500.0
	config.pause_max_seconds = 500.0
	config.seat_chance = 0.0
	agent._idle_behavior.config = config

## A dwarf whose wait ends at once, so it looks for company, a seat or a stroll.
func _eager(agent, seat_chance := 0.0) -> void:
	agent._idle_behavior.config.start_delay_min_seconds = .1
	agent._idle_behavior.config.start_delay_max_seconds = .1
	agent._idle_behavior.config.pause_min_seconds = .1
	agent._idle_behavior.config.pause_max_seconds = .1
	agent._idle_behavior.config.seat_chance = seat_chance
	agent._idle_behavior.timer = .1

func _place(agent, cell: Vector3i, yaw := 0.0) -> void:
	agent._idle_behavior.cancel()
	agent.stop_walking()
	agent.position = Vector3(cell)+Vector3(.5,1,.5)
	agent.rotation.y = yaw
	_patient(agent)

func _fresh(agent) -> void:
	agent._mood.hello_hours = 0.0
	agent._mood.chat_hours = 0.0
	agent._mood.chat_bonus = 0.0
	agent._mood.chat_with = ""

func _step(count := 1) -> void:
	for i in count:
		social.tick(.05)
		for agent in dwarves: agent._process(.05)
	await process_frame

func _wait_for(test: Callable, seconds := 30.0) -> bool:
	for i in int(seconds/.05):
		await _step()
		if test.call(): return true
	return false

func _thought(agent, id: String) -> Dictionary:
	for thought: Dictionary in agent._mood.thoughts():
		if thought.id == id: return thought
	return {}


# ── A hello ────────────────────────────────────────────────────────────────────

func _hello() -> void:
	var other = extra_worker
	_place(worker, Vector3i(50,20,50))
	_place(other, Vector3i(44,20,51))
	await _step(4)
	_expect(_thought(worker,"hello").is_empty(),"two dwarves six blocks apart do not greet")
	# One walks past the other, a block to its side.
	_expect(other.walk_to(Vector3i(56,20,51)),"the fixture's floor carries a walk past")
	var raised := -10.0
	var turned := 0.0
	for i in 120:
		await _step()
		raised = maxf(raised,maxf(worker._hand_l.position.y,worker._hand_r.position.y))
		if worker._greeting.active(): turned = maxf(turned,absf(worker._head.rotation.y))
	_expect(not _thought(worker,"hello").is_empty() and not _thought(other,"hello").is_empty(),"two dwarves who pass within three blocks each get the hello's thought")
	_expect(int(_thought(worker,"hello").points) == 1 and _thought(worker,"hello").text == "A friendly hello","a hello is +1 happiness, in its own words")
	_expect(raised > .8,"a dwarf with free hands raises one and waves")
	_expect(turned > .3,"its head turns to the dwarf going by")
	_expect(not other.is_walking() and Vector3(other.current_cell()-Vector3i(56,20,51)).length() < .1,"the walker never stopped for it")
	# The same two do not greet again on the way back.
	worker._mood.hello_hours = 1.0
	other.walk_to(Vector3i(44,20,51))
	await _step(120)
	_expect(worker._mood.hello_hours < 1.0,"the same two greet once in a while, not at every pass")
	# No hello through a wall, to a sleeper, or thought for a loner.
	social.reset()
	_fresh(worker)
	_fresh(other)
	var rock: int = blocks.get_id("base:terrain:rock:rock01")
	for y in range(21,25):
		for z in range(49,53): world.set_block(51,y,z,rock)
	_place(other, Vector3i(52,20,50))
	await _step(30)
	_expect(_thought(worker,"hello").is_empty(),"no hello through a wall")
	for y in range(21,25):
		for z in range(49,53): world.set_block(51,y,z,0)
	other._sleeping = true
	dwarves.erase(other)
	await _step(30)
	_expect(_thought(worker,"hello").is_empty(),"nobody greets a sleeper")
	other._sleeping = false
	dwarves.append(other)
	other.traits.append(LONER)
	await _step(30)
	_expect(not _thought(worker,"hello").is_empty() and _thought(other,"hello").is_empty(),"a Loner is greeted and takes nothing from it")
	other.traits.clear()
	_expect(pose.hello(.6,1.2,.5,false).left == Vector3.ZERO and pose.hello(.6,1.2,.5,false).right == Vector3.ZERO and pose.hello(.3,1.2,.5,false).nod > .1,"a dwarf with busy hands nods and keeps them where they are")
	_expect(pose.hello(.6,1.2,.5,true).left.y > 1.0 and pose.hello(.6,1.2,-.5,true).right.y > 1.0,"the hand on the other dwarf's side is the one that waves")


## The hello and the talking pose are laid over the frame's clip and taken off again, so a clip
## that leaves a part alone does not gather the turn frame after frame.
func _overlay() -> void:
	worker._rig.begin_frame()
	var before: Transform3D = worker._head.transform
	var hand: Transform3D = worker._hand_l.transform
	worker._rig.talk_overlay(pose.hello(.6,1.2,1.0,true))
	_expect(not worker._head.transform.is_equal_approx(before) and not worker._hand_l.transform.is_equal_approx(hand),"the overlay turns the head and moves the hand")
	worker._rig.begin_frame()
	_expect(worker._head.transform.is_equal_approx(before) and worker._hand_l.transform.is_equal_approx(hand),"the next frame starts from the clip's own pose")
	# About its own centre: the head's middle stays where it was while it turns.
	var centre: Vector3 = worker._head.transform*Vector3(0,2.45,0)
	worker._rig.talk_overlay(pose.hello(.6,1.2,1.0,false))
	_expect((worker._head.transform*Vector3(0,2.45,0)).is_equal_approx(centre),"the head turns and nods about its own centre")
	worker._rig.begin_frame()


# ── A chat ─────────────────────────────────────────────────────────────────────

func _standing_chat() -> void:
	var other = extra_worker
	social.reset()
	social.config.chat.chance = 1.0
	_fresh(worker)
	_fresh(other)
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	await _step(4)
	var before: float = worker._mood.value()
	_eager(worker)
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "to_chat",4.0),"an idle dwarf with another idle dwarf near walks over")
	var chat = worker._idle_behavior.chat
	_expect(chat != null and other._idle_behavior.chat == chat and other._idle_behavior.state == "chatting","the other waits for it where it stands")
	if chat == null: return
	_patient(worker)
	_expect(inspection.describe(worker).activity == wording.fill(social.words.activity.to_chat,{"name":other.dwarf_name}) and inspection.describe(other).activity == wording.fill(social.words.activity.waiting,{"name":worker.dwarf_name}),"the panel says who is going to whom")
	_expect(worker.dwarf_id in tasks._idle_dwarves and other.dwarf_id in tasks._idle_dwarves,"both stay in the idle pool")
	_expect(await _wait_for(func(): return chat.phase == "talking",8.0),"they meet, wave and begin to talk")
	var apart: Vector3i = worker.current_cell()-other.current_cell()
	_expect(maxi(absi(apart.x),absi(apart.z)) == 3 and apart.y == 0,"the one who came over stops three blocks off, a block between their heads")
	_expect(not _thought(worker,"hello").is_empty(),"the chat opens with the hello")
	await _step(20)
	var facing: Vector3 = other.global_position-worker.global_position
	_expect(absf(wrapf(worker.rotation.y-atan2(facing.x,facing.z),-PI,PI)) < .2 and absf(wrapf(other.rotation.y-atan2(-facing.x,-facing.z),-PI,PI)) < .2,"they turn to face each other")
	var speaker = chat.members[chat.speaker]
	var listener = chat.members[1-chat.speaker]
	_expect(speaker == worker,"the one who came over speaks first")
	var said: Dictionary = speaker.speech()
	_expect(said.has("turn") and said.has("picture") and said.get("tone","") in ["plain","glad","sour"] and listener.speech().is_empty(),"only the speaker has something for the bubble: a turn, a picture and a tone")
	_expect(inspection.describe(speaker).activity == wording.fill(social.words.activity.chatting,{"name":listener.dwarf_name}) and inspection.describe(speaker).explanation == chat.topic.telling
		and inspection.describe(listener).explanation == wording.fill(social.words.listening,{"name":speaker.dwarf_name}),"the panel says who it is chatting with, what it is telling and who is listening")
	var speaking_hands: float = maxf(speaker._hand_l.position.z,speaker._hand_r.position.z)
	var first_turn: int = chat.turn
	_expect(await _wait_for(func(): return chat.turn != first_turn,6.0) and chat.members[chat.speaker] == other and other.speech().get("turn",-1) != first_turn,"they take turns, and each thing said has a number of its own")
	_expect(speaking_hands > .5,"the speaker's hands come up in front of it")
	_expect(await _wait_for(func(): return chat.ended,25.0),"the talk ends by itself")
	_expect(chat.talked >= 9.0 and chat.talked <= 19.0,"a chat lasts nine to fifteen seconds, and its last turn is finished")
	var thought := _thought(worker,"chat")
	_expect(not thought.is_empty() and int(thought.points) == 3 and thought.text == "Had a chat with %s" % other.dwarf_name and thought.fields.name == other.dwarf_name,"a chat leaves +3 and names who it was with")
	_expect(_thought(other,"chat").get("fields",{}).get("name","") == worker.dwarf_name,"both dwarves get it")
	_expect(_thought(worker,"hello").is_empty() and is_equal_approx(worker._mood.value(),before+.03),"only the stronger of the hello and the chat counts")
	_expect(worker._idle_behavior.chat == null and worker._idle_behavior.state == "waiting" and other._idle_behavior.state == "waiting","both go back to idling where they stand")
	# Not again at once, even though one of them looks for company straight away.
	_eager(worker)
	await _step(60)
	_expect(worker._idle_behavior.chat == null,"the same dwarf does not chat again for a while")
	_patient(worker)
	# Who cannot be talked to.
	social.reset()
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	await _step(2)
	other._food.value = .1
	_expect(not social.start_chat(worker,true),"a hungry dwarf is left to its meal")
	other._food.value = 1.0
	other.sleep = .1
	_expect(not social.start_chat(worker,true),"a tired dwarf is left to its bed")
	other.sleep = 1.0
	other.position.y += 1.0
	_expect(not social.start_chat(worker,true),"company is looked for on the dwarf's own level")
	other.position.y -= 1.0
	_place(other, Vector3i(56,20,60))
	_expect(not social.start_chat(worker,true),"and no further than its reach")
	worker.traits.append(LONER)
	_place(other, Vector3i(46,20,60))
	_expect(not social.start_chat(worker),"a Loner never starts a chat")
	worker.traits.clear()


func _work_ends_a_chat() -> void:
	var other = extra_worker
	social.reset()
	_fresh(worker)
	_fresh(other)
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	await _step(2)
	_expect(social.start_chat(worker,true),"a chat can be started outright")
	var chat = worker._idle_behavior.chat
	# On the way over: the other dwarf is sent off.
	other.walk_to(Vector3i(46,20,64))
	_expect(chat.ended and worker._idle_behavior.chat == null and worker._idle_behavior.state == "waiting" and not worker.is_walking(),"a dwarf called away on the walk over ends the chat for both, and the walker stops")
	await _wait_for(func(): return not other.is_walking(),6.0)
	_expect(_thought(worker,"chat").is_empty(),"a chat that never began leaves nothing")
	# A few seconds in: too short to count.
	social.reset()
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	await _step(2)
	social.start_chat(worker,true)
	chat = worker._idle_behavior.chat
	_expect(await _wait_for(func(): return chat.phase == "talking" and chat.talked > 2.0,10.0),"they talk")
	var work: int = _post_mine_lease(Vector3i(48,20,58))
	for i in 60:
		tasks._run_scheduler()
		if worker.current_task_id == work or other.current_task_id == work: break
		await process_frame
	var busy = worker if worker.current_task_id == work else other
	var idle = other if busy == worker else worker
	_expect(busy.current_task_id == work and chat.ended,"a job is given to one of them at once, and that ends the chat")
	_expect(idle._idle_behavior.chat == null and idle._idle_behavior.state == "waiting" and idle.current_task_id < 0,"the other is left idling, not stuck")
	_expect(_thought(worker,"chat").is_empty() and _thought(other,"chat").is_empty(),"under six seconds nobody earns the thought")
	_clear_mine_leases()
	# Past six seconds the talk counts, however it ends.
	social.reset()
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	await _step(2)
	social.start_chat(worker,true)
	chat = worker._idle_behavior.chat
	await _wait_for(func(): return chat.talked > 6.5,14.0)
	other._idle_behavior.cancel()
	_expect(chat.ended and not _thought(worker,"chat").is_empty() and not _thought(other,"chat").is_empty(),"a talk of six seconds counts for both, however it ends")
	# The DEV button starts one from dwarves whose leisure has not begun, whatever the waits.
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	social.dev_chat(worker)
	chat = worker._idle_behavior.chat
	_expect(chat != null and worker._idle_behavior.state == "to_chat","the DEV button starts a chat at once")
	_expect(chat != null and await _wait_for(func(): return chat.phase == "talking",10.0),"and the dwarf it sends walks over and talks")
	worker._idle_behavior.cancel()
	# A dwarf that falls asleep leaves it the same way.
	social.reset()
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))
	await _step(2)
	social.start_chat(worker,true)
	chat = worker._idle_behavior.chat
	await _wait_for(func(): return chat.phase == "talking",10.0)
	other.dev_make_tired()
	await _step(2)
	_expect(other.is_sleeping() and chat.ended and worker._idle_behavior.chat == null,"sleep ends a chat as it ends any leisure")
	other.sleep = 1.0
	other._wake_up()


func _table_talk() -> void:
	var other = extra_worker
	social.reset()
	social.config.chat.chance = 0.0   # on their feet they keep to themselves: this is about the seats
	_fresh(worker)
	_fresh(other)
	furniture._install(STOOL,furniture.get_defs()[STOOL],Vector3i(70,20,60),0)
	furniture._install(STOOL,furniture.get_defs()[STOOL],Vector3i(73,20,60),0)
	var stools: Array = furniture.get_installed_pieces().filter(func(piece): return piece.furniture_key == STOOL and piece.origin_cell.x >= 70)
	_place(worker, Vector3i(70,20,63))
	_place(other, Vector3i(73,20,63))
	_eager(worker,1.0)
	_eager(other,1.0)
	_expect(await _wait_for(func(): return worker._idle_behavior.seated() and other._idle_behavior.seated(),20.0),"two dwarves sit on neighbouring stools")
	_expect(await _wait_for(func(): return worker._idle_behavior.chat != null,4.0),"two dwarves sitting near each other fall to talking")
	var chat = worker._idle_behavior.chat
	if chat == null: return
	_expect(chat.seated and other._idle_behavior.chat == chat and worker._idle_behavior.state == "sitting" and other._idle_behavior.state == "sitting","they talk from where they sit")
	var claims: Array = stools.map(func(piece): return piece.idle_seat_owner)
	_expect(worker.dwarf_id in claims and other.dwarf_id in claims,"each keeps its seat")
	await _wait_for(func(): return chat.phase == "talking",4.0)
	# Sitting side by side, each turns its head toward the other and no further than a head turns.
	var left: float = chat.pose_of(worker).yaw
	var right: float = chat.pose_of(other).yaw
	_expect(absf(left) > .8 and absf(right) > .8 and signf(left) != signf(right) and absf(left) <= pose.HEAD_REACH+.3,"heads turn to each other from the seats")
	worker._idle_behavior.timer = .2
	other._idle_behavior.timer = .2
	await _step(40)
	_expect(not chat.ended and worker._idle_behavior.state == "sitting" and other._idle_behavior.state == "sitting","they sit until the talk ends, whatever their sitting time was")
	_expect(await _wait_for(func(): return chat.ended,25.0),"table talk ends by itself")
	_expect(not _thought(worker,"chat").is_empty() and not _thought(other,"chat").is_empty(),"and leaves the chat's thought")
	_expect(worker._idle_behavior.state in ["sitting","standing_up"],"a sitter is still sitting when the talk ends")
	_expect(await _wait_for(func(): return worker._idle_behavior.state == "waiting",8.0),"then gets up as any sitter does")
	_patient(worker)
	_patient(other)
	_place(worker, Vector3i(40,20,60))
	_place(other, Vector3i(46,20,60))


# ── What they talk about ───────────────────────────────────────────────────────

func _topics() -> void:
	var other = extra_worker
	var third = _spawn(143, Vector3i(90,20,90))
	social.reset()
	for agent in [worker, other]:
		agent.deeds.clear()
		agent._food.last_meal = ""
		agent._tastes.found.clear()
	var topics: Dictionary = social.words.topics
	for kind: String in DEEDS: _expect(topics.has(kind),"what a dwarf does ('%s') is something it can tell" % kind)
	for code: String in topics:
		_expect(topics[code].mime in pose.MIMES and topics[code].tone in ["plain","glad","sour"] and not String(topics[code].telling).is_empty(),"the topic '%s' has its line, mime and tone" % code)
	for id: String in root.get_node("WeatherManager")._weather_by_id:
		_expect(social.words.weather.has(id) and ResourceLoader.exists(social.words.weather[id].picture),"the weather '%s' has its words and its picture" % id)
	# With nothing done and nothing of its own, a dwarf talks of the weather, then of nothing much.
	root.get_node("WeatherManager").set_weather("base:weather:rain")
	var topic: Dictionary = social.pick_topic(worker,other,{})
	_expect(topic.code == "weather" and topic.telling == "Talking with %s about the rain." % other.dwarf_name and topic.picture == social.words.weather["base:weather:rain"].picture and topic.mime == "point_up","with nothing else to say a dwarf talks of the weather")
	_expect(social.pick_topic(worker,other,{"weather":true}).code == "small_talk","and then of nothing much")
	# A thing it made: told once to each listener.
	worker.note_deed("made",{"thing":TORCH_ITEM})
	topic = social.pick_topic(worker,other,{})
	_expect(topic.code == "made" and topic.picture == pictures.of(TORCH_ITEM) and topic.telling == "Telling %s about the %s they made." % [other.dwarf_name, social.thing_name(TORCH_ITEM)] and topic.mime == "hammer","a dwarf tells what it made, with the thing's own picture")
	_expect(social.pick_topic(worker,other,{}).code != "made","the same listener hears it once")
	_expect(social.pick_topic(worker,third,{}).code == "made","another listener has not heard it")
	# The newest deed comes first; an old one is forgotten.
	worker.note_mined(blocks.get_id("base:terrain:ore:copper"))
	topic = social.pick_topic(worker,other,{})
	_expect(topic.code == "struck" and topic.picture == pictures.of("base:item:copper_ore") and topic.tone == "glad","ore struck is news, with the ore's picture")
	worker.deeds.clear()
	worker.note_mined(blocks.get_id("base:terrain:rock:rock01"))
	_expect(social.pick_topic(worker,other,{}).code == "mined","plain rock is plain digging")
	worker.deeds.mined.hour -= 13.0
	_expect(social.pick_topic(worker,other,{}).code == "weather","a deed is talked of for half a day")
	worker.deeds.clear()
	# Itself: its last meal and a taste it has found.
	worker._food.last_meal = "base:item:apple"
	topic = social.pick_topic(worker,other,{})
	_expect(topic.code == "meal" and topic.picture == pictures.of("base:item:apple") and topic.mime == "belly","a dwarf with nothing done talks of its last meal")
	worker._food.last_meal = ""
	var taste: String = worker._tastes.tastes.keys()[0]
	worker._tastes.found[taste] = true
	topic = social.pick_topic(worker,other,{})
	_expect(topic.code == "taste_" + String(worker._tastes.tastes[taste]) and ResourceLoader.exists(topic.picture),"or of a taste it has found, with that thing's picture")
	worker._tastes.found.clear()
	# An Unhappy dwarf leads with what is wrong.
	social.reset()
	worker.note_deed("made",{"thing":TORCH_ITEM})
	worker._mood.thermal_memory.cold = 10.0
	topic = social.pick_topic(worker,third,{})
	_expect(worker._mood.unhappy() and topic.code == "complaint" and topic.tone == "sour" and topic.picture == social.words.complaint_pictures.cold and topic.telling.contains("Slept in the cold"),"an Unhappy dwarf grumbles about its worst thought first")
	_expect(social.pick_topic(worker,third,{"complaint":true}).code == "made","then says the rest")
	worker._mood.thermal_memory.cold = 0.0
	worker.deeds.clear()
	dwarves.erase(third)
	tasks.deregister_dwarf(third.dwarf_id)
	third.free()


func _character() -> void:
	var other = extra_worker
	other.stats[CHARISMA] = 5
	_expect(is_equal_approx(social.chat_points(worker,other),.05),"a chat with an Excellent talker gives +5")
	other.stats[CHARISMA] = 1
	_expect(is_equal_approx(social.chat_points(worker,other),.01),"and with a Poor one +1")
	other.stats[CHARISMA] = 3
	worker.traits.append(SOCIAL)
	_expect(is_equal_approx(social.chat_points(worker,other),.04),"a Social dwarf takes one point more from a chat")
	worker.traits.clear()
	worker.traits.append(LONER)
	other.stats[CHARISMA] = 5
	_expect(is_equal_approx(social.chat_points(worker,other),.01),"a Loner takes +1 whoever it talks to")
	worker.traits.clear()
	other.stats[CHARISMA] = 3
	worker.stats[CHARISMA] = 4
	for stat: Dictionary in inspection.describe(worker).stat_details:
		if stat.id == CHARISMA: _expect(stat.live and stat.effect == "Others get +4 happiness from a chat with this dwarf","the sheet says what Charisma does")
	worker.stats[CHARISMA] = 3
	_expect(social.voice_of(worker) >= 0.0 and social.voice_of(worker) <= 1.0 and is_equal_approx(social.voice_of(worker),social.voice_of(worker)),"a dwarf's voice is its own, somewhere in the range")


func _saves() -> void:
	var mood = worker._mood
	_fresh(worker)
	mood.record_hello()
	var saved: Dictionary = mood.serialize()
	_expect(saved.has("hello_hours") and not saved.has("chat_hours") and not saved.has("chat_with"),"a save keeps the hello's hours while they last, and nothing of a chat that is not there")
	mood.record_chat("Birna",.04)
	saved = mood.serialize()
	_fresh(worker)
	mood.restore(saved)
	var thought := _thought(worker,"chat")
	_expect(not thought.is_empty() and int(thought.points) == 4 and thought.text == "Had a chat with Birna" and is_equal_approx(float(thought.hours),8.0),"a chat's hours, what it gave and who it was with come back from a save")
	saved.erase("hello_hours")
	saved.erase("chat_hours")
	saved.erase("chat_bonus")
	saved.erase("chat_with")
	mood.restore(saved)
	_expect(_thought(worker,"chat").is_empty() and _thought(worker,"hello").is_empty(),"a save from before company loads with neither")
	var journal = root.get_node("ColonyJournal")
	_expect(journal.line_codes().has("hello") and journal.line_codes().has("chat"),"the journal has lines for both thoughts")
	journal.clear_runtime_state()
	mood.record_chat("Birna",.03)
	journal.note(worker,_thought(worker,"chat"))
	var line: Dictionary = journal.lines()[0]
	_expect(line.text == "Had a chat with Birna" and not String(line.words).contains("{"),"a journal line names who the chat was with")
	journal.clear_runtime_state()
	_fresh(worker)


func _poses() -> void:
	for mime: String in pose.MIMES:
		var said: Dictionary = pose.speaking(1.0,1.5,7,mime)
		_expect(said.keys() == pose.still().keys() and (said.left as Vector3).is_finite() and (said.right as Vector3).is_finite() and (said.left != Vector3.ZERO or said.right != Vector3.ZERO),"the mime '%s' moves the hands" % mime)
		_expect(pose.speaking(0.0,3.0,7,mime).left == Vector3.ZERO and pose.speaking(3.0,0.0,7,mime).right == Vector3.ZERO,"'%s' eases in from rest and out to it" % mime)
	_expect(pose.listening(1.0,3).left == Vector3.ZERO and pose.listening(1.0,3).right == Vector3.ZERO,"a listener's hands stay where they rest")
