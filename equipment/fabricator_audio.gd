extends Node
## Samples the three independent local joints after the rig's physics tick.
const Axis = preload("res://equipment/fabricator_axis_audio.gd")
@onready var head: Node3D = $"../Gantry/Carriage/Head"
@onready var carriage: Node3D = $"../Gantry/Carriage"
@onready var mast: Node3D = $"../Gantry"
var axes: Array[Axis] = []
var _previous := Vector3.ZERO
var _silent := true

func _ready() -> void:
	var station := get_parent().get_parent()
	if Engine.is_editor_hint() or (station is Item and station.presentation_only):
		set_physics_process(false)
		return
	axes.assign([Axis.new(head, &"X"), Axis.new(mast, &"Y"), Axis.new(carriage, &"Z")])
	reset_measurement()

func joint_position() -> Vector3:
	return Vector3(head.position.x, mast.position.y, carriage.position.z)

func reset_measurement() -> void:
	_previous = joint_position()

func _physics_process(delta: float) -> void:
	var current := joint_position()
	var speed := (current - _previous).abs() / delta
	_previous = current
	if _silent and speed == Vector3.ZERO: return
	var weight := 1.0 - exp(-delta / Axis.SMOOTH_SECONDS)
	_silent = true
	for i in axes.size():
		axes[i].update(speed[i], weight)
		_silent = _silent and not axes[i].motor.playing and not axes[i].roll.playing
