extends Node3D
class_name ShelterGarageGate
## The two physical leaves slide in physics time; an occupied sweep reopens them.
signal opened
signal closed
signal obstructed
const TRAVEL := 3.6
const DURATION := 2.4
const DRIVE_AT := Vector3(0, 4.7, 0)
# StartRun loads this script before a clean editor import has scanned WAVs.
const RELEASE := "res://assets/audio/events/actions/gate_release.tres"
const STOP := "res://assets/audio/events/actions/gate_stop.tres"
var _drive: SoundLoop
var _direction := 0.0
var progress := 0.0
var target := 0.0
var left: AnimatableBody3D
var right: AnimatableBody3D
var left_closed := Vector3(-1.75, 2.5, 0)
var right_closed := Vector3(1.75, 2.5, 0)
var _replica := false
var _synced := false
var _received_progress := 0.0

func configure() -> void:
	_replica = Coop.guest()
	left = get_node("LeftLeaf")
	right = get_node("RightLeaf")
	left.sync_to_physics = false
	right.sync_to_physics = false
	set_physics_process(true)

func snap(open: bool) -> void:
	# Restoring a stable checkpoint or streamed chunk is silent.
	_direction = 0.0
	if _drive != null: _drive.stop()
	progress = 1.0 if open else 0.0
	target = progress
	_apply_pose()

func move_to(open: bool) -> void:
	target = 1.0 if open else 0.0

func stable() -> bool:
	return is_equal_approx(progress, target)

func is_open() -> bool:
	return progress >= 0.999 and target == 1.0

func sweep_occupied() -> bool:
	if not is_inside_tree(): return false
	var shape := BoxShape3D.new()
	# Cover each leaf's full travel, excluding floor/lintel boundary contact.
	shape.size = Vector3(3.5 + TRAVEL, 4.84, 0.7)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 3
	query.exclude = [left.get_rid(), right.get_rid()]
	for side in [-1.0, 1.0]:
		query.transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(side * (1.75 + TRAVEL * 0.5), 2.5, 0))
		for hit in get_world_3d().direct_space_state.intersect_shape(query, 64):
			var body: Node = hit.collider
			if body is CharacterBody3D or body is RigidBody3D:
				return true
	return false

func _physics_process(delta: float) -> void:
	if _replica:
		_follow_host(delta)
		return
	if not is_instance_valid(left) or stable(): return
	if target < progress and sweep_occupied():
		target = 1.0
		obstructed.emit()
	if not stable(): _drive_leaves(signf(target - progress))
	progress = move_toward(progress, target, delta / DURATION)
	_apply_pose()
	if stable():
		if _direction != 0.0:
			_drive.stop()
			_direction = 0.0
			_play_cue(STOP)
		progress = target
		_apply_pose()
		if target == 1.0: opened.emit()
		else: closed.emit()

func follow(host_progress: float, host_target: float) -> void:
	_received_progress = host_progress
	target = host_target
	if not _synced:
		progress = host_progress
		_synced = true
		_apply_pose()

func _follow_host(delta: float) -> void:
	if not _synced: return
	if not stable():
		var direction := signf(target - progress)
		var speed := clampf(1.0 + (_received_progress - progress) * direction * 3.0, 0.75, 1.5)
		progress = move_toward(progress, target, speed * delta / DURATION)
		_drive_leaves(direction, false)
		_apply_pose()
	elif _direction != 0.0:
		_drive.stop()
		_direction = 0.0

func _drive_leaves(direction: float, release := true) -> void:
	if _drive == null:
		_drive = SoundLoop.new()
		_drive.stream = load("res://assets/audio/actions/gate_drive.wav")
		_drive.bus = &"Exterior"
		_drive.position = DRIVE_AT
		_drive.base_db = -11.0
		preload("res://assets/audio/attenuation/vehicle.tres").apply(_drive)
		add_child(_drive)
	if _direction != direction:
		if release: _play_cue(RELEASE)
		_direction = direction
	var speed := smoothstep(0.0, .09, minf(progress, 1.0 - progress))
	_drive.set_level(lerpf(.25, 1.0, speed), (.91 if direction < 0 else 1.0) * lerpf(.8, 1.0, speed))

func _play_cue(path: String) -> void:
	var host := Coop.hosting()
	get_node("/root/Sfx").play(load(path), self, DRIVE_AT, 0.0, host)
	if host: Coop.tell(Coop.session.world.get_node("StartRun"), &"show_gate_cue", [path])

func _apply_pose() -> void:
	if not is_instance_valid(left): return
	left.position = left_closed + Vector3.LEFT * TRAVEL * progress
	right.position = right_closed + Vector3.RIGHT * TRAVEL * progress
