@tool
extends Node3D
## Expanding mast sections and independent X/Z carriages (Y is Godot height).
const MAST = preload("res://assets/models/fabricator/fabricator_mast.glb")
const Path = preload("res://equipment/fabricator_path.gd")
const NOZZLE_DROP := 0.22 # Distance from the unscaled gantry origin to the nozzle tip.
var _sections: Array[Node3D] = []
var _collision_ready := false
const RETURN_SPEED := 0.45 # Metres per second; taller jobs take longer to retract.
@onready var _parked_height: float = $Gantry.position.y
const HORIZONTAL_RETURN_SPEED := 0.65
var _printing := false
@onready var gantry: Node3D = $Gantry
@onready var carriage: Node3D = $Gantry/Carriage
@onready var head: Node3D = $Gantry/Carriage/Head

func _ready() -> void:
	_apply_height(_parked_height)

func parked_tip() -> float:
	return _parked_height - NOZZLE_DROP * gantry.scale.y

func _physics_process(delta: float) -> void:
	if not _printing:
		var next := Vector2(head.position.x, carriage.position.z).move_toward(Path.PARK, HORIZONTAL_RETURN_SPEED * delta)
		head.position.x = next.x
		carriage.position.z = next.y
		if next.is_equal_approx(Path.PARK) and not is_equal_approx(gantry.position.y, _parked_height):
			_apply_height(move_toward(gantry.position.y, _parked_height, RETURN_SPEED * delta))

func set_print_pose(tip: Vector3, seeking: bool) -> void:
	_printing = true
	head.position.x = clampf(tip.x, -Path.PARK.x, Path.PARK.x)
	carriage.position.z = clampf(tip.z, -Path.PARK.y, Path.PARK.y)
	var beam_y := maxf(_parked_height, tip.y + NOZZLE_DROP * gantry.scale.y)
	if not is_equal_approx(beam_y, gantry.position.y): _apply_height(beam_y)
	if seeking and not Engine.is_editor_hint(): $AxisAudio.reset_measurement()

func park() -> void:
	_printing = false

func is_parked() -> bool:
	return not _printing and Vector2(head.position.x, carriage.position.z).is_equal_approx(Path.PARK) and is_equal_approx(gantry.position.y, _parked_height)

func _apply_height(beam_y: float) -> void:
	$Gantry.position.y = beam_y
	var length := beam_y - 0.50
	var count := maxi(1, ceili(length / 0.40))
	while _sections.size() < count * 2:
		var stage: Node3D = MAST.instantiate()
		$Masts.add_child(stage)
		_sections.append(stage)
	for index in _sections.size():
		var tier := index / 2
		var stage := _sections[index]
		stage.visible = tier < count
		if not stage.visible: continue
		stage.position = Vector3(-0.64 if index % 2 == 0 else 0.64, 0.50 + tier * 0.40, 0.58)
		stage.scale.y = minf(0.50, length - tier * 0.40 + 0.05) / 0.50
	# Each station owns its extending root shapes; previews own no physics.
	if Engine.is_editor_hint(): return
	for side in ["Left", "Right"]:
		var collider := get_parent().get_node_or_null("MastCollision" + side) as CollisionShape3D
		if collider == null: continue
		if not _collision_ready: collider.shape = collider.shape.duplicate()
		collider.position.y = (0.5 + beam_y) * 0.5
		(collider.shape as BoxShape3D).size.y = length
	_collision_ready = true
