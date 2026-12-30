extends SkeletonModifier3D
## Post-animation face aiming; Skeleton3D restores the input pose each tick.
var actor: Raker
var yaw := 0.0
var pitch := 0.0
var rear_side := 0.0
var tracking_weight := 0.0
var world_positions: Dictionary = {}
var bite_pose: Array[Transform3D] = []
var bite_mouth := Vector3.ZERO
const Grab = preload("res://enemies/raker_grab.gd")
const WEIGHTS := [.35, .35, .30]
const BONES := ["neck_01", "neck_02", "head"]
# Half the width of the grip on a hanging victim's chest during a head bite.
const BODY_GRIP := .20
var head_latched := false
var latched_bite := Vector3.ZERO
var latched_facing := Vector3.FORWARD
# The reaching hands swing wide, then slam shut from both sides at contact.
const REACH_COCK := .15 # Share of the reach spent opening the arms.
const REACH_SWING := Vector3(1.5, .35, 0.0) # Outward and up, fading to contact.
const MISS_SNAP_SECONDS := .13 # The head follows the dive, then whips round.
const WHIP_SPEED := PI * 3.5
# Distance of the mouth from the victim's eyes in an on-foot grab, in metres: the
# pounce drives it in, it gnashes up close, then draws back for the bite. The
# hands clasp the skull behind the eyes, so they frame the face.
const POUNCE_GAP := .62
const FACE_GAP := .33
const WINDUP_GAP := .46
const FACE_RISE := .05
# The grille stands 4.3 cm in front of the original mouth at scene scale.
const MASK_CONTACT_GAP := .12
const CLASP := .15
var face_hold := 0.0
var face_gap := POUNCE_GAP
var last_eye := Vector3.ZERO # Actor-local.
var last_grip: Dictionary = {} # side -> actor-local wrist target
var last_grip_weight := 0.0
var let_go := 0.0
const RIP_PULL := Vector3(.10, .05, .16) # Actor-local: aside, up and back.

func step_angles(direction: Vector3, delta: float, tracking: bool = true, crouched: bool = false, down_limit: float = 25.0, turn_speed: float = PI) -> void:
	var target_yaw := 0.0
	var target_pitch := 0.0
	if tracking and direction.length_squared() > .0001:
		var raw := atan2(-direction.x, -direction.z) if Vector2(direction.x, direction.z).length() > .00001 else 0.0
		# Retain the chosen shoulder when a target crosses the exact rear seam.
		if absf(raw) < deg_to_rad(150): rear_side = 0
		elif is_zero_approx(rear_side): rear_side = signf(raw)
		if not is_zero_approx(rear_side): raw = rear_side * absf(raw)
		target_yaw = clampf(raw, -PI / 2, PI / 2)
		target_pitch = clampf(atan2(direction.y, Vector2(direction.x, direction.z).length()), deg_to_rad(-down_limit), deg_to_rad(40 if crouched else 30))
	else: rear_side = 0
	var next := Vector2(yaw, pitch).move_toward(Vector2(target_yaw, target_pitch), turn_speed * delta)
	yaw = next.x
	pitch = clampf(next.y, deg_to_rad(-down_limit), deg_to_rad(40 if crouched else 30))

func _process_modification_with_delta(delta: float) -> void:
	if not is_instance_valid(actor) or not actor.is_node_ready(): return
	var sk := get_skeleton()
	if actor.grab.phase == actor.grab.Phase.RELEASE and bite_pose.size() == sk.get_bone_count():
		# The victim is released on the tearing tick. Carry the last evaluated
		# bite into the rip, so the head tears away from the wound (and a severed
		# arm leaves with the mouth) instead of jumping to the recovery clip.
		var retained := 1.0 - smoothstep(.10, .34, actor.grab.elapsed)
		if retained > 0.0:
			for bone in sk.get_bone_count():
				sk.set_bone_pose(bone, sk.get_bone_pose(bone).interpolate_with(bite_pose[bone], retained))
			var rip := smoothstep(0.0, .12, actor.grab.elapsed) * retained
			var pull := sk.global_basis.inverse() * actor.global_basis * RIP_PULL
			_position_mouth(sk, mouth_position(sk).lerp(bite_mouth + pull, rip), face_direction(sk))
			tracking_weight = 0.0
			last_grip.clear()
			face_hold = 0.0
			_cache_contacts(sk)
			return
	var target: Node3D = actor.target_player
	var tracking := is_instance_valid(target) and WorldEntities.same_world(actor, target) and not actor.is_dead
	var direction := Vector3.ZERO
	if tracking:
		var at: Vector3 = target.camera.global_position if target.get("camera") is Camera3D else target.global_position + Vector3.UP
		if is_instance_valid(target.get("seated_in")): at = target.seated_in.seat_camera.global_position
		var face := sk.global_transform * face_position(sk)
		direction = actor.global_basis.inverse() * (at - face)
	var standing_grab: bool = not actor.crouched and actor.grab.phase in [actor.grab.Phase.REACH, actor.grab.Phase.HOLD, actor.grab.Phase.BITE]
	if tracking and standing_grab:
		var view: Vector3 = target.grab_control.hold_origin() if target.is_grabbed() else target.grab_contact_origin()
		direction = _standing_gaze_direction(sk, view)
	# Reach/hold keep the authored back posture; bite contact is solved below.
	# The neck looks down to a nearby player; locomotion retains its old cap.
	# A missed dive bites the air ahead before the face snaps back to the player.
	var missed: bool = actor.grab.phase == actor.grab.Phase.MISS
	var diving: bool = missed and actor.grab.elapsed < MISS_SNAP_SECONDS
	step_angles(direction, delta, tracking and not diving, actor.crouched, 70.0 if standing_grab else 25.0, WHIP_SPEED if missed else PI)
	# The rip and the escape stagger throw the head on their own; the face
	# finds the target again as those clips settle.
	var authored_head: bool = actor.grab.phase in [actor.grab.Phase.RELEASE, actor.grab.Phase.ESCAPE] and actor.grab.elapsed < actor.grab.DURATIONS[actor.grab.phase] - .22
	tracking_weight = move_toward(tracking_weight, 1.0 if tracking and not authored_head else 0.0, delta * 6.0)
	var biting: bool = is_instance_valid(actor.grab) and actor.grab.phase == actor.grab.Phase.BITE
	var desired := actor.global_basis * Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	_align_face(sk, desired, tracking_weight)
	_hold_face(sk, delta)
	if biting and is_instance_valid(actor.grab.victim):
		_solve_bite(sk)
	if is_instance_valid(actor.grab) and is_instance_valid(actor.grab.victim):
		var weight := 1.0
		var reaching: bool = actor.grab.phase == actor.grab.Phase.REACH
		var swing := Vector3.ZERO
		var anchor := Vector3.ZERO
		if reaching:
			var u := clampf(actor.grab.elapsed / actor.grab.reach_duration, 0.0, 1.0)
			weight = pow(clampf((u - REACH_COCK) / (1.0 - REACH_COCK), 0.0, 1.0), 1.6)
			swing = REACH_SWING * (1.0 - weight)
			anchor = actor.grab.update_reach_anchor()
		for side in [-1, 1]:
			var grip: Vector3 = actor.grab.victim.grab_contact_position(side, actor)
			if reaching:
				grip = actor.grab.head_grip(anchor, actor.global_basis, side) + actor.global_basis * Vector3(swing.x * side, swing.y, 0.0)
			if not actor.crouched: grip -= actor.global_basis.z * CLASP
			var victim_grab: Node = actor.grab.victim.grab_control
			var arm_weight: float = victim_grab.arm_grip_weight if actor.grab.victim.is_grabbed() else 0.0
			if arm_weight > 0.0:
				var target_sk: Skeleton3D = actor.grab.victim.get_node("Visuals").skeleton
				var bone := target_sk.find_bone("hand_L" if side > 0 else "spine_02")
				var at := target_sk.global_transform * target_sk.get_bone_global_pose(bone).origin
				grip = grip.lerp(at, arm_weight)
			elif biting and not is_instance_valid(actor.grab.victim.seated_in):
				# The jaws have the head: the hands take the chest and throw it.
				var target_sk: Skeleton3D = actor.grab.victim.get_node("Visuals").skeleton
				var chest := target_sk.global_transform * target_sk.get_bone_global_pose(target_sk.find_bone("spine_02")).origin
				grip = grip.lerp(chest + actor.global_basis.x * float(side) * BODY_GRIP, bite_weight(actor.grab.elapsed))
			_solve_arm(sk, side, grip, weight)
			last_grip[side] = actor.to_local(grip)
		last_grip_weight = weight
		let_go = 0.0
	elif not last_grip.is_empty():
		_let_go(sk, delta)
	if biting and is_instance_valid(actor.grab.victim):
		bite_pose.clear()
		for bone in sk.get_bone_count(): bite_pose.append(sk.get_bone_pose(bone))
		bite_mouth = mouth_position(sk)
	elif actor.grab.phase != actor.grab.Phase.RELEASE:
		bite_pose.clear()
	if not biting: head_latched = false
	_cache_contacts(sk)
	# Keep the breathing accent out of shoulder reach and occlusion checks.
	if not actor.grab.busy() and not actor.is_dead:
		var lift: float = actor.get_node("Audio").breath_lift()
		if lift > 0.0:
			var chest := sk.find_bone("spine_03")
			var pose := sk.get_bone_global_pose(chest)
			pose.basis = Basis(Vector3.LEFT, deg_to_rad(2.0) * lift) * pose.basis
			_set_global(sk, chest, pose)

func _hold_face(sk: Skeleton3D, delta: float) -> void:
	# The clip carries the body; the spine then brings the mouth to the same
	# place in the victim's view at any catching distance.
	var grab: Node = actor.grab
	if is_instance_valid(grab.victim) and not is_instance_valid(grab.victim.seated_in):
		if grab.phase == grab.Phase.REACH:
			last_eye = actor.to_local(grab.update_reach_anchor())
			var u: float = grab.elapsed / grab.reach_duration
			face_hold = smoothstep(0.0, .5, u)
			face_gap = lerpf(POUNCE_GAP, FACE_GAP, smoothstep(.4, 1.0, u))
		else:
			face_gap = lerpf(FACE_GAP, WINDUP_GAP, smoothstep(.70, .96, grab.elapsed)) if grab.phase == grab.Phase.HOLD else WINDUP_GAP
			# Where the victim is held up, not where the shaking throws them: the
			# face hangs still while they are thrown about in front of it.
			last_eye = actor.to_local(grab.victim.grab_control.hold_origin())
			face_hold = 1.0
	else:
		face_hold = move_toward(face_hold, 0.0, delta / .14)
	if face_hold <= 0.0: return
	var back := -last_eye.slide(Vector3.UP).normalized()
	var goal := sk.to_local(actor.to_global(last_eye + back * face_gap + Vector3.UP * FACE_RISE))
	var facing := face_direction(sk)
	if actor.crouched:
		# The crouch clip puts the chin above the eyes at close range. Re-aim
		# from the held position so the neck does not fold into the grille.
		var at := actor.global_basis * (-back * face_gap - Vector3.UP * FACE_RISE)
		facing = facing.slerp(at.normalized(), face_hold)
	_position_mouth(sk, mouth_position(sk).lerp(goal, face_hold), facing)

func _let_go(sk: Skeleton3D, delta: float) -> void:
	# Ease the hands out of their last grip instead of dropping them in one frame.
	let_go += delta
	var hold := 0.0
	var fade := .16
	var drift := Vector3.ZERO # Outward, up and back.
	match actor.grab.phase:
		actor.grab.Phase.MISS:
			# Both hands clap shut where the head was and are carried on by the dive.
			hold = .07
			fade = .20
			drift = Vector3(-.12, -.30, -.45) * smoothstep(0.0, .09, let_go)
		actor.grab.Phase.ESCAPE:
			drift = Vector3(.40, .10, .12) * smoothstep(0.0, .10, let_go)
	var weight := last_grip_weight * (1.0 - smoothstep(hold, hold + fade, let_go))
	if weight <= 0.0 or actor.is_dead:
		last_grip.clear()
		return
	for side: int in last_grip:
		_solve_arm(sk, side, actor.to_global(last_grip[side] + Vector3(drift.x * side, drift.y, drift.z)), weight)

func _cache_contacts(sk: Skeleton3D) -> void:
	for name in ["head", "upper_arm_L", "upper_arm_R", "hand_L", "hand_R"]:
		# Cache in skeleton space: physics can move the RV/actor between renders.
		world_positions[name] = sk.get_bone_global_pose(sk.find_bone(name)).origin
	world_positions["mouth"] = mouth_position(sk)
	world_positions["face"] = face_position(sk)
	world_positions["face_forward"] = face_position(sk) + sk.global_basis.inverse()*face_direction(sk)

func _standing_gaze_direction(sk: Skeleton3D, target: Vector3) -> Vector3:
	# Aiming changes the face position around the neck joints. Solve that small
	# parallax first, restore the animation, then apply the normal angular speed
	# limit. Never move a spine bone to compensate for eye contact.
	var original: Array[Quaternion] = []
	for name in BONES: original.append(sk.get_bone_pose_rotation(sk.find_bone(name)))
	var direction := actor.global_basis.inverse() * (target-sk.to_global(face_position(sk)))
	for iteration in 10:
		var y := clampf(atan2(-direction.x,-direction.z),-PI/2,PI/2)
		var p := clampf(atan2(direction.y,Vector2(direction.x,direction.z).length()),deg_to_rad(-70),deg_to_rad(30))
		var desired := Vector3(-sin(y)*cos(p),sin(p),-cos(y)*cos(p))
		_align_face(sk,actor.global_basis*desired,1)
		var next := (actor.global_basis.inverse()*(target-sk.to_global(face_position(sk)))).normalized()
		direction = desired.slerp(next,.5)
	for i in BONES.size(): sk.set_bone_pose_rotation(sk.find_bone(BONES[i]),original[i])
	return direction

func face_direction(sk: Skeleton3D) -> Vector3:
	var head := sk.find_bone("head")
	var local_forward := sk.get_bone_global_rest(head).basis.inverse() * Vector3.BACK
	return (sk.global_basis * sk.get_bone_global_pose(head).basis * local_forward).normalized()

func _align_face(sk: Skeleton3D, desired_world: Vector3, weight: float) -> void:
	# Correct the evaluated face, not an assumed upright animation. Crouching and
	# attacks bend the spine differently; an additive angle cannot cancel that.
	var from := sk.global_basis.inverse() * face_direction(sk)
	var to := sk.global_basis.inverse() * desired_world.normalized()
	var correction := Quaternion(from.normalized(), to.normalized())
	for i in BONES.size():
		var bone := sk.find_bone(BONES[i])
		var pose := sk.get_bone_global_pose(bone)
		pose.basis = Basis(Quaternion.IDENTITY.slerp(correction, WEIGHTS[i] * weight)) * pose.basis
		_set_global(sk, bone, pose)

static func bite_weight(seconds: float) -> float:
	# The wind-up is authored into the end of the hold; the lunge lands on the
	# clamp and stays there through the thrash.
	return smoothstep(.02, Grab.BITE_CONTACT, seconds)

func mouth_position(sk: Skeleton3D) -> Vector3:
	# v018 native mouth slit in imported rest space, converted to head-local.
	var head := sk.find_bone("head")
	var local := sk.get_bone_global_rest(head).affine_inverse() * Vector3(0, 2.013, .185)
	return sk.get_bone_global_pose(head) * local

func face_position(sk: Skeleton3D) -> Vector3:
	# The visible center between eyes and mouth, not the joint behind the jaw.
	var head := sk.find_bone("head")
	return sk.get_bone_global_pose(head) * (sk.get_bone_global_rest(head).affine_inverse() * Vector3(0,2.055,.19))

func _solve_bite(sk: Skeleton3D) -> void:
	var victim: Node3D = actor.grab.victim
	var view: Camera3D = victim.seated_in.seat_camera if is_instance_valid(victim.seated_in) else victim.camera
	var wound := Vector3.INF
	if actor.grab.bite_part == &"left_arm":
		wound = victim.get_node("Visuals").bite_contact(&"left_arm").origin
	_solve_face_contact(sk, view, bite_weight(actor.grab.elapsed), .055, wound)

func _solve_face_contact(sk: Skeleton3D, view: Camera3D, weight: float, clearance: float, wound := Vector3.INF) -> void:
	# Lower the torso to the victim's eye height instead of forcing a neck past
	# its downward limit. Aim/position the visible face, so close-up parallax
	# between the head joint and the front of the skull cannot misdirect it.
	var toward := (actor.global_position-view.global_position).slide(Vector3.UP).normalized()
	# Contact the cheek just below eye level so the muzzle stays in front of
	# the near plane; aiming the eye center at point-blank range folds the neck.
	var model_scale := sk.global_basis.get_scale().x
	var goal := sk.to_local(view.global_position + (toward * clearance - Vector3.UP * .04) * model_scale)
	var contact_facing := -toward
	if actor.grab.victim.is_grabbed():
		# The victim keeps the captured look-up angle. Bring the mouth into that
		# fixed view instead of forcing the camera to chase a lower contact point.
		var view_forward := -view.global_basis.z
		goal = sk.to_local(view.global_position + view_forward * MASK_CONTACT_GAP)
		var facing := actor.global_basis.inverse() * -view_forward
		var aim_yaw := clampf(atan2(-facing.x,-facing.z), -PI/2, PI/2)
		var aim_pitch := clampf(asin(clampf(facing.y,-1,1)), deg_to_rad(-25 if actor.crouched else -65), deg_to_rad(40 if actor.crouched else 30))
		contact_facing = actor.global_basis * Vector3(-sin(aim_yaw)*cos(aim_pitch),sin(aim_pitch),-cos(aim_yaw)*cos(aim_pitch))
	if wound.is_finite():
		goal = sk.to_local(wound)
		# Approach the shoulder from its front, rather than plunging vertically
		# through the victim's eye with the back of the skull and neck.
		contact_facing = ((wound - actor.global_position).slide(Vector3.UP).normalized() - Vector3.UP * .12).normalized()
	# Once the teeth close, the jaws stay where they closed: the hands throw the
	# victim against them, and a clamped head is twisted in place (see
	# follow_captor_head). The Raker itself never shakes.
	var tear := Grab.tear_progress(actor.grab.elapsed)
	var clamped: bool = tear > 0.0 and actor.grab.victim.is_grabbed()
	if clamped:
		var frame := view.get_parent() as Node3D # Seat-local, so a moving RV carries the bite.
		if not head_latched:
			head_latched = true
			latched_bite = frame.to_local(sk.to_global(goal))
			latched_facing = frame.global_basis.inverse() * contact_facing
		contact_facing = (frame.global_basis * latched_facing).normalized()
		goal = sk.to_local(frame.to_global(latched_bite))
	var target := mouth_position(sk).lerp(goal, weight)
	var bite_facing := face_direction(sk).slerp(contact_facing, weight).normalized()
	_position_mouth(sk, target, bite_facing)
	if clamped and not wound.is_finite():
		actor.grab.victim.grab_control.follow_captor_head(sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head")))

func _position_mouth(sk: Skeleton3D, target: Vector3, bite_facing: Vector3) -> void:
	var chain := ["spine_01", "spine_02", "spine_03"]
	var original: Array[Quaternion] = []
	for name in chain: original.append(sk.get_bone_pose_rotation(sk.find_bone(name)))
	for iteration in 24:
		for i in range(chain.size() - 1, -1, -1):
			var bone := sk.find_bone(chain[i])
			var pose := sk.get_bone_global_pose(bone)
			var from := mouth_position(sk) - pose.origin
			var to := target - pose.origin
			if minf(from.length_squared(), to.length_squared()) < .00001: continue
			pose.basis = Basis(Quaternion(from.normalized(), to.normalized())) * pose.basis
			_set_global(sk, bone, pose)
			var rotation := sk.get_bone_pose_rotation(bone)
			var angle := original[i].angle_to(rotation)
			var limit := deg_to_rad(55)
			if angle > limit:
				sk.set_bone_pose_rotation(bone, original[i].slerp(rotation, limit / angle))
		# Use the approach direction at contact: chasing a point centimeters from
		# the eyes creates an unstable near-field aim/position feedback loop.
		_align_face(sk, bite_facing, 1.0)

func _set_global(sk: Skeleton3D, bone: int, pose: Transform3D) -> void:
	var parent := sk.get_bone_parent(bone)
	var local := sk.get_bone_global_pose(parent).affine_inverse() * pose if parent >= 0 else pose
	# Preserve translation/scale: only the rotation is authorized to change.
	sk.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())

func _aim(sk: Skeleton3D, bone: int, child: int, point: Vector3) -> void:
	var pose := sk.get_bone_global_pose(bone)
	var from := sk.get_bone_global_pose(child).origin - pose.origin
	var to := point - pose.origin
	if from.length_squared() < .00001 or to.length_squared() < .00001: return
	pose.basis = Basis(Quaternion(from.normalized(), to.normalized())) * pose.basis
	_set_global(sk, bone, pose)

func _solve_arm(sk: Skeleton3D, side: int, contact: Vector3, weight: float) -> void:
	var suffix := "_R" if side > 0 else "_L"
	var upper := sk.find_bone("upper_arm" + suffix)
	var fore := sk.find_bone("forearm" + suffix)
	var hand := sk.find_bone("hand" + suffix)
	var shoulder := sk.get_bone_global_pose(upper).origin
	var elbow := sk.get_bone_global_pose(fore).origin
	var wrist := sk.get_bone_global_pose(hand).origin
	var target := wrist.lerp(sk.to_local(contact), weight)
	var length_a := shoulder.distance_to(elbow)
	var length_b := elbow.distance_to(wrist)
	var direction := (target - shoulder).normalized()
	var distance := clampf(target.distance_to(shoulder), .02, length_a + length_b - .001)
	var along := (length_a * length_a - length_b * length_b + distance * distance) / (2 * distance)
	var height := sqrt(maxf(0, length_a * length_a - along * along))
	var up := is_instance_valid(actor.grab.victim) and is_instance_valid(actor.grab.victim.seated_in)
	var down := sk.global_basis.inverse() * ((Vector3.UP if up else Vector3.DOWN * .5) + actor.global_basis.x * float(side) * (.75 if up else .9))
	var bend := down.slide(direction).normalized()
	if not up:
		# Swing the elbow out of the clip pose together with the hand.
		var relaxed := (elbow - shoulder).slide(direction).normalized()
		var eased := relaxed.lerp(bend, smoothstep(0.0, .4, weight))
		if eased.length_squared() > .01: bend = eased.normalized()
	var elbow_target := shoulder + direction * along + bend * height
	if up:
		var model_scale := sk.global_basis.get_scale().x
		var path: Dictionary = actor.grab.arm_path(sk.to_global(shoulder), sk.to_global(target), Vector2(length_a, length_b) * model_scale, actor.global_basis, side, actor.grab.victim)
		if not path.blocked.is_empty():
			var clavicle := sk.get_bone_parent(upper)
			var original := sk.get_bone_pose_rotation(clavicle)
			var seat: Node3D = actor.grab.victim.seated_in
			var outward: Vector3 = seat.global_basis.x * (-1.0 if seat.to_local(sk.to_global(shoulder)).x < 0.0 else 1.0)
			# At the deepest shoulder bite the upper arm starts just behind the
			# seatback. Rotate the clavicle to lift/clear that corner; moving only
			# the elbow cannot clear it. Bone lengths and the torso stay intact.
			_aim(sk, clavicle, upper, shoulder + sk.global_basis.inverse() * (outward * .08 + Vector3.UP * .08))
			var rotation := sk.get_bone_pose_rotation(clavicle)
			var angle := original.angle_to(rotation)
			if angle > deg_to_rad(25): sk.set_bone_pose_rotation(clavicle, original.slerp(rotation, deg_to_rad(25) / angle))
			shoulder = sk.get_bone_global_pose(upper).origin
			direction = (target - shoulder).normalized()
			distance = clampf(target.distance_to(shoulder), .02, length_a + length_b - .001)
			path = actor.grab.arm_path(sk.to_global(shoulder), sk.to_global(target), Vector2(length_a, length_b) * model_scale, actor.global_basis, side, actor.grab.victim)
		elbow_target = sk.to_local(path.elbow)
	_aim(sk, upper, fore, elbow_target)
	_aim(sk, fore, hand, shoulder + direction * distance)
	# Cup both sides of the head with fingers wrapping toward its back.
	_orient_grip(sk, side, fore, hand, weight)

func _hand_frame(sk: Skeleton3D, side: int, rest: bool) -> Basis:
	var suffix := "_R" if side > 0 else "_L"
	var hand := sk.find_bone("hand"+suffix)
	var middle := sk.find_bone("middle_01"+suffix)
	var index := sk.find_bone("index_01"+suffix)
	var h := sk.get_bone_global_rest(hand) if rest else sk.get_bone_global_pose(hand)
	var m := sk.get_bone_global_rest(middle) if rest else sk.get_bone_global_pose(middle)
	var ix := sk.get_bone_global_rest(index) if rest else sk.get_bone_global_pose(index)
	var fingers := (m.origin-h.origin).normalized()
	# The old sign described the BACK of this mesh's hands, not their palms.
	var palm := fingers.cross(ix.origin-m.origin).normalized()*float(-side)
	return Basis(fingers.cross(palm).normalized(), fingers, palm)

func _orient_grip(sk: Skeleton3D, side: int, fore: int, hand: int, weight: float) -> void:
	var palm := (sk.global_basis.inverse() * (-actor.global_basis.x * float(side))).normalized()
	var fingers := (sk.global_basis.inverse() * (Vector3.UP*.8-actor.global_basis.z*.6)).normalized()
	var fore_pose := sk.get_bone_global_pose(fore)
	var axis := (sk.get_bone_global_pose(hand).origin-fore_pose.origin).normalized()
	var current := _hand_frame(sk,side,false).z.slide(axis).normalized()
	var desired := palm.slide(axis).normalized()
	if current.length_squared() > .001 and desired.length_squared() > .001:
		var twist := current.signed_angle_to(desired,axis)
		fore_pose.basis = Basis(axis,twist*.65*weight)*fore_pose.basis
		_set_global(sk,fore,fore_pose)
	var rest_frame := sk.get_bone_global_rest(hand).basis.inverse()*_hand_frame(sk,side,true)
	var goal := Basis(fingers.cross(palm).normalized(),fingers,palm)*rest_frame.inverse()
	var pose := sk.get_bone_global_pose(hand)
	pose.basis = Basis(pose.basis.get_rotation_quaternion().slerp(goal.get_rotation_quaternion(),weight))
	_set_global(sk,hand,pose)
	# Flex in each finger's anatomical palm plane, independent of wrist roll.
	# A world-down target can hyperextend a joint during partial grip blending.
	var suffix := "_R" if side > 0 else "_L"
	var actual_palm := _hand_frame(sk,side,false).z
	for finger in ["index", "middle", "ring", "pinky"]:
		var base := sk.find_bone(finger+"_01"+suffix)
		var joint := sk.find_bone(finger+"_02"+suffix)
		var digit := sk.get_bone_global_pose(joint)
		var proximal := (digit.origin-sk.get_bone_global_pose(base).origin).normalized()
		var inward := actual_palm.slide(proximal).normalized()
		var tip_direction := proximal*cos(PI/4)+inward*sin(PI/4)
		var curl := Quaternion(digit.basis.y.normalized(), tip_direction)
		digit.basis = Basis(Quaternion.IDENTITY.slerp(curl, weight))*digit.basis
		_set_global(sk,joint,digit)
