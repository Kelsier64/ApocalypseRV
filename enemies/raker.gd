extends Monster
class_name Raker
## Telegraphed player grabs and structure strikes using shared RV locomotion.
signal attack_started(clip: String, duration: float)
signal reaction_started
signal death_started
## It has just seen a player and unfolds to stare before it charges.
signal alert_started
const BunkerBehavior := preload("res://enemies/raker_bunker_behavior.gd")

const STANDING_HEIGHT := 2.616
const CROUCH_HEIGHT := 1.85
const FOOT_OFFSET := 0.25
const SWEEP_CONTACT := 0.72
const FOOT_PURSUIT_SPEED := 6.4
const PURSUIT_ACCELERATION := 6.0
## It bears down on a standing target at no less than this, in m/s.
const CLOSING_SPEED := 4.6
## Length of the alert clip, authored in art_source/raker_motion_v024.
const ALERT_SECONDS := 0.6
## Spent inside the existing sight memory window, after reaching the last sighting.
const SNIFF_PAUSE_SECONDS := 0.8
## Off-heading range over which it brakes from full pace to turning in place.
const TURN_BRAKE_START := deg_to_rad(30.0)
const TURN_BRAKE_FULL := deg_to_rad(110.0)
## A second stall within this time, in seconds, falls back to the shared hop.
const STALL_WINDOW := 4.0
enum PursuitGait { STALK, RUN, VEHICLE_SPRINT }
@export var vehicle_sprint_margin := 1.2
@export var vehicle_sprint_cap := 18.0
@export var vehicle_sprint_acceleration := 10.0
## Relative closing speed along the contact normal, in m/s.
@export var vehicle_knockdown_min_approach_speed := 9.0
@export var ground_turn_rate := 4.2 # radians / second
var steering_delta := 1.0 / 60.0
var reversal_side := 0.0
var pursuit_gait := PursuitGait.STALK
var vehicle_sprint_speed := 0.0
var crouched := false
var strike_elapsed := -1.0
var strike_contact := SWEEP_CONTACT
var strike_duration := 1.2
var strike_target: Dictionary = {}
var strike_direction := Vector3.FORWARD
var strike_resolved := false
var strike_clip := ""
var next_left := true
var reaction_remaining := 0.0
var death_remaining := 18.0
var corpse_prop: Item
var grab: Node
var ragdoll: Node
var impact_stagger_remaining := 0.0
var bunker_behavior: BunkerBehavior
var alert_remaining := 0.0
## Pace on foot after a player. A staged chase may change it.
var pursuit_speed := FOOT_PURSUIT_SPEED
var path_follow := preload("res://enemies/raker_path_follow.gd").new()
var stall_window_remaining := 0.0

func _ready() -> void:
	super._ready()
	grab = preload("res://enemies/raker_grab.gd").new()
	add_child(grab)
	ragdoll = preload("res://enemies/raker_ragdoll.gd").new()
	add_child(ragdoll)
	var audio := preload("res://enemies/raker_audio.gd").new()
	audio.name = "Audio"
	add_child(audio)
	stagger_amount = 0.0
	body_collision_shape.shape = body_collision_shape.shape.duplicate()
	$HitBox/HitBoxShape.shape = $HitBox/HitBoxShape.shape.duplicate()
	nav_agent.height = STANDING_HEIGHT

func _physics_process(delta: float) -> void:
	if is_dead and is_instance_valid(corpse_prop) and corpse_prop.is_queued_for_deletion():
		queue_free()
		return
	# Re-entered only by actual ground chase; attacks, climbing and loss of
	# target cannot leave the sprint animation latched on.
	pursuit_gait = PursuitGait.STALK
	if ragdoll.is_busy():
		vehicle_impact_cooldown = maxf(0.0, vehicle_impact_cooldown - delta)
		ragdoll.tick(delta)
		if is_dead:
			death_remaining -= delta
			if death_remaining <= 0: queue_free()
		return
	if is_dead:
		return
	if bunker_behavior != null:
		bunker_behavior.check_wake(self)
		if bunker_behavior.dormant: return
	if impact_stagger_remaining > 0.0:
		impact_stagger_remaining -= delta
		vehicle_impact_cooldown = maxf(0.0, vehicle_impact_cooldown - delta)
		velocity.y -= gravity * delta
		move_and_slide()
		return
	reaction_remaining = maxf(0, reaction_remaining - delta)
	alert_remaining = maxf(0.0, alert_remaining - delta)
	stall_window_remaining = maxf(0.0, stall_window_remaining - delta)
	if not grab.busy(): _update_posture()
	grab.tick(delta)
	_tick_strike(delta)
	var was_wandering := ai_state == State.WANDER
	super._physics_process(delta)
	if was_wandering and ai_state == State.CHASE and is_foot_pursuit(_get_current_combat_target_node()):
		stand_off()
	elif ai_state != State.CHASE:
		alert_remaining = 0.0
	if bunker_behavior != null:
		if ai_state != State.WANDER: bunker_behavior.leave_idle()
		bunker_behavior.sound_run(self, delta)
	if ai_state != State.CHASE or locomotion_state != LocomotionState.NORMAL:
		pursuit_gait = PursuitGait.STALK
	if pursuit_gait != PursuitGait.VEHICLE_SPRINT:
		vehicle_sprint_speed = 0.0
	# All visible sway belongs to the authored bones.
	_body_mesh.rotation = Vector3.ZERO

## Stops, coils and stares at the player it is chasing, then charges.
func stand_off() -> void:
	alert_remaining = ALERT_SECONDS
	alert_started.emit()

func _process_wander(delta: float) -> bool:
	steering_delta = delta
	if grab.busy() or strike_elapsed >= 0 or reaction_remaining > 0:
		velocity.x = 0
		velocity.z = 0
		return false
	if bunker_behavior != null: return bunker_behavior.move_idle(self, delta)
	return super._process_wander(delta)

func configure_bunker_behavior(inside: Node3D, home: int, neighbor: int, dormant: bool) -> void:
	bunker_behavior = BunkerBehavior.new(inside, home, neighbor, dormant)
	inside.noise.heard.connect(_hear_indoor_noise)

func _hear_indoor_noise(at: Vector3, loudness: float) -> void:
	bunker_behavior.hear(self, at, loudness)

func searching_nearby() -> bool:
	return requires_sight and ai_state == State.CHASE and current_combat_target.is_empty() and _sight_search_remaining >= 0.0

func _process_chase(delta: float, destination: Vector3) -> bool:
	steering_delta = delta
	if grab.busy() or strike_elapsed >= 0 or reaction_remaining > 0:
		_apply_grab_approach()
		return false
	if alert_remaining > 0.0:
		_turn_in_place(destination, delta)
		return false
	if searching_nearby() and sight_memory_time - _sight_search_remaining <= SNIFF_PAUSE_SECONDS:
		velocity.x = 0.0
		velocity.z = 0.0
		return false
	var configured_speed := move_speed
	var desired_speed := _chase_speed(_get_current_combat_target_node(), destination)
	move_speed = move_toward(Vector2(velocity.x, velocity.z).length(), desired_speed, delta * PURSUIT_ACCELERATION)
	if crouched: move_speed = minf(move_speed, desired_speed)
	pursuit_gait = PursuitGait.RUN if move_speed > 2.0 else PursuitGait.STALK
	var sprint_target := _vehicle_sprint_target_speed()
	if sprint_target > 0.0:
		if vehicle_sprint_speed <= 0.0:
			vehicle_sprint_speed = minf(Vector2(velocity.x, velocity.z).length(), sprint_target)
		vehicle_sprint_speed = minf(sprint_target, move_toward(vehicle_sprint_speed, sprint_target, vehicle_sprint_acceleration * delta))
		move_speed = vehicle_sprint_speed
		pursuit_gait = PursuitGait.VEHICLE_SPRINT
	else:
		vehicle_sprint_speed = 0.0
	var moving := super._process_chase(delta, destination)
	move_speed = configured_speed
	if not moving or locomotion_state != LocomotionState.NORMAL:
		pursuit_gait = PursuitGait.STALK
		vehicle_sprint_speed = 0.0
	return moving

func is_foot_pursuit(victim: Node3D) -> bool:
	return victim is CharacterBody3D and victim.has_method("can_be_grabbed") \
		and not victim.is_queued_for_deletion() and not victim.is_player_dead \
		and victim.locomotion_state == victim.LocomotionState.NORMAL and not is_instance_valid(victim.seated_in) \
		and is_on_floor() and not crouched \
		and locomotion_state == LocomotionState.NORMAL and not _is_on_rv_surface() \
		and not is_instance_valid(victim.rv_support.rv) and not is_instance_valid(boarding.target_vehicle) \
		and not is_instance_valid(boarding.cabin_vehicle)

func _chase_speed(victim: Node3D, destination: Vector3) -> float:
	if crouched: return 0.7
	if not is_foot_pursuit(victim): return move_speed
	var offset := (destination - global_position).slide(Vector3.UP)
	# Ease off only for the last stride to a reachable, stationary target. Keep
	# closing on a retreating one, and keep full pace around an obstruction.
	var remaining := maxf(0.0, offset.length() - attack_range)
	var retreat_speed := maxf(0.0, victim.velocity.dot(offset.normalized()))
	var closing_speed := maxf(CLOSING_SPEED, sqrt(2.0 * PURSUIT_ACCELERATION * remaining))
	var approach_speed := retreat_speed + closing_speed
	if approach_speed >= pursuit_speed or not _has_attack_line_of_sight_to_target(victim):
		return pursuit_speed
	return approach_speed

func _get_navigation_direction(destination: Vector3) -> Vector3:
	# The shared step keeps the agent's path and waypoint progress up to date.
	var direct := super._get_navigation_direction(destination)
	if fallback_steer_timer > 0.0 or crouched or boarding.cabin.active or not _can_use_navigation(): return direct
	var origin := global_position + Vector3.UP * nav_agent.path_height_offset
	var steered := path_follow.direction(nav_agent.get_navigation_map(), nav_agent.get_current_navigation_path(),
		nav_agent.get_current_navigation_path_index(), origin, Vector2(velocity.x, velocity.z).length())
	return direct if steered.is_zero_approx() else steered

func _trigger_stuck_recovery() -> void:
	# A first stall replans and steps off the wall. Only a second one in a row,
	# such as an obstacle the mesh does not know, needs the shared hop.
	if boarding.cabin.active or not is_on_floor() or not _can_use_navigation() or stall_window_remaining > 0.0:
		super._trigger_stuck_recovery()
		return
	stall_window_remaining = STALL_WINDOW
	stuck_timer = 0.0
	nav_has_target = false
	if is_on_wall():
		var away := get_wall_normal().slide(Vector3.UP).normalized() * move_speed * 0.5
		velocity.x = away.x
		velocity.z = away.z

func _turn_in_place(destination: Vector3, delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	var offset := destination - global_position
	if offset.slide(Vector3.UP).length_squared() < 0.0001: return
	global_rotation = Vector3(0, rotate_toward(global_rotation.y, atan2(-offset.x, -offset.z), ground_turn_rate * delta), 0)

func _face_movement_direction() -> void:
	# Shared navigation supplies the desired velocity. Turn the actor first,
	# then move along that facing; the old controller changed velocity instantly
	# while easing the body, producing sideways/backward running on corners.
	if crouched or locomotion_state != LocomotionState.NORMAL or is_instance_valid(rv_support.rv):
		super._face_movement_direction()
		return
	var desired := velocity.slide(Vector3.UP)
	var speed := desired.length()
	if speed < .0001: return
	var direction := desired / speed
	var target_yaw := atan2(-direction.x, -direction.z)
	var yaw_error := angle_difference(global_rotation.y, target_yaw)
	if absf(yaw_error) < deg_to_rad(100): reversal_side = 0.0
	elif absf(yaw_error) > deg_to_rad(150) and is_zero_approx(reversal_side):
		reversal_side = 1.0 if yaw_error >= 0 else -1.0
	var step := ground_turn_rate * steering_delta
	# Targets crossing the exact rear direction must not alternate the chosen
	# left/right half-turn each tick. Release the choice once facing the target.
	var yaw := global_rotation.y + reversal_side * step if not is_zero_approx(reversal_side) else rotate_toward(global_rotation.y, target_yaw, step)
	global_rotation = Vector3(0, yaw, 0)
	var forward := -global_basis.z
	# Carry speed through a bend, brake into a sharp corner and turn in place
	# when the target is behind.
	var pace := 1.0 - smoothstep(TURN_BRAKE_START, TURN_BRAKE_FULL, forward.angle_to(direction))
	var motion := forward * speed * pace
	velocity.x = motion.x
	velocity.z = motion.z

func _vehicle_sprint_target_speed() -> float:
	var rv := boarding.target_vehicle
	if is_dead or crouched or strike_elapsed >= 0 or reaction_remaining > 0 or boarding.recovery > 0:
		return 0.0
	if locomotion_state != LocomotionState.NORMAL or is_instance_valid(rv_support.rv) or is_instance_valid(boarding.cabin_vehicle):
		return 0.0
	if not is_instance_valid(rv) or rv.is_queued_for_deletion() or not WorldEntities.same_world(self, rv): return 0.0
	if not is_instance_valid(target_player) or not WorldEntities.same_world(self, target_player): return 0.0
	if not _is_node_on_specific_rv_surface(target_player, rv) or _is_on_rv_surface(): return 0.0
	# Production road_speed samples displacement: spinning wheels against a wall
	# must not grant a stationary vehicle a high-speed pursuer.
	var speed: float = rv.road_speed() if rv.has_method("road_speed") else ClimbMath.point_velocity(rv, rv.global_position).slide(Vector3.UP).length()
	if speed < (3.0 if vehicle_sprint_speed > 0.0 else 4.0): return 0.0
	return minf(speed + maxf(0.0, vehicle_sprint_margin), maxf(0.0, vehicle_sprint_cap))

func _process_attack(delta: float) -> void:
	if grab.busy() or strike_elapsed >= 0 or reaction_remaining > 0:
		if locomotion_state == LocomotionState.NORMAL:
			_apply_grab_approach()
		return
	super._process_attack(delta)
	if grab.busy(): _apply_grab_approach()

func _apply_grab_approach() -> void:
	var motion: Vector3 = grab.approach_velocity()
	velocity.x = motion.x
	velocity.z = motion.z

func _execute_attack_on_target(data: Dictionary) -> void:
	if is_dead or grab.busy() or attack_timer > 0 or strike_elapsed >= 0 or reaction_remaining > 0: return
	var victim: Variant = data.get("node")
	if not is_instance_valid(victim) or not victim is Node3D or not CombatTargeting.is_live_target(victim) or not victim.has_method("take_damage"): return
	if not boarding.can_attack(self, victim): return
	if victim.is_in_group(Groups.PLAYER):
		# Both contact and pursuit come here. Wait out immunity or another
		# captor without spending the next grab on a structure strike.
		if locomotion_state == LocomotionState.NORMAL and grab.start(victim):
			attack_timer = attack_cooldown
		return
	strike_target = data.duplicate()
	strike_elapsed = 0
	strike_resolved = false
	strike_direction = -global_basis.z
	strike_clip = "attack_left" if next_left else "attack_right"
	next_left = not next_left
	strike_duration = 1.2
	strike_contact = SWEEP_CONTACT
	match str(data.get("attack_source", "")):
		"underfoot":
			strike_clip = "attack_down"
			strike_duration = 1.4
			strike_contact = 0.98
		"door_breach":
			strike_clip = "attack_door"
			strike_contact = 0.78
		_:
			if crouched:
				strike_clip = "crouch_attack"
				strike_contact = 0.6
	attack_timer = attack_cooldown
	attack_started.emit(strike_clip, strike_duration)

func _tick_strike(delta: float) -> void:
	if strike_elapsed < 0: return
	strike_elapsed += delta
	if not strike_resolved and strike_elapsed >= strike_contact:
		strike_resolved = true
		var victim: Variant = strike_target.get("node")
		if is_instance_valid(victim) and _strike_still_valid(victim):
			victim.take_damage(contact_damage)
			attack_landed.emit(victim, _resolve_attack_source_label(strike_target))
	if strike_elapsed >= strike_duration:
		strike_elapsed = -1
		strike_target = {}

func _strike_still_valid(victim: Node3D) -> bool:
	if not is_instance_valid(victim) or victim.is_queued_for_deletion() or victim.is_in_group(Groups.PLAYER): return false
	if not WorldEntities.same_world(self, victim) or not boarding.can_attack(self, victim): return false
	var source := str(strike_target.get("attack_source", ""))
	if source == "door_breach":
		return locomotion_state == LocomotionState.CLIMBING and boarding.valid_door(self) and victim == boarding.door
	if not _can_attack_combat_target(strike_target, _has_attack_line_of_sight_to_target(victim)): return false
	if source == "underfoot": return victim == _get_underfoot_raycast_target()
	var offset := (victim.global_position - global_position).slide(Vector3.UP)
	# Locked facing: sidestepping behind the swing really avoids damage.
	return offset.length() < 0.1 or strike_direction.dot(offset.normalized()) >= cos(deg_to_rad(65))

func _update_posture() -> void:
	var low := false
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not WorldEntities.same_world(self, rv): continue
		var local: Vector3 = rv.to_local(global_position)
		if absf(local.x) >= 3.5 or absf(local.z) >= 6.8 or local.y >= 2.0: continue
		if locomotion_state == LocomotionState.NORMAL:
			low = true
			# Keep closing the gap outside a moving RV; crouching several metres
			# before contact would reduce a vehicle sprint to 0.7 m/s.
			var moving_rv := ClimbMath.point_velocity(rv, rv.global_position).slide(Vector3.UP).length() > 3.0
			if rv.has_method("road_speed"): moving_rv = rv.road_speed() > 3.0
			if moving_rv and not boarding.cabin.inside(self, rv): low = false
		else:
			# Clamber over the sill of a real opening with the low capsule.
			# Standing up mid-transfer would reject the doorway and climb the roof.
			for opening in boarding.cabin.openings(rv):
				var point: Vector3 = opening.point
				if Vector2(local.x-point.x,local.z-point.z).length() < 1.5:
					low = true
		if low: break
	if crouched and not low and not can_stand(): low = true
	set_crouched(low)

func can_stand() -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = body_collision_shape.shape.radius
	shape.height = STANDING_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(0, FOOT_OFFSET + STANDING_HEIGHT * 0.5 + 0.025, 0))
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func set_crouched(value: bool) -> void:
	if crouched == value: return
	crouched = value
	attack_range = 1.6 if crouched else 1.15
	var height := CROUCH_HEIGHT if crouched else STANDING_HEIGHT
	body_collision_shape.shape.height = height
	body_collision_shape.position.y = FOOT_OFFSET + height * 0.5
	$HitBox/HitBoxShape.shape.height = height
	$HitBox.position.y = body_collision_shape.position.y
	nav_agent.height = height
	boarding.cabin.request_repath()

func take_damage(amount: float) -> void:
	if is_dead: return
	if amount > 0.0 and bunker_behavior != null: bunker_behavior.dormant = false
	if amount >= 8: grab.cancel("damaged")
	super.take_damage(amount)
	if not is_dead and amount >= 8 and not ragdoll.is_busy():
		pursuit_gait = PursuitGait.STALK
		vehicle_sprint_speed = 0.0
		strike_elapsed = -1
		strike_target = {}
		alert_remaining = 0.0
		reaction_remaining = .3
		reaction_started.emit()

func die() -> void:
	if is_dead: return
	grab.cancel("death")
	is_dead = true
	pursuit_gait = PursuitGait.STALK
	vehicle_sprint_speed = 0.0
	strike_elapsed = -1
	strike_target = {}
	var inherited := velocity + released_carrier_velocity.slide(Vector3.UP)
	if locomotion_state == LocomotionState.CLIMBING:
		inherited += climb_carrier_velocity
	elif is_instance_valid(rv_support.rv):
		inherited += rv_support.carrier_velocity
	if locomotion_state == LocomotionState.CLIMBING: _abort_climb("death")
	_spawn_loot()
	death_started.emit()
	$HitBox.set_deferred("monitoring", false)
	ragdoll.request(inherited)
	_ensure_corpse.call_deferred()

func _ensure_corpse() -> void:
	if not is_dead or not ragdoll.active or is_instance_valid(corpse_prop) or is_queued_for_deletion(): return
	corpse_prop = load("res://props/corpse.tscn").instantiate()
	var container := WorldEntities.get_container(self)
	if not WorldEntities.same_world(self, container): container = get_parent()
	container.add_child(corpse_prop)
	corpse_prop.adopt_raker(self)

func _vehicle_hit_reaction(_rv: Node3D, normal: Vector3, point: Vector3, approach: float) -> void:
	# Called only for a newly accepted contact, after lethal damage AND kick.
	# A pending death handoff receives the vehicle velocity before it starts.
	preload("res://enemies/raker_impact_effect.gd").spawn(self, point, normal, approach)
	if is_dead or approach >= vehicle_knockdown_min_approach_speed:
		ragdoll.request(velocity, normal, point, approach)
	else:
		impact_stagger_remaining = 0.55

func _apply_vehicle_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
	if ragdoll != null and ragdoll.is_busy(): return false
	return super._apply_vehicle_contact(rv, normal, point)

func grab_face_position() -> Vector3:
	var visual := $BodyMesh
	if visual.pose_modifier.world_positions.has("face"): return visual.bone_world_position("face")
	return visual.skeleton.to_global(visual.pose_modifier.face_position(visual.skeleton))

func grab_shoulder_position(side: int) -> Vector3:
	return $BodyMesh.bone_world_position("upper_arm_R" if side > 0 else "upper_arm_L")

func can_grab_from(origin: Vector3, victim: Node3D) -> bool:
	if not victim.has_method("can_be_grabbed"): return true
	if not victim.can_be_grabbed(): return true
	return grab.approach_clear(origin, victim)

func _can_take(player: Node3D) -> bool:
	if is_instance_valid(grab) and is_instance_valid(grab.victim): return grab.victim == player
	return not player.has_method("can_be_grabbed") or player.can_be_grabbed()

func _can_attack_combat_target(data: Dictionary, has_line_of_sight: bool = true) -> bool:
	if not super._can_attack_combat_target(data, has_line_of_sight): return false
	var victim: Node3D = data.get("node")
	if is_instance_valid(grab) and is_instance_valid(victim) and victim.has_method("can_be_grabbed") and victim.locomotion_state == victim.LocomotionState.NORMAL:
		return grab.busy() or can_grab_from(global_position, victim)
	return true

