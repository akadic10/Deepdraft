extends Node

## Owns short work/wildlife/promotion audio and disposable effects. All state is cosmetic;
## changing/reloading the scene clears it. No simulation RNG or save fields.
const CONFIG_PATH := "res://data/audio/work_feedback.json"
const DustBurst = preload("res://scripts/components/WorkDustBurst.gd")
var config: Dictionary = {}
var _streams: Dictionary = {}
var _last_variant: Dictionary = {}
var _last_sound_msec: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _voices: Array[Dictionary] = []
var _played_seconds := 0.0   # how long the clip _play last started will play (play_voice hands it on)
var _promotion_player: AudioStreamPlayer
var _bursts: Array[Node3D] = []
var _scene_id := 0
var _view: Node
var _slice: Node
var _dust_warmup: MultiMeshInstance3D
signal sound_started(kind: String, position: Vector3, variant: int)
signal burst_started(position: Vector3, stage: String)


func _ready() -> void:
	process_priority = 50 # Camera smoothing runs before spatial volume updates.
	_rng.randomize()
	config = preload("res://scripts/registries/JsonData.gd").read_dict(CONFIG_PATH)
	if config.is_empty(): return # reported by JsonData
	for kind: String in config.audio:
		if not config.audio[kind] is Array: continue
		var bank: Array[AudioStream] = []
		for path in config.audio[kind]:
			var stream := load(path) as AudioStream
			if stream != null:
				bank.append(stream)
		_streams[kind] = bank
	var bus := StringName(config.audio.bus)
	if AudioServer.get_bus_index(bus) < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count-1,bus)
		AudioServer.set_bus_send(AudioServer.bus_count-1,&"Master")
	set_volume_db(float(config.audio.volume_db))


func set_volume_db(value: float) -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(config.audio.bus),clampf(value,-80,0))


func set_muted(value: bool) -> void:
	AudioServer.set_bus_mute(AudioServer.get_bus_index(config.audio.bus),value)


func _sync_scene() -> bool:
	var scene := get_tree().current_scene
	var id := scene.get_instance_id() if is_instance_valid(scene) else 0
	if id != _scene_id:
		clear_transients()
		_scene_id = id
		_view = null
		_slice = null
		if scene != null:
			scene.tree_exiting.connect(clear_transients,CONNECT_ONE_SHOT)
			if DisplayServer.get_name() != "headless":
				# Instance the real dust format while the world is loading. Hidden
				# surfaces still allow Godot to prepare their rendering pipeline.
				_dust_warmup = DustBurst.create_render_mesh(1)
				_dust_warmup.visible = false
				add_child(_dust_warmup)
	return id != 0


func clear_transients() -> void:
	if is_instance_valid(_dust_warmup): _dust_warmup.free()
	_dust_warmup = null
	if is_instance_valid(_promotion_player):
		_promotion_player.stop()
		_promotion_player.free()
	_promotion_player = null
	for voice in _voices:
		voice.player.stop()
		voice.player.free()
	_voices.clear()
	for burst in _bursts:
		burst.free()
	_bursts.clear()
	_last_variant.clear()
	_last_sound_msec.clear()


func _exit_tree() -> void:
	clear_transients()
	_streams.clear()


func listener_context() -> Dictionary:
	if not is_instance_valid(_view):
		_view = get_tree().get_first_node_in_group("work_audio_view")
	if is_instance_valid(_view):
		return _view.call("get_work_audio_context")
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return {}
	# Standalone render/test scenes can supply a focus without a full RTS rig.
	return {"focus": camera.get_meta("work_focus",camera.global_position-camera.global_basis.z*24),
		"zoom": camera.get_meta("work_zoom",24.0)}


func visible_slice_y() -> int:
	if not is_instance_valid(_slice):
		_slice = get_tree().get_first_node_in_group("work_feedback_slice")
	return int(_slice.call("get_slice_y")) if is_instance_valid(_slice) else SliceController.MAX_SLICE_Y


## Horizontal distance to the looked-at area, independent of camera altitude.
func spatial_gain(position: Vector3, focus: Vector3, zoom: float, profile: Dictionary = {}) -> float:
	if profile.has("max_zoom") and zoom > float(profile.max_zoom): return 0.0
	var distance := Vector2(position.x-focus.x,position.z-focus.z).length()
	var proximity := 1.0-smoothstep(float(profile.get("near_radius",config.audio.near_radius)),float(profile.get("far_radius",config.audio.far_radius)),distance)
	var zoom_gain := pow(minf(1.0,float(profile.get("zoom_reference",config.audio.zoom_reference))/maxf(zoom,1)),float(profile.get("zoom_exponent",config.audio.zoom_exponent)))
	return proximity*proximity*zoom_gain*db_to_linear(float(profile.get("level_db",0)))


func play_chop(position: Vector3, floor_y: int) -> bool:
	return _play("chop",position,floor_y)


func play_hammer(position: Vector3, floor_y: int) -> bool:
	return _play("hammer",position,floor_y)


## Fishing (doc 42): fish_cast as the rod swings, fish_plop as the float lands, fish_bite at the bite,
## fish_land at the landing (fish_land_big for a big fish) and fish_flop as the catch flaps on the line.
func play_fishing(kind: String, position: Vector3, floor_y: int) -> bool:
	return _play(kind,position,floor_y)


## The basic smelter's charge (doc 44): smelt_toss as a lump lands in the pot, smelt_log as a log goes
## into the fire hole and smelt_blow with each breath blown on the coals (DwarfSmeltPose.cues).
func play_smelting(kind: String, position: Vector3, floor_y: int) -> bool:
	return _play(kind,position,floor_y)


## A field's handwork (doc 42, "Fields"): farm_sow as a tile is sown and farm_pull as a ripe one is pulled.
func play_farming(kind: String, position: Vector3, floor_y: int) -> bool:
	return _play(kind,position,floor_y)


## The hoe's bite in a field's ground (doc 42, "Fields"): farm_hoe, with the dust a pick raises from the
## same soil.
func hoe_impact(position: Vector3, block: Vector3i, visible_id: int, normal: Vector3) -> void:
	if not _can_emit(position,block.y):
		return
	_play("farm_hoe",position,block.y)
	var settings := _mining_colors(config.mining.impact,visible_id)
	_spawn_burst(position,block.y,settings,float(settings.scale),"mining_impact",normal)


## A batch taken off its workshop (doc 292), heard as its recipe's `collect_sound` names: smelt_bar
## as the cast bar comes off the basic smelter's casting stone.
func play_collect(kind: String, position: Vector3, floor_y: int) -> bool:
	return _play(kind,position,floor_y)


## A colony notification, audible even when the appointment was made while
## paused or its dwarf is outside the current view/slice. One voice bounds spam.
## Uses the same player volume/mute controls as the rest of the Work bus.
func play_promotion(position: Vector3) -> bool:
	if config.is_empty() or not _sync_scene() or _streams.get("promotion", []).is_empty(): return false
	var now := Time.get_ticks_msec()
	var profile := _profile("promotion")
	if now - int(_last_sound_msec.get("promotion", -100000)) < float(profile.get("cooldown_seconds", .2)) * 1000: return false
	if not is_instance_valid(_promotion_player):
		_promotion_player = AudioStreamPlayer.new()
		_promotion_player.bus = config.audio.bus
		add_child(_promotion_player)
	_promotion_player.stream = _streams.promotion[0]
	_promotion_player.volume_db = float(profile.get("level_db", 0))
	if DisplayServer.get_name() != "headless": _promotion_player.play()
	_last_sound_msec.promotion = now
	sound_started.emit("promotion", position, 0)
	return true


func _profile(kind: String) -> Dictionary:
	if kind.begins_with("footstep_"): return config.audio.get("profiles",{}).get("footsteps",{})
	return config.audio.get("profiles",{}).get(kind,{})


func _source_ready(source: Node3D, profile: Dictionary) -> bool:
	if not is_instance_valid(source) or not source.is_inside_tree() or source.is_queued_for_deletion() or not source.is_visible_in_tree(): return false
	if bool(profile.get("silence_during_loading",false)) and SaveManager.is_loading(): return false
	if bool(profile.get("requires_sleep_pose",false)) and (not source.has_method("is_resting") or not source.is_resting()): return false
	var required := String(profile.get("required_activity",""))
	return required.is_empty() or String(source.get("activity")) == required


func play_animal(kind: String, source: Node3D) -> bool:
	if not _source_ready(source,_profile(kind)): return false
	return _play(kind,source.global_position,floori(source.global_position.y),source)


func play_snore(source: Node3D) -> bool:
	if not _source_ready(source,_profile("snore")): return false
	return _play("snore",source.global_position,floori(source.global_position.y),source)


## A dwarf's voice (doc 41, "Company"): one clip of `kind` ("chatter" while it has the turn in a
## chat, "hello" in passing), which follows the dwarf as a snore does. `voice` is the dwarf's place
## from 0 (lowest) to 1 (highest) in the kind's pitch range. Returns how long the clip plays, in
## real seconds, or 0.0 when nothing was played.
func play_voice(kind: String, source: Node3D, voice: float) -> float:
	if config.is_empty(): return 0.0
	var profile := _profile(kind)
	if not _source_ready(source,profile): return 0.0
	# The dwarf's own pitch, steady from clip to clip: no random pitch on top of it.
	var pitch := lerpf(float(profile.get("pitch_low",1.0)),float(profile.get("pitch_high",1.0)),clampf(voice,0.0,1.0))
	if not _play(kind,source.global_position,floori(source.global_position.y),source,pitch): return 0.0
	return _played_seconds


## Actual support selects the surface; air and ladder movement have no steps.
func play_footstep(source: DwarfAgent) -> bool:
	if config.is_empty() or not _source_ready(source,_profile("footstep_stone")) or not source.is_walking(): return false
	var cell := source.current_cell()
	var block := WorldData.get_live_block(cell.x,cell.y,cell.z)
	if not BlockRegistry.is_solid(block): return false
	var material := String(BlockRegistry.get_def(BlockRegistry.get_key(block)).get("kind",""))
	var settings: Dictionary = config.footsteps
	var surface := String(settings.materials.get(material,settings.default_surface))
	return _play("footstep_"+surface,source.global_position,cell.y,source)


## `pitch` above 0 sets the clip's pitch (a dwarf's voice); otherwise it varies a little at random.
## A clip that starts leaves how long it plays, in real seconds, in _played_seconds.
func _play(kind: String, position: Vector3, floor_y: int, source: Node3D = null, pitch := 0.0) -> bool:
	if config.is_empty() or not _sync_scene() or not _streams.has(kind):
		return false
	var profile := _profile(kind)
	if (WorldClock.paused or WorldClock.speed <= 0) and not bool(profile.get("allow_paused",false)): return false
	var now := Time.get_ticks_msec()
	if _last_sound_msec.has(kind) and now - int(_last_sound_msec[kind]) < float(profile.get("cooldown_seconds",0))*1000: return false
	var context := listener_context()
	if context.is_empty() or floor_y > visible_slice_y():
		return false
	var gain := spatial_gain(position,context.focus,context.zoom,profile)
	if gain < float(config.audio.minimum_gain) or _streams[kind].is_empty():
		return false
	_update_voices(0,context)
	var kind_count := 0
	var group := String(profile.get("voice_group",kind))
	for voice in _voices:
		var voice_kind := String(voice.get("kind",""))
		if float(voice.remaining) > 0 and String(_profile(voice_kind).get("voice_group",voice_kind)) == group: kind_count += 1
	if profile.has("max_voices") and kind_count >= int(profile.max_voices): return false
	var selected := -1
	var quietest := INF
	var quiet_index := -1
	for i in range(_voices.size()):
		var candidate_voice := _voices[i]
		if float(candidate_voice.remaining) <= 0:
			selected = i
			break
		var current_gain := spatial_gain(candidate_voice.player.global_position,context.focus,context.zoom,_profile(String(candidate_voice.get("kind",""))))
		if current_gain < quietest:
			quietest = current_gain
			quiet_index = i
	if selected < 0 and _voices.size() < int(config.audio.max_voices):
		var new_player := AudioStreamPlayer3D.new()
		new_player.bus = config.audio.bus
		new_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		new_player.attenuation_filter_cutoff_hz = 20500
		new_player.panning_strength = float(config.audio.panning_strength)
		add_child(new_player)
		_voices.append({"player":new_player,"remaining":0.0,"floor":floor_y,"level":0.0})
		selected = _voices.size()-1
	if selected < 0:
		if gain <= quietest:
			return false
		selected = quiet_index # A near hit may replace a distant, quieter tail.
	var bank: Array = _streams[kind]
	var variant := _rng.randi_range(0,bank.size()-1)
	if bank.size() > 1 and variant == int(_last_variant.get(kind,-1)):
		variant = (variant + _rng.randi_range(1,bank.size()-1)) % bank.size()
	_last_variant[kind] = variant
	var voice := _voices[selected]
	var player: AudioStreamPlayer3D = voice.player
	player.stop()
	player.stream_paused = false
	player.global_position = position
	player.stream = bank[variant]
	var variation := float(config.audio.pitch_variation)
	player.pitch_scale = pitch if pitch > 0.0 else _rng.randf_range(1.0-variation,1.0+variation)
	voice.remaining = player.stream.get_length()/player.pitch_scale
	_played_seconds = float(voice.remaining)
	voice.floor = floor_y
	voice.kind = kind
	voice.source = weakref(source) if source != null else null
	voice.level = _rng.randf_range(-float(config.audio.volume_variation_db),float(config.audio.volume_variation_db))
	_update_voices(0,context)
	# Headless simulation has no audio mixer to retire playback handles.
	if DisplayServer.get_name() != "headless":
		player.play()
	_last_sound_msec[kind] = now
	sound_started.emit(kind,position,variant)
	return true


func tree_felled(position: Vector3, stage: String, floor_y: int) -> void:
	if not _can_emit(position,floor_y):
		return
	_play("completion",position,floor_y)
	_spawn_burst(position,floor_y,config.poof,float(config.poof.stage_scale.get(stage,1.0)),stage)


func mining_impact(position: Vector3, block: Vector3i, visible_id: int, normal: Vector3) -> void:
	if not _can_emit(position,block.y):
		return
	# Match the renderer's neutral rock fallback if strata is unavailable.
	if not BlockRegistry.is_solid(visible_id):
		visible_id = BlockRegistry.get_id(config.mining.fallback_block)
	var kind: String = BlockRegistry.get_def(BlockRegistry.get_key(visible_id)).get("kind","")
	# mining_soil for earth, mining_wood (chopping) for built wood, else mining_stone.
	var family := "soil" if kind in config.mining.soil_kinds else "wood" if kind in config.mining.wood_kinds else "stone"
	_play("mining_"+family,position,block.y)
	var settings := _mining_colors(config.mining.impact,visible_id)
	_spawn_burst(position,block.y,settings,float(settings.scale),"mining_impact",normal)


## Called only by the successful mining commit, never by restore/world writes.
func block_mined(block: Vector3i, removed_id: int) -> void:
	var position := Vector3(block)+Vector3.ONE*.5
	if not _can_emit(position,block.y):
		return
	var settings := _mining_colors(config.mining.completion,removed_id)
	_spawn_burst(position,block.y,settings,float(settings.scale),"mining_completion")


func _mining_colors(profile: Dictionary, block_id: int) -> Dictionary:
	var settings := profile.duplicate()
	var color := BlockRegistry.get_color(block_id,WorldClock.season)
	settings.dust_colors = [color.lightened(.18),color.lightened(.32),color]
	settings.chip_colors = [color,color.darkened(.18)]
	return settings


func _can_emit(position: Vector3, floor_y: int) -> bool:
	if config.is_empty() or not _sync_scene() or WorldClock.paused or WorldClock.speed <= 0:
		return false
	var context := listener_context()
	if context.is_empty() or floor_y > visible_slice_y():
		return false
	# Offscreen work never queues effects to replay on return.
	return spatial_gain(position,context.focus,context.zoom) >= float(config.audio.minimum_gain)


func _spawn_burst(position: Vector3, floor_y: int, settings: Dictionary, size: float, stage: String, direction := Vector3.ZERO) -> void:
	if _bursts.size() >= int(config.poof.max_bursts):
		_bursts.pop_front().free()
	var burst := DustBurst.new()
	add_child(burst)
	burst.global_position = position
	burst.setup(settings,size,_rng.randi(),floor_y,direction)
	_bursts.append(burst)
	burst_started.emit(position,stage)


func _process(delta: float) -> void:
	if config.is_empty() or not _sync_scene():
		return
	_update_voices(delta,listener_context())
	var step := WorldClock.game_seconds(delta)
	var slice_y := visible_slice_y()
	for i in range(_bursts.size()-1,-1,-1):
		var burst := _bursts[i]
		burst.visible = burst.floor_y <= slice_y
		if burst.advance(step):
			_bursts.remove_at(i)
			burst.free()


func _update_voices(delta: float, context: Dictionary) -> void:
	var active := 0
	for voice in _voices:
		var profile := _profile(String(voice.get("kind","")))
		var paused := bool(profile.get("pause_with_simulation",false)) and (WorldClock.paused or WorldClock.speed <= 0)
		voice.player.stream_paused = paused
		voice.remaining = maxf(0,float(voice.remaining)-(0.0 if paused else delta))
		var source_valid := true
		if voice.get("source") != null:
			var source := (voice.source as WeakRef).get_ref() as Node3D
			source_valid = _source_ready(source,profile)
			if source_valid:
				voice.player.global_position = source.global_position
				voice.floor = floori(source.global_position.y)
		var gain := 0.0
		if source_valid and not context.is_empty() and voice.floor <= visible_slice_y():
			gain = spatial_gain(voice.player.global_position,context.focus,context.zoom,profile)
		voice.gain = gain
		if gain < float(config.audio.minimum_gain) or float(voice.remaining) <= 0:
			voice.player.stop()
			voice.remaining = 0.0
		else:
			active += 1
	# Leave headroom for simultaneous hits instead of simply summing full volume.
	var crowd_db := linear_to_db(1.0/sqrt(maxi(1,active)))
	for voice in _voices:
		if float(voice.remaining) > 0:
			voice.player.volume_db = linear_to_db(float(voice.gain)) + float(voice.level) + crowd_db
