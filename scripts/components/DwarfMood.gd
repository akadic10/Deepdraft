extends RefCounted

## Actual sleeping time earns comfort thoughts, never walking/settling time.
## Exposure and memories use game hours and survive mid-sleep saves.
## Room thoughts (doc 41): a sleep, a meal or a game in a sealed room leaves the room's
## appeal word for a while (horrid, pleasant or beautiful; plain leaves none), and the next
## of each replaces it. Their hours are room_appeal's slept_hours, ate_hours and played_hours.
## The word is the room as this dwarf feels it: their found tastes (DwarfTastes) count, and
## the thought names the strongest ("Slept in a pleasant room · loves the log bed").
const Tastes = preload("res://scripts/components/DwarfTastes.gd")
const Diet = preload("res://scripts/components/DwarfDiet.gd")
const ROOM_ACTIVITIES := {"slept": "Slept", "ate": "Ate", "played": "Played"}
const ROOM_HOURS := {"slept": "slept_hours", "ate": "ate_hours", "played": "played_hours"}
## Each thought's words by its id. A room's thought has none here: thought_text() words it
## from its id, the activity and the room's word ("slept_pleasant"). Nor has the diet's
## (same_food, well_fed, rich_table): its words are its step's, in task_config.json's food.diet.
const THOUGHT_WORDS := {"recreation_together": "Played a board game with a friend", "recreation_alone": "Played a board game on my own",
	"quiet_hour": "A quiet hour by the water", "grilled_together": "Grilled fish with company", "grilled_alone": "Grilled fish by the fire",
	"famished": "Famished", "hungry": "Hungry", "injured": "Injured", "dining_seat_only": "Ate without a table",
	"dining_table_only": "Ate standing up", "dining_neither": "Ate without a proper place", "bedroom": "Slept in my own bedroom",
	"cold": "Slept in the cold", "chilly": "Chilly sleep", "hot": "Slept in the heat",
	"hello": "A friendly hello", "chat": "Had a chat with {name}", "played_with_cat": "Played with {name}", "slept_near_cat": "Slept near {name}"}
var config: Dictionary
var personal_sleep_hours := 0.0
var bedroom_memory_hours := 0.0
var thermal_hours := {"cold":0.0,"chilly":0.0,"hot":0.0}
var thermal_memory := {"cold":0.0,"chilly":0.0,"hot":0.0}
var food: RefCounted
var tastes: RefCounted   # DwarfTastes, the dwarf's own
var health: RefCounted   # DwarfHealth: Badly hurt brings the Injured thought (doc 41 "Health")
var dining_outcome := ""
var dining_memory_hours := 0.0
var recreation_memory_hours := 0.0
var solo_recreation_memory_hours := 0.0
var recreation_retry_hours := 0.0
var grill_memory_hours := 0.0            # a fish grilled at the campfire alone (doc 290)
var grill_together_memory_hours := 0.0   # ... with company at the same fire
var quiet_hour_hours := 0.0              # a catch landed, renewed by the next (doc 42)
## Company (doc 41, "Company"): a hello in passing, and a chat. Only the stronger counts. What a
## chat gave is kept with it, since the other dwarf's Charisma and this one's traits set it.
var hello_hours := 0.0
var chat_hours := 0.0
var chat_bonus := 0.0
var chat_with := ""   # the other dwarf's name
## Company's second kind (doc 321, step 3): a play with the colony's cat. Its own thought, beside a chat's or a
## hello's; what it gave is kept with it, since the dwarf's bond with the cat sets it (a tier). `pet_retry_hours`
## is the wait before this dwarf plays with the cat again.
var pet_hours := 0.0
var pet_bonus := 0.0
var pet_with := ""    # the cat's name
var pet_retry_hours := 0.0
## A night with the colony's cat curled up beside the bed (doc 321, step 4): waking with it near leaves "Slept near
## Biscuit", renewed by the next such night and never stacked.
var cat_sleep_hours := 0.0
var cat_sleep_with := ""   # the cat's name
var room_words := {"slept": "", "ate": "", "played": ""}   # activity -> the room's word, lower case
var room_hours := {"slept": 0.0, "ate": 0.0, "played": 0.0}
var room_tastes := {"slept": "", "ate": "", "played": ""}   # activity -> the taste its thought names

func _init() -> void:
	config = TaskManager.get_config_section("mood")

func tick(hours: float) -> void:
	recreation_memory_hours = maxf(0.0,recreation_memory_hours-hours)
	solo_recreation_memory_hours = maxf(0.0,solo_recreation_memory_hours-hours)
	recreation_retry_hours = maxf(0.0,recreation_retry_hours-hours)
	grill_memory_hours = maxf(0.0,grill_memory_hours-hours)
	grill_together_memory_hours = maxf(0.0,grill_together_memory_hours-hours)
	quiet_hour_hours = maxf(0.0,quiet_hour_hours-hours)
	hello_hours = maxf(0.0,hello_hours-hours)
	chat_hours = maxf(0.0,chat_hours-hours)
	pet_hours = maxf(0.0,pet_hours-hours)
	pet_retry_hours = maxf(0.0,pet_retry_hours-hours)
	cat_sleep_hours = maxf(0.0,cat_sleep_hours-hours)
	dining_memory_hours = maxf(0.0,dining_memory_hours-hours)
	bedroom_memory_hours = maxf(0.0,bedroom_memory_hours-hours)
	for kind: String in thermal_memory: thermal_memory[kind] = maxf(0.0,float(thermal_memory[kind])-hours)
	for activity: String in room_hours: room_hours[activity] = maxf(0.0,float(room_hours[activity])-hours)

func begin_sleep() -> void:
	personal_sleep_hours = 0.0
	for kind: String in thermal_hours: thermal_hours[kind] = 0.0

func record_sleep(hours: float, personal_room: bool, temperature_c := 20.0) -> void:
	if personal_room: personal_sleep_hours += hours
	var kind := RoomManager.comfort_label(temperature_c).to_lower()
	if not thermal_hours.has(kind): return
	thermal_hours[kind] += hours
	if float(thermal_hours[kind])>=float(config.thermal.minimum_sleep_hours):
		thermal_memory[kind] = float(config.thermal.duration_hours)

## `appeal` is the room the dwarf slept in (RoomManager.appeal_at), or {} outside rooms.
func finish_sleep(appeal := {}) -> void:
	if personal_sleep_hours >= float(config.personal_bedroom.minimum_sleep_hours):
		bedroom_memory_hours = float(config.personal_bedroom.duration_hours)
	personal_sleep_hours = 0.0
	record_room("slept", appeal)

func value() -> float:
	return clampf(float(config.baseline)+(float(config.personal_bedroom.bonus) if bedroom_memory_hours>0 else 0.0)+_recreation_bonus()+_grill_bonus()+_company_bonus()+_pet_bonus()+_cat_sleep_bonus()+(float(config.quiet_hour.bonus) if quiet_hour_hours>0 else 0.0)-_thermal_penalty()-_dining_penalty()-(food.mood_penalty() if food != null else 0.0)
		+(food.diet.happiness() if food != null else 0.0)-(health.mood_penalty() if health != null else 0.0)+_room_bonus(),0.0,1.0)

## After a sleep, a meal or a game: the room's appeal (RoomManager.appeal_at), or {} outside
## rooms, felt through the dwarf's found tastes. A word that gives nothing (Plain), or no
## room, ends the last memory of it.
func record_room(activity: String, appeal: Dictionary) -> void:
	var felt: Dictionary = tastes.felt(appeal) if tastes != null and not appeal.is_empty() else {"word": appeal.get("word", {}), "taste": ""}
	var word: Dictionary = felt.word
	var gives := not word.is_empty() and not is_zero_approx(float(word.get("points", 0.0)))
	room_words[activity] = String(word.id) if gives else ""
	room_hours[activity] = float(config.room_appeal[ROOM_HOURS[activity]]) if gives else 0.0
	room_tastes[activity] = String(felt.taste) if gives else ""

func _room_bonus() -> float:
	var total := 0.0
	for activity: String in ROOM_ACTIVITIES: total += _room_points(activity)
	return total

## The points of the word an activity's memory holds (appeal.json), while it lasts.
func _room_points(activity: String) -> float:
	if float(room_hours[activity]) <= 0.0: return 0.0
	for entry: Dictionary in RoomManager.appeal_config.get("words", []):
		if String(entry.id) == String(room_words[activity]): return float(entry.points)
	return 0.0

func _recreation_bonus() -> float:
	return maxf(float(config.recreation.bonus) if recreation_memory_hours>0 else 0.0,
		float(config.recreation.solo_bonus) if solo_recreation_memory_hours>0 else 0.0)

func record_recreation(together := true) -> void:
	# Separate timers prevent solo play from downgrading or extending an earned
	# social memory. Only the strongest current recreation thought contributes.
	if together: recreation_memory_hours = float(config.recreation.duration_hours)
	else: solo_recreation_memory_hours = float(config.recreation.duration_hours)

## A meal by the campfire ("fire", doc 290) is a proper meal: it leaves no dining memory.
func record_dining(outcome: String) -> void:
	dining_outcome = outcome
	dining_memory_hours = 0.0 if outcome in ["proper", "fire"] else float(config.dining.duration_hours)

## A fish grilled and eaten at the campfire (doc 290), with company at the fire or alone. As with
## board games, the two memories keep their own hours and only the stronger counts.
func record_grill(together: bool) -> void:
	if together: grill_together_memory_hours = float(config.grilled.duration_hours)
	else: grill_memory_hours = float(config.grilled.duration_hours)

## A Ranger's catch: the first work that lifts a dwarf's mood.
func record_quiet_hour() -> void:
	quiet_hour_hours = float(config.quiet_hour.duration_hours)

## Two dwarves greeted each other in passing, or as their chat began.
func record_hello() -> void:
	hello_hours = float(config.company.hello_hours)

## A chat with `who` that lasted. `bonus` is what it gave this dwarf (DwarfSocial.chat_points).
func record_chat(who: String, bonus: float) -> void:
	chat_hours = float(config.company.chat_hours)
	chat_bonus = bonus
	chat_with = who

## A play with the cat `who` that lasted (CatCompany.finish_play gave the dwarf's `tier` with it after the play's
## points). It leaves "Played with {name}" for `duration_hours`, renewed by the next and never stacked, and
## the dwarf plays again only after `cooldown_hours`.
func record_pet(who: String, tier := 0) -> void:
	pet_hours = float(config.pet.duration_hours)
	pet_bonus = pet_points(tier)
	pet_with = who
	pet_retry_hours = float(config.pet.cooldown_hours)

## What a play gives, as a share of happiness: `bonus`, and `tier_step` more for each step of the bond.
func pet_points(tier := 0) -> float:
	return float(config.pet.bonus)+float(tier)*float(config.pet.tier_step)

func _pet_bonus() -> float:
	return pet_bonus if pet_hours>0 else 0.0

## The dwarf woke with the colony's cat `who` curled up beside it (DwarfCatSleep): "Slept near {name}" for
## `cat_sleep.duration_hours`, renewed by the next such night and never stacked.
func record_cat_sleep(who: String) -> void:
	cat_sleep_hours = float(config.cat_sleep.duration_hours)
	cat_sleep_with = who

func _cat_sleep_bonus() -> float:
	return float(config.cat_sleep.bonus) if cat_sleep_hours>0 else 0.0

func _hello_bonus() -> float:
	return float(config.company.hello_bonus) if hello_hours>0 else 0.0

func _chat_bonus() -> float:
	return chat_bonus if chat_hours>0 else 0.0

func _company_bonus() -> float:
	return maxf(_chat_bonus(),_hello_bonus())

func _grill_bonus() -> float:
	return maxf(float(config.grilled.together_bonus) if grill_together_memory_hours>0 else 0.0,
		float(config.grilled.bonus) if grill_memory_hours>0 else 0.0)

func _dining_penalty() -> float:
	return float(config.dining.get(dining_outcome,0.0)) if dining_memory_hours>0 else 0.0

func _thermal_penalty() -> float:
	var penalty := 0.0
	for kind: String in thermal_memory:
		if float(thermal_memory[kind])>0: penalty = maxf(penalty,float(config.thermal[kind+"_penalty"]))
	return penalty


## The thoughts that count toward happiness now (doc 261), as rows: a stable id (the
## journal's topic and its lines' key), the words, the fields its words took beyond the id
## (a room's taste and the dwarf's feeling for it), the happiness points (+ or −), the game
## hours left (−1 while it lasts until the dwarf eats), how many hours ago it came, what
## helps a bad one, and any other effect.
func thoughts() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if recreation_memory_hours>0:
		rows.append(_thought("recreation_together",float(config.recreation.bonus),recreation_memory_hours,float(config.recreation.duration_hours)))
	elif solo_recreation_memory_hours>0:
		rows.append(_thought("recreation_alone",float(config.recreation.solo_bonus),solo_recreation_memory_hours,float(config.recreation.duration_hours)))
	if quiet_hour_hours>0:
		var quiet := _thought("quiet_hour",float(config.quiet_hour.bonus),quiet_hour_hours,float(config.quiet_hour.duration_hours))
		quiet.steady = true   # each catch renews it; the journal speaks only as it begins
		rows.append(quiet)
	if grill_together_memory_hours>0:
		rows.append(_thought("grilled_together",float(config.grilled.together_bonus),grill_together_memory_hours,float(config.grilled.duration_hours)))
	elif grill_memory_hours>0:
		rows.append(_thought("grilled_alone",float(config.grilled.bonus),grill_memory_hours,float(config.grilled.duration_hours)))
	if _chat_bonus()>0 and _chat_bonus()>=_hello_bonus():
		rows.append(_thought("chat",_chat_bonus(),chat_hours,float(config.company.chat_hours),"",{"name":chat_with}))
	elif _hello_bonus()>0:
		var hello := _thought("hello",_hello_bonus(),hello_hours,float(config.company.hello_hours))
		hello.steady = true   # each hello renews it; the journal speaks only as it begins
		rows.append(hello)
	if _pet_bonus()>0:
		rows.append(_thought("played_with_cat",_pet_bonus(),pet_hours,float(config.pet.duration_hours),"",{"name":pet_with}))
	if _cat_sleep_bonus()>0:
		rows.append(_thought("slept_near_cat",_cat_sleep_bonus(),cat_sleep_hours,float(config.cat_sleep.duration_hours),"",{"name":cat_sleep_with}))
	if food != null and food.hungry():
		var hunger := _thought("famished" if food.famished() else "hungry",-food.mood_penalty(),-1.0,0.0,"Keep harvested food accessible.")
		hunger.effect = "Work speed −%d%% until fed" % roundi((1.0-food.hunger_work_multiplier())*100)
		rows.append(hunger)
	# The diet's step (doc 41, "A balanced diet") lasts while the kinds eaten stay as they are.
	var diet: Dictionary = food.diet.thought() if food != null else {}
	if not diet.is_empty():
		var fed := _thought(String(diet.id),float(diet.happiness),-1.0,0.0,String(diet.help))
		fed.effect = String(diet.effect)
		rows.append(fed)
	if health != null and health.badly_hurt():
		var injured := _thought("injured",-health.mood_penalty(),-1.0,0.0,"Health comes back slowly, faster while asleep.")
		injured.effect = "Until health is back above half"
		rows.append(injured)
	if _dining_penalty()>0:
		rows.append(_thought("dining_"+dining_outcome,-_dining_penalty(),dining_memory_hours,float(config.dining.duration_hours),"Provide a seat beside a table. The memory will fade over time."))
	if bedroom_memory_hours>0:
		rows.append(_thought("bedroom",float(config.personal_bedroom.bonus),bedroom_memory_hours,float(config.personal_bedroom.duration_hours)))
	for kind: String in thermal_memory:
		if float(thermal_memory[kind])<=0 or not is_equal_approx(float(config.thermal[kind+"_penalty"]),_thermal_penalty()): continue
		rows.append(_thought(kind,-_thermal_penalty(),
			float(thermal_memory[kind]),float(config.thermal.duration_hours),
			"Reduce heating in the sleeping room. The memory will fade over time." if kind=="hot" else "Warm the sleeping room with a fire stone. The memory will fade over time."))
		break
	for activity: String in ROOM_ACTIVITIES:
		var points := _room_points(activity)
		if is_zero_approx(points): continue
		var taste := String(room_tastes[activity])
		var fields := {}
		if not taste.is_empty() and tastes != null: fields = {"taste": taste, "feeling": String(tastes.tastes.get(taste, ""))}
		rows.append(_thought("%s_%s" % [activity, String(room_words[activity])], points,
			float(room_hours[activity]), float(config.room_appeal[ROOM_HOURS[activity]]),
			"Furnish the room, and clear loose goods and stores out of it. The memory will fade over time." if points < 0 else "", fields))
	return rows

func _thought(id: String, amount: float, hours: float, duration: float, help := "", fields := {}) -> Dictionary:
	return {"id":id,"text":thought_text(id,fields),"fields":fields,"points":roundi(amount*100),"hours":hours,
		"age":maxf(0.0,duration-hours) if hours>=0 else 0.0,"help":help,"effect":""}

## A thought's words from its id alone, so a thought can be kept as a code (the journal does):
## its own words, or for a room's thought ("slept_pleasant") the activity and the room's
## word, with the taste it names when `fields` has one (taste, a thing's id; feeling, the
## dwarf's for it: love, like or dislike).
static func thought_text(id: String, fields: Dictionary = {}) -> String:
	if THOUGHT_WORDS.has(id): return String(THOUGHT_WORDS[id]).format(fields)
	var diet_words := Diet.words_of(id)
	if not diet_words.is_empty(): return diet_words
	var activity := id.get_slice("_", 0)
	var text := "%s in a %s room" % [String(ROOM_ACTIVITIES.get(activity, activity.capitalize())), id.substr(activity.length() + 1)]
	if fields.has("taste"): text += " · " + Tastes.said(String(fields.get("feeling", "")), String(fields.taste))
	return text

## Happiness on the sheet's 0-100 scale.
func points() -> int:
	return roundi(value()*100)

## Happiness as one of five steps (doc 261): its place on the scale (0 Miserable to
## 4 Joyful), its word, its line and its face.
func step() -> Dictionary:
	var steps: Array = config.steps
	for i in range(steps.size()):
		var entry: Dictionary = steps[i]
		if i == steps.size()-1 or points() <= int(entry.most):
			return {"index":i,"word":String(entry.word),"line":String(entry.line),"icon":String(entry.icon)}
	return {}

## The two lowest steps, Unhappy and Miserable: the face shows over the dwarf's head.
func unhappy() -> bool:
	return int(step().index) < 2

func strongest_negative_thought() -> Dictionary:
	var strongest := {}
	for thought: Dictionary in thoughts():
		if int(thought.points) < int(strongest.get("points",0)): strongest = thought
	return {} if strongest.is_empty() else {"reason":strongest.text,"help":strongest.help}

func describe() -> Dictionary:
	var lines: PackedStringArray = []
	for thought: Dictionary in thoughts():
		var points := int(thought.points)
		lines.append("%s · %s%d happiness\n%s" % [thought.text,"+" if points>0 else "−",absi(points),
			thought.effect if float(thought.hours)<0 else "%.1f game hours remaining" % float(thought.hours)])
	return {"value":value(),"label":step().word,"thought":"\n\n".join(lines) if not lines.is_empty() else "No recent comfort thoughts."}

func serialize() -> Dictionary:
	var data := {"personal_sleep_hours":personal_sleep_hours,"bedroom_memory_hours":bedroom_memory_hours,"dining_outcome":dining_outcome,"dining_memory_hours":dining_memory_hours}
	data.recreation_memory_hours = recreation_memory_hours
	if solo_recreation_memory_hours>0: data.solo_recreation_memory_hours = solo_recreation_memory_hours
	data.recreation_retry_hours = recreation_retry_hours
	if grill_memory_hours>0: data.grill_memory_hours = grill_memory_hours
	if grill_together_memory_hours>0: data.grill_together_memory_hours = grill_together_memory_hours
	if quiet_hour_hours>0: data.quiet_hour_hours = quiet_hour_hours
	if hello_hours>0: data.hello_hours = hello_hours
	if chat_hours>0:
		data.chat_hours = chat_hours
		data.chat_bonus = chat_bonus
		data.chat_with = chat_with
	if pet_hours>0:
		data.pet_hours = pet_hours
		data.pet_bonus = pet_bonus
		data.pet_with = pet_with
	if pet_retry_hours>0: data.pet_retry_hours = pet_retry_hours
	if cat_sleep_hours>0:
		data.cat_sleep_hours = cat_sleep_hours
		data.cat_sleep_with = cat_sleep_with
	for kind: String in thermal_hours:
		data[kind+"_sleep_hours"] = thermal_hours[kind]
		data[kind+"_memory_hours"] = thermal_memory[kind]
	for activity: String in ROOM_ACTIVITIES:
		data[activity+"_room"] = room_words[activity]
		data[activity+"_room_hours"] = room_hours[activity]
		data[activity+"_room_taste"] = room_tastes[activity]
	return data

func restore(data: Dictionary) -> void:
	recreation_memory_hours = clampf(float(data.recreation_memory_hours),0.0,float(config.recreation.duration_hours))
	solo_recreation_memory_hours = clampf(float(data.get("solo_recreation_memory_hours",0.0)),0.0,float(config.recreation.duration_hours))
	recreation_retry_hours = clampf(float(data.recreation_retry_hours),0.0,float(TaskManager.get_config_section("recreation").cooldown_hours))
	grill_memory_hours = clampf(float(data.get("grill_memory_hours",0.0)),0.0,float(config.grilled.duration_hours))
	grill_together_memory_hours = clampf(float(data.get("grill_together_memory_hours",0.0)),0.0,float(config.grilled.duration_hours))
	quiet_hour_hours = clampf(float(data.get("quiet_hour_hours",0.0)),0.0,float(config.quiet_hour.duration_hours))
	hello_hours = clampf(float(data.get("hello_hours",0.0)),0.0,float(config.company.hello_hours))
	chat_hours = clampf(float(data.get("chat_hours",0.0)),0.0,float(config.company.chat_hours))
	chat_bonus = clampf(float(data.get("chat_bonus",0.0)),0.0,1.0) if chat_hours>0 else 0.0
	chat_with = str(data.get("chat_with","")) if chat_hours>0 else ""
	pet_hours = clampf(float(data.get("pet_hours",0.0)),0.0,float(config.pet.duration_hours))
	pet_bonus = clampf(float(data.get("pet_bonus",0.0)),0.0,1.0) if pet_hours>0 else 0.0
	pet_with = str(data.get("pet_with","")) if pet_hours>0 else ""
	pet_retry_hours = clampf(float(data.get("pet_retry_hours",0.0)),0.0,float(config.pet.cooldown_hours))
	cat_sleep_hours = clampf(float(data.get("cat_sleep_hours",0.0)),0.0,float(config.cat_sleep.duration_hours))
	cat_sleep_with = str(data.get("cat_sleep_with","")) if cat_sleep_hours>0 else ""
	dining_outcome = String(data.dining_outcome)
	dining_memory_hours = clampf(float(data.dining_memory_hours),0.0,float(config.dining.duration_hours))
	personal_sleep_hours = clampf(float(data.personal_sleep_hours),0.0,DwarfAgent.SLEEP_HOURS)
	bedroom_memory_hours = clampf(float(data.bedroom_memory_hours),0.0,float(config.personal_bedroom.duration_hours))
	for kind: String in thermal_hours:
		thermal_hours[kind] = clampf(float(data[kind+"_sleep_hours"]),0.0,DwarfAgent.SLEEP_HOURS)
		thermal_memory[kind] = clampf(float(data[kind+"_memory_hours"]),0.0,float(config.thermal.duration_hours))
	# A word appeal.json no longer has leaves no memory.
	var words := RoomManager.appeal_word_ids()
	for activity: String in ROOM_ACTIVITIES:
		var word := str(data.get(activity+"_room",""))
		room_words[activity] = word if words.has(word) else ""
		room_hours[activity] = 0.0 if room_words[activity] == "" else clampf(float(data.get(activity+"_room_hours",0.0)),0.0,float(config.room_appeal[ROOM_HOURS[activity]]))
		# Only a taste the dwarf has found can be named.
		var taste := str(data.get(activity+"_room_taste",""))
		room_tastes[activity] = taste if tastes != null and tastes.found.has(taste) and room_words[activity] != "" else ""
