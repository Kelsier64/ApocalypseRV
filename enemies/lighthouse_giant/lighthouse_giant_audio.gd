class_name LighthouseGiantAudio
extends Node3D
## The lamp's electrical hum and the pads' footfalls. Both only carry close by and
## there is no melody: from afar the beam is the whole warning, and a melody always
## means a Slender Speaker.
const HUM: AudioStream = preload("res://assets/audio/ambience/room_small.ogg")
const HUM_FALLOFF: SoundAttenuation = preload("res://assets/audio/attenuation/lamp_hum.tres")
const STEP: SoundEvent = preload("res://assets/audio/events/lighthouse_giant/step.tres")
const PAD: SoundEvent = preload("res://assets/audio/events/lighthouse_giant/pad.tres")
const STOMP: SoundEvent = preload("res://assets/audio/events/lighthouse_giant/stomp.tres")
const RAISE: SoundEvent = preload("res://assets/audio/events/lighthouse_giant/raise.tres")
## The feet landing in the gait clips: phase and foot, 0 left and 1 right.
const PLANTS := {&"gait": [[0.0, 1], [0.5, 0]]}
const FEET := ["foot.L", "foot.R"]
const HUM_PITCH := 1.7

var giant: LighthouseGiant
var hum := SoundLoop.new()
var footfalls := MonsterFootfalls.new(PLANTS)
var _phase := LighthouseGiant.Phase.PATROL

func _ready() -> void:
	giant = get_parent()
	hum.name = "Hum"
	hum.stream = HUM
	hum.base_db = 2.0
	hum.occlusion_by_position = true
	HUM_FALLOFF.apply(hum)
	add_child(hum)

func _physics_process(_delta: float) -> void:
	hum.global_position = giant.beam.global_position
	# A lamp that has something works harder.
	hum.set_level(giant.lamp_power * (1.0 if giant.lock > 0.0 else 0.75), HUM_PITCH + 0.12 * giant.lock)
	var sfx := get_node("/root/Sfx")
	if giant.phase == LighthouseGiant.Phase.STOMP and _phase != giant.phase: sfx.play(RAISE, giant, Vector3.UP * 5.0)
	_phase = giant.phase
	var stride := giant.gait_phase()
	for foot in footfalls.advance(&"gait" if stride >= 0.0 else &"", maxf(stride, 0.0)):
		var at := giant.to_local(giant.visual.bone_world(FEET[foot]).origin)
		sfx.play(STEP, giant, at)
		sfx.play(PAD, giant, at)
