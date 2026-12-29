extends RefCounted
## Advances the authored reach and owns the captured player through execution.
const ArmIK := preload("res://enemies/slender_speaker/slender_speaker_arm_ik.gd")

var _grab_contact := Vector3.ZERO
var _grab_hand_contact := Vector3.ZERO
var _grab_tracking_origin := Vector3.ZERO
var _grab_local_origin := Vector3.ZERO
var _grab_authored_contact := Vector3.ZERO
var _grab_end_wrists: Dictionary = {}
var _grab_lift_wrists: Dictionary = {}
var socket_offset := Vector3.ZERO
var _execution_capture_position := Vector3.ZERO
var correction := Vector3.ZERO
var _grab_locked := false
var _previous_hands: Dictionary = {}
var _grab_safe_hands: Dictionary = {}
var capture_sweep: Dictionary = {}
var _previous_palms: Dictionary = {}
var _grab_cleared_rids: Array[RID] = []
var cleared_obstacles: Array[Dictionary] = []
var hands_touched: Dictionary = {}
var _grab_blocked_bones: Dictionary = {}
var _grab_last_fraction := INF
var _grab_capture_pose: Array[Transform3D] = []
var blocked := false
var blocking_hits: Array[Dictionary] = []
var _execution_player: Node3D
var _execution_resolved := false
var _release_callback: Callable

func has_player() -> bool:
	return is_instance_valid(_execution_player)

func clear_sweep_origins() -> void:
	_previous_hands.clear()

func remember_contact_bones(actor: SlenderSpeaker, side: String) -> void:
	for bone in hand_contact_bones(side): _previous_hands[bone] = actor._bone_position(bone)

func remember_hand_origin(actor: SlenderSpeaker, side: String) -> void:
	_previous_palms[side] = palm_position(actor, side)
	_remember_hand(actor, side)

func update(actor: SlenderSpeaker, delta: float) -> void:
	var pacing := actor._action_context.has("cabin_stance")
	if pacing: actor._capture_attack_feet(delta)
	match actor.phase:
		SlenderSpeaker.Phase.GRAB: _advance_reach(actor, delta)
		SlenderSpeaker.Phase.LIFT, SlenderSpeaker.Phase.HOLD, SlenderSpeaker.Phase.CRUSH: _advance_execution(actor)
	if pacing: actor._apply_attack_feet()

func begin(actor: SlenderSpeaker) -> void:
	if not is_instance_valid(actor.target_player): return
	actor._action_context = {"kind": "grab", "player": actor.target_player, "vehicle": actor.target_vehicle, "point": actor._player_contact(actor.target_player), "moving": false}
	actor._lock_cabin_stance()
	actor._action_context.mobile_occupant = actor._parked_plan.get("mobile_occupant", false)
	actor._action_context.climbing = is_instance_valid(actor.target_player.get("active_climb_rv"))
	actor._action_context.crawling = actor.target_player.has_method("is_crawling") and actor.target_player.is_crawling()
	var target_velocity: Vector3 = actor.target_player.get("velocity") if actor.target_player.get("velocity") is Vector3 else Vector3.ZERO
	# Commit the observed runner's faster reach once; later speed or posture
	# changes cannot jump the animation clock or change the attack profile.
	actor._action_context.running_ground_grab = not is_instance_valid(actor.target_vehicle) and not actor._action_context.climbing \
		and not actor._action_context.crawling and target_velocity.slide(Vector3.UP).length() >= actor.settings.ground_running_grab_min_speed
	actor._action_context.grab_speed_scale = maxf(1.0, actor.settings.ground_running_grab_speed_scale) if actor._action_context.running_ground_grab else 1.0
	actor._attack_effect = false
	actor._set_phase(SlenderSpeaker.Phase.GRAB)
	_grab_locked = false
	hands_touched.clear()
	_grab_safe_hands.clear()
	capture_sweep.clear()
	_previous_palms.clear()
	_grab_cleared_rids.clear()
	cleared_obstacles.clear()
	_grab_blocked_bones.clear()
	_grab_capture_pose.clear()
	_grab_lift_wrists.clear()
	blocked = false
	blocking_hits.clear()
	_grab_contact = actor._player_contact(actor.target_player)
	_grab_tracking_origin = _grab_contact
	if actor._vehicle_is_observed(actor.target_vehicle): _grab_local_origin = actor.target_vehicle.to_local(_grab_contact)
	_grab_hand_contact = _grab_contact
	if actor._action_context.crawling:
		_grab_hand_contact.y = maxf(_grab_contact.y, actor.global_position.y + 0.75)
	actor._sample("grab", actor.settings.grab_windup)
	_grab_authored_contact = actor._bone_position("socket_grip_R")
	correction = _grab_hand_contact - _grab_authored_contact
	_grab_end_wrists = {"R": actor._bone_position("hand.R") + correction, "L": actor._bone_position("hand.L") + correction}
	actor._sample("grab", 0.0)
	for side in ["R", "L"]:
		remember_contact_bones(actor, side)
		remember_hand_origin(actor, side)

func _advance_reach(actor: SlenderSpeaker, delta: float) -> void:
	if not actor._player_can_be_executed():
		actor._set_phase(SlenderSpeaker.Phase.RECOVER)
		return
	pose_reach(actor, delta)
	# Pose both arms first, then test their actual motion. Either hand can
	# acquire the survivor immediately; windup lock only fixes the aim.
	var contacts: Dictionary = {}
	var contact_probes: Dictionary = {}
	_grab_blocked_bones.clear()
	for side in ["R", "L"]:
		_limit_grab_hand_step(actor, side, delta)
		var palm := palm_position(actor, side)
		var previous_palm: Vector3 = _previous_palms.get(side, palm)
		var palm_hit := _clear_grab_palm_path(actor, previous_palm, palm, .24)
		var palm_blocked := not palm_hit.is_empty() and not actor._belongs_to(palm_hit.get("collider"), actor.target_player)
		var first_contact := INF
		if not palm_hit.is_empty() and not palm_blocked:
			first_contact = float(palm_hit.get("safe_fraction", 0.0))
			contact_probes[side] = {"from": previous_palm, "to": palm, "radius": .24, "fraction": first_contact, "bone": "palm." + side}
		var proposed: Dictionary = {}
		for bone in hand_contact_bones(side):
			var current := actor._bone_position(bone)
			var previous: Vector3 = _previous_hands.get(bone, current)
			proposed[bone] = current
			if hand_hits_player(actor, previous, current, .13, bone) and not palm_blocked:
				# Fingers may brush through a frame, but cannot acquire someone
				# behind an intact surface that still separates them from the palm.
				var contact_point := previous.lerp(current, _grab_last_fraction)
				if not sweep(actor, palm, contact_point, .04, [actor.target_player.get_rid()]).is_empty(): continue
				if _grab_last_fraction < first_contact:
					contact_probes[side] = {"from": previous, "to": current, "radius": .13, "fraction": _grab_last_fraction, "bone": bone}
				first_contact = minf(first_contact, _grab_last_fraction)
		if first_contact < INF: contacts[side] = first_contact
		elif palm_blocked:
			_grab_blocked_bones[side] = true
			# Keep the last legal sweep origins. Advancing origins into a wall
			# would authorize contact on its far side on the following tick.
			_restore_grab_hand(actor, side)
		else:
			for bone in proposed: _previous_hands[bone] = proposed[bone]
			_previous_palms[side] = palm
			_remember_hand(actor, side)
	# Only palms clear scenery. Fingers independently contribute real contact,
	# without freezing the entire hand because a fingertip brushes a fixture.
	if not contacts.is_empty():
		var side: String = "L" if float(contacts.get("L", INF)) < float(contacts.get("R", INF)) else "R"
		hands_touched[side] = true
		capture_sweep = contact_probes[side]
		# A refused capture must still end this reach instead of repeating it.
		if not start_execution(actor) and actor.phase == SlenderSpeaker.Phase.GRAB: actor._set_phase(SlenderSpeaker.Phase.RECOVER)
		return
	if actor.phase_elapsed * float(actor._action_context.get("grab_speed_scale", 1.0)) >= actor.settings.grab_windup: actor._finish_grab(not _grab_blocked_bones.is_empty())

func _track_cabin_reach(actor: SlenderSpeaker, delta: float) -> void:
	var pacing := actor._action_context.has("cabin_stance")
	var mobile: bool = actor._action_context.mobile_occupant
	var lock_time := actor.settings.grab_windup - actor.settings.cabin_grab_lock_seconds
	var tracking := not _grab_locked and actor.phase_elapsed < lock_time
	if (tracking or mobile) and actor.can_see_player(actor.target_player):
		var observed := actor._player_contact(actor.target_player)
		var vehicle_visible := actor._vehicle_is_observed(actor.target_vehicle)
		var origin: Vector3 = actor.target_vehicle.to_global(_grab_local_origin) if vehicle_visible else _grab_tracking_origin
		var offset := observed - origin
		if mobile and offset.slide(Vector3.UP).length() >= actor.settings.cabin_grab_dodge_distance:
			actor._action_context.survivor_dodged = true
		if tracking:
			var contact := origin + offset.limit_length(actor.settings.cabin_grab_tracking_distance)
			if pacing and vehicle_visible:
				contact += ClimbMath.point_velocity(actor.target_vehicle, contact) * actor.settings.cabin_grab_lock_seconds
			if actor._action_context.crawling:
				contact.y = maxf(contact.y, actor.global_position.y + 0.75)
			_grab_hand_contact = _grab_hand_contact.move_toward(contact, actor.settings.cabin_grab_tracking_speed * delta)
			if mobile:
				var facing := (_grab_hand_contact - actor.global_position).slide(Vector3.UP).normalized()
				actor.rotation.y = rotate_toward(actor.rotation.y, atan2(-facing.x, -facing.z), deg_to_rad(actor.settings.near_turn_degrees) * delta)
	_grab_locked = _grab_locked or actor.phase_elapsed >= lock_time
	# Keep the aimed endpoint in world space as the shoulder walks underneath it.
	actor._sample("grab", actor.settings.grab_windup)
	correction = _grab_hand_contact - actor._bone_position("socket_grip_R")

func palm_position(actor: SlenderSpeaker, side: String) -> Vector3:
	var knuckles := Vector3.ZERO
	for finger in ["index", "middle", "ring", "little"]:
		knuckles += actor._bone_position("finger_%s_01.%s" % [finger, side])
	return actor._bone_position("hand." + side).lerp(knuckles / 4.0, .5)

func _clear_grab_palm_path(actor: SlenderSpeaker, from: Vector3, to: Vector3, radius: float) -> Dictionary:
	# Resolve actual palm contacts in order, not an area attack. Never clear
	# objects behind a survivor or erase chassis/terrain collision wholesale.
	for attempt in 16:
		var hit := sweep(actor, from, to, radius)
		if actor.phase != SlenderSpeaker.Phase.GRAB: return hit
		if is_instance_valid(actor.target_player) and is_instance_valid(actor.target_player.get("seated_in")):
			var entry := INF
			for proxy in actor._seated_contact_proxies(): entry = minf(entry, actor._sphere_entry(from, to, proxy.center, radius + proxy.radius))
			if entry <= 1.0 and entry < float(hit.get("safe_fraction", 0.0) if not hit.is_empty() else INF):
				return {"collider": actor.target_player, "safe_fraction": entry}
		if hit.is_empty(): return hit
		var collider: Node = hit.get("collider")
		if not is_instance_valid(collider) or actor._belongs_to(collider, actor.target_player): return hit
		var path := String(collider.get_path())
		var cleared := false
		if collider is RVStructurePanel:
			collider.take_damage(collider.current_health)
			cleared = collider.is_destroyed
			# This loop sweeps again immediately after clearing the panel.
			# Remove its chassis proxy for that sweep too.
			if cleared:
				var vehicle := collider.get_connected_rv() as Chassis
				if vehicle: vehicle.clear_destroyed_hull_slot(collider.mount_slot)
		# Equipment remains a physical obstacle during a grab. Its direct
		# demolition belongs to a smash, not to a reaching hand.
		if not cleared: return hit
		_grab_cleared_rids.append(collider.get_rid())
		cleared_obstacles.append({"node": path, "kind": "panel"})
	return sweep(actor, from, to, radius)

func _remember_hand(actor: SlenderSpeaker, side: String) -> void:
	if actor.visual == null or not actor.visual.available: return
	var skeleton: Skeleton3D = actor.visual.skeleton
	var fingers: Dictionary = {}
	for bone in hand_contact_bones(side):
		if bone == "hand." + side: continue
		var index := skeleton.find_bone(bone)
		fingers[index] = Transform3D(Basis(skeleton.get_bone_pose_rotation(index)), skeleton.get_bone_pose_position(index))
	_grab_safe_hands[side] = {"wrist": actor.visual.bone_world("hand." + side), "fingers": fingers}

func _limit_grab_hand_step(actor: SlenderSpeaker, side: String, delta: float) -> void:
	if not _grab_safe_hands.has(side) or actor.visual == null or not actor.visual.available: return
	var saved: Dictionary = _grab_safe_hands[side]
	var previous: Transform3D = saved.wrist
	var desired: Transform3D = actor.visual.bone_world("hand." + side)
	var distance := previous.origin.distance_to(desired.origin)
	var angle := previous.basis.get_rotation_quaternion().angle_to(desired.basis.get_rotation_quaternion())
	var fraction := minf(1.0, minf(18.0 * delta / maxf(distance, .0001), deg_to_rad(600.0) * delta / maxf(angle, .0001)))
	if fraction >= 1.0: return
	# After a brush clears, rejoin the authored pose over real swept steps,
	# not a large chord that skips the intervening hand trajectory.
	var skeleton: Skeleton3D = actor.visual.skeleton
	var wrist := previous.interpolate_with(desired, fraction)
	if not ArmIK.reach(skeleton, side, wrist.origin): return
	ArmIK._set_global(skeleton, skeleton.find_bone("hand." + side), skeleton.global_transform.affine_inverse() * wrist)
	for index in saved.fingers:
		var before: Transform3D = saved.fingers[index]
		skeleton.set_bone_pose_position(index, before.origin.lerp(skeleton.get_bone_pose_position(index), fraction))
		skeleton.set_bone_pose_rotation(index, before.basis.get_rotation_quaternion().slerp(skeleton.get_bone_pose_rotation(index), fraction))
	skeleton.force_update_all_bone_transforms()

func _restore_grab_hand(actor: SlenderSpeaker, side: String) -> void:
	if not _grab_safe_hands.has(side) or actor.visual == null or not actor.visual.available: return
	var skeleton: Skeleton3D = actor.visual.skeleton
	var saved: Dictionary = _grab_safe_hands[side]
	var wrist: Transform3D = saved.wrist
	# Reach from the live shoulder, preserving segment lengths. Do not pull
	# the whole torso or the other hand backward when one hand meets a frame.
	if not ArmIK.reach(skeleton, side, wrist.origin): return
	ArmIK._set_global(skeleton, skeleton.find_bone("hand." + side), skeleton.global_transform.affine_inverse() * wrist)
	for index in saved.fingers:
		var pose: Transform3D = saved.fingers[index]
		skeleton.set_bone_pose_position(index, pose.origin)
		skeleton.set_bone_pose_rotation(index, pose.basis.get_rotation_quaternion())
	skeleton.force_update_all_bone_transforms()

func pose_reach(actor: SlenderSpeaker, delta: float = 1.0 / 60.0) -> void:
	# This samples the shared indoor/outdoor reach without ownership side effects.
	var speed_scale := float(actor._action_context.get("grab_speed_scale", 1.0))
	var reach_time := actor.phase_elapsed * speed_scale
	var running: bool = actor._action_context.get("running_ground_grab", false)
	var tracking_distance := actor.settings.ground_running_grab_tracking_distance if running else .75
	var tracking_speed := actor.settings.ground_running_grab_tracking_speed if running else 2.0
	var lock_seconds := actor.settings.ground_running_grab_lock_seconds if running else .25
	var lock_time := actor.settings.grab_windup / speed_scale - lock_seconds
	if actor._action_context.has("cabin_stance") or actor._action_context.get("mobile_occupant", false):
		_track_cabin_reach(actor, delta)
	elif not _grab_locked:
		# Track only genuinely visible movement, with a finite reach adjustment.
		# A fleeing or occluded survivor must be able to evade the committed grab.
		if actor.phase_elapsed < lock_time and actor.can_see_player(actor.target_player):
			actor._action_context.climbing = is_instance_valid(actor.target_player.get("active_climb_rv"))
			actor._action_context.crawling = actor.target_player.has_method("is_crawling") and actor.target_player.is_crawling()
			var observed := actor._player_contact(actor.target_player)
			_grab_contact = _grab_tracking_origin + (observed - _grab_tracking_origin).limit_length(tracking_distance)
			_grab_hand_contact = _grab_contact
			if actor._action_context.crawling:
				_grab_hand_contact.y = maxf(_grab_contact.y, actor.global_position.y + 0.75)
			var corrected := correction.move_toward(_grab_hand_contact - _grab_authored_contact, tracking_speed * maxf(delta, 0.0))
			for side in _grab_end_wrists: _grab_end_wrists[side] += corrected - correction
			correction = corrected
		if actor.phase_elapsed >= lock_time:
			_grab_locked = true
	actor._sample("grab", minf(reach_time, actor.settings.grab_windup))
	var weight := smoothstep(0.0, actor.settings.grab_windup, reach_time)
	var horizontal_weight := smoothstep(0.0, actor.settings.grab_windup * .8, reach_time)
	# Reach the target's height before the shared downward close. This applies
	# equally to an elevated outdoor survivor and a seated one; no wrist turn
	# or obstacle-dependent detour changes the authored palm/finger motion.
	var height_weight := smoothstep(0.0, actor.settings.grab_windup * .25, reach_time) if correction.y > 0.0 else weight
	var wrists := {"R": actor._bone_position("hand.R"), "L": actor._bone_position("hand.L")}
	var desired_wrists: Dictionary = {}
	for side in ["R", "L"]:
		var desired: Vector3 = wrists[side] + correction * weight
		desired += (correction * (horizontal_weight - weight)).slide(Vector3.UP)
		desired.y += correction.y * (height_weight - weight)
		var forward := -actor.global_basis.z
		var end_distance: float = (_grab_end_wrists[side] - actor.global_position).dot(forward)
		var outside_distance := lerpf(0.34, -0.05, smoothstep(0.0, actor.settings.grab_windup * 0.3, reach_time))
		var reach_distance := lerpf(outside_distance, end_distance, smoothstep(actor.settings.grab_windup * .85, actor.settings.grab_windup, reach_time))
		if actor._action_context.get("climbing", false):
			desired += forward * (reach_distance - (desired - actor.global_position).dot(forward))
		desired.y += minf(0.8, absf(correction.y) * 0.5) * pow(sin(PI * clampf(reach_time / actor.settings.grab_windup, 0.0, 1.0)), 2.0)
		if actor._action_context.get("crawling", false):
			var lowest: float = wrists[side].y
			for bone in hand_contact_bones(side): lowest = minf(lowest, actor._bone_position(bone).y)
			desired.y += maxf(0.0, actor.global_position.y + .14 - (desired.y + lowest - wrists[side].y))
		desired_wrists[side] = desired
	_adapt_grab_crouch(actor, desired_wrists, correction.y * weight)
	for side in ["R", "L"]:
		var desired: Vector3 = desired_wrists[side]
		actor._correct_hand(side, desired - actor._bone_position("hand." + side))

func hand_contact_bones(side: String) -> Array[String]:
	var result: Array[String] = ["hand." + side]
	for finger in ["index", "middle", "ring", "little", "thumb"]:
		for section in [1, 2, 3]: result.append("finger_%s_%02d.%s" % [finger, section, side])
	return result

func hand_touches_player(actor: SlenderSpeaker, side: String) -> bool:
	# Report instantaneous overlap for this hand without acquiring ownership.
	for bone in hand_contact_bones(side):
		var point := actor._bone_position(bone)
		var hit := sweep(actor, point, point, .13)
		if not hit.is_empty() and actor._belongs_to(hit.get("collider"), actor.target_player): return true
		if is_instance_valid(actor.target_player.get("seated_in")) and _seated_point_touches_player(actor, point, .13):
			# Seated torso shape is disabled; the same actual posed proxy used by
			# the approach sweep supplies its contact volume. Shell clearance is
			# still independently required before acquiring ownership.
			return true
	return false

func sweep(actor: SlenderSpeaker, from: Vector3, to: Vector3, radius: float, extra_exclude: Array[RID] = []) -> Dictionary:
	# The occupied seat assembly may overlap the hands during this grab.
	# Ignore that body and already cleared objects while deferred frees settle.
	var excluded := extra_exclude.duplicate()
	excluded.append_array(_grab_cleared_rids)
	var seat: Node = actor.target_player.get("seated_in") if is_instance_valid(actor.target_player) else null
	if seat is CollisionObject3D: excluded.append(seat.get_rid())
	return actor.sweep_hand(from, to, radius, excluded)

func hand_hits_player(actor: SlenderSpeaker, from: Vector3, to: Vector3, radius: float, bone := "") -> bool:
	var hit := sweep(actor, from, to, radius)
	_grab_last_fraction = float(hit.get("safe_fraction", 0.0)) if not hit.is_empty() else INF
	# A seated body has no active physics RID shape. Put its posed torso proxy
	# into the same first-contact ordering, rather than checking it only after
	# the inactive player capsule. The nearer shell still wins this comparison.
	if is_instance_valid(actor.target_player.get("seated_in")):
		var entry := INF
		for proxy in actor._seated_contact_proxies(): entry = minf(entry, actor._sphere_entry(from, to, proxy.center, radius + proxy.radius))
		var blocking: float = float(hit.get("safe_fraction", 0.0)) if not hit.is_empty() else INF
		if entry <= 1.0 and entry < blocking:
			_grab_last_fraction = entry
			return true
	if not hit.is_empty():
		if actor._belongs_to(hit.get("collider"), actor.target_player): return true
		blocked = true
		if blocking_hits.size() < 6:
			blocking_hits.append({"time": actor.phase_elapsed, "node": String(hit.collider.get_path()) if hit.get("collider") != null else "", "bone": bone, "from": from, "to": to})
		return false
	return false

func _seated_point_touches_player(actor: SlenderSpeaker, point: Vector3, radius: float) -> bool:
	for proxy in actor._seated_contact_proxies():
		if point.distance_to(proxy.center) <= radius + proxy.radius: return true
	return false

func start_execution(actor: SlenderSpeaker) -> bool:
	if not is_instance_valid(actor.target_player) or actor.execution_anchor == null or actor.execution_focus == null: return false
	actor.execution_anchor.global_position = actor._player_contact(actor.target_player)
	_execution_capture_position = actor.execution_anchor.global_position
	actor._action_context.capture_origin = actor.global_position
	socket_offset = actor.execution_anchor.global_position - actor._bone_position("socket_grip_R")
	actor.execution_focus.global_position = actor._focus_position()
	if not actor.target_player.begin_execution(actor, actor.execution_anchor, actor.execution_focus):
		actor._set_phase(SlenderSpeaker.Phase.RECOVER)
		return false
	_execution_player = actor.target_player
	_execution_resolved = false
	actor._note_effect()
	# Carry the actual reached wrists into the shared authored lift.
	_grab_capture_pose = actor._capture_pose()
	var capture_wrists := {"R": actor._bone_position("hand.R"), "L": actor._bone_position("hand.L")}
	actor._sample("lift", 0.0)
	var lift_wrists := {"R": actor._bone_position("hand.R"), "L": actor._bone_position("hand.L")}
	for side in ["R", "L"]: _grab_lift_wrists[side] = capture_wrists[side] - lift_wrists[side] - correction
	actor._blend_from_pose(_grab_capture_pose, 0.0)
	# Preserve the authored-to-contact correction for the first lift frame.
	# The current socket already includes IK, so recomputing here would erase it.
	if _execution_player.get("grab_control") != null:
		var control: Node = _execution_player.grab_control
		_release_callback = _on_player_released.bind(actor)
		if not control.released.is_connected(_release_callback): control.released.connect(_release_callback)
	# This event follows successful ownership, in the same physics frame.
	actor._set_phase(SlenderSpeaker.Phase.LIFT)
	return true

func _advance_execution(actor: SlenderSpeaker) -> void:
	if not is_instance_valid(_execution_player) or not WorldEntities.same_world(actor, _execution_player) or not _execution_player.is_executing():
		cancel(actor, "invalid_owner")
		actor._set_phase(SlenderSpeaker.Phase.RECOVER)
		return
	var lift_correction := Vector3.ZERO
	match actor.phase:
		SlenderSpeaker.Phase.LIFT:
			actor._sample("lift", minf(actor.phase_elapsed, actor.settings.lift_seconds))
			lift_correction = correction * (1.0 - smoothstep(0.0, actor.settings.lift_seconds, actor.phase_elapsed))
		SlenderSpeaker.Phase.HOLD: actor._sample("hold", minf(actor.phase_elapsed, actor.settings.hold_seconds))
		SlenderSpeaker.Phase.CRUSH: actor._sample("crush", minf(actor.phase_elapsed, actor.settings.crush_seconds))
	var wrists := {"R": actor._bone_position("hand.R"), "L": actor._bone_position("hand.L")}
	if actor.phase == SlenderSpeaker.Phase.LIFT:
		var lift_weight := 1.0 - smoothstep(0.0, actor.settings.lift_seconds, actor.phase_elapsed)
		for side in ["R", "L"]: wrists[side] += _grab_lift_wrists.get(side, Vector3.ZERO) * lift_weight
	_adapt_grab_crouch(actor, {"R": wrists["R"] + lift_correction, "L": wrists["L"] + lift_correction}, lift_correction.y)
	for side in ["R", "L"]: actor._correct_hand(side, wrists[side] + lift_correction - actor._bone_position("hand." + side))
	if actor.phase == SlenderSpeaker.Phase.LIFT:
		actor._blend_from_pose(_grab_capture_pose, smoothstep(0.0, .22, actor.phase_elapsed))
	# Both cases retain contact at first, then settle onto the torso grip.
	var current_socket_offset := socket_offset * (1.0 - smoothstep(.3, actor.settings.lift_seconds, actor.phase_elapsed)) if actor.phase == SlenderSpeaker.Phase.LIFT else Vector3.ZERO
	actor.execution_anchor.global_position = actor._bone_position("socket_grip_R") + current_socket_offset
	if actor.phase == SlenderSpeaker.Phase.LIFT:
		# First lift along the contact column, then return toward the authored
		# raised grip. Its initial lateral wrist swing otherwise pushes a body
		# resting by a console/door into that solid before it leaves the cabin.
		# Translate both wrists with the grip, retaining the common bent pose;
		# the complete player sweep still checks each part of this trajectory.
		var rise := maxf(0.0, actor.execution_anchor.global_position.y - _execution_capture_position.y)
		var capture_column := _execution_capture_position
		if actor._action_context.has("cabin_stance"):
			# Carry the extraction column with the giant's actual paced motion.
			# The survivor still sweeps their full shape out of the cabin.
			capture_column += (actor.global_position - Vector3(actor._action_context.capture_origin)).slide(Vector3.UP)
		var horizontal := (capture_column - actor.execution_anchor.global_position).slide(Vector3.UP) * (1.0 - smoothstep(2.75, 3.75, rise))
		for side in ["R", "L"]: actor._correct_hand(side, horizontal)
		actor.execution_anchor.global_position += horizontal
		# Blending a stopped hand back into lift can dip the socket a few mm.
		# Start upward from the real capture height, never into the cabin floor;
		# the complete player shape still checks every subsequent motion.
		actor.execution_anchor.global_position.y = maxf(actor.execution_anchor.global_position.y, _execution_capture_position.y)
	actor.execution_focus.global_position = actor._focus_position()
	if actor.phase == SlenderSpeaker.Phase.LIFT and actor.phase_elapsed + 0.000001 >= actor.settings.lift_seconds:
		var overshoot := maxf(0.0, actor.phase_elapsed - actor.settings.lift_seconds)
		actor._set_phase(SlenderSpeaker.Phase.HOLD)
		actor.phase_elapsed = overshoot
	elif actor.phase == SlenderSpeaker.Phase.HOLD and actor.phase_elapsed + 0.000001 >= actor.settings.hold_seconds:
		var overshoot := maxf(0.0, actor.phase_elapsed - actor.settings.hold_seconds)
		actor._set_phase(SlenderSpeaker.Phase.CRUSH)
		actor.phase_elapsed = overshoot
	elif actor.phase == SlenderSpeaker.Phase.CRUSH and actor.phase_elapsed + 0.000001 >= actor.settings.crush_seconds and not _execution_resolved:
		_execution_resolved = true
		_execution_player.complete_execution(actor)
		_disconnect_player()
		_execution_player = null
		actor._set_phase(SlenderSpeaker.Phase.RECOVER)

func _on_player_released(reason: String, actor: SlenderSpeaker) -> void:
	if _execution_resolved: return
	if is_instance_valid(_execution_player):
		cancel(actor, reason)
		actor._set_phase(SlenderSpeaker.Phase.RECOVER)

func _disconnect_player() -> void:
	if is_instance_valid(_execution_player) and _execution_player.get("grab_control") != null:
		var control: Node = _execution_player.grab_control
		if control.released.is_connected(_release_callback): control.released.disconnect(_release_callback)
	_release_callback = Callable()

func cancel(actor: SlenderSpeaker, reason: String) -> void:
	var player := _execution_player
	_disconnect_player()
	_execution_player = null
	if is_instance_valid(player) and player.has_method("cancel_execution"): player.cancel_execution(actor, reason)

func _adapt_grab_crouch(actor: SlenderSpeaker, world_wrists: Dictionary, height_correction: float) -> void:
	if actor.visual == null or actor.visual.get("available") != true: return
	var drop := maxf(0.0, -height_correction)
	for side in ["R", "L"]:
		var shoulder := actor._bone_position("upper_arm." + side)
		var elbow := actor._bone_position("forearm." + side)
		var wrist := actor._bone_position("hand." + side)
		var target: Vector3 = world_wrists[side]
		var reach := shoulder.distance_to(elbow) + elbow.distance_to(wrist) - .04
		var horizontal := (target - shoulder).slide(Vector3.UP).length()
		var vertical_room := sqrt(maxf(0.0, reach * reach - horizontal * horizontal))
		drop = maxf(drop, shoulder.y - target.y - vertical_room)
	actor._adapt_crouch(-drop)

func sample_recovery(actor: SlenderSpeaker, source: SlenderSpeaker.Phase, lift_time: float) -> void:
	match source:
		SlenderSpeaker.Phase.GRAB:
			actor._sample("grab_miss", minf(1.05 + actor.phase_elapsed, actor._duration("grab_miss")))
			var recovery_correction := correction * (1.0 - smoothstep(0.0, .95, actor.phase_elapsed))
			var wrists := {"R": actor._bone_position("hand.R"), "L": actor._bone_position("hand.L")}
			actor._adapt_crouch(recovery_correction.y)
			for side in ["R", "L"]: actor._correct_hand(side, wrists[side] + recovery_correction - actor._bone_position("hand." + side))
		SlenderSpeaker.Phase.LIFT:
			var lowering := minf(.8, maxf(.15, lift_time))
			if actor.phase_elapsed < lowering:
				actor._sample("lift", lift_time * (1.0 - smoothstep(0.0, lowering, actor.phase_elapsed)))
			else: actor._sample("grab_miss", minf(1.05 + actor.phase_elapsed - lowering, actor._duration("grab_miss")))
