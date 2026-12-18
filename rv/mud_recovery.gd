extends RefCounted
## One rut and one resisting force per RV, regardless of how many winches
## are mounted. Only a deployed cable reserves the driver's controls.
var bogged := false
var dug := 0.0
var _rut := Vector3.ZERO
var _hold_point := Vector3.ZERO
var _lifeline: CollisionShape3D
var _rescue: RecoveryWinch
var _search_in := 0.0

func remaining(rv: Chassis) -> float:
	return RecoveryWinch.BREAKOUT - rv.global_position.distance_to(_rut) if bogged else RecoveryWinch.BREAKOUT

func _free_wheels() -> void:
	bogged = false
	dug = 0.0
	_lifeline = null
	_rescue = null

func _has_way_out(rv: Chassis) -> bool:
	if rv.winch.linked():
		_rescue = rv.winch
		_lifeline = _rescue.anchor
		return _rescue._clear(_lifeline, not bogged)
	if is_instance_valid(_rescue) and _rescue.can_operate() and _rescue.rv == rv and _rescue._clear(_lifeline, true):
		return true
	for item in rv.get_equipment():
		if not item is RecoveryWinch or not item.can_operate(): continue
		_lifeline = item._find_anchor()
		if _lifeline != null:
			_rescue = item
			return true
	return false

func step(rv: Chassis, delta: float) -> void:
	if not rv.winch.can_operate():
		if rv.winch.busy(): rv.winch.release()
		for item in rv.get_equipment():
			if item is RecoveryWinch and item.can_operate():
				rv.winch = item
				break
	if not rv.winch.can_operate() or not rv.has_usable_power() or rv.rollover_state() != Chassis.Rollover.UPRIGHT:
		if rv.winch.busy(): rv.winch.release("Winch unavailable")
		_free_wheels()
		return
	rv.winch.run_motor(delta)
	_search_in -= delta
	if not bogged:
		var digging := rv.is_player_driving and not rv.handbrake and rv.throttle_input > 0.62 and absf(rv.engine_force) > 0.0 and rv.linear_velocity.length() < 1.65 and rv.drivetrain.slip_speed > 1.0
		if not digging or rv.drivetrain.rear_drag < lerpf(rv.handling_profile.soil_response.y, rv.handling_profile.mud_response.y, 0.75):
			dug = maxf(0.0, dug - delta * 2.0)
			return
		dug += delta
		if dug < RecoveryWinch.DIG_TIME or _search_in > 0: return
		_search_in = 0.5
		if not rv.has_usable_power(15.0) or not _has_way_out(rv):
			_free_wheels()
			return
		bogged = true
		_rut = rv.global_position
		_hold_point = _rut
	if rv.global_position.distance_to(_rut) >= RecoveryWinch.BREAKOUT:
		_free_wheels()
		rv.winch._message("Wheels free")
		return
	if not rv.winch.linked() and not rv.has_usable_power(RecoveryWinch.POWER * (RecoveryWinch.BREAKOUT / RecoveryWinch.RATE + 1.0)):
		_free_wheels()
		return
	if not _has_way_out(rv):
		_free_wheels()
		return
	if rv.handbrake or rv.winch.tension > 0.0:
		_hold_point = rv.global_position
		return
	# Resist travel along the ground without freezing suspension or roll.
	var velocity := rv.linear_velocity.slide(rv.global_basis.y)
	var drift := (_hold_point - rv.global_position).slide(rv.global_basis.y)
	rv.apply_central_force(((drift * 4.0 - velocity) * rv.mass / delta).limit_length(RecoveryWinch.MAX_FORCE))
