extends RefCounted

## A hello (doc 41, "Company"): for a moment the dwarf's head turns to another dwarf, and a free
## hand waves, or a dwarf with busy hands nods. It is laid over whatever the dwarf is doing after
## that has written its pose, so walking, carrying and work go on beneath it. Nothing is saved.
const TalkPose = preload("res://scripts/components/DwarfTalkPose.gd")
const Social = preload("res://scripts/components/DwarfSocial.gd")

var agent: DwarfAgent
var _other: WeakRef
var _time := 0.0
var _length := 0.0
var _said := false


func _init(owner: DwarfAgent) -> void:
	agent = owner


## Greets `other`, starting `delay` game seconds from now (the one who answers waits a moment).
func begin(other: DwarfAgent, delay: float) -> void:
	_other = weakref(other)
	_time = -delay
	_length = float(TaskManager.get_config_section("social").hello.wave_seconds)
	_said = false


func active() -> bool:
	return _other != null


## Called each frame after the dwarf's clip, with the game seconds that passed.
func apply(seconds: float) -> void:
	if _other == null: return
	var other := _other.get_ref() as DwarfAgent
	_time += seconds
	if not is_instance_valid(other) or _time >= _length or agent.is_sleeping() or agent.is_climbing():
		_other = null
		return
	if _time < 0.0: return
	if not _said:
		_said = true
		WorkFeedback.play_voice("hello", agent, Social.voice_of(agent))
	var toward := agent.to_local(other.global_position)
	agent.talk_overlay(TalkPose.hello(_time, _length, clampf(atan2(toward.x, toward.z), -TalkPose.HEAD_REACH, TalkPose.HEAD_REACH), agent.hands_free()))
