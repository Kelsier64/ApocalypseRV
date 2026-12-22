class_name StationDuct
extends Node3D
## One shelter room's share of the building's systems: air in the ceiling duct and, outside the
## dispatch room, a horn on its face that repeats whatever the supervisor says at the terminal.

const CASE := preload("res://assets/models/bunker_facility_devices/speaker_case.res")
const LAMP := preload("res://assets/models/bunker_facility_devices/speaker_lamp.res")
const LAMP_AT := Vector3(0.141, 0.119, 0.030) ## In the case's space, whose origin is at its lower edge.
const CASE_SIZE := Vector2(0.25, 0.22) ## Height and depth.
const START := preload("res://assets/audio/events/dispatch_room/air_start.tres")
const BUS := &"Station"
const VOICE_DB := -5.0
const AIR_DB := -12.0
const SPIN_UP := 2.5 ## Seconds until the air is at full speed.
const SLOW := 0.4 ## Pitch of the standing and of the running fan; it is a big one, far down the duct.
const FULL := 0.72

var voice: AudioStreamPlayer3D ## Null without a horn.
var air := SoundLoop.new()
var running := false
var _speed := 0.0
var _lamp: MeshInstance3D


## Hangs on the duct's front face, between two of its joints.
static func fit(room: PoiRoom, horn := true) -> StationDuct:
	var duct := StationDuct.new()
	duct.name = "StationDuct"
	var spot: Transform3D = room.call("duct_face")
	duct.transform = spot.translated_local(Vector3(0, -CASE_SIZE.x * 0.5, CASE_SIZE.y * 0.5))
	if horn: duct._add_horn()
	room.add_child(duct)
	return duct


func _init() -> void:
	air.name = "Air"
	air.bus = &"Exterior"
	air.base_db = AIR_DB
	air.stream = preload("res://assets/audio/actions/fan.wav")
	preload("res://assets/audio/attenuation/near.tres").apply(air)
	add_child(air)


func _add_horn() -> void:
	var case := MeshInstance3D.new()
	case.name = "Case"
	case.mesh = CASE
	add_child(case)
	_lamp = MeshInstance3D.new()
	_lamp.name = "Lamp"
	_lamp.mesh = LAMP
	_lamp.position = LAMP_AT
	_lamp.hide()
	add_child(_lamp)
	voice = AudioStreamPlayer3D.new()
	voice.name = "Voice"
	voice.bus = BUS
	voice.unit_size = 3.0
	voice.max_distance = 24.0
	voice.position = Vector3(0, CASE_SIZE.x * 0.5, CASE_SIZE.y)
	SoundAttenuation.set_level_db(voice, VOICE_DB)
	voice.finished.connect(_lamp.hide)
	add_child(voice)


func _process(delta: float) -> void:
	_speed = move_toward(_speed, 1.0 if running else 0.0, delta / SPIN_UP)
	air.set_level(_speed, lerpf(SLOW, FULL, _speed))


## Air moves only where the circuits work. `at_once` for a building that was already running.
func ventilate(at_once := false) -> void:
	running = true
	if at_once: _speed = 1.0
	else: get_node("/root/Sfx").play(START, air, Vector3.ZERO)


func say(clip: AudioStream, caption: String) -> void:
	voice.stream = clip
	voice.play()
	_lamp.show()
	BroadcastCaptions.show_for(voice, caption)
