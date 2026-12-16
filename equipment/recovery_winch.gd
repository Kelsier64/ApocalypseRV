class_name RecoveryWinch
extends Area3D
## Front-mounted electric winch. References are to individual live shape owners,
## never to a tile or a compound body's (mutable) shape index.
const REACH := 12.0
const STOP := 1.5
const RATE := 0.5
const POWER := 0.8
const MAX_FORCE := 24000.0
const HOLD := 0.3
const BREAKOUT := 2.5
const DIG_TIME := 1.35

var rv: Chassis
var anchor: CollisionShape3D
var carrier: CharacterBody3D
var length := 0.0
var tension := 0.0
var bogged := false
var _dug := 0.0
var _rut := Vector3.ZERO
var _hold_point := Vector3.ZERO
var _hold_time := -1.0
var _notice := ""
var _notice_time := 0.0
var _lifeline: CollisionShape3D
var _search_in := 0.0

func _ready() -> void:
	rv = get_parent() as Chassis
	rv.winch = self

func _exit_tree() -> void:
	if is_instance_valid(rv) and rv.winch == self: rv.winch = null
	release()
	bogged = false

func linked() -> bool:
	return is_instance_valid(anchor) and anchor.is_inside_tree()

func release(reason := "") -> void:
	anchor = null
	carrier = null
	_hold_time = -1.0
	tension = 0.0
	length = 0.0
	$Line.hide()
	$Strap.hide()
	$Hook.position = Vector3(0, 0, -0.18)
	_notice = reason
	_notice_time = 2.5

func take(player: CharacterBody3D) -> void:
	if linked() or carrier == player:
		release()
	elif not rv.handbrake or rv.linear_velocity.length() > 0.3:
		_message("Park and set the handbrake first")
	elif not rv.has_usable_power():
		_message("Winch needs battery power")
	elif player.can_use_hands():
		carrier = player
		_notice_time = 0

func _message(text: String) -> void:
	_notice = text
	_notice_time = 2.5

func driver_hint() -> String:
	if _notice_time > 0 and not _notice.is_empty(): return _notice
	if linked():
		var action := "Space  Release brake" if rv.handbrake else "Hold E  Reel in"
		return "%s   %.1f m   %.1f kN    %s    Tap E  Stand    F  Unhook" % [
			"STUCK" if bogged else "WINCH", length, tension / 1000.0, action]
	if bogged: return "STUCK    Set brake and leave seat    E  Take hook at left front bumper"
	if _dug > 0.3: return "Wheels digging in    Ease off the throttle"
	return ""

func foot_hint(target: Node) -> String:
	if _notice_time > 0 and not _notice.is_empty(): return _notice
	if target == self:
		return "E  Retract winch" if linked() or is_instance_valid(carrier) else "E  Take winch hook"
	if is_instance_valid(carrier): return "E  Hook a standing tree    %.1f / %.0f m    Return to winch to cancel" % [global_position.distance_to(carrier.global_position), REACH]
	if linked(): return "Winch attached    Return to the driver seat"
	return ""

# Called only by the occupied seat. The press used to sit down never starts the motor.
func driver_input(event: InputEvent, seat: Node) -> bool:
	if not linked(): return false
	if event.is_action_pressed("place_equipment"):
		release("Winch released")
		return true
	if event.is_action_pressed("interact"):
		_hold_time = 0.0
		return true
	if event.is_action_released("interact") and _hold_time >= 0:
		var tap := _hold_time < HOLD
		_hold_time = -1.0
		if tap: seat.exit_seat()
		return true
	return false

static func target_shape(body: Object, index: int) -> CollisionShape3D:
	if not body is StaticBody3D or index < 0: return null
	if body is ForestTrunks:
		if body.is_shrub: return null
	elif not body.is_in_group(&"winch_anchor"): return null
	return body.shape_owner_get_owner(body.shape_find_owner(index)) as CollisionShape3D

func _point(shape: CollisionShape3D) -> Vector3:
	var body := shape.get_parent()
	if body is ForestTrunks:
		return body.to_global(shape.get_meta("tree_point")) + Vector3.UP * 1.15
	return shape.global_position

func _clear(shape: CollisionShape3D, recovery := false) -> bool:
	if not is_instance_valid(shape) or not shape.is_inside_tree() or shape.disabled or shape.is_queued_for_deletion(): return false
	var body := shape.get_parent()
	if body.is_queued_for_deletion() or (body is ForestTrunks and body.broken.has(shape)): return false
	var end := _point(shape)
	var offset := end - global_position
	var distance := offset.length()
	if distance > REACH or distance <= STOP: return false
	var remaining := BREAKOUT - rv.global_position.distance_to(_rut) if bogged else BREAKOUT
	if recovery and distance < STOP + remaining + 0.5: return false
	if -rv.global_basis.z.dot(offset.normalized()) < (0.8 if recovery else 0.3): return false
	var ray := PhysicsRayQueryParameters3D.create(global_position, end, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	# The player can stand between the bumper and trunk while latching.
	if not hit.is_empty() and hit.collider is CharacterBody3D:
		ray.exclude = [hit.rid]
		hit = get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider == body and target_shape(body, hit.shape) == shape

func attach(shape: CollisionShape3D) -> void:
	if not is_instance_valid(carrier): return
	if not _clear(shape, bogged):
		_message("Need a clear line to a solid anchor ahead within 12 m")
		return
	length = global_position.distance_to(_point(shape))
	anchor = shape
	if bogged: _lifeline = shape
	carrier = null
	_notice_time = 0.0

func _find_anchor() -> CollisionShape3D:
	var query := PhysicsShapeQueryParameters3D.new()
	# Search ahead of the bumper. A sphere centred on it would fill the
	# result buffer with the RV's own compound colliders.
	var box := BoxShape3D.new()
	box.size = Vector3(REACH * 1.2, REACH * 1.2, REACH)
	query.shape = box
	query.transform = global_transform.translated_local(Vector3.FORWARD * REACH * 0.5)
	query.collision_mask = 1
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 64):
		var shape := target_shape(hit.collider, hit.shape)
		if _clear(shape, true): return shape
	return null

func _physics_process(delta: float) -> void:
	_notice_time -= delta
	tension = 0.0
	if not rv.has_usable_power() or rv.rollover_state() != Chassis.Rollover.UPRIGHT:
		if length > 0 or is_instance_valid(carrier): release("Winch unavailable")
		_free_wheels()
		return
	if is_instance_valid(carrier):
		var end := carrier.global_position + Vector3.UP * 1.05
		if not carrier.can_use_hands() or carrier.seated_in != null or carrier.is_player_dead or not rv.handbrake or end.distance_to(global_position) > REACH + 0.5:
			release("Winch retracted")
		else: _draw_line(end)
	elif length > 0:
		if not _clear(anchor):
			release("Winch released    Check clearance and anchor")
		else:
			var end := _point(anchor)
			_draw_line(end)
			_pull(delta, end - global_position)
	elif $Line.visible: release()
	_step_mud(delta)

func _pull(delta: float, offset: Vector3) -> void:
	if not rv.is_player_driving or rv.driver_controls_locked() or not Input.is_action_pressed("interact"):
		_hold_time = -1.0
	if _hold_time < 0: return
	_hold_time += delta
	if _hold_time < HOLD or rv.handbrake or rv.drive_blocked() or rv.freeze: return
	if not rv.consume_power(POWER * delta):
		release("Winch battery empty")
		return
	length = maxf(STOP, length - RATE * delta)
	var stretch := offset.length() - length
	if stretch <= 0: return
	var axis := offset.normalized()
	var speed := ClimbMath.point_velocity(rv, global_position).dot(axis)
	tension = clampf(stretch * 32000.0 - speed * 16500.0, 0.0, MAX_FORCE)
	rv.apply_force(axis * tension, global_position - rv.global_position)

func _draw_line(end: Vector3) -> void:
	var line: MeshInstance3D = $Line
	var local_end := to_local(end)
	line.visible = true
	line.position = local_end * 0.5
	line.basis = Basis(Quaternion(Vector3.UP, local_end.normalized()))
	line.scale.y = local_end.length()
	var tree := linked() and anchor.get_parent() is ForestTrunks
	$Strap.visible = tree
	if tree:
		$Strap.global_transform = Transform3D(Basis.IDENTITY, end)
	$Hook.position = local_end - local_end.normalized() * (0.37 if tree else 0.25)

func _free_wheels() -> void:
	bogged = false
	_dug = 0.0
	_lifeline = null

func _step_mud(delta: float) -> void:
	_search_in -= delta
	if not bogged:
		var digging := rv.is_player_driving and not rv.handbrake and rv.throttle_input > 0.62 and absf(rv.engine_force) > 0.0 and rv.linear_velocity.length() < 1.65 and rv.drivetrain.slip_speed > 1.0
		if not digging or rv.drivetrain.rear_drag < lerpf(rv.handling_profile.soil_response.y, rv.handling_profile.mud_response.y, 0.75):
			_dug = maxf(0.0, _dug - delta * 2.0)
			return
		_dug += delta
		if _dug < DIG_TIME or _search_in > 0: return
		_search_in = 0.5
		_lifeline = anchor if linked() else _find_anchor()
		if not _clear(_lifeline, true) or not rv.has_usable_power(15.0):
			_free_wheels()
			return
		bogged = true
		_rut = rv.global_position
		_hold_point = _rut
	if rv.global_position.distance_to(_rut) >= BREAKOUT:
		_free_wheels()
		_message("Wheels free")
		return
	if not linked() and not rv.has_usable_power(POWER * (BREAKOUT / RATE + 1.0)):
		_free_wheels()
		return
	if not _clear(_lifeline, not linked()):
		_lifeline = _find_anchor()
		if _lifeline == null:
			_free_wheels()
			return
	if rv.handbrake or tension > 0.0:
		_hold_point = rv.global_position
		return
	# Resist travel along the ground without freezing suspension or roll.
	var velocity := rv.linear_velocity.slide(rv.global_basis.y)
	var drift := (_hold_point - rv.global_position).slide(rv.global_basis.y)
	rv.apply_central_force(((drift * 4.0 - velocity) * rv.mass / delta).limit_length(MAX_FORCE))
