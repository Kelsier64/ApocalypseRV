extends RefCounted
class_name PlayerSitting
## Resting in a chair: the body stays put, the head looks around, and stamina and SAN recover.

const LOOK_YAW := deg_to_rad(110.0)
const LOOK_PITCH := deg_to_rad(80.0)
## The seated torso, clear of the seat below and the backrest behind it.
const POSE_COLLISION := Transform3D(Basis.IDENTITY, Vector3(0, 0.95, -0.05))
## Farther than this, the player stands up beside the chair instead of where they came from.
const RETURN_REACH := 1.3
const CHEST := Vector3(0, 1.0, 0)
const NOTICE_SECONDS := 2.5

var chair: RestChair
var capsule := CapsuleShape3D.new()
var _active := false
var _entry_local := Vector3.INF
var _stand_requested := false
var _notice := 0.0

func _init() -> void:
	capsule.radius = 0.2
	capsule.height = 0.88

func active() -> bool:
	return _active

func begin(player: Node3D, target: RestChair) -> String:
	if player.is_gameplay_input_blocked() or player.get_player_mode() != player.PlayerMode.NORMAL or player.locomotion_state != player.LocomotionState.NORMAL:
		return "Chair unavailable"
	if player.inventory.is_holding_large_item(): return "Put down the large item to sit"
	if player.is_crawling() or player.is_crouching() or not player.is_on_floor(): return "Stand up to use the chair"
	var pose := _pose(target)
	if not PlayerSleep.volume_clear(player, capsule, pose * POSE_COLLISION): return "Clear the space above the chair"
	chair = target
	_entry_local = pose.affine_inverse() * player.global_position
	if not _exit(player, false).is_finite():
		chair = null
		return "Clear the space around the chair"
	chair.occupant = player
	_active = true
	_stand_requested = false
	_notice = 0.0
	player.consumables.cancel()
	player.weapon.cancel_actions()
	player.rv_support.clear()
	player.released_carrier_velocity = Vector3.ZERO
	player.velocity = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	player.global_transform = pose
	player.reset_physics_interpolation()
	player._apply_body_collision()
	player._advance_flashlight(0.0)
	player.sanity.refresh()
	return ""

func request_stand() -> void:
	_stand_requested = active()

func handle_input(player: Node3D, event: InputEvent) -> void:
	if player.is_gameplay_input_blocked(): return
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var turn: float = player.look_sensitivity()
		var tilt := -turn if bool(player.game_settings.get_setting(&"invert_y")) else turn
		var view: Camera3D = player.camera
		view.rotation = Vector3(clampf(view.rotation.x - event.relative.y * tilt, -LOOK_PITCH, LOOK_PITCH),
			clampf(view.rotation.y - event.relative.x * turn, -LOOK_YAW, LOOK_YAW), 0.0)
	elif event.is_action_pressed("interact") and not event.is_echo():
		request_stand()
		player.get_viewport().set_input_as_handled()

func advance(player: Node3D, delta: float) -> void:
	if not active(): return
	_notice = maxf(0.0, _notice - delta)
	if not is_instance_valid(chair) or not chair.can_operate():
		end(player)
		return
	if _stand_requested or player.is_crawling():
		_stand_requested = false
		var exit := _exit(player, false)
		if exit.is_finite():
			_leave(player, exit)
			return
		_notice = NOTICE_SECONDS
	player.global_transform = _pose(chair)

func hints() -> Dictionary:
	return {"E": "No room to stand" if _notice > 0.0 else "Stand up"}

func stamina_factor() -> float:
	return PlayerSanity.RATES.chair_stamina if active() else 1.0

## Gives the body back at once, for a grab, a lost chair or a world change. Death keeps it where it is.
func end(player: Node3D) -> void:
	if not active(): return
	if player.is_player_dead:
		_release(player)
		return
	var exit := _exit(player, true)
	if exit.is_finite():
		_leave(player, exit)
		return
	# The seat itself had room for a torso, so a crouch still fits there.
	player.crouching = true
	_leave(player, player.global_position)

func _leave(player: Node3D, position: Vector3) -> void:
	var pitch: float = player.camera.rotation.x
	var yaw := _view_yaw(player)
	_release(player)
	player.global_transform = Transform3D(Basis(Vector3.UP, yaw), position)
	player.camera.rotation = Vector3(pitch, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	# The press that stood up must not also use what the player now looks at.
	if player.interaction != null: player.interaction.cancel_input_gestures()
	player.reset_physics_interpolation()

func _release(player: Node3D) -> void:
	if is_instance_valid(chair) and chair.occupant == player: chair.occupant = null
	chair = null
	_active = false
	_stand_requested = false
	player._apply_body_collision()
	player.sanity.refresh()

func _pose(seat: RestChair) -> Transform3D:
	return seat.global_transform.orthonormalized()

func _view_yaw(player: Node3D) -> float:
	return player.camera.global_basis.get_euler().y

func _exit(player: Node3D, forced: bool) -> Vector3:
	var held := is_instance_valid(chair) and chair.is_inside_tree()
	var frame: Transform3D = _pose(chair) if held else player.global_transform
	var excluded: Array[RID] = [player.get_rid()]
	if held: excluded.append(chair.get_rid())
	var candidates: Array[Vector3] = []
	if _entry_local.length() <= RETURN_REACH: candidates.append(_entry_local)
	candidates.append_array([Vector3(0, 0, -0.8), Vector3(0.8, 0, -0.2), Vector3(-0.8, 0, -0.2), Vector3(0.8, 0, 0.05), Vector3(-0.8, 0, 0.05), Vector3(0.7, 0, -0.7), Vector3(-0.7, 0, -0.7), Vector3(0, 0, 0.9)])
	if forced:
		for reach: float in [1.2, 1.7]:
			for i in 8: candidates.append(Vector3(sin(i * TAU / 8.0), 0, -cos(i * TAU / 8.0)) * reach)
	var space := player.get_world_3d().direct_space_state
	for candidate in candidates:
		# A wall between the seat and the spot rules it out, even with clear floor behind it.
		var way := PhysicsRayQueryParameters3D.create(frame * CHEST, frame * (candidate + CHEST), player.collision_mask, excluded)
		way.hit_from_inside = false
		if not space.intersect_ray(way).is_empty(): continue
		var spot := PlayerSleep.find_exit(player, frame, [candidate], excluded, _view_yaw(player))
		if spot.is_finite(): return spot
	return Vector3.INF
