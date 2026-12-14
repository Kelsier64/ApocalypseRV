extends RefCounted
## One spatial motor/bearing pair on the moving part. Both gains are linear.
const SMOOTH_SECONDS := .012
const GATE_SPEED := .06
const FULL_SPEED := 3.0
const SMOOTH_ROLL_GAIN := .35 + .65 * .2
const OUTPUT_GAIN_DB := -6.0
const AXES := {
	&"X": {"f0": 800., "k": 330., "gain": 1., "motor_gain": .45, "roll_gain": .8,
		"motor": preload("res://assets/audio/fabricator/x_motor.wav"), "roll": preload("res://assets/audio/fabricator/x_roll.wav")},
	&"Z": {"f0": 600., "k": 420., "gain": .9, "motor_gain": .4, "roll_gain": .9,
		"motor": preload("res://assets/audio/fabricator/z_motor.wav"), "roll": preload("res://assets/audio/fabricator/z_roll.wav")},
	&"Y": {"f0": 400., "k": 1100., "gain": .8, "motor_gain": .55, "roll_gain": .7,
		"motor": preload("res://assets/audio/fabricator/y_motor.wav"), "roll": preload("res://assets/audio/fabricator/y_roll.wav")},
}
var motor := SoundLoop.new()
var roll := SoundLoop.new()
var pitch_per_speed: float
var motor_pitch := .02
var roll_pitch := .75
var motor_level := 0.0
var roll_level := 0.0

func _init(node: Node3D, axis: StringName) -> void:
	var spec: Dictionary = AXES[axis]
	pitch_per_speed = spec.k / spec.f0
	motor.name = "AxisMotor"
	motor.stream = spec.motor
	motor.base_db = linear_to_db(spec.gain * spec.motor_gain) + OUTPUT_GAIN_DB
	roll.name = "AxisRoll"
	roll.stream = spec.roll
	roll.base_db = linear_to_db(spec.gain * spec.roll_gain * SMOOTH_ROLL_GAIN) + OUTPUT_GAIN_DB
	node.add_child(motor)
	node.add_child(roll)

func update(speed: float, weight: float) -> void:
	var u := clampf(speed / FULL_SPEED, 0, 1)
	var gate := minf(speed / GATE_SPEED, 1)
	motor_pitch = lerpf(motor_pitch, maxf(.02, speed * pitch_per_speed), weight)
	roll_pitch = lerpf(roll_pitch, .75 + .5 * u, weight)
	motor_level = lerpf(motor_level, gate * (.5 + .5 * sqrt(u)), weight)
	roll_level = lerpf(roll_level, minf(gate * pow(u, .7) * 1.6, 1), weight)
	if not motor.playing and motor_level >= SoundLoop.SILENT_LEVEL:
		motor.bus = motor.get_node("/root/Sfx").bus_at(motor.global_position, motor.get_world_3d())
		roll.bus = motor.bus
	motor.set_level(motor_level, motor_pitch)
	roll.set_level(roll_level, roll_pitch)
