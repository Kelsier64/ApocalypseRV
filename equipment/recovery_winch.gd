class_name RecoveryWinch
extends Item
## The housing's local -Z is the cable exit. Only the selected mounted item
## handles the hook and motor. It only pulls: whatever holds the vehicle, mud,
## a ditch or a slope, resists through the ordinary physics. Hooked to a RoadWreck
## it drags the wreck instead.
const REACH := 20.0
const STOP := 1.5
const RATE := 0.5
const POWER := 0.8
const MAX_FORCE := 24000.0
## The cable pays out this far past REACH before it slips out of the hand.
const SLIP := 3.0
## The motor runs on while its operator stays this close to the winch.
const LEASH := 8.0
## Seconds a cable may graze something before the motor stops.
const GRAZE := 0.5
## Closing slower than this, in m/s, reads as stalled.
const STALL := 0.05
const STIFFNESS := 32000.0
## A frame resting on the ground grips far harder than the cable can pull.
## Let it skid while the motor runs; it grips again once the motor stops.
const SKID_FRICTION := 0.5
## Bodies or single collision shapes in this group are fixed firmly enough to
## pull against. Standing trees and driven ground anchors qualify without it.
const ANCHORS := &"winch_anchor"
## Where the cable leaves the fairlead rollers. Visual only: reach, line of
## sight and pull are measured from the origin.
const EXIT := Vector3(0, -0.05, -0.19)
## Sizes of the hook and strap models: from the hook's eye to its bowl, round
## a trunk, and from the trunk's axis to where the shackle holds the bowl.
const HOOK_LENGTH := 0.152
const STRAP_RADIUS := 0.25
const STRAP_REACH := 0.388

var rv: Chassis:
	get: return get_connected_rv() as Chassis
var anchor: CollisionShape3D
## Where the hook holds, in the anchor's local space.
var _hook := Vector3.ZERO
var carrier: CharacterBody3D
var length := 0.0
var tension := 0.0
## Who started the motor, null while it is switched off.
var _operator: CharacterBody3D
## The vehicle whose brake the running motor holds off, null while stopped.
var _hauled: Chassis
var _grazed := 0.0
## Smoothed closing speed and the distance it was last measured from.
var _pace := 0.0
var _gap := 0.0
var _notice := ""
var _notice_until := 0

func _on_service_stopped() -> void:
	release()

## Runs the vehicle's selected winch, or hands over to another working one.
static func serve(vehicle: Chassis, delta: float) -> void:
	if not vehicle.winch.can_operate():
		if vehicle.winch.busy(): vehicle.winch.release()
		for item in vehicle.get_equipment():
			if item is RecoveryWinch and item.can_operate():
				vehicle.winch = item
				break
	if not vehicle.winch.can_operate() or vehicle.rollover_state() != Chassis.Rollover.UPRIGHT:
		if vehicle.winch.busy(): vehicle.winch.release("Winch unavailable")
		return
	vehicle.winch.run_motor(delta)

func busy() -> bool:
	return is_instance_valid(carrier) or length > 0.0

func can_pickup(player: Node3D) -> bool:
	return not busy() and super.can_pickup(player)

func linked() -> bool:
	return is_instance_valid(anchor) and anchor.is_inside_tree()

func reeling() -> bool:
	return is_instance_valid(_hauled)

## E at the winch with the hook attached.
func toggle_motor(player: CharacterBody3D) -> void:
	if not linked(): return
	if is_instance_valid(_operator):
		_halt()
		return
	_notice_until = 0
	_grazed = 0.0
	var fault := "Fully reeled in" if length <= STOP else _fault(anchor, _point(), REACH + SLIP)
	if fault.is_empty(): _operator = player
	else: _message(fault)

## Switches the motor off and leaves the hook on.
func _halt(reason := "") -> void:
	_operator = null
	_stop_motor()
	_message(reason)

func _stop_motor() -> void:
	if reeling():
		_hauled.set_handbrake(true)
		_hauled.physics_material_override = null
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
	$Hook.transform = Transform3D(Basis.IDENTITY, EXIT)
	_message(reason)

func take(player: CharacterBody3D) -> void:
	if not can_operate() or linked(): return
	if carrier == player:
		release()
	elif rv.winch != null and rv.winch != self and rv.winch.busy():
		_message("Retract the other winch first")
	elif rv.linear_velocity.length() > 0.3:
		_message("Stop the vehicle first")
	elif not rv.has_usable_power():
		_message("Winch needs battery power")
	elif player.can_use_hands():
		rv.set_handbrake(true)
		rv.winch = self
		carrier = player
		_notice_until = 0

func _message(text: String) -> void:
	_notice = text
	_notice_until = Time.get_ticks_msec() + 2500

func driver_hint() -> String:
	if _notified(): return _notice
	return "Hook still on    Retract at the winch" if linked() else ""

func _notified() -> bool:
	return not _notice.is_empty() and Time.get_ticks_msec() < _notice_until

## The winch line on foot. It names the key and says what will happen before the player presses it.
func foot_hint(target: Node, index := -1, aim := Vector3.ZERO, normal := Vector3.ZERO) -> String:
	if target == self: return _notice if _notified() else _panel()
	if is_instance_valid(carrier):
		if target is GroundAnchor and target.waiting(carrier): return "[Hold E] Drive in"
		# Open ground is under every glance, so it only answers when E is pressed.
		if takes_hook(target) and (target_shape(target, index) != null or normal.y < 0.7):
			var fault := aim_fault(target, index, aim)
			return fault if not fault.is_empty() else "[E] Hook on    %.1f m" % global_position.distance_to(hook_point(target_shape(target, index), aim))
		if _notified(): return _notice
		return "Hook in hand    %.1f / %.0f m" % [global_position.distance_to(carrier.global_position), REACH]
	if _notified(): return _notice
	if not linked(): return ""
	if reeling(): return _readout()
	return "Hooked    %.1f m    Reel in at the winch" % length

## What the keys do at the winch itself.
func _panel() -> String:
	if not can_operate(): return "Winch offline    Mount on RV and enable it"
	if rv.winch != null and rv.winch != self and rv.winch.busy(): return "Retract the other winch first"
	if is_instance_valid(carrier): return "[E] Put hook back"
	if not linked(): return "[E] Take hook"
	if is_instance_valid(_operator): return "[E] Stop    " + _readout()
	return "[E] Reel in    [Hold F] Retract    %.1f m" % length

func _readout() -> String:
	return ("Stalled    %.1f m" if _pace < STALL else "Reeling    %.1f m") % length

## Whether E offers the carried hook to a body. target_shape() decides if it holds.
static func takes_hook(body: Object) -> bool:
	return body is StaticBody3D or body is RoadWreck or (body is GroundAnchor and body.holds())

static func target_shape(body: Object, index: int) -> CollisionShape3D:
	if not takes_hook(body) or index < 0: return null
	if body is ForestTrunks and body.is_shrub: return null
	var shape := body.shape_owner_get_owner(body.shape_find_owner(index)) as CollisionShape3D
	if shape == null: return null
	return shape if body is ForestTrunks or body is GroundAnchor or body.is_in_group(ANCHORS) or shape.is_in_group(ANCHORS) else null

## The strap goes round a trunk at chest height and a ground anchor has a ring.
## Anything else is hooked where the player aimed.
static func hook_point(shape: CollisionShape3D, aim: Vector3) -> Vector3:
	var body := shape.get_parent()
	if body is ForestTrunks:
		return body.to_global(shape.get_meta("tree_point")) + Vector3.UP * 1.15
	if body is GroundAnchor: return body.to_global(GroundAnchor.EYE)
	return aim

func _point() -> Vector3:
	return anchor.to_global(_hook)

## Why the carried hook cannot go where the player aims, or nothing when it can.
func aim_fault(body: Object, index: int, aim: Vector3) -> String:
	var shape := target_shape(body, index)
	return "Won't hold" if shape == null else _fault(shape, hook_point(shape, aim))

static func _solid(shape: CollisionShape3D) -> bool:
	if not is_instance_valid(shape) or not shape.is_inside_tree() or shape.disabled or shape.is_queued_for_deletion(): return false
	var body := shape.get_parent()
	return not body.is_queued_for_deletion() and not (body is ForestTrunks and body.broken.has(shape))

func _clear(shape: CollisionShape3D, end: Vector3) -> bool:
	return _fault(shape, end).is_empty()

func _fault(shape: CollisionShape3D, end: Vector3, reach := REACH) -> String:
	if not _solid(shape): return "Won't hold"
	var body := shape.get_parent()
	var offset := end - global_position
	var distance := offset.length()
	if distance > reach: return "Too far    %.0f m" % ceilf(distance)
	if distance <= STOP: return "Too close"
	if -global_basis.z.dot(offset.normalized()) < 0.3: return "Bad angle"
	# The hook may sit right on a surface; reach just past it to hit.
	var hit := _trace(end + offset.normalized() * 0.1)
	# A dragged wreck turns, and the line may then touch another part of it.
	if hit.is_empty() or hit.collider != body or not (body is RoadWreck or target_shape(body, hit.shape) == shape): return "Cable blocked"
	return ""

func _trace(end: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(global_position, end, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	# The player can stand between the bumper and trunk while latching.
	if not hit.is_empty() and hit.collider is CharacterBody3D:
		ray.exclude = [get_rid(), hit.rid]
		hit = get_world_3d().direct_space_state.intersect_ray(ray)
	return hit

func attach(shape: CollisionShape3D, aim: Vector3) -> void:
	if not is_instance_valid(carrier): return
	var end := Vector3.ZERO if shape == null else hook_point(shape, aim)
	var fault := _fault(shape, end)
	if not fault.is_empty():
		_message(fault)
		return
	length = global_position.distance_to(end)
	anchor = shape
	_hook = shape.to_local(end)
	carrier = null
	_notice_until = 0

func run_motor(delta: float) -> void:
	tension = 0.0
	if is_instance_valid(carrier):
		var end := carrier.global_position + Vector3.UP * 1.05
		if not carrier.can_use_hands() or carrier.seated_in != null or carrier.is_player_dead or not rv.handbrake: release("Hook retracted")
		elif end.distance_to(global_position) > REACH + SLIP: release("Cable ran out    Hook retracted")
		else: _draw_line(end)
	elif length > 0:
		if not _solid(anchor): release("Hook came off")
		elif _point().distance_to(global_position) > REACH + SLIP: release("Cable ran out    Hook retracted")
		else:
			_draw_line(_point())
			_run(delta)
	elif $Line.visible: release()

## Whatever stops the motor leaves the hook on, so the player can fix it and press E again.
func _run(delta: float) -> void:
	if not is_instance_valid(_operator):
		_operator = null
		_stop_motor()
		return
	var fault := _fault(anchor, _point(), REACH + SLIP)
	_grazed = 0.0 if fault.is_empty() else _grazed + delta
	if length <= STOP: _halt("Fully reeled in")
	elif _operator.is_player_dead or _operator.seated_in != null or _operator.global_position.distance_to(global_position) > LEASH: _halt("Motor stopped    Stay near the winch")
	elif rv.drive_blocked(): _halt("Secure the rear ramp first")
	elif not rv.has_usable_power(): _halt("Battery empty")
	elif _grazed > GRAZE: _halt("Motor stopped    " + fault)
	elif rv.freeze: _stop_motor()
	else: _pull(delta, _point() - global_position)

func _pull(delta: float, offset: Vector3) -> void:
	# A wreck slides before a parked RV does, so the brake stays on and the wreck comes to the winch.
	var wreck := anchor.get_parent() as RoadWreck
	if wreck != null and wreck.freeze: wreck = null # Dug in: it holds like a rock.
	if not reeling():
		# Take up slack left by driving; keep the stretch of a paused pull.
		length = clampf(length, offset.length() - MAX_FORCE / STIFFNESS, offset.length())
		_hauled = rv
		_pace = RATE
		_gap = offset.length()
		if wreck == null:
			rv.set_handbrake(false)
			rv.physics_material_override = PhysicsMaterial.new()
			rv.physics_material_override.friction = SKID_FRICTION
	if not consume_rv_power(POWER * delta):
		_halt("Battery empty")
		return
	_pace = lerpf(_pace, (_gap - offset.length()) / delta, minf(delta * 2.0, 1.0))
	_gap = offset.length()
	# A line at full tension stalls the drum instead of storing up more pull.
	length = maxf(maxf(STOP, length - RATE * delta), offset.length() - MAX_FORCE / STIFFNESS)
	var stretch := offset.length() - length
	if stretch <= 0: return
	var axis := offset.normalized()
	var speed := ClimbMath.point_velocity(rv, global_position).dot(axis)
	if wreck != null: speed -= ClimbMath.point_velocity(wreck, _point()).dot(axis)
	tension = clampf(stretch * STIFFNESS - speed * 16500.0, 0.0, MAX_FORCE)
	rv.apply_force(axis * tension, global_position - rv.global_position)
	if wreck != null: wreck.pull(-axis * tension, _point())

## The cable runs from the fairlead to the hook's eye; the hook pulls in line.
func _draw_line(end: Vector3) -> void:
	var grip := end
	var tree := linked() and anchor.get_parent() is ForestTrunks
	$Strap.visible = tree
	if tree:
		# Trunks lean, so the loop centres on the bole at this height, not above its root.
		var bole := anchor.global_basis.y
		grip = anchor.global_position + bole * ((end.y - anchor.global_position.y) / bole.y)
		var back := (global_position - grip).slide(Vector3.UP).normalized()
		var fit: float = anchor.get_meta("trunk_radius", STRAP_RADIUS) / STRAP_RADIUS
		$Strap.global_transform = Transform3D(Basis.looking_at(back).scaled_local(Vector3(fit, 1, fit)), grip)
		grip += back * STRAP_REACH * fit
	var pull := to_local(grip) - EXIT
	var axis := pull.normalized()
	var span := maxf(pull.length() - HOOK_LENGTH, 0.01)
	$Hook.transform = Transform3D(Basis(Quaternion(Vector3.DOWN, axis)), EXIT + axis * span)
	var line: MeshInstance3D = $Line
	line.visible = true
	line.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)).scaled_local(Vector3(1, span, 1)), EXIT + axis * span * 0.5)
