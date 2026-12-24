class_name RecoveryWinch
extends Item
## The housing's local -Z is the cable exit. Only the selected mounted item
## handles the hook and motor. Mud resistance belongs to the vehicle.
const REACH := 12.0
const STOP := 1.5
const RATE := 0.5
const POWER := 0.8
const MAX_FORCE := 24000.0
const HOLD := 0.3
const STIFFNESS := 32000.0
const BREAKOUT := 2.5
const DIG_TIME := 1.35

var rv: Chassis:
	get: return get_connected_rv() as Chassis
var anchor: CollisionShape3D
var carrier: CharacterBody3D
var length := 0.0
var tension := 0.0
## Set by the player each tick E is held at the winch; the motor consumes it.
var _operator: Node3D
## The vehicle whose brake the running motor holds off, null while stopped.
var _hauled: Chassis
var _notice := ""
var _notice_until := 0

func _on_service_stopped() -> void:
	release()

func busy() -> bool:
	return is_instance_valid(carrier) or length > 0.0

func can_pickup(player: Node3D) -> bool:
	return not busy() and super.can_pickup(player)

func linked() -> bool:
	return is_instance_valid(anchor) and anchor.is_inside_tree()

func reeling() -> bool:
	return is_instance_valid(_hauled)

func reel_in(player: Node3D) -> void:
	if linked(): _operator = player

func _stop_motor() -> void:
	if reeling(): _hauled.set_handbrake(true)
	_hauled = null
	tension = 0.0

func release(reason := "") -> void:
	_stop_motor()
	_operator = null
	anchor = null
	carrier = null
	length = 0.0
	$Line.hide()
	$Strap.hide()
	$Hook.position = Vector3(0, 0, -0.18)
	_message(reason)

func take(player: CharacterBody3D) -> void:
	if not can_operate(): return
	if linked() or carrier == player:
		release()
	elif rv.winch != null and rv.winch != self and rv.winch.busy():
		_message("Retract the other winch first")
	elif not rv.handbrake or rv.linear_velocity.length() > 0.3:
		_message("Park and set the handbrake first")
	elif not rv.has_usable_power():
		_message("Winch needs battery power")
	elif player.can_use_hands():
		rv.winch = self
		carrier = player
		_notice_until = 0

func _message(text: String) -> void:
	_notice = text
	_notice_until = Time.get_ticks_msec() + 2500

func driver_hint() -> String:
	if not _notice.is_empty() and Time.get_ticks_msec() < _notice_until: return _notice
	if linked(): return ("STUCK    " if rv.recovery.bogged else "") + "Winch attached    Reel in or retract at the winch"
	if rv.recovery.bogged: return "STUCK    Set brake and leave seat    Take hook from a mounted winch"
	if rv.recovery.dug > 0.3: return "Wheels digging in    Ease off the throttle"
	return ""

func foot_hint(target: Node) -> String:
	if not _notice.is_empty() and Time.get_ticks_msec() < _notice_until: return _notice
	if target == self:
		if not can_operate(): return "Winch offline    Mount on RV and enable it"
		if rv.winch != null and rv.winch != self and rv.winch.busy(): return "Retract the other winch first"
		return _readout() if linked() else ""
	if is_instance_valid(carrier): return "Hook a standing tree    %.1f / %.0f m    Return to winch to cancel" % [global_position.distance_to(carrier.global_position), REACH]
	if linked(): return _readout() if reeling() else "Winch attached    Return to the winch"
	return ""

func _readout() -> String:
	return "%s   %.1f m   %.1f kN" % [
		"STUCK" if rv.recovery.bogged else "WINCH", length, tension / 1000.0]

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
	var remaining := rv.recovery.remaining(rv)
	if recovery and distance < STOP + remaining + 0.5: return false
	if -global_basis.z.dot(offset.normalized()) < (0.8 if recovery else 0.3): return false
	var hit := _trace(end)
	return not hit.is_empty() and hit.collider == body and target_shape(body, hit.shape) == shape

func _trace(end: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(global_position, end, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	# The player can stand between the bumper and trunk while latching.
	if not hit.is_empty() and hit.collider is CharacterBody3D:
		ray.exclude = [get_rid(), hit.rid]
		hit = get_world_3d().direct_space_state.intersect_ray(ray)
	return hit

func attach(shape: CollisionShape3D) -> void:
	if not is_instance_valid(carrier): return
	if not _clear(shape, rv.recovery.bogged):
		_message("Face the hook toward a clear anchor within 12 m")
		return
	length = global_position.distance_to(_point(shape))
	anchor = shape
	carrier = null
	_notice_until = 0

func _find_anchor() -> CollisionShape3D:
	var query := PhysicsShapeQueryParameters3D.new()
	# Search out from the hook. A sphere centred on it would fill the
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

func run_motor(delta: float) -> void:
	var operated := is_instance_valid(_operator)
	_operator = null
	tension = 0.0
	if is_instance_valid(carrier):
		var end := carrier.global_position + Vector3.UP * 1.05
		if not carrier.can_use_hands() or carrier.seated_in != null or carrier.is_player_dead or not rv.handbrake or end.distance_to(global_position) > REACH + 0.5:
			release("Winch retracted")
		elif not _trace(end).is_empty():
			release("Winch retracted    Cable obstructed")
		else: _draw_line(end)
	elif length > 0:
		if not _clear(anchor):
			release("Winch released    Check clearance and anchor")
		else:
			var end := _point(anchor)
			_draw_line(end)
			_pull(delta, end - global_position, operated)
	elif $Line.visible: release()

func _pull(delta: float, offset: Vector3, operated: bool) -> void:
	if operated and rv.drive_blocked():
		_message("Secure the rear ramp first")
		operated = false
	if not operated or rv.freeze:
		_stop_motor()
		return
	if not reeling():
		# Take up slack left by driving; keep the stretch of a paused pull.
		length = clampf(length, offset.length() - MAX_FORCE / STIFFNESS, offset.length())
		_hauled = rv
		rv.set_handbrake(false)
	if not consume_rv_power(POWER * delta):
		release("Winch battery empty")
		return
	length = maxf(STOP, length - RATE * delta)
	var stretch := offset.length() - length
	if stretch <= 0: return
	var axis := offset.normalized()
	var speed := ClimbMath.point_velocity(rv, global_position).dot(axis)
	tension = clampf(stretch * STIFFNESS - speed * 16500.0, 0.0, MAX_FORCE)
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
