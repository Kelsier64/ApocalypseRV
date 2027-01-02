extends Node
## Presentation of controller-relative velocity. No controller root motion. Cycles
## play at the speed the body really moves, so planted boots hold the ground, and
## each plant is announced once for the footstep sound and the water around it.

## A boot meets the ground: 0 is the left foot, 1 the right.
signal foot_planted(foot: int)

const CLIPS = preload("res://assets/models/player_animations_v021/player_animations_v021.glb")
const INJURY_CLIPS = preload("res://assets/models/player_dismemberment/player_injury_animations.glb")
const AUTHORED_CLIMB_SPEED := 2.6
const LADDER_TRANSITION_POSE_SPEED := 0.6
## Ground speed each gait was authored at. Keep in step with GAITS in
## scripts/build_player_animations.py.
const GAIT_SPEEDS := {"jog": 5.0, "run": 8.0, "wade": 3.1, "wade_run": 4.96}
## The clip phases at which each boot lands, as [phase, foot].
const LEFT_THEN_RIGHT := [[0.0, 0], [0.5, 1]]
const CROUCH_PLANTS := {"crouch/forward": LEFT_THEN_RIGHT, "crouch/back": [[0.3, 0], [0.8, 1]],
	"crouch/left": LEFT_THEN_RIGHT, "crouch/right": [[0.0, 1], [0.5, 0]]}
## Walking starts here in the cycle, with a boot about to land.
const START_PHASE := 0.86
## A slow push against a wall still steps instead of freezing mid-stride.
const MIN_GAIT_RATE := 0.35
## Kerbs and stair edges leave the floor for less than this without breaking stride.
const STRIDE_AIR_SECONDS := 0.08
const CROUCH_EYE_DROP := 0.58
const CROUCH_EYE_FORWARD := 0.12
@export var crouch_clips: AnimationLibrary = preload("res://assets/animations/player/crouch_bent.res"):
	set(value):
		crouch_clips = value
		if is_node_ready():
			animation.stop()
			animation.remove_animation_library("crouch")
			animation.add_animation_library("crouch", crouch_clips)
			reset_posture()
static var library: AnimationLibrary
static var injury_library: AnimationLibrary
var actor: CharacterBody3D
var animation: AnimationPlayer
var current_clip := ""
var suspended := false
var air_time := 0.0
var last_vertical_speed := 0.0
var landing_remaining := 0.0
var climb_rv: Node3D
var climb_carrier_basis := Basis.IDENTITY
var climb_local_position := Vector3.ZERO
var climb_normal := Vector3.ZERO
var climb_exit_remaining := 0.0
var landing_animation_started := false
var manual_top_departure := false
var climb_pose_offset := Vector3.ZERO
var climb_pose_target := Vector3.ZERO
var skeleton: Skeleton3D
var root_bone := -1
var applied_root_offset := Vector3.ZERO
var view_camera: Camera3D
var camera_rest_position := Vector3.ZERO
var was_crawling := false
var crawl_eye := Vector3(0, .58, -.48)
const STAND_CLIP := "idle"
var _stand_weight := 0.0
var _stand_eye_from := Vector3.ZERO
var crouch_eye_drop := 0.0
var driving := preload("res://player/player_driving_visual.gd").new()
var sitting := preload("res://player/player_sitting_visual.gd").new()
var _footfalls := MonsterFootfalls.new(_plants())

func _ready() -> void:
	process_physics_priority = 1 # Observe Player after movement, before pose modifiers.
	actor = get_parent().get_parent() as CharacterBody3D
	animation = get_parent().model.get_node("AnimationPlayer")
	skeleton = get_parent().skeleton
	root_bone = skeleton.find_bone("root")
	view_camera = actor.get_node("Camera3D")
	camera_rest_position = view_camera.position
	if library == null:
		library = AnimationLibrary.new()
		var source := CLIPS.instantiate()
		var imported: AnimationPlayer = source.get_node("AnimationPlayer")
		var source_skeleton := source.find_child("Skeleton3D", true, false) as Skeleton3D
		for clip in imported.get_animation_list():
			var resource: Animation = imported.get_animation(clip).duplicate()
			_complete_bone_channels(resource, source_skeleton)
			resource.loop_mode = Animation.LOOP_NONE if clip.begins_with("jump_") or clip == "climb_exit" else Animation.LOOP_LINEAR
			library.add_animation(clip, resource)
		source.free()
	animation.add_animation_library("locomotion", library)
	if injury_library == null: injury_library = _injury_library()
	animation.add_animation_library("injury", injury_library)
	animation.add_animation_library("crouch", crouch_clips)
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	animation.active = true
	_select("idle")
	animation.advance(0)
	set_physics_process(actor != null)

func _complete_bone_channels(resource: Animation, source_skeleton: Skeleton3D) -> void:
	# glTF omits constant channels. A full-body authored pose can change those
	# bones, so every locomotion clip must explicitly restore their source rest
	# values. AnimationPlayer then blends them normally instead of retaining
	# the preceding crouch, injury or driving pose indefinitely.
	for bone in source_skeleton.get_bone_count():
		var path := NodePath("PLAYER_Rig/Skeleton3D:" + source_skeleton.get_bone_name(bone))
		var rest := source_skeleton.get_bone_rest(bone)
		for type in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			if resource.find_track(path, type) >= 0: continue
			var track := resource.add_track(type)
			resource.track_set_path(track, path)
			match type:
				Animation.TYPE_POSITION_3D: resource.position_track_insert_key(track, 0.0, rest.origin)
				Animation.TYPE_ROTATION_3D: resource.rotation_track_insert_key(track, 0.0, rest.basis.get_rotation_quaternion())
				Animation.TYPE_SCALE_3D: resource.scale_track_insert_key(track, 0.0, rest.basis.get_scale())

func _physics_process(delta: float) -> void:
	if actor.is_player_dead:
		suspend()
		return
	var carry := get_parent().get_node("Carry")
	carry.clear_pose()
	if actor.seated_in != null:
		suspend()
		current_clip = "drive"
		crouch_eye_drop = 0.0
		view_camera.position = camera_rest_position
		driving.update(actor, skeleton, carry, delta)
		return
	# Extraction keeps the contact pose, including seated/prone torso height,
	# so the grabbed chest cannot jump when seat ownership is relinquished.
	if actor.is_executing():
		if actor.grab_control.is_standing_from_prone(): _update_execution_stand()
		else: suspend()
		return
	driving.clear(skeleton)
	if actor.sitting.active() and is_instance_valid(actor.sitting.chair):
		suspend()
		current_clip = "sit"
		crouch_eye_drop = 0.0
		view_camera.position = camera_rest_position + sitting.settle(actor, skeleton, carry, delta)
		return
	sitting.clear(skeleton)
	if actor.is_grabbed():
		suspend()
		return
	if actor.sleep.active():
		_select("idle", 0.0)
		_advance(delta)
		return
	if suspended:
		current_clip = ""
		suspended = false
	if actor.is_crawling():
		crouch_eye_drop = 0.0
		_update_crawl(delta)
		return
	was_crawling = false
	if actor.is_crouching():
		_update_crouch(delta)
		return
	if actor.locomotion_state == actor.LocomotionState.CLIMBING:
		_update_climb(delta)
		return
	if is_instance_valid(climb_rv) or landing_animation_started or manual_top_departure:
		# The controller confirms the completed landing. Recovery already plays
		# during the bounded step, so completing it must not restart the clip.
		if actor.ladder_landed and not landing_animation_started and not manual_top_departure:
			climb_exit_remaining = animation.get_animation("locomotion/climb_exit").length
			_select("climb_exit", .08)
		elif not actor.ladder_landed or manual_top_departure:
			climb_exit_remaining = 0.0
		landing_animation_started = false
		manual_top_departure = false
		climb_rv = null
	climb_pose_target = Vector3.ZERO
	if climb_exit_remaining > 0.0 and (actor.is_on_floor() or (actor.velocity.y <= 0 and actor.velocity.y > -1.0)):
		if actor.in_ui_mode: return
		climb_exit_remaining = maxf(0.0, climb_exit_remaining - delta)
		_advance(delta, 1.0, delta, LADDER_TRANSITION_POSE_SPEED)
		return
	var in_stride := air_time < STRIDE_AIR_SECONDS and actor.velocity.y <= 0.2 and _gait_of(current_clip) != ""
	if not actor.is_on_floor() and in_stride and not actor.in_ui_mode:
		air_time += delta
		last_vertical_speed = actor.velocity.y
		_update_gait(delta)
		return
	if not actor.is_on_floor():
		climb_exit_remaining = 0.0
		# The controller freezes airborne motion in UI mode. Manual playback
		# freezes alongside it without consuming the landing transition.
		if actor.in_ui_mode: return
		air_time += delta
		last_vertical_speed = actor.velocity.y
		landing_remaining = 0.0
		_select("jump_rise" if actor.velocity.y > .2 else "jump_fall", .08)
		_advance(delta)
		return
	if air_time > .1 and last_vertical_speed < -1.0:
		landing_remaining = animation.get_animation("locomotion/jump_land").length
		_select("jump_land", .06)
	air_time = 0.0
	last_vertical_speed = 0.0
	if landing_remaining > 0.0:
		landing_remaining = maxf(0.0, landing_remaining - delta)
		_advance(delta)
		return
	_update_gait(delta)

func _update_gait(delta: float) -> void:
	var local := actor.global_basis.orthonormalized().inverse() * actor.velocity
	# UI mode returns before controller movement and can retain its last velocity.
	var speed := 0.0 if actor.in_ui_mode else Vector2(local.x, local.z).length()
	if speed <= .12:
		_select("idle")
		_advance(delta)
		return
	var direction := "forward" if local.z < 0 else "back"
	if absf(local.x) > absf(local.z): direction = "right" if local.x > 0 else "left"
	var wading: bool = actor.standing_water() != null
	var walk := "wade" if wading else "jog"
	var sprint := "wade_run" if wading else "run"
	var gait: String = sprint if speed > (GAIT_SPEEDS[walk] + GAIT_SPEEDS[sprint]) * .5 else walk
	_select(gait + "_" + direction)
	_advance(delta * maxf(speed / GAIT_SPEEDS[gait], MIN_GAIT_RATE), 1.0, delta)
	_announce_plants()

## The gait a standing cycle belongs to, or "" for any other clip.
static func _gait_of(clip: String) -> String:
	var gait := clip.get_slice("_", 0) if not clip.begins_with("wade_run_") else "wade_run"
	return gait if GAIT_SPEEDS.has(gait) else ""

static func _plants() -> Dictionary:
	var table := CROUCH_PLANTS.duplicate()
	for gait: String in GAIT_SPEEDS:
		for direction in ["forward", "back", "left", "right"]: table[gait + "_" + direction] = LEFT_THEN_RIGHT
	return table

func _announce_plants() -> void:
	for foot in _footfalls.advance(current_clip, MonsterFootfalls.player_phase(animation)): foot_planted.emit(foot)

## Where a boot is above the ground now: 0 is the left foot, 1 the right.
func foot_position(foot: int) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("foot_R" if foot == 1 else "foot_L")).origin

func _update_climb(delta: float) -> void:
	var carrier: Node3D = actor.active_climb_rv
	if not is_instance_valid(carrier): return
	var local_position := carrier.to_local(actor.global_position)
	var relative_velocity := Vector3.ZERO
	if climb_rv == carrier and delta > 0.0:
		relative_velocity = carrier.global_basis * (local_position - climb_local_position) / delta
	# Preserve the existing approach distance during a carrier turn. This
	# rotation follows the RV without pulling the eye closer while input rests.
	if not actor.in_ui_mode:
		var carrier_basis := carrier.global_basis.orthonormalized()
		if climb_rv == carrier:
			climb_pose_offset = carrier_basis * climb_carrier_basis.inverse() * climb_pose_offset
		climb_carrier_basis = carrier_basis
	climb_rv = carrier
	climb_local_position = local_position
	climb_normal = actor.active_wall_normal
	air_time = 0.0
	last_vertical_speed = 0.0
	landing_remaining = 0.0
	if actor.in_ui_mode: return
	var probe: RayCast3D = actor.climb_wall_probe
	if is_instance_valid(actor.active_climb_ladder):
		var ladder: RVLadder = actor.active_climb_ladder
		var distance := (skeleton.global_position - ladder.global_position).dot(ladder.global_basis.z.normalized())
		climb_pose_target = -actor.active_wall_normal * clampf(distance - .365, -.12, .15)
	elif probe.is_colliding():
		var normal: Vector3 = actor.active_wall_normal
		var distance := (skeleton.global_position - probe.get_collision_point()).dot(normal)
		# Pose-space approach only. The original controller can catch the wall
		# from farther away than the authored palms (0.365 m from the root).
		climb_pose_target = -normal * clampf(distance - .365, -.12, .5)
	var transition: int = actor.ladder_transition
	if transition == actor.LadderTransition.ENTRY:
		landing_animation_started = false
		manual_top_departure = false
		climb_exit_remaining = 0.0
		_select("climb_hold", .08)
		var advancing := _transition_input_pressed()
		_advance(delta if advancing else 0.0, 1.0, delta if advancing else 0.0, LADDER_TRANSITION_POSE_SPEED)
		return
	if transition == actor.LadderTransition.TOP:
		landing_animation_started = false
		climb_exit_remaining = 0.0
		if actor.ladder_top_input_ready and relative_velocity.slide(carrier.global_basis.y.normalized()).length() > .08:
			manual_top_departure = true
		if manual_top_departure:
			_update_top_walk(relative_velocity, delta)
		else:
			_select("climb_hold", .08)
			_advance(delta, 1.0, delta, LADDER_TRANSITION_POSE_SPEED)
		return
	if transition == actor.LadderTransition.LANDING:
		climb_pose_target = Vector3.ZERO
		if actor.ladder_landing_at_top:
			# Reaching real support only settles vertically. The authored exit
			# leans forward, so top walking uses ordinary poses throughout.
			manual_top_departure = true
			landing_animation_started = false
			climb_exit_remaining = 0.0
			_update_top_walk(relative_velocity, delta)
			return
		if not landing_animation_started:
			landing_animation_started = true
			climb_exit_remaining = animation.get_animation("locomotion/climb_exit").length
			_select("climb_exit", .08)
		if _transition_input_pressed():
			climb_exit_remaining = maxf(0.0, climb_exit_remaining - delta)
			_advance(delta, 1.0, delta, LADDER_TRANSITION_POSE_SPEED)
		else:
			_advance(0.0, 1.0, 0.0, LADDER_TRANSITION_POSE_SPEED)
		return
	landing_animation_started = false
	manual_top_departure = false
	climb_exit_remaining = 0.0
	var up := carrier.global_basis.y.normalized()
	var tangent := up.cross(actor.active_wall_normal).normalized()
	var vertical := relative_velocity.dot(up)
	var horizontal := relative_velocity.dot(tangent)
	var clip := "climb_hold"
	var rate := 1.0
	if absf(vertical) > .08:
		clip = "climb_up"
		rate = clampf(absf(vertical) / AUTHORED_CLIMB_SPEED, 0.0, 1.5)
	elif absf(horizontal) > .08:
		clip = "climb_right" if horizontal > 0 else "climb_left"
		rate = clampf(absf(horizontal) / actor.CLIMB_SIDE_SPEED, 0.0, 1.5)
	_select(clip, .08)
	# Keep the approach gentle after a short entry too; changing phases must
	# not accelerate a partly completed eye/body blend back to the old rate.
	var pose_speed := LADDER_TRANSITION_POSE_SPEED if is_instance_valid(actor.active_climb_ladder) else 3.0
	_advance(delta * rate, -1.0 if vertical < -.08 else 1.0, delta, pose_speed)

func _update_top_walk(relative_velocity: Vector3, delta: float) -> void:
	climb_pose_target = Vector3.ZERO
	var local := actor.global_basis.orthonormalized().inverse() * relative_velocity
	var clip := "idle"
	if Vector2(local.x, local.z).length() > .12:
		var direction := "forward" if local.z < 0 else "back"
		if absf(local.x) > absf(local.z): direction = "right" if local.x > 0 else "left"
		clip = "jog_" + direction
	_select(clip, .12)
	var advancing: bool = not actor.is_gameplay_input_blocked()
	_advance(delta if advancing else 0.0, 1.0, delta if advancing else 0.0, LADDER_TRANSITION_POSE_SPEED)

func _transition_input_pressed() -> bool:
	if actor.is_gameplay_input_blocked(): return false
	var forward := PlayerControls.of(actor).pressed("move_forward")
	var backward := PlayerControls.of(actor).pressed("move_back")
	if forward == backward: return false
	return forward if actor.ladder_transition_direction > 0 else backward

func _advance(delta: float, playback_direction: float = 1.0, pose_delta: float = -1.0, pose_speed: float = 3.0) -> void:
	_clear_pose_offset()
	animation.advance(delta * playback_direction)
	# Animation and procedural pose clocks both pause on released transition
	# controls; carrier rotation is handled independently in _update_climb.
	var blend_delta := delta if pose_delta < 0.0 else pose_delta
	climb_pose_offset = climb_pose_offset.move_toward(climb_pose_target, blend_delta * pose_speed)
	# Animation resets this track each sample; never accumulate into a bind pose.
	applied_root_offset = skeleton.global_basis.inverse() * climb_pose_offset
	skeleton.set_bone_pose_position(root_bone, skeleton.get_bone_pose_position(root_bone) + applied_root_offset)
	crouch_eye_drop = move_toward(crouch_eye_drop, CROUCH_EYE_DROP if actor.is_crouching() else 0.0, blend_delta * 2.8)
	# Move forward with the crouch blend so the bent torso stays behind the eye.
	var crouch_eye_offset := Vector3(0.0, -crouch_eye_drop, -CROUCH_EYE_FORWARD * (crouch_eye_drop / CROUCH_EYE_DROP))
	view_camera.position = camera_rest_position + crouch_eye_offset + actor.global_basis.inverse() * climb_pose_offset

func _clear_pose_offset() -> void:
	# Never let the transition blend capture last frame's procedural offset.
	skeleton.set_bone_pose_position(root_bone, skeleton.get_bone_pose_position(root_bone) - applied_root_offset)
	applied_root_offset = Vector3.ZERO

func _select(clip: String, blend: float = .16) -> void:
	if current_clip == clip: return
	_clear_pose_offset()
	# Turning or changing pace keeps the leg that is already swinging.
	var phase := MonsterFootfalls.player_phase(animation) if _gait_of(current_clip) != "" else START_PHASE
	animation.play(clip if clip.begins_with("crouch/") else "locomotion/" + clip, blend if not current_clip.is_empty() else 0.0)
	current_clip = clip
	if _gait_of(clip) != "": animation.seek(phase * animation.current_animation_length)
	_footfalls.advance(clip, MonsterFootfalls.player_phase(animation))

func _update_crouch(delta: float) -> void:
	if actor.in_ui_mode: return
	climb_exit_remaining = 0.0
	climb_pose_target = Vector3.ZERO
	air_time = 0.0
	last_vertical_speed = 0.0
	landing_remaining = 0.0
	var local := actor.global_basis.orthonormalized().inverse() * actor.velocity
	var speed := 0.0 if actor.is_gameplay_input_blocked() or not actor.is_on_floor() else Vector2(local.x, local.z).length()
	var clip := "idle"
	if speed > .12:
		clip = "forward" if local.z < 0 else "back"
		if absf(local.x) > absf(local.z): clip = "right" if local.x > 0 else "left"
	_select("crouch/" + clip, .22)
	# Match controller travel to the authored planted portion of each cycle.
	var planted_travel := float(crouch_clips.get_meta(&"planted_foot_travel", .42))
	var rate := 1.0 if clip == "idle" else speed * .6 * .6 / planted_travel
	_advance(delta * rate, 1.0, delta)
	if clip != "idle": _announce_plants()

func reset_posture() -> void:
	# Restores/respawns are discontinuous: do not blend an upright head through
	# a low ceiling or reuse the crouch eye offset after ragdoll recovery.
	get_parent().get_node("Carry").clear_pose()
	get_parent().get_node("LimpBody").reset()
	driving.clear(skeleton)
	sitting.clear(skeleton)
	_clear_pose_offset()
	current_clip = ""
	suspended = false
	air_time = 0.0
	last_vertical_speed = 0.0
	landing_remaining = 0.0
	climb_rv = null
	climb_exit_remaining = 0.0
	landing_animation_started = false
	manual_top_departure = false
	climb_pose_offset = Vector3.ZERO
	climb_pose_target = Vector3.ZERO
	crouch_eye_drop = CROUCH_EYE_DROP if actor.is_crouching() else 0.0
	if actor.is_crawling():
		was_crawling = true
		current_clip = "injury/prone_idle"
		animation.play(current_clip, 0.0)
		animation.advance(0.0)
		view_camera.position = crawl_eye
	else:
		was_crawling = false
		_select("crouch/idle" if actor.is_crouching() else "idle", 0.0)
		_advance(0.0)

func _update_crawl(delta: float) -> void:
	climb_rv = null
	climb_exit_remaining = 0
	landing_animation_started = false
	manual_top_departure = false
	climb_pose_target = Vector3.ZERO
	climb_pose_offset = Vector3.ZERO
	air_time = 0
	landing_remaining = 0
	var local: Vector3 = actor.global_basis.inverse() * actor.velocity
	var speed := 0.0 if actor.in_ui_mode else Vector2(local.x, local.z).length()
	var clip := "prone_idle"
	if speed > .06 and actor.usable_arms() > 0:
		if actor.usable_arms() == 1: clip = "crawl_onearm_L" if actor.body_state.has_part(&"left_arm") else "crawl_onearm_R"
		elif not actor.body_state.has_part(&"left_leg") and not actor.body_state.has_part(&"right_leg"): clip = "crawl_no_legs"
		else: clip = "crawl_missing_right_leg" if actor.body_state.has_part(&"left_leg") else "crawl_missing_left_leg"
	var name := "injury/" + clip
	if current_clip != name:
		_clear_pose_offset()
		animation.play(name, .45 if not was_crawling else .18)
		current_clip = name
	was_crawling = true
	if not actor.in_ui_mode:
		# Authored palms pull back 34 cm during 67% of each cycle. Match the
		# controller's travel while planted, including the slower one-arm drag.
		var rate := 1.0 if clip == "prone_idle" else clampf(speed * animation.get_animation(name).length * .67 / .34, .0, 2.2)
		# Crawling backwards runs the cycle in reverse: the palms push instead of pull.
		if clip != "prone_idle" and local.z > absf(local.x): rate = -rate
		animation.advance(delta * rate)
	view_camera.position = view_camera.position.move_toward(crawl_eye, delta * 2.8)

## A prone survivor in the giant's hand stands upright as the lift raises them. The
## crossfade from the held crawl pose advances by exactly the grab's stand weight, so
## the pose and the body's move into the hand finish together.
func _update_execution_stand() -> void:
	var weight: float = actor.grab_control.execution_stand_weight
	if current_clip != STAND_CLIP:
		_clear_pose_offset()
		animation.play("locomotion/" + STAND_CLIP, 1.0)
		current_clip = STAND_CLIP
		suspended = false
		_stand_weight = 0.0
		_stand_eye_from = view_camera.position
	if weight > _stand_weight:
		animation.advance(weight - _stand_weight)
		_stand_weight = weight
	view_camera.position = _stand_eye_from.lerp(camera_rest_position, _stand_weight)

func _injury_library() -> AnimationLibrary:
	var result := AnimationLibrary.new()
	var source := INJURY_CLIPS.instantiate()
	var source_skeleton := source.find_child("Skeleton3D", true, false) as Skeleton3D
	var clips := source.get_node("AnimationPlayer") as AnimationPlayer
	for name in clips.get_animation_list():
		if name == "RESET": continue
		var imported := clips.get_animation(name)
		var converted := Animation.new()
		converted.length = imported.length
		converted.loop_mode = Animation.LOOP_LINEAR
		var channels: Array[Dictionary] = []
		for bone in skeleton.get_bone_count():
			var bone_name := skeleton.get_bone_name(bone)
			var donor_bone := source_skeleton.find_bone(bone_name)
			if donor_bone < 0: continue
			var path := NodePath("PLAYER_Rig/Skeleton3D:" + bone_name)
			var p := imported.find_track(path, Animation.TYPE_POSITION_3D)
			var r := imported.find_track(path, Animation.TYPE_ROTATION_3D)
			var s := imported.find_track(path, Animation.TYPE_SCALE_3D)
			var out_p := converted.add_track(Animation.TYPE_POSITION_3D)
			var out_r := converted.add_track(Animation.TYPE_ROTATION_3D)
			var out_s := converted.add_track(Animation.TYPE_SCALE_3D)
			for track in [out_p, out_r, out_s]: converted.track_set_path(track, path)
			channels.append({"bone": bone, "donor": donor_bone, "p": p, "r": r, "s": s, "out_p": out_p, "out_r": out_r, "out_s": out_s})
		for frame in ceili(imported.length * 60) + 1:
			var t := minf(float(frame) / 60, imported.length)
			var donor_locals: Dictionary = {}
			for channel in channels:
				# glTF omits constant channels. Their values remain the donor's
				# local rest transform, including the length of each limb segment.
				var rest := source_skeleton.get_bone_rest(channel.donor)
				var position := imported.position_track_interpolate(channel.p, t) if channel.p >= 0 else rest.origin
				var rotation := imported.rotation_track_interpolate(channel.r, t) if channel.r >= 0 else rest.basis.get_rotation_quaternion()
				var scale := imported.scale_track_interpolate(channel.s, t) if channel.s >= 0 else rest.basis.get_scale()
				donor_locals[channel.donor] = Transform3D(Basis(rotation).scaled(scale), position)
			# This import helper is outside the SceneTree. Evaluate parent chains
			# directly rather than depending on deferred Skeleton3D pose caches.
			var donor_globals: Dictionary = {}
			for bone in source_skeleton.get_bone_count():
				var parent := source_skeleton.get_bone_parent(bone)
				donor_globals[bone] = donor_globals.get(parent, Transform3D.IDENTITY) * donor_locals.get(bone, source_skeleton.get_bone_rest(bone))
			var world_poses: Dictionary = {}
			for channel in channels:
				# Blender's glTF import can realign bone axes. Retarget deformation
				# relative to GLOBAL rest, not raw local rotations: the latter folds
				# wrists/elbows even when the bone names and joint positions match.
				world_poses[channel.bone] = donor_globals[channel.donor] * source_skeleton.get_bone_global_rest(channel.donor).affine_inverse() * skeleton.get_bone_global_rest(channel.bone)
			for channel in channels:
				var parent := skeleton.get_bone_parent(channel.bone)
				var parent_pose: Transform3D = world_poses.get(parent, Transform3D.IDENTITY)
				# Godot animation tracks store the complete parent-relative bone
				# transform, not an additive offset from that bone's rest matrix.
				var pose: Transform3D = parent_pose.affine_inverse() * world_poses[channel.bone]
				converted.position_track_insert_key(channel.out_p, t, pose.origin)
				converted.rotation_track_insert_key(channel.out_r, t, pose.basis.orthonormalized().get_rotation_quaternion())
				converted.scale_track_insert_key(channel.out_s, t, pose.basis.get_scale())
		for track in converted.get_track_count():
			converted.track_set_key_value(track, converted.track_get_key_count(track) - 1, converted.track_get_key_value(track, 0))
		result.add_animation(name, converted)
	source.free()
	return result

func suspend() -> void:
	if suspended: return
	animation.pause() # Preserve the visible pose for the physics handoff.
	suspended = true
	air_time = 0.0
	last_vertical_speed = 0.0
	landing_remaining = 0.0
	climb_rv = null
	climb_exit_remaining = 0.0
	landing_animation_started = false
	manual_top_departure = false
	climb_pose_target = Vector3.ZERO
	climb_pose_offset = Vector3.ZERO # Keep the currently evaluated skeleton for death.
	applied_root_offset = Vector3.ZERO
