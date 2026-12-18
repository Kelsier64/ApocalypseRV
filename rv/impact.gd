class_name RVImpact
extends RefCounted
## Resolves chassis contacts and samples wheel suspension across the physics step.

var _impact_velocity := Vector3.ZERO
var _impact_angular_velocity := Vector3.ZERO
var _vehicle_impacts := VehicleImpact.new()
var _crash_damage := RVCrashDamage.new()
var hull_scrape_speed := 0.0
var _impact_age := 0.0
var _impact_position := Vector3.INF
var _suspension_before := Vector3.ZERO
var _suspension_angular_before := Vector3.ZERO
var _suspension_pending := false
var _airborne := false
var _was_impact_frozen := false
var _monster_impacts: Dictionary = {}
var _monster_impact_times: Dictionary = {}
var _monster_explosion_impacts: Dictionary = {}

func setup(vehicle: Chassis) -> void:
	vehicle.contact_monitor = true
	vehicle.max_contacts_reported = maxi(vehicle.max_contacts_reported, 128)
	vehicle.collision_mask |= TreeImpact.SHRUB_LAYER

func vehicle_impact_point_velocity(vehicle: Chassis, point: Vector3) -> Vector3:
	if _impact_age <= 0.0: return ClimbMath.point_velocity(vehicle, point)
	var centre := ClimbMath.mass_center(vehicle)
	return _impact_velocity + _impact_angular_velocity.cross(point - centre)

func suspension_incoming_velocity(vehicle: Chassis, point: Vector3) -> Vector3:
	# VehicleBody3D uses the chassis origin to measure damper velocity.
	return _suspension_before + _suspension_angular_before.cross(point - vehicle.global_position)

func set_incoming_linear_velocity(velocity: Vector3) -> void:
	_impact_velocity = velocity

func queue_monster_impact(vehicle: Chassis, monster: Node3D, normal: Vector3, point: Vector3, approach: float, charges_damage: bool = true) -> void:
	if not is_instance_valid(monster) or not normal.is_finite() or not point.is_finite() or not is_finite(approach): return
	if approach <= 0.1 or normal.is_zero_approx(): return
	var id := monster.get_instance_id()
	if _vehicle_impacts.clock - _monster_impact_times.get(id, -10.0) < 1.0: return
	_monster_impacts[id] = weakref(monster)
	_monster_impact_times[id] = _vehicle_impacts.clock
	if not charges_damage:
		_monster_explosion_impacts[id] = true
		# Yielding barrels still make contact before the separate blast resolves.
		vehicle._present_collision(normal.normalized(), approach * 0.35, point)

func _settle_vehicle_impact(vehicle: Chassis, kind: String, loss: float, key: String = "", incoming_limit: float = INF, slot: String = "", wheel: int = -1, direction := Vector3.ZERO, point := Vector3.INF) -> void:
	if _impact_age < 0.75: return
	var paid := VehicleImpact.damage(loss, kind)
	var effective_loss := loss
	if not key.is_empty():
		var result: Dictionary
		if kind == "ground" and vehicle.handling_profile.tire_strike_speed > 0.0:
			result = _vehicle_impacts.record_ground_peak(minf(loss, incoming_limit))
		else:
			result = _vehicle_impacts.record(key, loss, kind, incoming_limit)
		if result.is_empty(): return
		paid = result.damage
		effective_loss = result.loss
	if paid <= 0.0: return
	RVCrashDamage.apply(vehicle, paid, slot, wheel)
	vehicle._present_collision(direction, minf(effective_loss, loss), point)
	vehicle.vehicle_impact.emit(kind, effective_loss, paid)

func begin_step(delta: float) -> void:
	_vehicle_impacts.advance(delta)

func resolve_contacts(vehicle: Chassis, state: PhysicsDirectBodyState3D) -> void:
	if _impact_position.is_finite() and state.transform.origin.distance_to(_impact_position) > maxf(10.0, _impact_velocity.length() * state.step * 4.0):
		_vehicle_impacts.reset()
		_crash_damage.reset()
		_impact_age = 0.0
		_airborne = false
		_impact_velocity = state.linear_velocity
		_impact_angular_velocity = state.angular_velocity
	_impact_position = state.transform.origin
	_impact_age += state.step
	for id in _monster_impact_times.keys():
		if _vehicle_impacts.clock - _monster_impact_times[id] > 2.0: _monster_impact_times.erase(id)
	var pass_through := false
	var new_trunks := {}
	var solid_normals: Array[Vector3] = []
	var contacts: Array[Dictionary] = []
	for contact in range(state.get_contact_count()):
		var collider := state.get_contact_collider_object(contact) as Node
		if collider == null: continue
		var normal := state.get_contact_local_normal(contact)
		var offset := state.get_contact_local_position(contact) - state.transform.origin - state.center_of_mass
		# Keep the incoming speed: the contact solver may already have stopped us.
		var incoming := _impact_velocity + _impact_angular_velocity.cross(offset)
		var current := state.get_contact_local_velocity_at_position(contact)
		var velocity := incoming if incoming.dot(normal) < current.dot(normal) else current
		var shape_index := state.get_contact_collider_shape(contact)
		var target := TreeImpact.target_for(collider)
		var hit := TreeImpact.hit(vehicle, collider, shape_index, velocity, normal)
		if hit: new_trunks["%d:%d" % [collider.get_instance_id(), shape_index]] = TreeImpact.retained_for(target)
		if collider is Monster or collider is OilBarrel:
			collider.receive_vehicle_body_contact(vehicle, -normal, state.get_contact_local_position(contact))
		var owner := RVHullCollision.shape_node(vehicle, state.get_contact_local_shape(contact))
		var slot: String = owner.get_meta(&"rv_hull_slot", "") if owner else ""
		var wheel: int = owner.get_meta(&"rv_wheel_slot", -1) if owner else -1
		contacts.append({"collider": collider, "normal": normal, "target": target, "shape": shape_index, "slot": slot, "wheel": wheel, "hit": hit, "offset": offset, "incoming": incoming})
	# One trunk can report a glancing contact before its frontal hit. Classify
	# blocking normals only after every shape has had a chance to break.
	for contact in contacts:
		var collider: Node = contact.collider
		var normal: Vector3 = contact.normal
		if contact.hit or (contact.target != null and contact.target.vehicle_tree_is_broken(contact.shape)):
			pass_through = true
		elif collider is Monster:
			if collider.vehicle_impact_cooldown > 0.0 and absf(normal.y) < 0.65 and _impact_velocity.slide(Vector3.UP).dot(normal) < -0.1:
				pass_through = true
		elif collider is OilBarrel and collider._explosion_queued:
			pass_through = true
		elif absf(normal.y) < 0.65 and not (collider is RigidBody3D and collider.get_parent() is TreeFall):
			solid_normals.append(normal)
	# The solver has already applied a hard trunk collision. Restore only lost
	# horizontal motion after a trunk yields, retaining a 15% cost per new tree.
	# Other walls/rocks and incomplete contact reports still block the vehicle.
	var incoming_horizontal := _impact_velocity.slide(Vector3.UP)
	var incoming_speed := incoming_horizontal.length()
	var new_monsters := 0
	var charged_monsters := 0
	for id in _monster_impacts:
		var pending: WeakRef = _monster_impacts[id]
		if is_instance_valid(pending.get_ref()) or _monster_explosion_impacts.has(id):
			new_monsters += 1
			if not _monster_explosion_impacts.has(id): charged_monsters += 1
	if new_monsters > 0: pass_through = true
	_monster_impacts.clear()
	_monster_explosion_impacts.clear()
	var yielding_blocked := false
	# Every yielding obstacle keeps its own share of speed: a trunk costs 15%, a fence post far less.
	var trunks_retained := 1.0
	var nominal_trunk_loss_fraction := 0.0
	for retained: float in new_trunks.values():
		trunks_retained *= retained
		nominal_trunk_loss_fraction += 1.0 - retained
	if pass_through and state.get_contact_count() < vehicle.max_contacts_reported and incoming_speed > 0.1:
		var direction := incoming_horizontal.normalized()
		var desired := incoming_speed * trunks_retained * pow(VehicleImpact.MONSTER_SPEED_RETAINED, new_monsters)
		var correction := direction * (desired - state.linear_velocity.dot(direction))
		yielding_blocked = solid_normals.any(func(normal: Vector3) -> bool: return correction.dot(normal) < -0.05)
		if not yielding_blocked:
			# A probe may notify us before rigid contact; still apply its small
			# impact loss once, while restoring a solver's artificial hard stop.
			if new_monsters > 0 or correction.dot(direction) > 0.0: state.linear_velocity += correction
	elif pass_through:
		yielding_blocked = true
	if not yielding_blocked and incoming_speed > 0.1:
		var direction := incoming_horizontal.normalized()
		var remaining_loss := maxf(0.0, incoming_speed - state.linear_velocity.dot(direction))
		var expected_loss := incoming_speed * (1.0 - trunks_retained * pow(VehicleImpact.MONSTER_SPEED_RETAINED, new_monsters))
		var scale_loss := minf(1.0, remaining_loss / expected_loss) if expected_loss > 0.0 else 0.0
		if nominal_trunk_loss_fraction > 0.0:
			var trunk_loss := incoming_speed * (1.0 - trunks_retained) * scale_loss
			# Every nominal loss uses the same incoming speed, which cancels in the ratio.
			for retained: float in new_trunks.values():
				var share := (1.0 - retained) / nominal_trunk_loss_fraction
				_settle_vehicle_impact(vehicle, "tree", trunk_loss * share, "", INF, "", -1, direction)
		var speed := incoming_speed * trunks_retained
		for i in range(charged_monsters):
			_settle_vehicle_impact(vehicle, "monster", speed * (1.0 - VehicleImpact.MONSTER_SPEED_RETAINED) * scale_loss, "", INF, "", -1, direction)
			speed *= VehicleImpact.MONSTER_SPEED_RETAINED
	# Use only true collision normals, after all soft-obstacle restoration.
	# Brake/steering losses tangent to the ground are not impact damage.
	var losses: Dictionary = {}
	var crash_loss := 0.0
	var scrapes: Dictionary = {}
	var overturned := state.transform.basis.y.dot(Vector3.UP) <= vehicle.handling_profile.rollover_side_up_dot
	for contact in contacts:
		var collider: Node = contact.collider
		if collider is Monster: continue
		if collider is OilBarrel and collider._explosion_queued: continue
		if contact.target != null and contact.target.vehicle_tree_is_broken(contact.shape): continue
		if vehicle.is_ancestor_of(collider) or (collider is Item and collider.get_connected_rv() == vehicle): continue
		var normal: Vector3 = contact.normal.normalized()
		var closing: float = -contact.incoming.dot(normal)
		var point: Vector3 = state.transform.origin + state.center_of_mass + contact.offset
		if contact.wheel >= 0 and absf(normal.dot(state.transform.basis.x)) > 0.55 and closing >= vehicle.handling_profile.tire_side_impact_min_speed:
			var wheel_damage := closing ** 2 * vehicle.handling_profile.tire_side_impact_damage_scale
			if _impact_age >= 0.75:
				var wheel_key := "wheel:%d:%d" % [collider.get_instance_id(), contact.wheel]
				var result := _vehicle_impacts.record(wheel_key, closing, "body", closing)
				if not result.is_empty():
					vehicle.damage_tire(contact.wheel, minf(wheel_damage, result.damage))
					vehicle._present_collision(-normal, closing, point)
			crash_loss = maxf(crash_loss, closing)
			continue
		var ground := normal.y > 0.5
		# Sidewall guards are not chassis rails. The wheel probe owns vertical hits.
		if ground and contact.wheel >= 0 and vehicle.handling_profile.tire_strike_speed > 0.0: continue
		var key := "ground" if ground else "body:%d" % collider.get_instance_id()
		if not ground: _vehicle_impacts.touch(key)
		if overturned and ground and not contact.slot.is_empty():
			var speed: float = contact.incoming.slide(normal).length()
			scrapes[contact.slot] = maxf(scrapes.get(contact.slot, 0.0), speed)
		if closing < (1.5 if ground else 0.75): continue
		var after := state.linear_velocity + state.angular_velocity.cross(contact.offset)
		var loss: float = maxf(0.0, (after - contact.incoming).dot(normal))
		if ground:
			# Load transfer pitches the chassis during acceleration/braking. A
			# flat-floor contact needs real downward translation, not that pitch.
			if contact.slot.is_empty() and normal.y > 0.98 and -_impact_velocity.dot(normal) < 1.5: continue
			loss = maxf(0.0, loss + state.total_gravity.dot(normal) * state.step)
		if ground and loss < 0.15: continue
		crash_loss = maxf(crash_loss, loss)
		var incoming_limit := maxf(0.0, -_impact_velocity.dot(normal)) if ground and contact.slot.is_empty() else closing
		if not losses.has(key) or losses[key].loss < loss:
			losses[key] = {"loss": loss, "kind": "ground" if ground else "body", "limit": incoming_limit, "slot": contact.slot, "direction": -normal, "point": point}
	for key: String in losses:
		var hit: Dictionary = losses[key]
		_settle_vehicle_impact(vehicle, hit.kind, hit.loss, key, hit.limit, hit.slot, -1, hit.direction, hit.point)
	if _impact_age >= 0.75:
		_crash_damage.sample(vehicle, _vehicle_impacts.clock, state, _impact_velocity, _impact_angular_velocity, crash_loss)
	hull_scrape_speed = 0.0
	for slot: String in scrapes:
		var speed: float = scrapes[slot]
		hull_scrape_speed = maxf(speed, hull_scrape_speed)
		var amount := maxf(0.0, speed - vehicle.handling_profile.shell_scrape_min_speed) * vehicle.handling_profile.shell_scrape_damage_per_meter * state.step
		if amount > 0.0: RVCrashDamage.apply(vehicle, amount, slot, -1)
	_impact_velocity = state.linear_velocity
	_impact_angular_velocity = state.angular_velocity
	_suspension_before = state.linear_velocity
	_suspension_angular_before = state.angular_velocity
	_suspension_pending = true

func sample_suspension(vehicle: Chassis) -> void:
	if vehicle.freeze != _was_impact_frozen:
		_was_impact_frozen = vehicle.freeze
		_impact_age = 0.0
		_vehicle_impacts.reset()
		_crash_damage.reset()
		_suspension_pending = false
		_airborne = false
	if vehicle.freeze or not _suspension_pending: return
	_suspension_pending = false
	var state := PhysicsServer3D.body_get_direct_state(vehicle.get_rid())
	if state == null: return
	var loss := 0.0
	var incoming_limit := 0.0
	var contact_wheel := -1
	var profile := vehicle.handling_profile
	var strike := 0.0
	var grounded := false
	var direction := Vector3.ZERO
	var point := Vector3.INF
	for index in vehicle.installed_wheels.size():
		var wheel: VehicleWheel3D = vehicle.installed_wheels[index]
		if wheel == null or not wheel.is_in_contact(): continue
		var normal := wheel.get_contact_normal().normalized()
		if normal.y < 0.5: continue
		grounded = true
		var offset := wheel.get_contact_point() - state.transform.origin - state.center_of_mass
		var before := _suspension_before + _suspension_angular_before.cross(offset)
		var closing := -before.dot(normal)
		var inward := -_suspension_before.dot(normal)
		var after := state.linear_velocity + state.angular_velocity.cross(offset)
		var shock := (after - before).dot(normal) + state.total_gravity.dot(normal) * state.step
		if profile.tire_strike_speed > 0.0:
			# A short, sharp rut can compress just one tyre without a large
			# change in centre-of-mass speed. Require a real upward impulse
			# above static support, and reject pitch without inward travel.
			if closing < profile.tire_strike_speed or inward < 1.0 or shock < 2.5 * state.step: continue
			var landing := _airborne and minf(inward, -_suspension_before.y) >= profile.hard_landing_speed
			var speed := inward if landing else closing
			if speed > strike:
				strike = speed
				contact_wheel = -1 if landing else index
				direction = -normal
				point = wheel.get_contact_point()
			loss = maxf(loss, shock)
			continue
		if closing < 1.5 or (normal.y > 0.98 and inward < 1.5): continue
		if shock > loss:
			loss = shock
			contact_wheel = index
			direction = -normal
			point = wheel.get_contact_point()
		incoming_limit = maxf(incoming_limit, inward)
	_airborne = not grounded
	if strike > 0.0:
		_settle_vehicle_impact(vehicle, "ground", strike, "ground", strike, "", contact_wheel, direction, point)
	elif loss >= 0.15:
		_settle_vehicle_impact(vehicle, "ground", loss, "ground", incoming_limit, "", contact_wheel, direction, point)
	if loss >= 0.15 and _impact_age >= 0.75:
		_crash_damage.sample(vehicle, _vehicle_impacts.clock, state, _suspension_before, _suspension_angular_before, loss)
	# Incoming velocity for the next solver callback must include suspension
	# and wheel traction impulses applied after _integrate_forces.
	_impact_velocity = state.linear_velocity
	_impact_angular_velocity = state.angular_velocity
