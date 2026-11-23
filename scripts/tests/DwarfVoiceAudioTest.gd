extends "res://scripts/tests/HaulingAnimationTest.gd"

## The dwarves' voices (doc 41, "Company"): the two recorded banks as Godot imported them, and
## WorkFeedback.play_voice: a dwarf's own steady pitch, the playing time it returns, two voices
## at most across both kinds, and the guards every work sound has (pause, slice, distance, zoom,
## loading, a hidden or deleted dwarf).

class VoiceSlice extends Node:
	var height := 127
	func get_slice_y() -> int: return height

## kind: [fewest clips, most clips, shortest seconds, longest seconds]
const BANKS := {"chatter": [8, 12, .3, 1.25], "hello": [3, 4, .2, .55]}
const RATE := 24000

var feedback
var sounds: Array = []
var slice := VoiceSlice.new()


func _run() -> void:
	create_timer(80).timeout.connect(func(): push_error("Dwarf voice audio timeout"); quit(1))
	await _setup_fixture()
	tasks.reset_runtime_state()
	worker.abort_task()
	feedback = root.get_node("WorkFeedback")
	feedback.set_process(false)
	camera = Camera3D.new()
	scene.add_child(camera)
	camera.position = Vector3(42,35,55)
	camera.look_at(Vector3(42,21,40))
	camera.current = true
	camera.set_meta("work_focus",Vector3(42,21,40))
	camera.set_meta("work_zoom",18.0)
	slice.add_to_group("work_feedback_slice")
	scene.add_child(slice)
	feedback.sound_started.connect(func(kind,position,variant): sounds.append([kind,position,variant]))
	var profiles: Dictionary = feedback.config.audio.profiles

	# The banks, as imported: mono one-shots at the snores' rate, of a talking length.
	for kind: String in BANKS:
		var limits: Array = BANKS[kind]
		var streams: Array = feedback._streams.get(kind,[])
		_expect(streams.size()>=int(limits[0]) and streams.size()<=int(limits[1]),"clips in the bank: "+kind)
		for stream: AudioStreamWAV in streams:
			_expect(not stream.stereo and stream.mix_rate==RATE and stream.loop_mode==AudioStreamWAV.LOOP_DISABLED,"mono 24 kHz one-shot import: "+kind)
			_expect(stream.get_length()>=float(limits[2]) and stream.get_length()<=float(limits[3]),"clip length in range: "+kind)
		var profile: Dictionary = profiles.get(kind,{})
		_expect(String(profile.get("voice_group",""))=="voices" and int(profile.get("max_voices",0))==2,"the two kinds share two voices: "+kind)
		_expect(float(profile.get("pitch_low",1.0))<1.0 and float(profile.get("pitch_high",1.0))>1.0,"a pitch range around the recording's own: "+kind)
		_expect(bool(profile.get("pause_with_simulation",false)),"voices pause with the game: "+kind)

	# A dwarf's own pitch: its place between the profile's ends, held to them, with nothing random on top.
	for kind: String in BANKS:
		var profile: Dictionary = profiles[kind]
		for voice: float in [0.0,1.0,0.5,0.25,-1.0,2.0]:
			feedback.clear_transients()
			sounds.clear()
			var seconds: float = feedback.play_voice(kind,worker,voice)
			var pitch := lerpf(float(profile.pitch_low),float(profile.pitch_high),clampf(voice,0.0,1.0))
			_expect(seconds>0.0 and sounds.size()==1 and sounds[0][0]==kind,"a ready dwarf is heard: %s at %.2f" % [kind,voice])
			if feedback._voices.is_empty(): continue
			var playing: Dictionary = feedback._voices[0]
			_expect(is_equal_approx(playing.player.pitch_scale,pitch),"pitch follows the voice: %s at %.2f" % [kind,voice])
			_expect(is_equal_approx(seconds,playing.player.stream.get_length()/pitch),"the playing time is the clip's at that pitch: %s at %.2f" % [kind,voice])
			_expect(playing.player.global_position.is_equal_approx(worker.global_position),"the voice starts at the dwarf: "+kind)
	var pitches: Array = []
	for i in range(4):
		feedback.clear_transients()
		feedback.play_voice("chatter",worker,0.3)
		pitches.append(feedback._voices[0].player.pitch_scale)
	_expect(pitches.min()==pitches.max(),"a dwarf's pitch is the same from clip to clip")
	_expect(feedback.play_voice("no_such_voice",worker,0.5)==0.0,"an unknown kind plays nothing")

	# The voice follows the dwarf, as a snore does.
	feedback.clear_transients()
	feedback.play_voice("hello",worker,0.5)
	worker.position += Vector3(2,0,1)
	feedback._process(.01)
	_expect(feedback._voices[0].player.global_position.is_equal_approx(worker.global_position),"a voice follows its dwarf")
	worker.position -= Vector3(2,0,1)

	# One clip at a time from one call, two voices at most across both kinds, and room left for work.
	feedback.clear_transients()
	_expect(feedback.play_voice("chatter",worker,0.2)>0.0,"first voice")
	_expect(feedback.play_voice("chatter",worker,0.2)==0.0,"a clip does not start twice in the same instant")
	feedback._last_sound_msec.erase("chatter")
	_expect(feedback.play_voice("chatter",worker,0.8)>0.0,"second voice")
	feedback._last_sound_msec.erase("chatter")
	_expect(feedback.play_voice("chatter",worker,0.5)==0.0,"a third voice waits")
	_expect(feedback.play_voice("hello",worker,0.5)==0.0,"a hello shares the two voices")
	var talking := 0
	for voice: Dictionary in feedback._voices:
		if float(voice.remaining)>0.0 and String(voice.get("kind","")) in BANKS: talking += 1
	_expect(talking==2,"two voices talk at once at most")
	_expect(feedback.play_chop(worker.position,worker.current_cell().y),"voices leave room for work sounds")
	feedback._process(2.0)
	feedback._last_sound_msec.clear()
	_expect(feedback.play_voice("hello",worker,0.5)>0.0,"a voice is free again once a clip has ended")

	# Pause holds a voice and starts none; game speed never changes its pitch.
	feedback.clear_transients()
	feedback.play_voice("chatter",worker,1.0)
	var held: Dictionary = feedback._voices[0]
	var remaining: float = held.remaining
	clock_node.set_paused(true)
	feedback._process(1)
	# (The player's own paused flag cannot be read back here: headless starts no playback.)
	_expect(held.remaining==remaining,"pause holds a voice where it is")
	clock_node.set_paused(false)
	feedback._process(.1)
	_expect(is_equal_approx(held.remaining,remaining-.1),"and it goes on when the game does")
	clock_node.set_paused(true)
	feedback._last_sound_msec.clear()
	_expect(feedback.play_voice("chatter",worker,0.5)==0.0,"nothing is said while the game is paused")
	clock_node.set_paused(false)
	clock_node.set_speed(3)
	feedback._process(.01)
	_expect(is_equal_approx(held.player.pitch_scale,float(profiles.chatter.pitch_high)),"game speed never changes a voice's pitch")
	clock_node.set_speed(1)

	# The guards every work sound has.
	for label in ["hidden","slice","far","overview","loading","no_camera","zero_speed"]:
		feedback.clear_transients()
		worker.visible = label!="hidden"
		slice.height = 19 if label=="slice" else 127
		camera.set_meta("work_focus",Vector3(140,21,140) if label=="far" else Vector3(42,21,40))
		camera.set_meta("work_zoom",100.0 if label=="overview" else 18.0)
		root.get_node("SaveManager")._loading = label=="loading"
		if label=="no_camera": camera.clear_current()
		else: camera.make_current()
		clock_node.set_speed(0 if label=="zero_speed" else 1)
		_expect(feedback.play_voice("chatter",worker,0.5)==0.0 and feedback.play_voice("hello",worker,0.5)==0.0,"no voice: "+label)
	root.get_node("SaveManager")._loading = false
	clock_node.set_speed(1)
	feedback.clear_transients()
	_expect(feedback.play_voice("chatter",worker,0.5)>0.0,"the dwarf is heard again")
	worker.hide()
	feedback._process(.001)
	_expect(feedback._voices[0].remaining==0,"a hidden dwarf's voice is cut")
	worker.show()
	feedback._last_sound_msec.clear()
	feedback.play_voice("chatter",worker,0.5)
	worker.free()
	feedback._process(.001)
	_expect(feedback._voices.all(func(v): return v.remaining==0),"a deleted dwarf leaves no voice")
	_expect(feedback.play_voice("chatter",null,0.5)==0.0,"no dwarf, no voice")
	feedback.clear_transients()
	for failure in failures: push_error(failure)
	print("DWARF_VOICE_AUDIO_OK: banks, own pitch, playing time, two voices, pause, speed and guards" if failures.is_empty() else "DWARF_VOICE_AUDIO_FAIL")
	quit(0 if failures.is_empty() else 1)
