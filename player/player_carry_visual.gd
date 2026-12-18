extends Node
## Arm-only overlay, evaluated after locomotion. Never modifies rest poses or physics.
## Restore before the next animation sample so blends cannot accumulate IK offsets.
const FlatGrip := preload("res://player/player_flat_grip.gd")
const DRIVING_GRIP_SECONDS := .30
const WRAP_MIN_ASPECT := 1.25
const WRAP_MIN_ROUNDNESS := .76
const WRAP_MIN_DIAMETER := .014
const WRAP_MAX_DIAMETER := .105
const PINCH_SMALL_LENGTH := .16
const PINCH_FLAT_LENGTH := .22
const PINCH_FLAT_ASPECT := .27
const FINGER_CLEARANCE := .012

var actor: CharacterBody3D
var skeleton: Skeleton3D
var base_rotations: Dictionary = {}
var item: Node3D
var item_hold_transform := Transform3D.IDENTITY
var bounds := AABB()
var surface_grips: Dictionary = {}
var right_weight := 0.0
var left_weight := 0.0
var phase := 0.0
var grip_right := Vector3.ZERO
var grip_left := Vector3.ZERO
var hand_frames: Dictionary = {}
var grip_hand_bases: Dictionary = {}
var grip_kind := "small"
var grip_style := Item.GripStyle.AUTO
var item_bounds := AABB()
var wrap_tube := AABB()
var wrap_axis := Vector3.AXIS_Y
var wrap_radius := 0.0
var wrap_frame := Basis.IDENTITY
var flat_grips: Dictionary[String, FlatGrip] = {}
var active_hand := "R"
var driving_item_id := -1
var driving_grip_elapsed := 0.0
var driving_grip_start := Vector3.ZERO
var driving_palm := Vector3.ZERO

func _ready() -> void:
	process_physics_priority = 2
	actor = get_parent().get_parent() as CharacterBody3D
	skeleton = get_parent().skeleton
	for side in ["L", "R"]:
		hand_frames[side] = _rest_hand_frame(side)
	set_physics_process(actor != null)

func clear_pose() -> void:
	for bone: int in base_rotations:
		skeleton.set_bone_pose_rotation(bone, base_rotations[bone])
	base_rotations.clear()

func reset() -> void:
	base_rotations.clear()
	right_weight = 0.0
	left_weight = 0.0
	item = null
	surface_grips.clear()
	grip_hand_bases.clear()
	grip_kind = "small"
	grip_style = Item.GripStyle.AUTO
	driving_item_id = -1

func prepare_current_pose() -> void:
	# Slot changes can happen between physics ticks. Solve from the current
	# animation sample on foot. In the seat, wait for the next driving pose.
	if actor.seated_in != null: return
	clear_pose()
	_physics_process(0.0)

func _physics_process(delta: float) -> void:
	if actor.is_player_dead: return # Preserve the evaluated pose for ragdoll handoff.
	var held: Node3D = actor.held_item_node
	var driver: Node = get_parent().get_node("Locomotion")
	var grabbed: bool = actor.is_grabbed()
	var seated: bool = actor.seated_in != null
	var blocked := false
	if not seated:
		blocked = actor.sleep.active() or actor.locomotion_state == actor.LocomotionState.CLIMBING or driver.climb_exit_remaining > 0.0
		blocked = blocked or not actor.can_use_hands() or (actor.is_crawling() and Vector2(actor.velocity.x, actor.velocity.z).length() > .06)
	var carrying: bool = is_instance_valid(held) and (actor.can_hold_item_while_driving() if seated else not blocked)
	var drives_right: bool = seated and not grabbed and actor.body_state.has_part(&"right_arm")
	if not drives_right: driving_item_id = -1
	var large: bool = carrying and bool(actor.inventory.active_item().get("is_large", false))
	var pistol: bool = carrying and held is Pistol and not grabbed
	# Arm weights fade after unequipping, but the preview may already be freed.
	# Only a currently carried pistol can own the special wrist orientation.
	if not pistol and grip_kind == "pistol": grip_kind = "small"
	if large and not actor.can_use_hands(2): carrying = false
	active_hand = "R" if actor.body_state.has_part(&"right_arm") else "L"
	if grabbed:
		_grab_arms(not seated and is_instance_valid(held))
		# Free hands belong entirely to the grab pose, with no stale carry blend
		# overriding it (including the support hand of a normally two-hand prop).
		if not carrying or active_hand != "R": right_weight = 0.0
		if not carrying or active_hand != "L": left_weight = 0.0
	# A visible item always has a full-strength grip. Only released arms fade
	# back to locomotion; blending a holding arm lets the item leave its palm.
	var holding_right := carrying and (active_hand == "R" or pistol)
	var holding_left := carrying and ((large and not grabbed) or active_hand == "L" or pistol)
	if seated:
		right_weight = 1.0 if holding_right else 0.0
		left_weight = 0.0
	else:
		right_weight = 1.0 if holding_right else move_toward(right_weight, 0.0, delta * 7.0)
		left_weight = 1.0 if holding_left else move_toward(left_weight, 0.0, delta * 7.0)
	# Keep grip pose and held simulation while placement hides the real model.
	if blocked:
		if is_instance_valid(held): held.hide()
		right_weight = 0.0
		left_weight = 0.0
		return
	if carrying:
		if item != held:
			grip_hand_bases.clear()
			item = held
			flat_grips.clear()
			bounds = _held_bounds(item)
			var ordinary := item is Item and not item is Pistol and not item is Flashlight and not large and not item.has_method("held_support_center") and not item.has_method("set_held")
			ordinary = ordinary and (item.definition == null or not item.definition.requires_rv_connection)
			grip_style = Item.GripStyle.AUTO
			if ordinary:
				item_bounds = _held_bounds(item, item)
				grip_style = resolve_grip_style(item.grip_style, item_bounds)
				wrap_axis = _longest_axis(item_bounds.size)
				if grip_style == Item.GripStyle.WRAP:
					wrap_tube = _wrap_tube_bounds()
					wrap_radius = maxf(wrap_tube.size[(wrap_axis + 1) % 3], wrap_tube.size[(wrap_axis + 2) % 3]) * .5
			surface_grips = _surface_grips(item) if not item is Pistol and not item is Flashlight and not item.has_method("held_support_center") and not item.has_method("set_held") else {}
			if item.has_method("set_held"):
				# The corpse grip is full size; never scale its live physical skeleton.
				bounds = AABB(Vector3(-.2, -.15, -.15), Vector3(.4, .3, .3))
			# Keep world dimensions, even when the held silhouette blocks the view.
			item_hold_transform = item.transform
		grip_kind = "pistol" if pistol else ("round" if held is Flashlight else ("large" if large else "small"))
		if not grabbed and not seated and not actor.is_crawling():
			if grip_style == Item.GripStyle.WRAP:
				grip_kind = "wrap"
			elif grip_style in [Item.GripStyle.PINCH, Item.GripStyle.PALM] and item.grip_style != Item.GripStyle.AUTO:
				grip_kind = "flat"
				if not flat_grips.has(active_hand):
					flat_grips[active_hand] = FlatGrip.new(item, item_bounds, _source_meshes(item), active_hand)
		if pistol: _update_pistol(delta)
		else: _update_item(delta, large)
	if seated:
		if drives_right: _drive_right_arm(driver.driving.right_wheel_contact, holding_right, delta)
	else:
		if right_weight > 0.0 and actor.body_state.has_part(&"right_arm"): _arm("R", grip_right, right_weight, holding_right)
		if left_weight > 0.0 and actor.body_state.has_part(&"left_arm"): _arm("L", grip_left, left_weight, holding_left)
	if pistol:
		for side in ["R", "L"]:
			if actor.body_state.has_part(&"right_arm" if side == "R" else &"left_arm"):
				_pose_pistol_hand(side, right_weight if side == "R" else left_weight)
	if carrying: _seat_grip_contacts(large and not grabbed)
	if carrying and grip_kind == "round":
		_align_flashlight()
		var body := item.get_node("Body") as MeshInstance3D
		var box := body.get_aabb()
		var tube := body.global_transform.translated_local(box.get_center())
		_pose_flashlight_fingers(tube, maxf(box.size.x, box.size.z) * .5)
	if carrying and grip_kind == "wrap":
		_pose_wrap_digits(Transform3D(wrap_frame, item.to_global(wrap_tube.get_center())))
	if carrying and grip_kind == "flat": _pose_flat_digits(flat_grips[active_hand])
	if is_instance_valid(held): held.visible = carrying and not actor.is_placing_equipment()

func _drive_right_arm(wheel_contact: Vector3, holding: bool, delta: float) -> void:
	var next_item_id := item.get_instance_id() if holding else 0
	if driving_item_id != next_item_id:
		# Start from the last solved palm so changing slots mid-motion is continuous.
		driving_grip_start = actor.to_local(wheel_contact) if driving_item_id == -1 else driving_palm
		driving_grip_elapsed = DRIVING_GRIP_SECONDS if driving_item_id == -1 and not holding else 0.0
		driving_item_id = next_item_id
	driving_grip_elapsed = minf(driving_grip_elapsed + delta, DRIVING_GRIP_SECONDS)
	var weight := smoothstep(0.0, DRIVING_GRIP_SECONDS, driving_grip_elapsed)
	var target := grip_right if holding else wheel_contact
	_arm("R", actor.to_global(driving_grip_start).lerp(target, weight), 1.0, holding)
	driving_palm = actor.to_local(_palm_position("R"))

func _seat_grip_contacts(two_hands: bool) -> void:
	# Reach clamping can leave even a full-strength IK palm short of its target.
	# Seat the shared item frame on the solved palm before publishing it; both
	# the source mesh and first-person copies then follow the same real contact.
	if item is Pistol or item.has_method("held_support_center") or item.has_method("set_held"): return
	if item is Item and item.definition != null and item.definition.requires_rv_connection: return
	var sides: Array[String] = [active_hand]
	if two_hands: sides.push_front("L" if active_hand == "R" else "R")
	for iteration in 4:
		var seated := true
		for side in sides:
			var target := grip_right if side == "R" else grip_left
			var correction := _palm_position(side) - target
			if correction.length_squared() <= .00000001: continue
			seated = false
			item.get_parent().global_position += correction
			grip_right += correction
			grip_left += correction
			for other in sides:
				if other != side: _arm(other, grip_right if other == "R" else grip_left, 1.0, true)
		if seated: break

func _palm_position(side: String) -> Vector3:
	var hand := skeleton.find_bone("hand_" + side)
	var rest := skeleton.get_bone_global_rest(hand)
	var middle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
	var frame: Basis = hand_frames[side]
	var normal := frame.y.cross(frame.x) * (1.0 if side == "L" else -1.0)
	var offset := rest.basis.inverse() * ((middle - rest.origin) * .72 + normal * .014)
	return skeleton.global_transform * (skeleton.get_bone_global_pose(hand) * offset)

func _update_pistol(delta: float) -> void:
	var weapon: Node = actor.weapon
	var aim: float = weapon.aim_weight
	var kick: float = weapon.recoil
	var reload: float = 1.0 - weapon.reload_remaining / PistolRules.RELOAD_SECONDS if weapon.reload_remaining > 0.0 else 0.0
	var reload_arc := sin(reload * PI)
	var side := 1.0 if active_hand == "R" else -1.0
	phase += delta * 7.0
	var speed := minf(Vector2(actor.velocity.x, actor.velocity.z).length(), 1.0)
	var offset := Vector3(.10 * side, -.19, -.38).lerp(Vector3(0, -.077, -.42), aim)
	# Above shoulder height, draw the elbows in. Retraction along the view
	# axis preserves the sight line without stretching either real arm.
	var raised: float = smoothstep(.35, 1.0, actor.camera.rotation.x)
	offset.x *= 1.0 - raised * .85
	offset.z += raised * .23
	offset.y += raised * .03 * (1.0 - aim)
	# Looking down lowers the gun toward the waist instead of folding both
	# elbows above the shoulders. Reach fitting still bounds this extension.
	offset.z -= smoothstep(.15, 1.1, -actor.camera.rotation.x) * .35
	offset += Vector3(sin(phase) * .003, cos(phase * 2.0) * .003, 0) * speed * (1.0 - aim)
	offset += Vector3(0, -.055 * reload_arc, .024 * kick + .04 * reload_arc)
	var pose: Transform3D = actor.camera.global_transform * Transform3D(Basis.from_euler(Vector3(kick * .10, 0, side * reload_arc * -.22)), offset)
	pose = _fit_pistol_reach(pose, reload_arc)
	item.get_parent().global_transform = pose
	item.transform = Transform3D.IDENTITY
	grip_right = item.to_global(_pistol_grip("R", reload_arc))
	grip_left = item.to_global(_pistol_grip("L", reload_arc))

func _pistol_grip(side: String, reload_arc: float) -> Vector3:
	var handed := 1.0 if side == "R" else -1.0
	return Vector3(.025 * handed, -.023, .047) if side == active_hand else Vector3(.028 * handed, -.023 - .055 * reload_arc, .027)

func _fit_pistol_reach(pose: Transform3D, reload_arc: float) -> Transform3D:
	# Translate along the barrel within the intersection of both arm reaches.
	# Clamping wrists inside IK alone would leave the palms behind the gun.
	var local := skeleton.global_transform.affine_inverse() * pose
	var direction := -local.basis.z.normalized()
	var minimum := -INF
	var maximum := INF
	for side in ["R", "L"]:
		if not actor.body_state.has_part(&"right_arm" if side == "R" else &"left_arm"): continue
		var upper := skeleton.find_bone("upper_arm_" + side)
		var lower := skeleton.find_bone("forearm_" + side)
		var hand := skeleton.find_bone("hand_" + side)
		var rest := skeleton.get_bone_global_rest(hand)
		var elbow := skeleton.get_bone_global_rest(lower).origin
		var reach := skeleton.get_bone_global_rest(upper).origin.distance_to(elbow) + elbow.distance_to(rest.origin) - .015
		var middle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
		var frame: Basis = hand_frames[side]
		var normal := frame.y.cross(frame.x) * (1.0 if side == "L" else -1.0)
		var palm := rest.basis.inverse() * ((middle - rest.origin) * .72 + normal * .014)
		var hand_basis := local.basis * Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT) * frame.inverse() * rest.basis
		var wrist := local * _pistol_grip(side, reload_arc) - hand_basis * palm
		var from_shoulder := wrist - skeleton.get_bone_global_pose(upper).origin
		var along := from_shoulder.dot(direction)
		var radius := sqrt(maxf(0.0, along * along + reach * reach - from_shoulder.length_squared()))
		minimum = maxf(minimum, -along - radius)
		maximum = minf(maximum, -along + radius)
	if minimum <= maximum:
		pose.origin -= pose.basis.z * clampf(0.0, minimum, maximum)
	return pose

func _pose_pistol_hand(side: String, weight: float) -> void:
	var hand := skeleton.find_bone("hand_" + side)
	var desired := _pistol_hand_basis(side)
	_align_pistol_elbow(side, weight)
	_set_global_rotation(hand, desired.orthonormalized().get_rotation_quaternion(), weight)
	var old_hand := active_hand
	active_hand = side
	var inward := -1.0 if side == "R" else 1.0
	for finger in ["index", "middle", "ring", "pinky"]:
		var first := skeleton.find_bone(finger + "_01_" + side)
		var second := skeleton.find_bone(finger + "_02_" + side)
		var trigger: bool = finger == "index" and side == old_hand
		_finger_world_direction(first, item.global_basis * Vector3(inward * .25, -.10, -1.0), weight)
		_finger_world_direction(second, item.global_basis * Vector3(inward, -.1, -.20 if trigger else .20), weight)
	_finger_world_direction(skeleton.find_bone("thumb_01_" + side), item.global_basis * Vector3(inward * .35, .15, -1), weight)
	_finger_world_direction(skeleton.find_bone("thumb_02_" + side), item.global_basis * Vector3(0, 0, -1), weight)
	active_hand = old_hand

func _align_pistol_elbow(side: String, weight: float) -> void:
	# The elbow is a hinge. Orient the upper arm from its bend plane, never
	# from the palm: copying palm roll into the humerus twists the whole sleeve.
	var upper := skeleton.find_bone("upper_arm_" + side)
	var lower := skeleton.find_bone("forearm_" + side)
	var hand := skeleton.find_bone("hand_" + side)
	var upper_rest := skeleton.get_bone_global_rest(upper)
	var lower_rest := skeleton.get_bone_global_rest(lower)
	var hand_rest := skeleton.get_bone_global_rest(hand)
	var rest_lower_axis := (hand_rest.origin - lower_rest.origin).normalized()
	var rest_upper_axis := (lower_rest.origin - upper_rest.origin).normalized()
	var upper_pose := skeleton.get_bone_global_pose(upper)
	var lower_pose := skeleton.get_bone_global_pose(lower)
	var hand_pose := skeleton.get_bone_global_pose(hand)
	var lower_axis := (hand_pose.origin - lower_pose.origin).normalized()
	var upper_axis := (lower_pose.origin - upper_pose.origin).normalized()
	var rest_bend := rest_lower_axis.slide(rest_upper_axis).normalized()
	var bend := lower_axis.slide(upper_axis).normalized()
	var upper_basis := _pistol_radial_basis(upper_pose.basis, upper_rest.basis.inverse() * rest_bend, bend, upper_axis, weight)
	var upper_delta := upper_basis * upper_rest.basis.inverse()
	var inherited_axis := upper_delta * rest_lower_axis
	var natural_lower := Basis(Quaternion(inherited_axis, lower_axis)) * upper_delta * lower_rest.basis
	# This rig has no forearm twist chain. Its authored wrist owns palm roll;
	# keep the skinned forearm in the elbow's natural bending plane.
	_set_global_rotation(upper, upper_basis.get_rotation_quaternion(), 1.0)
	_set_global_rotation(lower, natural_lower.get_rotation_quaternion(), 1.0)

func _pistol_radial_basis(posed: Basis, reference: Vector3, target: Vector3, axis: Vector3, weight: float) -> Basis:
	var current := (posed * reference).slide(axis).normalized()
	var wanted := target.slide(axis).normalized()
	if current.length_squared() < .5 or wanted.length_squared() < .5: return posed
	var angle := atan2(axis.dot(current.cross(wanted)), current.dot(wanted))
	return Basis(axis, angle * weight) * posed

func _pistol_hand_basis(side: String) -> Basis:
	var hand := skeleton.find_bone("hand_" + side)
	var frame := Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT)
	return skeleton.global_basis.inverse() * item.global_basis * frame * hand_frames[side].inverse() * skeleton.get_bone_global_rest(hand).basis

func _grab_arms(holding_item: bool) -> void:
	# The same skinned arms are visible to the victim and external cameras.
	# Keep the original restrained-arm height, mirrored by the other hand.
	var grab: Node = actor.grab_control
	var weight := smoothstep(0.0, .28, grab.camera_elapsed)
	if grab.is_executing():
		# Both real arms brace against the giant grip; the Raker arm-bite
		# branch and its captor-specific fields never run for execution.
		for side in ["L", "R"]:
			var part: StringName = &"left_arm" if side == "L" else &"right_arm"
			if actor.body_state.has_part(part) and not (holding_item and active_hand == side):
				_arm(side, actor.to_global(Vector3(-.32 if side == "L" else .32, .62 if actor.is_crawling() else 1.26, -.38)), weight)
		return
	var bite := 0.0
	var haul := 0.0
	var shake := 0.0
	var captor_grab: Node = grab.captor.grab
	if captor_grab.phase == captor_grab.Phase.BITE and captor_grab.bite_part == &"left_arm":
		bite = preload("res://enemies/raker_pose_modifier.gd").bite_weight(captor_grab.elapsed)
		shake = captor_grab.thrash(captor_grab.elapsed)
		haul = smoothstep(0.0, 1.0, captor_grab.tear_progress(captor_grab.elapsed)) * .04 + absf(shake) * .12
	# The jaws hold the wound: each wrench hauls the clamped arm out toward the
	# Raker and twists it a little with the rolling head. The mouth follows it.
	var toward := actor.to_local(grab.captor.global_position).slide(Vector3.UP).normalized()
	var left := Vector3(-.28, 1.53, -.49).lerp(Vector3(-.38, 1.48, -.55), bite) + toward * haul + Vector3(.03 * shake, 0, 0)
	grip_kind = "small"
	if actor.body_state.has_part(&"left_arm") and not (holding_item and active_hand == "L"):
		_arm("L", actor.to_global(left), weight)
	if actor.body_state.has_part(&"right_arm") and not (holding_item and active_hand == "R"):
		_arm("R", actor.to_global(Vector3(.28, 1.53, -.49)), weight)

func _update_item(delta: float, large: bool) -> void:
	if grip_kind == "round" or grip_style == Item.GripStyle.WRAP or not flat_grips.is_empty(): item.transform = item_hold_transform
	var marker: Node3D = item.get_parent()
	marker.global_transform = actor.global_transform * _item_hold_pose(delta, large)
	if item.has_method("update_held_grips"): item.update_held_grips()
	if grip_kind == "wrap":
		_update_wrap_frame()
		return
	if grip_kind == "flat":
		var grip := flat_grips[active_hand]
		var center := item_hold_transform * item_bounds.get_center()
		var fitted := grip.carry_basis * Basis.from_scale(item_hold_transform.basis.get_scale())
		item.transform = Transform3D(fitted, center - fitted * item_bounds.get_center())
		var contact := item.to_global(grip.palm)
		if active_hand == "R": grip_right = contact
		else: grip_left = contact
		return
	# Generic contacts were fitted to visible triangles on equip. Bounds are
	# only a seed; irregular silhouettes need not fill their AABB corners.
	# Explicit support/flashlight grips retain their authored behavior.
	var right: Vector3 = surface_grips.get("R", Vector3(bounds.end.x + .035, bounds.get_center().y, bounds.end.z - .04))
	var left: Vector3 = surface_grips.get("L", Vector3(bounds.position.x - .035, bounds.get_center().y, bounds.end.z - .04))
	grip_right = marker.to_global(right)
	grip_left = marker.to_global(left)
	for side in ["Right", "Left"]:
		var grip := item.get_node_or_null("Grip" + side) as Node3D
		if grip != null:
			if side == "Right": grip_right = grip.global_position
			else: grip_left = grip.global_position
	if active_hand == "L" and grip_kind == "round": grip_left = grip_right

func _item_hold_pose(delta: float, large: bool) -> Transform3D:
	if actor.seated_in != null:
		# Keep the prop beside and above the rim. Its display can be seen by
		# looking down while the grip stays fixed relative to the seat.
		var seated_basis := Basis(Vector3.RIGHT, -.25)
		var seated_center := Vector3(.30, 1.36, -.46)
		if item is SurveyTablet:
			seated_center = Vector3(.365, 1.39, -.56)
			seated_basis = Basis.from_euler(Vector3(-.26, -.32, 0))
		return Transform3D(seated_basis, seated_center - seated_basis * bounds.get_center())
	# Pitch is limited by reach, independent of free camera look. Both observers
	# and the first-person camera see these same hands and this same prop.
	var pitch: float = clampf(actor.camera.rotation.x, -.45, .45)
	var carry_basis := Basis(Vector3.RIGHT, pitch * .65)
	var speed := Vector2(actor.velocity.x, actor.velocity.z).length() if not actor.in_ui_mode else 0.0
	phase += delta * (8.0 if speed > .1 else 2.0)
	var sway := Vector3(sin(phase * .5) * .006, sin(phase) * .006, 0) * minf(speed, 1.0)
	# Follow the animated torso while keeping the shared prop and real arms
	# visible to both the local camera and observers.
	var shoulder := skeleton.find_bone("upper_arm_" + active_hand)
	var shoulder_height := actor.to_local(skeleton.global_transform * skeleton.get_bone_global_pose(shoulder).origin).y
	var crouch_drop := 0.0
	var crouch_depth := 0.0
	var crouch_eye_drop: float = get_parent().get_node("Locomotion").crouch_eye_drop
	if crouch_eye_drop > 0.0:
		var rest_shoulder := actor.to_local(skeleton.global_transform * skeleton.get_bone_global_rest(shoulder).origin)
		var posed_shoulder := actor.to_local(skeleton.global_transform * skeleton.get_bone_global_pose(shoulder).origin)
		crouch_drop = clampf(rest_shoulder.y - shoulder_height, 0.0, .7)
		crouch_depth = posed_shoulder.z - rest_shoulder.z
	# Prone clips already lower the skeleton; retain their existing hold
	# profile before the crawl downshift rather than lowering it twice.
	var small_height := 1.60 if actor.is_crawling() else shoulder_height - .19
	var center := Vector3(0.0 if large else .04, 1.70 - bounds.size.y * .5 if large else small_height, -.55 if large else -.48)
	if large and item is Item and item.definition != null and item.definition.requires_rv_connection:
		# Full-sized machines sit below eye level, with their nearest face outside
		# the chest. Their near-side grips remain within the arms' reach.
		center = Vector3(0, 1.30 - bounds.size.y * .5, -maxf(.70, bounds.size.z * .5 + .35))
	if item.has_method("held_support_center"): center = item.held_support_center()
	if large or item.has_method("held_support_center"): center.y -= crouch_drop
	# Relax raised single-hand grips as the player looks down at their body.
	var lookdown_drop := .30 * smoothstep(.12, .92, -actor.camera.rotation.x)
	lookdown_drop *= 1.0 - smoothstep(0.0, .58, crouch_eye_drop)
	if not actor.is_crawling() and not actor.is_grabbed() and not item.has_method("held_support_center"):
		# Raise compact props beside the shoulder. Very wide props still need
		# an authored support grip rather than an unreachable outer-edge grip.
		if grip_kind in ["small", "wrap", "flat"] and bounds.size.x <= .70:
			center = Vector3(.18, shoulder_height + .16 - lookdown_drop, -maxf(.50, bounds.size.z * .5 + .35))
			if grip_kind == "flat":
				# Keep the hand at carry height when a packet rises from its lower edge.
				var grip := flat_grips[active_hand]
				var palm_offset := grip.carry_basis * (grip.palm - item_bounds.get_center())
				center.y -= palm_offset.y
		elif grip_kind == "small":
			# Wide props keep their low hold, with the near face clear of the eye.
			center.z = -maxf(.48, bounds.size.z * .5 + .25)
		elif large and not (item is Item and item.definition != null and item.definition.requires_rv_connection):
			# Keep the top in view and the nearest face clear of the eye.
			center = Vector3(0, 1.88 - bounds.size.y * .5 - crouch_drop, -maxf(.60, bounds.size.z * .5 + .35))
	if grip_kind == "round":
		center = Vector3(.10, 1.69 if actor.is_crawling() else shoulder_height - .21, -.46)
		# Raise the light beside the shoulder so the real barrel clears the
		# bottom of the first-person view. Keep the restrained/prone grips.
		if not actor.is_crawling() and not actor.is_grabbed():
			center = Vector3(.18, shoulder_height + .24 - lookdown_drop, -.50)
	# Follow the crouched torso in depth too, keeping real grips in arm reach.
	center.z += crouch_depth
	if item is Item: center += item.carry_offset
	if active_hand == "L" and not large: center.x = -center.x
	# Item sway is solved into the holding arms in this same transaction.
	center += sway
	var pivot := Vector3(0, 1.45 - crouch_drop, 0)
	center = pivot + carry_basis * (center - pivot)
	if actor.is_crawling(): center += Vector3(0, -1.0, -.12)
	return Transform3D(carry_basis, center - carry_basis * bounds.get_center())

func _align_flashlight() -> void:
	# Follow the full view angle while keeping the handle against the natural palm.
	# Move the prop, never roll the wrist to force it onto the cylinder.
	var hand := skeleton.find_bone("hand_" + active_hand)
	var delta := skeleton.global_basis * skeleton.get_bone_global_pose(hand).basis * skeleton.get_bone_global_rest(hand).basis.inverse()
	var frame: Basis = delta * hand_frames[active_hand]
	var grip := item.get_node("GripRight") as Node3D
	var forward: Vector3 = -actor.camera.get_camera_transform().basis.z.normalized()
	var aiming_at_face: bool = actor.is_grabbed() and actor.grab_control.keep_flashlight
	var target: Vector3 = actor.grab_control.captor.grab_face_position() if aiming_at_face else Vector3.ZERO
	if aiming_at_face: forward = (target - grip_right).normalized()
	# At close range the lens is offset from the palm. Refit its direction from
	# the actual light origin, keeping the grip anchored on every iteration.
	for iteration in (8 if aiming_at_face else 1):
		var outward := (-frame.z - forward * (-frame.z).dot(forward)).normalized()
		if outward.length_squared() < .001:
			outward = Basis.looking_at(forward).x
		var rotation := Basis(outward, forward, outward.cross(forward))
		var fitted := rotation * Basis.from_scale(item_hold_transform.basis.get_scale())
		item.global_transform = Transform3D(fitted, grip_right - fitted * grip.position)
		if aiming_at_face:
			forward = (target - (item.get_node("Beam") as Node3D).global_position).normalized()

func _update_wrap_frame() -> void:
	var carry_basis: Basis = item.get_parent().global_basis
	var center := item.to_global(item_bounds.get_center())
	var handed := 1.0 if active_hand == "R" else -1.0
	var axis := item.global_basis[wrap_axis].normalized()
	if item_hold_transform.basis[wrap_axis].y < -.0001: axis = -axis
	# Project the relaxed palm onto the tube's cross section. Roll the prop
	# around that axis to match the hand while retaining its authored tilt.
	var outward := (carry_basis.x * handed - carry_basis.z * .70).slide(axis)
	if outward.length_squared() < .001: outward = carry_basis.z.slide(axis)
	outward = outward.normalized()
	wrap_frame = Basis(outward, axis, outward.cross(axis))
	var marker := item.get_node_or_null("GripRight" if active_hand == "R" else "GripLeft") as Node3D
	var shaft_center := item.to_global(wrap_tube.get_center())
	var radial := item.global_basis[(wrap_axis + 2) % 3].normalized()
	if marker != null:
		var marker_radial := (marker.global_position - shaft_center).slide(axis)
		if marker_radial.length_squared() > .000001: radial = marker_radial.normalized()
	var roll := radial.signed_angle_to(outward, axis)
	var fitted := Basis(axis, roll) * item.global_basis
	item.global_transform = Transform3D(fitted, center - fitted * item_bounds.get_center())
	var contact := item.to_global(wrap_tube.get_center()) + outward * (wrap_radius - .004) - axis * minf(.020, wrap_tube.size[wrap_axis] * .18) if marker == null else marker.global_position
	if active_hand == "R": grip_right = contact
	else: grip_left = contact

func _wrap_hand_basis(side: String, rest: Basis) -> Basis:
	var handed := 1.0 if side == "R" else -1.0
	var target := Basis(wrap_frame.y, wrap_frame.z * -handed, -wrap_frame.x * handed)
	# Bring the thumb root toward the near side on wide shafts while keeping
	# the palm normal on the axis and giving each finger room to curl.
	var cant := .63
	var wrist := Basis(wrap_frame.x, cant * handed) * target
	return skeleton.global_basis.inverse() * wrist * (hand_frames[side] as Basis).inverse() * rest

func _pose_flashlight_fingers(tube: Transform3D, barrel_radius: float) -> void:
	# Solve each knuckle around the actual barrel cross-section. The index and
	# little finger start at different heights; a shared fist angle clips the tube.
	var weight := right_weight if active_hand == "R" else left_weight
	var inverse := tube.affine_inverse()
	var radius := barrel_radius + FINGER_CLEARANCE
	var hand := skeleton.find_bone("hand_" + active_hand)
	var hand_delta := skeleton.get_bone_global_pose(hand).basis * skeleton.get_bone_global_rest(hand).basis.inverse()
	var frame: Basis = skeleton.global_basis * hand_delta * hand_frames[active_hand]
	var palm := frame.y.cross(frame.x) * (1.0 if active_hand == "L" else -1.0)
	var natural_curl := frame.y * cos(.6) + palm * sin(.6)
	for finger in ["index", "middle", "ring", "pinky"]:
		var first := skeleton.find_bone(finger + "_01_" + active_hand)
		var second := skeleton.find_bone(finger + "_02_" + active_hand)
		var start := inverse * (skeleton.global_transform * skeleton.get_bone_global_pose(first).origin)
		var joint := inverse * (skeleton.global_transform * skeleton.get_bone_global_pose(second).origin)
		var length := start.distance_to(joint)
		var radial := Vector2(start.x, start.z)
		var distance := maxf(radial.length(), .001)
		var along := (distance * distance + radius * radius - length * length) / (2.0 * distance)
		var offset := acos(clampf(along / radius, -1.0, 1.0))
		# A lowered forearm makes the finger plane oblique to the tube. Allow
		# contact to slide along its axis instead of forcing both joints to the
		# same tube height, which can fold the proximal joint through the palm.
		var contact := Vector3(cos(radial.angle() + offset) * radius, start.y, sin(radial.angle() + offset) * radius)
		var best_alignment := -INF
		for sample in 17:
			var angle := radial.angle() + lerpf(-offset, offset, sample / 16.0)
			var candidate := Vector3(cos(angle) * radius, start.y, sin(angle) * radius)
			var axial := sqrt(maxf(0.0, length * length - start.distance_squared_to(candidate)))
			for sign_y in [-1.0, 1.0]:
				candidate.y = start.y + axial * sign_y
				var alignment := (tube.basis * (candidate - start)).normalized().dot(natural_curl)
				if alignment > best_alignment:
					best_alignment = alignment
					contact = candidate
		_finger_world_direction(first, tube.basis * (contact - start), weight)
		# The tube tangent can reverse the distal curl when the arm is lowered.
		# Continue bending in the natural hand plane from the solved knuckle.
		var proximal := skeleton.global_basis * skeleton.get_bone_global_pose(first).basis.y.normalized()
		var flex := atan2(proximal.dot(palm), proximal.dot(frame.y)) + .6
		var direction := inverse.basis * (frame.y * cos(flex) + palm * sin(flex))
		var second_start := inverse * (skeleton.global_transform * skeleton.get_bone_global_pose(second).origin)
		var radial_axis := Vector2(second_start.x, second_start.z).normalized()
		var transverse := Vector2(direction.x, direction.z)
		var clearance := maxf(Vector2(second_start.x, second_start.z).length(), .001)
		var inward_limit := sqrt(maxf(0.0, 1.0 - pow((barrel_radius + .001) / clearance, 2.0)))
		if transverse.length_squared() > .000001 and transverse.normalized().dot(radial_axis) < -inward_limit:
			# Keep the entire distal direction outside the solid tube. Preserve
			# its axial component and choose the nearest safe barrel tangent.
			var tangent := Vector2(-radial_axis.y, radial_axis.x)
			var tangent_sign := 1.0 if transverse.dot(tangent) >= 0.0 else -1.0
			transverse = (-radial_axis * inward_limit + tangent * tangent_sign * sqrt(1.0 - inward_limit * inward_limit)) * transverse.length()
			direction.x = transverse.x
			direction.z = transverse.y
		_finger_world_direction(second, tube.basis * direction, weight)
	var thumb_axis := tube.basis.orthonormalized()
	_finger_world_direction(skeleton.find_bone("thumb_01_" + active_hand), thumb_axis.y - thumb_axis.x * .25 + thumb_axis.z * .15, weight)
	_finger_world_direction(skeleton.find_bone("thumb_02_" + active_hand), thumb_axis.y - thumb_axis.x * .15 + thumb_axis.z * .1, weight)

func _pose_flat_digits(grip: FlatGrip) -> void:
	var hand := skeleton.find_bone("hand_" + active_hand)
	var hand_delta := skeleton.get_bone_global_pose(hand).basis * skeleton.get_bone_global_rest(hand).basis.inverse()
	var reference: Basis = hand_frames[active_hand]
	var handed := 1.0 if active_hand == "R" else -1.0
	for digit: String in grip.tips:
		var first := skeleton.find_bone(digit + "_01_" + active_hand)
		var second := skeleton.find_bone(digit + "_02_" + active_hand)
		var start := skeleton.to_global(skeleton.get_bone_global_pose(first).origin)
		var tip := item.to_global(grip.tips[digit])
		var link := skeleton.get_bone_rest(second).origin
		var proximal := link.length()
		var distal := proximal if digit == "thumb" else proximal + .001
		var direction := (tip - start).normalized()
		var distance := clampf(start.distance_to(tip), absf(proximal - distal) + .0001, proximal + distal - .0001)
		var along := (proximal * proximal - distal * distal + distance * distance) / (2.0 * distance)
		var outward := item.global_basis.y if digit == "thumb" else -item.global_basis.y
		var pole := outward + item.global_basis * grip.radial * (1.4 if digit == "thumb" else .25)
		var joint := start + direction * along + pole.slide(direction).normalized() * sqrt(maxf(0, proximal * proximal - along * along))
		var pad := reference.z * handed - (reference.x if digit == "thumb" else Vector3.ZERO)
		_digit_rotation(first, link.normalized(), joint - start, -outward, pad, hand_delta, 1.0)
		var inherited := skeleton.get_bone_global_pose(first).basis * skeleton.get_bone_global_rest(first).basis.inverse()
		_digit_rotation(second, Vector3.UP, tip - joint, -outward, pad, inherited, 1.0)

func _pose_wrap_digits(tube: Transform3D) -> void:
	var handed := 1.0 if active_hand == "R" else -1.0
	var weight := right_weight if active_hand == "R" else left_weight
	var rig_to_tube := tube.affine_inverse() * skeleton.global_transform
	var hand := skeleton.find_bone("hand_" + active_hand)
	var hand_delta := skeleton.get_bone_global_pose(hand).basis * skeleton.get_bone_global_rest(hand).basis.inverse()
	var rest_frame: Basis = hand_frames[active_hand]
	var grasp_height := maxf(0.0, wrap_tube.size[wrap_axis] * .5 - .005)
	for digit in ["index", "middle", "ring", "pinky", "thumb"]:
		var thumb: bool = digit == "thumb"
		var first := skeleton.find_bone(digit + "_01_" + active_hand)
		var second := skeleton.find_bone(digit + "_02_" + active_hand)
		var start := rig_to_tube * skeleton.get_bone_global_pose(first).origin
		var link := skeleton.get_bone_rest(second).origin
		var proximal := link.length()
		# The glove extends past the distal joint by roughly one phalanx.
		var distal := proximal if thumb else proximal + .001
		var thin := 1.0 - smoothstep(.008, .030, wrap_radius)
		var axial_offset := proximal * (1.05 + .40 * thin) if thumb else -proximal * thin * .85
		var height := clampf(start.y + axial_offset, -grasp_height, grasp_height)
		var contact_radius := wrap_radius + (.006 if thumb else .007)
		var curl := 1.0 if thumb else -1.0
		var arc := 118.0 if thumb else lerpf(120.0, 144.0, smoothstep(.016, .035, wrap_radius))
		var target := start
		var joint := start
		var best := INF
		# Find the furthest comfortable contact around each side of the shaft.
		# Search the arc in order and prefer joint paths clear of the surface.
		for sample in 19:
			var angle := deg_to_rad(arc - sample * 4.0) * curl * handed
			var tip := Vector3(cos(angle) * contact_radius, height, sin(angle) * contact_radius)
			var distance := start.distance_to(tip)
			if distance > proximal + distal or distance < absf(proximal - distal): continue
			var direction := (tip - start) / distance
			var along := (proximal * proximal - distal * distal + distance * distance) / (2.0 * distance)
			var bend := Vector3.UP.cross(direction) * curl * handed
			if thumb: bend += Vector3.UP.slide(direction) * .25
			var knuckle := start + direction * along + bend.normalized() * sqrt(maxf(0.0, proximal * proximal - along * along))
			var clearance := minf(_shaft_distance(start, knuckle), _shaft_distance(knuckle, tip))
			var clipping := maxf(0.0, wrap_radius + .006 - clearance)
			if clipping >= best: continue
			best = clipping
			joint = knuckle
			target = tip
			if is_zero_approx(clipping): break
		if target == start: continue
		var pad := rest_frame.z * handed - (rest_frame.x if thumb else Vector3.ZERO)
		_digit_rotation(first, link / proximal, tube.basis * (joint - start), tube.basis * Vector3(-joint.x, 0, -joint.z), pad, hand_delta, weight)
		var proximal_delta := skeleton.get_bone_global_pose(first).basis * skeleton.get_bone_global_rest(first).basis.inverse()
		_digit_rotation(second, Vector3.UP, tube.basis * (target - joint), tube.basis * Vector3(-target.x, 0, -target.z), pad, proximal_delta, weight)

static func _shaft_distance(a: Vector3, b: Vector3) -> float:
	return Geometry2D.get_closest_point_to_segment(Vector2.ZERO, Vector2(a.x, a.z), Vector2(b.x, b.z)).length()

func _digit_rotation(bone: int, link: Vector3, direction: Vector3, inward: Vector3, rest_pad: Vector3, hand_delta: Basis, weight: float) -> void:
	var rest := skeleton.get_bone_global_rest(bone).basis
	var axis := (skeleton.global_basis.inverse() * direction).normalized()
	var neutral := hand_delta * rest
	var swing := Basis(Quaternion((neutral * link).normalized(), axis))
	var swung_pad := (swing * hand_delta * rest_pad).slide(axis).normalized()
	var target_pad := (skeleton.global_basis.inverse() * inward).slide(axis).normalized()
	var roll := Basis(axis, clampf(swung_pad.signed_angle_to(target_pad, axis), -.35, .35))
	_set_global_rotation(bone, (roll * swing * neutral).get_rotation_quaternion(), weight)

func _finger_world_direction(bone: int, direction: Vector3, weight: float) -> void:
	var hand := skeleton.find_bone("hand_" + active_hand)
	var hand_delta := skeleton.get_bone_global_pose(hand).basis * skeleton.get_bone_global_rest(hand).basis.inverse()
	var rest_direction := (skeleton.global_basis * hand_delta).inverse() * direction
	_finger_direction(bone, rest_direction, hand_delta, weight)

func _arm(side: String, contact: Vector3, weight: float, holding := false) -> void:
	var upper := skeleton.find_bone("upper_arm_" + side)
	var forearm := skeleton.find_bone("forearm_" + side)
	var hand := skeleton.find_bone("hand_" + side)
	var sign_x := 1.0 if side == "R" else -1.0
	var locked_grip: bool = holding and grip_kind in ["small", "large", "round"] and not (grip_kind == "round" and actor.is_grabbed()) and is_instance_valid(item) and not item.has_method("held_support_center") and not item.has_method("set_held")
	var fitted_wrist := holding and grip_kind in ["wrap", "flat"]
	# Ordinary props retain their initial wrist orientation in the carry frame;
	# locomotion must not rotate the palm independently of the held surface.
	# Pistols additionally supply a palm orientation and a forward-facing elbow bend plane.
	var source: Basis = hand_frames[side]
	var rest := skeleton.get_bone_global_rest(hand)
	var middle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
	var palm_normal := source.y.cross(source.x) * (1.0 if side == "L" else -1.0)
	var palm_center := rest.basis.inverse() * ((middle - rest.origin) * .72 + palm_normal * .014)
	var fitted_basis := Basis.IDENTITY
	if fitted_wrist:
		if grip_kind == "wrap": fitted_basis = _wrap_hand_basis(side, rest.basis)
		else: fitted_basis = skeleton.global_basis.inverse() * item.global_basis * flat_grips[side].wrist * source.inverse() * rest.basis
	var shoulder := skeleton.get_bone_global_pose(upper).origin
	var elbow := skeleton.get_bone_global_pose(forearm).origin
	var old_wrist := skeleton.get_bone_global_pose(hand).origin
	var a := shoulder.distance_to(elbow)
	var b := elbow.distance_to(old_wrist)
	var pole := skeleton.global_basis.inverse() * actor.global_basis * Vector3(sign_x * .45, -1, .15)
	if grip_kind == "large" and is_instance_valid(item) and not actor.is_grabbed() and not actor.is_crawling() and not item.has_method("held_support_center") and not (item is Item and item.definition != null and item.definition.requires_rv_connection):
		# Cup two-handed props with elbows apart, keeping both palms on their grips.
		pole = skeleton.global_basis.inverse() * actor.global_basis * Vector3(sign_x * 1.5, -.45, .10)
	# The inherited hand orientation changes as the elbow bends. Re-evaluate
	# the palm offset with a small fixed solve, without twisting the wrist.
	for iteration in (1 if fitted_wrist else 4):
		# Pistol wrists have an authored grip orientation. Solve the arm against
		# that final palm offset, so rotating the wrist cannot detach the grip.
		var hand_basis := _pistol_hand_basis(side) if grip_kind == "pistol" else skeleton.get_bone_global_pose(hand).basis
		if fitted_wrist: hand_basis = fitted_basis
		if locked_grip and grip_hand_bases.has(side): hand_basis = _grip_hand_basis(side)
		var wrist := skeleton.to_local(contact) - hand_basis * palm_center
		var axis := (wrist - shoulder).normalized()
		var distance := clampf(shoulder.distance_to(wrist), absf(a - b) + .001, a + b - .003)
		wrist = shoulder + axis * distance
		var bend := (pole - axis * pole.dot(axis)).normalized()
		if grip_kind == "pistol":
			var lateral := skeleton.global_basis.inverse() * actor.global_basis.x
			# Keep the elbow bend outward and down through lowered aim. Reversing
			# this bend while looking down folds both sleeves up across the chest.
			var elbow_angle := lerpf(.65, 1.05, actor.weapon.aim_weight)
			elbow_angle = lerpf(elbow_angle, .55, smoothstep(.15, .85, -actor.camera.rotation.x))
			bend = lateral.slide(axis).normalized() * sign_x * cos(elbow_angle) + axis.cross(lateral).normalized() * sin(elbow_angle)
		var along := (a * a - b * b + distance * distance) / (2.0 * distance)
		var height := sqrt(maxf(0, a * a - along * along))
		var target_elbow := shoulder + axis * along + bend * height
		_aim(upper, forearm, target_elbow, 1.0)
		_aim(forearm, hand, wrist, 1.0)
	for bone in [upper, forearm]:
		skeleton.set_bone_pose_rotation(bone, base_rotations[bone].slerp(skeleton.get_bone_pose_rotation(bone), weight))
	if fitted_wrist:
		_set_global_rotation(hand, fitted_basis.orthonormalized().get_rotation_quaternion(), weight)
	elif locked_grip:
		if not grip_hand_bases.has(side):
			grip_hand_bases[side] = item.get_parent().global_basis.inverse() * skeleton.global_basis * skeleton.get_bone_global_pose(hand).basis
		_set_global_rotation(hand, _grip_hand_basis(side).orthonormalized().get_rotation_quaternion(), weight)
	_pose_fingers(side, weight, holding)

func _grip_hand_basis(side: String) -> Basis:
	return skeleton.global_basis.inverse() * item.get_parent().global_basis * grip_hand_bases[side]

func _rest_hand_frame(side: String) -> Basis:
	var wrist := skeleton.get_bone_global_rest(skeleton.find_bone("hand_" + side)).origin
	var middle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
	var index := skeleton.get_bone_global_rest(skeleton.find_bone("index_01_" + side)).origin
	var pinky := skeleton.get_bone_global_rest(skeleton.find_bone("pinky_01_" + side)).origin
	var forward := (middle - wrist).normalized()
	var radial := index - pinky
	radial = (radial - forward * radial.dot(forward)).normalized()
	return Basis(radial, forward, radial.cross(forward))

func _pose_fingers(side: String, weight: float, holding: bool) -> void:
	if grip_kind in ["round", "wrap", "pistol"]: return # Grip-specific fingers are solved after fitting the prop.
	var frame: Basis = hand_frames[side]
	var palm := frame.y.cross(frame.x) * (1.0 if side == "L" else -1.0)
	var hand := skeleton.find_bone("hand_" + side)
	var hand_delta := skeleton.get_bone_global_pose(hand).basis * skeleton.get_bone_global_rest(hand).basis.inverse()
	# Box support grips stay open, with a small cascade across the four fingers.
	var proximal := 24.0 if grip_kind == "large" else 20.0
	var distal := 32.0 if grip_kind == "large" else 45.0
	var flat_packet := holding and grip_kind == "flat"
	if flat_packet:
		proximal = 48.0
		distal = 65.0
	var fingers := ["index", "middle", "ring", "pinky"]
	for index in fingers.size():
		if flat_packet and flat_grips[side].tips.has(fingers[index]): continue
		var first := skeleton.find_bone(fingers[index] + "_01_" + side)
		var second := skeleton.find_bone(fingers[index] + "_02_" + side)
		var axis := skeleton.get_bone_global_rest(first).basis.y.normalized()
		var flat := (axis - palm * axis.dot(palm)).normalized()
		var first_angle := deg_to_rad(proximal + index * 3.0)
		var tip_angle := first_angle + deg_to_rad(distal + index * 2.0)
		if flat_packet and flat_grips[side].two_finger_pinch:
			# A two-finger pinch leaves the ulnar fingers free to close toward
			# the heel of the palm, progressively more from middle to pinky.
			first_angle = deg_to_rad(26.0 + index * 9.0)
			tip_angle = deg_to_rad(118.0 + index * 11.0)
		_finger_direction(first, flat * cos(first_angle) + palm * sin(first_angle), hand_delta, weight)
		_finger_direction(second, flat * cos(tip_angle) + palm * sin(tip_angle), hand_delta, weight)
	# A relaxed thumb runs along the fingers/forearm with slight radial opening.
	# Never fold it back across the palm, or rotate the wrist to orient it.
	if flat_packet: return
	var thumb_first := (frame.y + frame.x * .25 + palm * .1).normalized()
	var thumb_tip := (frame.y + frame.x * .12 + palm * .18).normalized()
	_finger_direction(skeleton.find_bone("thumb_01_" + side), thumb_first, hand_delta, weight)
	_finger_direction(skeleton.find_bone("thumb_02_" + side), thumb_tip, hand_delta, weight)

func _finger_direction(bone: int, direction: Vector3, hand_delta: Basis, weight: float) -> void:
	var rest := skeleton.get_bone_global_rest(bone).basis
	var rotation := Basis(Quaternion(rest.y.normalized(), direction.normalized())) * rest
	_set_global_rotation(bone, (hand_delta * rotation).get_rotation_quaternion(), weight)

func _save(bone: int) -> void:
	if not base_rotations.has(bone): base_rotations[bone] = skeleton.get_bone_pose_rotation(bone)

func _aim(bone: int, child: int, target: Vector3, weight: float) -> void:
	var pose := skeleton.get_bone_global_pose(bone)
	var from := (skeleton.get_bone_global_pose(child).origin - pose.origin).normalized()
	var to := (target - pose.origin).normalized()
	_set_global_rotation(bone, Quaternion(from, to) * pose.basis.get_rotation_quaternion(), weight)

func _set_global_rotation(bone: int, rotation: Quaternion, weight: float) -> void:
	_save(bone)
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(bone, base_rotations[bone].slerp(parent.inverse() * rotation, weight))

static func _longest_axis(size: Vector3) -> int:
	if size.y >= size.x and size.y >= size.z: return Vector3.AXIS_Y
	return Vector3.AXIS_X if size.x >= size.z else Vector3.AXIS_Z

static func resolve_grip_style(authored: Item.GripStyle, mesh_bounds: AABB) -> Item.GripStyle:
	if authored != Item.GripStyle.AUTO: return authored
	var dimensions := [mesh_bounds.size.x, mesh_bounds.size.y, mesh_bounds.size.z]
	dimensions.sort()
	var shortest: float = dimensions[0]
	var diameter: float = dimensions[1]
	var length: float = dimensions[2]
	if diameter >= WRAP_MIN_DIAMETER and diameter <= WRAP_MAX_DIAMETER and shortest >= diameter * WRAP_MIN_ROUNDNESS and length >= diameter * WRAP_MIN_ASPECT:
		return Item.GripStyle.WRAP
	if length <= PINCH_SMALL_LENGTH or (length <= PINCH_FLAT_LENGTH and shortest <= length * PINCH_FLAT_ASPECT):
		return Item.GripStyle.PINCH
	return Item.GripStyle.PALM

func _wrap_tube_bounds() -> AABB:
	# Use the shaft when it occupies its own mesh. Caps and hanging labels
	# count for classification but should not move the axis of the grip.
	var result := item_bounds
	var largest := 0.0
	var inverse := item.global_transform.affine_inverse()
	for mesh: MeshInstance3D in _source_meshes(item):
		var box: AABB = (inverse * mesh.global_transform) * mesh.get_aabb()
		var volume := box.get_volume()
		if box.size[wrap_axis] >= item_bounds.size[wrap_axis] * .7 and volume > largest:
			result = box
			largest = volume
	return result

func _held_bounds(prop: Node3D, frame: Node3D = null) -> AABB:
	var result := AABB()
	var first := true
	if frame == null: frame = prop.get_parent()
	var inverse := frame.global_transform.affine_inverse()
	for mesh: MeshInstance3D in _source_meshes(prop):
		var relative := inverse * mesh.global_transform
		var box: AABB = relative * mesh.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result if not first else AABB(Vector3(-.06, -.06, -.06), Vector3.ONE * .12)

func _source_meshes(prop: Node3D) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or mesh.is_queued_for_deletion() or mesh.has_meta(&"first_person_render_copy") or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		# Ignore authored hidden helpers, even if placement temporarily hides
		# the held root itself while the carry pose is still evaluated.
		var node: Node = mesh
		var visible_mesh := true
		while node != prop and node != null:
			if node is Node3D and not node.visible:
				visible_mesh = false
				break
			node = node.get_parent()
		if visible_mesh: result.append(mesh)
	return result

func _surface_grips(prop: Node3D) -> Dictionary:
	var seeds: Dictionary = {}
	var height := bounds.get_center().y
	# Large machines hang lower; support their upper casing within arm reach.
	if prop is Item and prop.definition != null and prop.definition.requires_rv_connection:
		height = bounds.end.y - minf(.08, bounds.size.y * .2)
	for side: String in ["R", "L"]:
		if prop.get_node_or_null("Grip" + ("Right" if side == "R" else "Left")) != null: continue
		seeds[side] = Vector3(bounds.end.x + .035 if side == "R" else bounds.position.x - .035, height, bounds.end.z - .04)
	if seeds.is_empty(): return {}
	var triangles := PackedVector3Array()
	var inverse: Transform3D = prop.get_parent().global_transform.affine_inverse()
	for mesh: MeshInstance3D in _source_meshes(prop):
		var relative: Transform3D = inverse * mesh.global_transform
		for vertex in mesh.mesh.get_faces(): triangles.append(relative * vertex)
	if triangles.is_empty(): return {}
	var result: Dictionary = {}
	for side: String in seeds:
		var seed: Vector3 = seeds[side]
		var closest := seed
		var distance := INF
		for triangle in range(0, triangles.size(), 3):
			var point := _closest_triangle(seed, triangles[triangle], triangles[triangle + 1], triangles[triangle + 2])
			var candidate := seed.distance_squared_to(point)
			if candidate < distance:
				distance = candidate
				closest = point
		# A small skin clearance seats the glove against the real surface.
		result[side] = closest + (seed - closest).normalized() * .006
	return result

func _closest_segment(point: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var edge := b - a
	return a + edge * clampf((point - a).dot(edge) / maxf(edge.length_squared(), .000000000001), 0.0, 1.0)

func _closest_triangle(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b - a
	var ac := c - a
	if ab.cross(ac).length_squared() < .000000000001:
		var best := _closest_segment(point, a, b)
		for candidate: Vector3 in [_closest_segment(point, b, c), _closest_segment(point, c, a)]:
			if point.distance_squared_to(candidate) < point.distance_squared_to(best): best = candidate
		return best
	var ap := point - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0: return a
	var bp := point - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3: return b
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0: return a + ab * (d1 / (d1 - d3))
	var cp := point - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6: return c
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0: return a + ac * (d2 / (d2 - d6))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and d4 - d3 >= 0.0 and d5 - d6 >= 0.0: return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
	var denominator := 1.0 / (va + vb + vc)
	return a + ab * (vb * denominator) + ac * (vc * denominator)
