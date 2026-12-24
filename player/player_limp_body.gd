extends Node
## The survivor's body while a Raker holds it up by the head: a light ragdoll of
## swinging points under the gripped skull. Presentation only. The controller, its
## collision and the grab rules stay where they were, and a death hands this pose
## to the full physics ragdoll. Points are kept relative to the controller, so a
## moving RV carries them.
const RakerPose := preload("res://enemies/raker_pose_modifier.gd")
const GRAVITY := 9.8
const DAMPING := .985
const SUBSTEPS := 2
const LIMP_SECONDS := .14 # From the caught pose to hanging.
const LAND_SECONDS := .32 # From hanging back to the animated pose.
const TURN_RATE := 11.0 # The hanging body swings round to the captor.
const SKIN := .06
const CAPTOR_CLEARANCE := .30
const HEAD_PITCH := deg_to_rad(28)
const BITE_PRESS := .12 # The bitten head is pushed up against the teeth.
const TORSO_SWING := deg_to_rad(65)
const FLIP := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)) # The rig faces +Z.
const LIMBS := {
	"arm_L": ["upper_arm_L", "forearm_L", "hand_L"], "arm_R": ["upper_arm_R", "forearm_R", "hand_R"],
	"leg_L": ["thigh_L", "shin_L", "foot_L"], "leg_R": ["thigh_R", "shin_R", "foot_R"]}
var actor: CharacterBody3D
var skeleton: Skeleton3D
var active := false
var offset := Vector3.ZERO # Drop left after the release, world metres.
var facing := 0.0
var points: Dictionary = {}
var previous: Dictionary = {}
var step := 1.0 / 120.0
var hung := 0.0
var landing := -1.0
var drop := Vector3.ZERO
var held_pose: Array[Transform3D] = []
var held_pelvis := Transform3D.IDENTITY
var view_offset := Vector3.ZERO
var view_written := Vector3.INF
var chest := Basis.IDENTITY
var hips := Basis.IDENTITY

func _ready() -> void:
	process_physics_priority = 1 # Follows locomotion in tree order; precedes the carried item.
	actor = get_parent().get_parent() as CharacterBody3D
	skeleton = get_parent().skeleton
	set_physics_process(actor != null)

func begin() -> void:
	reset()
	active = true
	hung = 0.0
	facing = actor.global_rotation.y
	held_pose.clear()
	for bone in skeleton.get_bone_count(): held_pose.append(skeleton.get_bone_pose(bone))
	for bone_name: String in ["pelvis", "forearm_L", "hand_L", "forearm_R", "hand_R", "shin_L", "foot_L", "shin_R", "foot_R"]:
		points[bone_name] = _world_bone(bone_name) - actor.global_position
		previous[bone_name] = points[bone_name] - actor.velocity.limit_length(3.0) * step
	hips = Basis(Vector3.UP, facing)
	chest = hips

func reset() -> void:
	active = false
	landing = -1.0
	offset = Vector3.ZERO
	view_offset = Vector3.ZERO
	view_written = Vector3.INF

## Lets go: the body falls the rest of the way and finds its feet again.
func release(from: Vector3) -> void:
	active = false
	landing = 0.0
	drop = from
	offset = from
	held_pose.clear()
	for bone in skeleton.get_bone_count(): held_pose.append(skeleton.get_bone_pose(bone))
	held_pelvis = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("pelvis"))
	held_pelvis.origin -= actor.global_position + drop

func velocity() -> Vector3:
	return ((points["pelvis"] - previous["pelvis"]) / step).limit_length(4.0) if active else Vector3.ZERO

## Where the hanging torso would stand, for whatever it still holds.
func frame() -> Transform3D:
	if not active: return actor.global_transform
	var rest: Vector3 = get_parent().get_node("Locomotion").camera_rest_position
	var turn := Basis(Vector3.UP, facing)
	return Transform3D(turn, actor.camera.global_position - turn * rest)

func _physics_process(delta: float) -> void:
	if actor.is_player_dead: return # The pose belongs to the ragdoll.
	if active:
		if not actor.is_grabbed() or delta <= 0.0: return
		hung += delta
		_swing(delta)
		_pose(smoothstep(0.0, LIMP_SECONDS, hung))
	elif landing >= 0.0: _land(delta)

func _world_bone(bone_name: String) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name)).origin

func _rest(bone_name: String) -> Vector3:
	# Standing rest position with the body facing -Z.
	return FLIP * skeleton.get_bone_global_rest(skeleton.find_bone(bone_name)).origin

func _skull() -> Vector3:
	# The head joint behind the gripped eyes, relative to the controller.
	var eye: Vector3 = get_parent().get_node("Locomotion").camera_rest_position
	var joint: Vector3 = get_parent().position + _rest("head") - eye
	var grab: Node = actor.grab_control.captor.grab
	if grab.phase == grab.Phase.BITE and grab.bite_part == &"head": joint.z -= BITE_PRESS * RakerPose.bite_weight(grab.elapsed)
	return actor.camera.global_position + _head_frame() * joint - actor.global_position

func _head_frame() -> Basis:
	# The gripped head cannot fold down as far as eyes turned to a torn shoulder.
	var view: Vector3 = actor.camera.global_basis.orthonormalized().get_euler()
	return Basis.from_euler(Vector3(clampf(view.x, -HEAD_PITCH, HEAD_PITCH), view.y, view.z))

func _upright(up: Vector3) -> Basis:
	var right := (Basis(Vector3.UP, facing).x).slide(up).normalized()
	return Basis(right, up, right.cross(up))

static func _within(direction: Vector3, axis: Vector3, limit: float) -> Vector3:
	var angle := axis.angle_to(direction)
	if angle <= limit: return direction
	var around := axis.cross(direction)
	if around.length_squared() < .000001: return axis
	return axis.rotated(around.normalized(), limit)

func _swing(delta: float) -> void:
	var view: Vector3 = -actor.camera.global_basis.z
	if Vector2(view.x, view.z).length() > .1:
		facing = lerp_angle(facing, atan2(-view.x, -view.z), 1.0 - exp(-TURN_RATE * delta))
	step = delta / SUBSTEPS
	var control: Node = actor.grab_control
	var captor: Node3D = control.captor
	var fling := Vector3.DOWN * GRAVITY
	if captor.grab.phase == captor.grab.Phase.BITE:
		fling += captor.global_basis.x * control.shake_side() * (control.ARM_FLING if captor.grab.bite_part == &"left_arm" else control.BITE_FLING)
	var skull := _skull()
	for _i in SUBSTEPS:
		for key: String in points:
			var at: Vector3 = points[key]
			points[key] = at + (at - previous[key]) * DAMPING + fling * step * step
			previous[key] = at
		_constrain(skull)
	_collide(skull, captor)

func _constrain(skull: Vector3) -> void:
	var spine := _within((points["pelvis"] - skull).normalized(), Vector3.DOWN, TORSO_SWING)
	points["pelvis"] = skull + spine * _rest("head").distance_to(_rest("pelvis"))
	hips = _upright(-spine)
	chest = _upright((-spine).slerp(_head_frame().y, .25).normalized())
	for limb: String in LIMBS:
		var bones: Array = LIMBS[limb]
		var leg := limb.begins_with("leg")
		var body := hips if leg else chest
		var root := _limb_root(bones[0], skull)
		var ahead := -body.z
		# Hips hardly bend back and shoulders swing wide. Knees fold back, elbows forward.
		var axis := (-body.y + ahead * (.45 if leg else .15)).normalized()
		var upper := _within((points[bones[1]] - root).normalized(), axis, deg_to_rad(62 if leg else 80))
		var joint := root + upper * _rest(bones[0]).distance_to(_rest(bones[1]))
		var lower: Vector3 = (points[bones[2]] - joint).normalized()
		var fold := ahead.slide(upper).normalized() * (-1.0 if leg else 1.0)
		var wrong := lower.dot(fold)
		if wrong < 0.0: lower = (lower - fold * wrong).normalized()
		lower = _within(lower, upper, deg_to_rad(125))
		points[bones[1]] = joint
		points[bones[2]] = joint + lower * _rest(bones[1]).distance_to(_rest(bones[2]))

func _limb_root(bone_name: String, skull: Vector3) -> Vector3:
	if bone_name.begins_with("thigh"): return points["pelvis"] + hips * (_rest(bone_name) - _rest("pelvis"))
	return skull + chest * (_rest(bone_name) - _rest("head"))

func _collide(skull: Vector3, captor: Node3D) -> void:
	var space := actor.get_world_3d().direct_space_state
	var base := actor.global_position
	var away := (base - captor.global_position).slide(Vector3.UP).normalized()
	for key: String in points:
		var from := base + skull
		var to: Vector3 = base + points[key]
		var exclude: Array[RID] = [actor.get_rid()]
		if captor is CollisionObject3D: exclude.append(captor.get_rid())
		var query := PhysicsRayQueryParameters3D.create(from, to + (to - from).normalized() * SKIN, 1, exclude)
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit.normal != Vector3.ZERO: to = hit.position + hit.normal * SKIN
		# The body knocks against the Raker's front instead of passing through it.
		# Loose arms may brush it.
		var gap := (to - captor.global_position).dot(away)
		if gap < CAPTOR_CLEARANCE and not key.begins_with("forearm") and not key.begins_with("hand"): to += away * (CAPTOR_CLEARANCE - gap)
		var moved: Vector3 = to - base - points[key]
		if moved.length_squared() > .000001:
			points[key] += moved
			previous[key] = previous[key].lerp(points[key], .4)

func _pose(weight: float) -> void:
	var skull := _skull()
	var head: Basis = _head_frame()
	var frames := {
		"pelvis": hips, "spine_01": hips.slerp(chest, .5), "spine_02": chest, "clavicle_L": chest, "clavicle_R": chest,
		"neck_01": chest.slerp(head, .35), "neck_02": chest.slerp(head, .7), "head": head}
	for limb: String in LIMBS:
		var bones: Array = LIMBS[limb]
		var body := hips if limb.begins_with("leg") else chest
		var at := _limb_root(bones[0], skull)
		for i in 2:
			var straight := (body * (_rest(bones[i + 1]) - _rest(bones[i]))).normalized()
			var toward: Vector3 = (points[bones[i + 1]] - at).normalized()
			frames[bones[i]] = Basis(Quaternion(straight, toward)) * body
			at = points[bones[i + 1]]
		frames[bones[2]] = frames[bones[1]] * Basis(Vector3.RIGHT, deg_to_rad(-38 if limb.begins_with("leg") else 0)) # Toes droop.
	var to_rig := skeleton.global_basis.orthonormalized().inverse()
	var global: Array[Transform3D] = []
	var pose: Array[Transform3D] = []
	for bone in skeleton.get_bone_count():
		var bone_name := String(skeleton.get_bone_name(bone))
		var parent := skeleton.get_bone_parent(bone)
		var above: Transform3D = global[parent] if parent >= 0 else Transform3D.IDENTITY
		var local: Transform3D = skeleton.get_bone_rest(bone) if frames.has(bone_name) or parent < 0 else held_pose[bone]
		if frames.has(bone_name):
			local.basis = above.basis.inverse() * to_rig * frames[bone_name] * FLIP * skeleton.get_bone_global_rest(bone).basis
		pose.append(local)
		global.append(above * local)
	# Hang the chain from the skull: everything below the root moves as one.
	var pelvis := skeleton.find_bone("pelvis")
	var target := skeleton.to_local(actor.global_position + skull)
	pose[pelvis].origin += global[skeleton.get_bone_parent(pelvis)].basis.inverse() * (target - global[skeleton.find_bone("head")].origin)
	for bone in pose.size():
		_set_pose(bone, held_pose[bone].orthonormalized().interpolate_with(pose[bone].orthonormalized(), weight))

func _set_pose(bone: int, pose: Transform3D) -> void:
	skeleton.set_bone_pose_position(bone, pose.origin)
	skeleton.set_bone_pose_rotation(bone, pose.basis.get_rotation_quaternion())

func _land(delta: float) -> void:
	landing += delta
	if actor.is_grabbed() or actor.is_crawling() or is_instance_valid(actor.seated_in) or actor.locomotion_state != actor.LocomotionState.NORMAL:
		_lift_view(Vector3.ZERO)
		reset()
		return
	var fallen := .5 * GRAVITY * landing * landing
	offset = drop.slide(Vector3.UP) * (1.0 - smoothstep(0.0, .22, landing)) + Vector3.UP * maxf(0.0, drop.y - fallen)
	var weight := 1.0 - smoothstep(0.0, LAND_SECONDS, landing)
	var pelvis := skeleton.find_bone("pelvis")
	var standing := skeleton.global_transform * skeleton.get_bone_global_pose(pelvis)
	var hanging := Transform3D(held_pelvis.basis, actor.global_position + held_pelvis.origin)
	var body := standing.orthonormalized().interpolate_with(hanging.orthonormalized(), weight)
	body.origin += offset
	var above := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.get_bone_parent(pelvis))
	for bone in held_pose.size():
		if bone == pelvis or skeleton.get_bone_parent(bone) < 0: continue
		skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(held_pose[bone].basis.get_rotation_quaternion(), weight))
	_set_pose(pelvis, (above.affine_inverse() * body).orthonormalized())
	_lift_view(offset)
	if landing >= LAND_SECONDS and offset.length_squared() < .000001: reset()

## Keeps the eyes in the falling head. Locomotion rewrites the camera most ticks;
## when it did not, last tick's share comes off first.
func carry_view() -> void:
	if landing >= 0.0: _lift_view(offset)

func _lift_view(world: Vector3) -> void:
	var view: Camera3D = actor.camera
	if view.position.is_equal_approx(view_written): view.position -= view_offset
	view_offset = actor.global_basis.inverse() * world
	view.position += view_offset
	view_written = view.position
