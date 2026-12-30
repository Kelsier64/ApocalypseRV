extends "res://enemies/monster_model_visual.gd"
## Per-actor animation library; imported resources are never mutated.
const LOOPS := ["idle", "walk", "chase", "sprint", "crouch_idle", "crouch_walk", "climb_loop", "hang_idle", "slip_loop", "fall_loop"]
var skeleton: Skeleton3D
var throat: MeshInstance3D
var pose_modifier: SkeletonModifier3D
var actor: Raker
var locked := 0.0
var previous_climbing := false
var previous_floor := true
const GAITS := ["walk", "chase", "sprint"]
## Ground speed in unscaled metres per second that plants each clip's feet at
## normal playback, as authored in art_source/raker_motion_v024 and v022.
const GAIT_SPEEDS := {"walk": 1.13, "chase": 2.3, "sprint": 6.0, "crouch_walk": 0.4}
var ground_clip := "idle"
var filtered_speed := 0.0
var airborne_time := 0.0

func _ready() -> void:
	actor = get_parent()
	for node in $Model.find_children("*", "MeshInstance3D", true, false): meshes.append(node)
	animation_player = $Model/AnimationPlayer
	var library := AnimationLibrary.new()
	for name in animation_player.get_animation_list():
		if name == "RESET": continue
		# Godot consumes glTF's _loop naming suffix during scene import.
		var canonical: String = name + "_loop" if name in ["climb", "slip", "fall"] else name
		var clip: Animation = animation_player.get_animation(name).duplicate()
		# Grab holds are one-shot: struggle, then a wind-up into the bite.
		clip.loop_mode = Animation.LOOP_LINEAR if canonical in LOOPS else Animation.LOOP_NONE
		library.add_animation(canonical, clip)
	animation_player.add_animation_library("game", library)
	flash_material = StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.albedo_color = Color(1,1,1,0)
	actor.attack_started.connect(_attack)
	actor.reaction_started.connect(_reaction)
	actor.death_started.connect(_death)
	actor.alert_started.connect(_alert)
	skeleton = $Model.find_child("Skeleton3D", true, false)
	throat = skeleton.find_child("Throat", true, false)
	pose_modifier = preload("res://enemies/raker_pose_modifier.gd").new()
	pose_modifier.actor = actor
	skeleton.add_child(pose_modifier)
	play("idle")

func play(clip: String, speed: float = 1.0, restart: bool = false, blend: float = .16) -> void:
	var name := "game/" + clip
	animation_player.speed_scale = speed
	if animation_player.current_animation != name or restart:
		var old_clip := animation_player.current_animation.trim_prefix("game/")
		var preserve_step := not restart and old_clip in GAITS and clip in GAITS
		var phase := 0.0
		if preserve_step and animation_player.current_animation_length > 0:
			phase = fposmod(animation_player.current_animation_position / animation_player.current_animation_length, 1.0)
		animation_player.play(name, 0.24 if preserve_step else blend)
		if preserve_step:
			animation_player.seek(phase * animation_player.get_animation(name).length, false)

func _ground_locomotion(delta: float, speed: float) -> void:
	filtered_speed = move_toward(filtered_speed, speed, delta * 12.0)
	# A wall or completed stop must not leave a fast cycle playing in place.
	if speed < .08: filtered_speed = 0.0
	if speed < .08 and filtered_speed < .18: ground_clip = "idle"
	elif actor.crouched: ground_clip = "crouch_walk" if speed > .12 else "crouch_idle"
	elif actor.pursuit_gait != Raker.PursuitGait.STALK and filtered_speed > (4.0 if ground_clip == "sprint" else 5.0): ground_clip = "sprint"
	elif filtered_speed > (1.9 if ground_clip == "chase" or ground_clip == "sprint" else 2.5): ground_clip = "chase"
	else: ground_clip = "walk"
	if actor.crouched and ground_clip == "idle": ground_clip = "crouch_idle"
	var rate := 1.0
	var stride_scale: float = $Model.scale.z
	# Filter only gait selection. Planted feet must follow the current travel
	# speed, including slow starts and the sprint exit hysteresis range.
	match ground_clip:
		"walk", "chase", "sprint", "crouch_walk":
			rate = clampf(speed / (GAIT_SPEEDS[ground_clip] * stride_scale), .05, 2.5 if ground_clip == "sprint" else 1.8)
	play(ground_clip, rate)

func _attack(clip: String, duration: float) -> void:
	locked = duration
	var speed := 1.0
	var blend := .16
	if clip.begins_with("grab_"):
		if clip.ends_with("_bite") or clip.ends_with("_release"):
			# Authored at gameplay speed; the lunge and the rip must not be softened.
			blend = .05
		elif clip.ends_with("_miss"):
			blend = .06
		elif clip.ends_with("_reach"):
			speed = .6 / duration
			# The player fades in clip time; keep the fade out of the stride a
			# fixed share of the reach however fast the clip runs.
			blend = duration * .4 * speed
	play(clip, speed, true, blend)

func _alert() -> void:
	locked = Raker.ALERT_SECONDS
	play("alert", 1.0, true, .12)

func _reaction() -> void:
	locked = .3
	play("crouch_hit_react" if actor.crouched else "hit_react", 1, true)

func _death() -> void:
	locked = 100
	animation_player.pause()

func _breathe() -> void:
	var grab := actor.grab
	var inhale := 0.0
	match grab.phase:
		grab.Phase.REACH:
			inhale = .35 * smoothstep(.35, 1.0, grab.elapsed / grab.reach_duration)
		grab.Phase.HOLD:
			# Flare the hooks on capture, exhale through the struggle, then
			# draw the airway wide as the head pulls back.
			var t: float = grab.elapsed / grab.GrabRules.HOLD_DURATION
			inhale = .35 + .35 * smoothstep(0.0, .24, t) - .56 * smoothstep(.24, .73, t)
			inhale += .86 * smoothstep(.83, 1.0, t)
		grab.Phase.BITE:
			inhale = 1.0 - smoothstep(.20, .80, grab.elapsed / grab.BITE_CONTACT)
		grab.Phase.NONE:
			inhale = actor.get_node("Audio").breath_lift() * .4
	if not is_equal_approx(throat.get_blend_shape_value(0), inhale):
		throat.set_blend_shape_value(0, inhale)

func _process(delta: float) -> void:
	if actor.is_dead or (actor.ragdoll != null and actor.ragdoll.is_busy()): return
	_breathe()
	# The lock also runs down during a grab, or its last pose would freeze for a
	# second time once the grab is over.
	locked = maxf(0, locked-delta)
	if is_instance_valid(actor.grab) and actor.grab.busy(): return
	var climbing := actor.locomotion_state == Monster.LocomotionState.CLIMBING
	var floor_now := actor.is_on_floor()
	if not floor_now and not climbing: airborne_time += delta
	if actor.strike_elapsed < 0 and actor.reaction_remaining <= 0:
		if previous_climbing and not climbing and actor.post_climb_transfer_time_remaining > 0:
			locked = .7
			play("mantle", 1, true)
		elif floor_now and not previous_floor and airborne_time > .12 and not climbing and locked <= 0:
			locked = .4
			play("crouch_land" if actor.crouched else "land", 1, true)
	previous_climbing = climbing
	previous_floor = floor_now
	if floor_now or climbing: airborne_time = 0.0
	if locked > 0: return
	if climbing:
		if actor.boarding.grip < actor.grip_capacity*.2: play("slip_loop")
		elif actor.boarding.mode == MonsterBoarding.Mode.DOOR: play("hang_idle")
		else: play("climb_loop")
	elif actor.boarding.settle > 0 and actor.boarding.on_roof(actor): play("roof_settle")
	elif not floor_now and actor.velocity.y < -.5: play("fall_loop")
	else:
		var speed := Vector2(actor.velocity.x, actor.velocity.z).length()
		_ground_locomotion(delta, speed)

func bone_world_position(bone_name: String) -> Vector3:
	if pose_modifier.world_positions.has(bone_name): return skeleton.global_transform * pose_modifier.world_positions[bone_name]
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name)).origin

func arm_lengths(side: int) -> Vector2:
	var suffix := "_R" if side > 0 else "_L"
	# Reach checks operate in world space, while the retained GLB bones are in
	# source metres. The visual model has a uniform presentation scale.
	var model_scale := skeleton.global_basis.get_scale().x
	return Vector2(skeleton.get_bone_rest(skeleton.find_bone("forearm" + suffix)).origin.length(), skeleton.get_bone_rest(skeleton.find_bone("hand" + suffix)).origin.length()) * model_scale
