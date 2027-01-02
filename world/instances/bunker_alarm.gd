class_name BunkerAlarm
extends Node
## The alarm of one bunker floor. It runs on the floor's generator. A broken beam sounds
## it at that sensor and calls the floor's Rakers there; nothing learns where the player is.

const SETTINGS: BunkerAlarmSettings = preload("res://world/instances/bunker_alarm_settings.tres")
const SIREN := preload("res://assets/audio/bunker_hazards/alarm.wav")

signal tripped(sensor: BunkerAlarmSensor)

var inside: Node3D
var level := 0
var sensors: Array[BunkerAlarmSensor] = []
var box: BunkerAlarmBox
var powered := false
## Switched off at the box, for good.
var disabled := false
## Seconds the alarm still sounds.
var remaining := 0.0
var source: BunkerAlarmSensor
var _pulse := 0.0
var _rearm := 0.0
@onready var _siren := SoundLoop.new()


func setup(interior: Node3D, floor_index: int) -> void:
	inside = interior
	level = floor_index
	name = "Alarm_B%d" % (level + 1)
	for sensor in sensors: sensor.alarm = self
	box.alarm = self


func _ready() -> void:
	_siren.name = "Siren"
	_siren.stream = SIREN
	_siren.bus = &"Exterior"
	_siren.base_db = -6.0
	preload("res://assets/audio/attenuation/loud.tres").apply(_siren)
	add_child(_siren)


func watches(room_index: int) -> bool:
	return sensors.any(func(sensor: BunkerAlarmSensor) -> bool: return inside.rooms[room_index].is_ancestor_of(sensor))


## Whether its beams are lit.
func watching() -> bool:
	return powered and not disabled and remaining <= 0.0 and _rearm <= 0.0


func trip(sensor: BunkerAlarmSensor) -> bool:
	if not watching(): return false
	source = sensor
	remaining = SETTINGS.sound_seconds
	_pulse = 0.0
	_siren.global_position = sensor.global_position
	tripped.emit(sensor)
	return true


func disable() -> void:
	disabled = true
	remaining = 0.0
	_siren.set_level(0.0)
	if not level in inside.content.get_or_add("silenced_floors", []): inside.content.silenced_floors.append(level)


func _physics_process(delta: float) -> void:
	if remaining <= 0.0:
		_rearm = maxf(0.0, _rearm - delta)
		return
	remaining -= delta
	if remaining <= 0.0:
		_rearm = SETTINGS.rearm_seconds
		_siren.set_level(0.0)
		return
	_siren.set_level(1.0 if get_node("/root/Sfx").listening_to(inside) else 0.0)
	_pulse -= delta
	if _pulse > 0.0: return
	_pulse = SETTINGS.pulse_seconds
	var spot := source.floor_point()
	inside.noise.emit_noise(spot, SETTINGS.loudness)
	for actor in inside.entities.get_children():
		if actor is Raker and actor.bunker_behavior != null and inside.floor_at(actor.global_position) == level:
			actor.bunker_behavior.summon(actor, spot, SETTINGS.sound_seconds)
