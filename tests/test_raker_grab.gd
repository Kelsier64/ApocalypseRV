extends SceneTree
const GrabRules = preload("res://core/raker_grab_rules.gd")
const Grab = preload("res://enemies/raker_grab.gd")
const MonsterSounds := preload("res://tests/support/monster_sound_probe.gd")
const RakerAudio := preload("res://enemies/raker_audio.gd")
var failures: Array[String] = []
var world: Node3D
var player: CharacterBody3D
var actor: Raker
func _init() -> void: run.call_deferred()
func check(value: bool, note: String) -> void:
	if not value: failures.append(note)
func key(down: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_SPACE
	event.pressed = down
	event.echo = echo
	player.grab_control._input(event)
func reset() -> void:
	player.ragdoll_control.stop()
	actor.grab.cancel()
	actor.grab.phase = Grab.Phase.NONE
	actor.attack_timer = 0
	actor.strike_elapsed = -1
	actor.strike_target = {}
	actor.reaction_remaining = 0
	player.grab_control.immunity = 0
	player.is_player_dead = false
	player.body_state.reset()
	player._apply_body_capabilities()
	player._sync_body_collision_to_locomotion()
	player.current_player_health = 100
	player.damage_cooldown = .5
	player.position = Vector3(0, .02, -.80)
	actor.position = Vector3(0, -.23, 0)
	actor.rotation = Vector3.ZERO
	player.rotation = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	player.get_node("Visuals/Locomotion").reset_posture()
	actor.get_node("BodyMesh").pose_modifier.world_positions.clear()
	key(false)
func capture(count: int, facing: float = 0.0, player_yaw: float = 0.0) -> void:
	reset()
	actor.rotation.y = facing
	player.position = actor.position + Basis(Vector3.UP, facing) * Vector3(0, .25, -.80)
	player.rotation.y = player_yaw
	actor.grab.victim = player
	check(actor.grab.valid_contact(false), "Unobstructed head contact is reachable")
	check(player.begin_grab(actor, count), "Capture succeeds")
	actor.grab._change(Grab.Phase.HOLD)
	actor.grab.had_support = false
	actor.grab.was_seated = false
func check_ground_animation(raker: Raker) -> void:
	var visual := raker.get_node("BodyMesh")
	var animation: AnimationPlayer = visual.animation_player
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var other_animation: AnimationPlayer = actor.get_node("BodyMesh").animation_player
	var walk := animation.get_animation("game/walk")
	check(walk != null and walk != other_animation.get_animation("game/walk"), "Rakers own separate gameplay animation resources")
	if walk == null: return
	var model_scale: float = visual.get_node("Model").scale.z
	var gait_speeds: Dictionary = visual.GAIT_SPEEDS
	visual._ground_locomotion(.01, .2)
	check(animation.current_animation == "game/walk" and is_equal_approx(animation.speed_scale, .2 / (gait_speeds.walk * model_scale)), "Slow walk cadence follows movement during gait filtering")
	var phase := .37
	animation.seek(phase * walk.length, true)
	visual._ground_locomotion(1.0, 3.0)
	check(animation.current_animation == "game/chase" and is_equal_approx(animation.current_animation_position / animation.current_animation_length, phase), "Walk to chase preserves normalized step phase")
	visual._ground_locomotion(.01, .9)
	check(animation.current_animation == "game/chase" and is_equal_approx(animation.speed_scale, .9 / (gait_speeds.chase * model_scale)), "Chase cadence follows deceleration before the gait changes")
	raker.pursuit_gait = Raker.PursuitGait.RUN
	visual._ground_locomotion(1.0, 5.4)
	check(animation.current_animation == "game/sprint" and is_equal_approx(animation.current_animation_position / animation.current_animation_length, phase), "Chase to sprint preserves normalized step phase")
	raker.pursuit_gait = Raker.PursuitGait.VEHICLE_SPRINT
	visual._ground_locomotion(1.0, 4.5)
	check(animation.current_animation == "game/sprint" and is_equal_approx(animation.speed_scale, 4.5 / (gait_speeds.sprint * model_scale)), "Sprint hysteresis keeps the gait and matches its cadence to 4.5 m/s")
	raker.set_crouched(true)
	visual._ground_locomotion(1.0, .16)
	check(animation.current_animation == "game/crouch_walk" and is_equal_approx(animation.speed_scale, .16 / (gait_speeds.crouch_walk * model_scale)), "Slow crouch cadence follows movement")

func check_grab_clips(animation: AnimationPlayer) -> void:
	# Clip timing is authored in Blender against the same phase clock.
	var skeleton: Skeleton3D = actor.get_node("BodyMesh").skeleton
	var jaw := skeleton.find_bone("jaw")
	var closed := skeleton.get_bone_rest(jaw).basis.get_rotation_quaternion()
	var jaw_path := NodePath(str(animation.get_node(animation.root_node).get_path_to(skeleton)) + ":jaw")
	for clip_name in ["idle", "walk", "chase", "sprint", "alert", "crouch_idle", "crouch_walk"]:
		var clip := animation.get_animation("game/" + clip_name)
		var rotation := clip.find_track(jaw_path, Animation.TYPE_ROTATION_3D)
		if rotation < 0: continue # Godot drops constant rest tracks.
		for key_index in clip.track_get_key_count(rotation):
			check(closed.angle_to(clip.track_get_key_value(rotation, key_index)) < .01, "The filter stays closed during " + clip_name)
	for variant in ["stand", "low", "seat"]:
		for phase: int in Grab.CLIPS:
			var clip := animation.get_animation("game/grab_%s_%s" % [variant, Grab.CLIPS[phase]])
			check(clip != null and clip.loop_mode == Animation.LOOP_NONE, "Grab clip %s/%s exists and plays once" % [variant, Grab.CLIPS[phase]])
			if clip == null or phase == Grab.Phase.REACH: continue
			check(clip.length > Grab.DURATIONS[phase] - .02, "Grab clip %s/%s covers its phase" % [variant, Grab.CLIPS[phase]])
		var bite := animation.get_animation("game/grab_%s_bite" % variant)
		if bite == null: continue
		var track := bite.find_track(jaw_path, Animation.TYPE_ROTATION_3D)
		check(track >= 0, "Bite clip animates the jaw (%s)" % variant)
		if track < 0: continue
		var wound_up := closed.angle_to(bite.rotation_track_interpolate(track, 0.0))
		var clamp := closed.angle_to(bite.rotation_track_interpolate(track, Grab.BITE_CONTACT))
		var hold := animation.get_animation("game/grab_%s_hold" % variant)
		var hold_track := hold.find_track(bite.track_get_path(track), Animation.TYPE_ROTATION_3D)
		check(hold_track >= 0 and absf(closed.angle_to(hold.rotation_track_interpolate(hold_track, GrabRules.HOLD_DURATION)) - wound_up) < deg_to_rad(3), "Hold winds the jaw up into the bite (%s)" % variant)
		check(wound_up > clamp + deg_to_rad(15) and clamp > deg_to_rad(4), "Jaw snaps from gaping to clamped on flesh at contact (%s)" % variant)
		var reach := animation.get_animation("game/grab_%s_reach" % variant)
		var reach_track := reach.find_track(jaw_path, Animation.TYPE_ROTATION_3D)
		check(reach_track >= 0 and closed.angle_to(reach.rotation_track_interpolate(reach_track, reach.length)) > clamp, "Filter opens during the reach (%s)" % variant)
		for ending in ["miss", "release", "escape"]:
			var finish := animation.get_animation("game/grab_%s_%s" % [variant, ending])
			var end_track := finish.find_track(jaw_path, Animation.TYPE_ROTATION_3D)
			check(end_track >= 0 and closed.angle_to(finish.rotation_track_interpolate(end_track, finish.length)) < .01, "Filter reseals after %s %s" % [variant, ending])

func check_throat() -> void:
	const STEP := 1.0 / 60.0
	var visual := actor.get_node("BodyMesh")
	var throat: MeshInstance3D = visual.throat
	var tissue := throat.get_active_material(0) as StandardMaterial3D
	check(tissue != null and tissue.vertex_color_use_as_albedo, "The imported throat keeps its tissue and tooth colors")
	capture(GrabRules.MIN_PRESSES)
	visual._process(STEP)
	var caught := throat.get_blend_shape_value(0)
	actor.grab.tick(GrabRules.HOLD_DURATION * .25)
	visual._process(STEP)
	check(throat.get_blend_shape_value(0) > caught, "The hooks flare as the Raker lifts its victim")
	actor.grab.tick(GrabRules.HOLD_DURATION * .5)
	visual._process(STEP)
	check(throat.get_blend_shape_value(0) < caught, "The throat exhales during the struggle")
	actor.grab.tick(GrabRules.HOLD_DURATION * .25)
	visual._process(STEP)
	check(throat.get_blend_shape_value(0) > caught, "The airway opens for the lunge")
	actor.grab.tick(Grab.BITE_CONTACT)
	visual._process(STEP)
	check(is_zero_approx(throat.get_blend_shape_value(0)), "The throat contracts by tooth contact")

func check_grab_transitions(animation: AnimationPlayer) -> void:
	const STEP := 1.0 / 60.0
	var visual := actor.get_node("BodyMesh")
	# The clip lock is spent during the grab, not served again after it.
	for phase in [Grab.Phase.MISS, Grab.Phase.RELEASE, Grab.Phase.ESCAPE]:
		reset()
		actor.grab._change(phase)
		for _frame in ceili(Grab.DURATIONS[phase] / STEP) + 1: visual._process(STEP)
		check(is_zero_approx(visual.locked), "%s leaves no frozen pose behind" % Grab.Phase.keys()[phase])
	# Dodged hands stop at the edge of the catch and carry on into the miss.
	reset()
	actor.grab.start(player)
	var caught: Vector3 = actor.grab.update_reach_anchor()
	check(caught.is_equal_approx(player.grab_contact_origin()), "Hands aim straight at a player who can be caught")
	var hand := Vector3.INF
	var largest_reach_step := 0.0
	var miss_step := -1.0
	while actor.grab.phase in [Grab.Phase.REACH, Grab.Phase.MISS] and miss_step < 0.0:
		player.position.x += 5.0 * STEP
		var was_reaching: bool = actor.grab.phase == Grab.Phase.REACH
		actor.grab.tick(STEP)
		animation.advance(STEP)
		await process_frame
		await process_frame
		var now: Vector3 = actor.to_local(visual.bone_world_position("hand_R"))
		if hand.is_finite():
			if actor.grab.phase == Grab.Phase.REACH: largest_reach_step = maxf(largest_reach_step, now.distance_to(hand))
			elif was_reaching: miss_step = now.distance_to(hand)
		hand = now
	check(actor.grab.phase == Grab.Phase.MISS, "The dodge makes the reach miss")
	check(actor.grab.reach_anchor.slide(Vector3.UP).length() <= Grab.GRAB_RANGE + .001, "Dodged hands do not chase past the catching range")
	check(miss_step >= 0.0 and miss_step <= largest_reach_step, "Hands flow from the reach into the miss (%.3f m against %.3f m)" % [miss_step, largest_reach_step])
	reset()
	animation.play("game/idle", 0.0)

func check_hoist(animation: AnimationPlayer) -> void:
	# The Raker stands still and throws the victim, who hangs limp off the ground.
	const STEP := 1.0 / 60.0
	var visual := actor.get_node("BodyMesh")
	var limp: Node = player.limp_body()
	for ending in ["escape", "head", "left_arm"]:
		capture(10)
		player.set_physics_process(false) # Every release hands the controller back.
		visual.pose_modifier.yaw = 0.0
		var stood := player.global_transform
		var eye: Vector3 = player.grab_contact_origin()
		var foot_height: float = limp._world_bone("foot_L").y
		var body_side := Vector2.ZERO # Least and greatest, along the Raker's right.
		var mouth_side := Vector2.ZERO
		var base := Vector2.INF
		var raised := INF
		player.grab_control.presses = 6 if ending == "left_arm" else 0
		var previous_eye := Vector3.INF
		var largest_view_step := 0.0
		var face_turn := 0.0
		while player.is_grabbed():
			if ending == "escape" and actor.grab.elapsed > Grab.HOLD_SHAKES[3].x: actor.grab.escape()
			else: actor.grab.tick(STEP)
			if not player.is_grabbed(): break
			animation.advance(STEP)
			player.grab_control._update_bite_pull(STEP)
			player.grab_control._process(STEP)
			limp._physics_process(STEP)
			await process_frame
			var now: Vector3 = player.camera.global_position
			if previous_eye.is_finite(): largest_view_step = maxf(largest_view_step, now.distance_to(previous_eye))
			previous_eye = now
			if actor.grab.phase != Grab.Phase.HOLD or actor.grab.elapsed < Grab.HOLD_SHAKES[0].x + .06: continue
			var sides := Vector2(actor.to_local(limp._world_bone("pelvis")).x, actor.to_local(visual.bone_world_position("mouth")).x)
			if not base.is_finite(): base = sides
			body_side = Vector2(minf(body_side.x, sides.x - base.x), maxf(body_side.y, sides.x - base.x))
			mouth_side = Vector2(minf(mouth_side.x, sides.y - base.y), maxf(mouth_side.y, sides.y - base.y))
			face_turn = maxf(face_turn, absf(visual.pose_modifier.yaw))
			if actor.grab.elapsed > Grab.LIFT_END + .05: raised = minf(raised, limp._world_bone("foot_L").y - foot_height)
		check(player.global_position.is_equal_approx(stood.origin), "Hanging leaves the controller where it stood (%s)" % ending)
		check(raised > .1, "The Raker lifts the victim's feet off the ground (%s, %.2f m)" % [ending, raised])
		check(body_side.y - body_side.x > .1 and body_side.y - body_side.x > (mouth_side.y - mouth_side.x) * 3.0, "The victim is shaken, not the Raker (%s, %.3f m against %.3f m)" % [ending, body_side.y - body_side.x, mouth_side.y - mouth_side.x])
		check(face_turn < deg_to_rad(12), "The Raker's face stays square to the victim it shakes (%s, %.1f degrees)" % [ending, rad_to_deg(face_turn)])
		check(largest_view_step < .2, "The carried view never jumps (%s, %.3f m)" % [ending, largest_view_step])
		if ending == "head":
			check(player.is_player_dead and not limp.active, "A fatal bite hands the hanging body to the ragdoll (dead %s, limp %s, %s)" % [player.is_player_dead, limp.active, actor.grab.contact_failure])
			continue
		check(player.camera.global_position.y > eye.y + .1, "A released victim falls from where they hung (%s)" % ending)
		for _frame in ceili(limp.LAND_SECONDS / STEP) + 2:
			player.get_node("Visuals/Locomotion")._physics_process(STEP)
			limp._physics_process(STEP)
		check(limp.landing < 0.0 and limp.offset == Vector3.ZERO, "They land and the body is theirs again (%s)" % ending)
		check(absf(player.camera.position.y - player.get_node("Visuals/Locomotion").camera_rest_position.y) < .001, "The eyes return to standing height (%s)" % ending)
	reset()
	animation.play("game/idle", 0.0)

func check_alert(animation: AnimationPlayer) -> void:
	const STEP := 1.0 / 60.0
	var clip := animation.get_animation("game/alert")
	check(clip != null and clip.loop_mode == Animation.LOOP_NONE and is_equal_approx(clip.length, Raker.ALERT_SECONDS), "The alert clip plays once for the whole stand-off")
	for interrupted in [false, true]:
		reset()
		actor.ai_state = Monster.State.WANDER
		actor.current_combat_target = {}
		actor.velocity = Vector3.ZERO
		actor.is_idle = true
		actor.idle_timer = 10.0
		player.velocity = Vector3.ZERO
		player.position = Vector3(4, .02, -actor.detection_range * 2.0)
		for _frame in 20:
			await physics_frame
			actor._physics_process(STEP)
		check(actor.is_on_floor() and actor.ai_state == Monster.State.WANDER, "The Raker waits on the ground while nobody is near")
		player.position = Vector3(4, .02, -4)
		await physics_frame
		actor._physics_process(STEP)
		check(actor.ai_state == Monster.State.CHASE and actor.alert_remaining > 0.0, "Noticing a player on foot starts the stand-off")
		var start := actor.position
		if interrupted:
			actor.take_damage(8)
			check(is_zero_approx(actor.alert_remaining), "A solid hit breaks the stand-off")
			actor.current_health = actor.max_health
			continue
		var held := 0.0
		while actor.alert_remaining > 0.0 and held < 2.0:
			await physics_frame
			actor._physics_process(STEP)
			if actor.alert_remaining > 0.0: held += STEP
		check(absf(held - Raker.ALERT_SECONDS) < STEP * 3.0, "The stand-off lasts as long as its clip (%.2f s)" % held)
		check((actor.position - start).slide(Vector3.UP).length() < .15, "It holds its ground while it stares")
		check((-actor.global_basis.z).angle_to((player.position - actor.position).slide(Vector3.UP).normalized()) < deg_to_rad(10), "It turns to face the player before charging")
		for _frame in 30:
			await physics_frame
			actor._physics_process(STEP)
		check((actor.position - start).slide(Vector3.UP).length() > .3, "The charge follows the stand-off")
	reset()
	animation.play("game/idle", 0.0)

func check_foot_pursuit(animation: AnimationPlayer) -> void:
	const STEP := 1.0 / 60.0
	for escape in ["walk", "sprint", "sidestep"]:
		reset()
		actor.ai_state = Monster.State.CHASE
		actor.velocity = Vector3.ZERO
		player.position.z = actor.position.z - 2.7
		var began_reach := false
		for _frame in 360:
			await physics_frame
			var retreat := 8.0 if escape == "sprint" else 5.0
			player.velocity = Vector3(5, -1, 0) if escape == "sidestep" and began_reach else Vector3(0, -1, -retreat)
			player.move_and_slide()
			actor._physics_process(STEP)
			animation.advance(STEP)
			if not began_reach and actor.grab.phase == Grab.Phase.REACH:
				began_reach = true
				check(actor.grab.reach_duration == Grab.MOVING_REACH_DURATION, "Retreating target uses the moving reach")
				check(actor.velocity.z < -5.0, "Moving reach carries chase speed into the grab")
			if player.is_grabbed() or actor.grab.phase == Grab.Phase.MISS: break
		match escape:
			"walk": check(began_reach and player.is_grabbed(), "Raker catches a player retreating at 5 m/s inside the old slowdown range (phase %s, gap %.2f, %s)" % [Grab.Phase.keys()[actor.grab.phase], actor.position.distance_to(player.position), actor.grab.contact_failure])
			"sprint": check(not began_reach and not player.is_grabbed(), "A straight 8 m/s sprint opens the gap")
			"sidestep": check(began_reach and actor.grab.phase == Grab.Phase.MISS, "Sidestep during committed reach avoids capture")

## It leaves a survivor another monster holds to them, and never forgets who it picked.
func check_two_in_reach() -> void:
	reset()
	var mate: CharacterBody3D = load("res://player/player.tscn").instantiate()
	mate.controls = RemoteControls.new()
	mate.position = Vector3(.45, .02, -.85)
	world.add_child(mate)
	mate.set_physics_process(false)
	await process_frame
	player.position.x = -.3
	actor._refresh_combat_target(false)
	check(actor.target_player == player, "With two in reach it takes the nearer one")
	player.grab_control.immunity = 1.0
	actor._refresh_combat_target(false)
	check(actor.target_player == mate, "It turns to the one who can be taken")
	actor.grab.victim = player
	actor._refresh_combat_target(false)
	check(actor.target_player == player, "Mid-grab it keeps to the one it holds")
	actor.grab.victim = mate
	actor.grab._change(Grab.Phase.HOLD)
	mate.free()
	actor.grab.tick(.01)
	check(not actor.grab.busy() and actor.grab.victim == null, "A victim who leaves the game ends the grab")
	reset()

func check_sounds(animation: AnimationPlayer) -> void:
	var sfx := root.get_node("Sfx")
	var audio: Node = actor.get_node("Audio")
	MonsterSounds.stop_all(sfx)
	reset()
	# Play one chase cycle under the audio node; the plants land as footfalls.
	actor.velocity = Vector3.ZERO
	actor.move_and_slide()
	animation.play("game/chase", 0.0)
	animation.advance(0.0)
	var stepping_frames := 0
	for frame in ceili(animation.current_animation_length * Engine.physics_ticks_per_second) + 2:
		animation.advance(1.0 / Engine.physics_ticks_per_second)
		await physics_frame
		if MonsterSounds.playing(sfx, RakerAudio.RUN) > 0: stepping_frames += 1
	check(stepping_frames > 0, "A chasing Raker's gait lands audible footfalls")
	animation.play("game/idle", 0.0)
	MonsterSounds.stop_all(sfx)
	audio._rng.seed = 27
	actor.requires_sight = true
	actor.ai_state = Monster.State.CHASE
	actor.current_combat_target = {"node": player}
	actor.stand_off()
	check(MonsterSounds.playing(sfx, RakerAudio.ALERT) == 1, "The stare gets its own warning")
	actor.alert_remaining = 0.0
	player.position = actor.position + Vector3.FORWARD * RakerAudio.PANT_DISTANCE.y
	audio._physics_process(audio.vocal_in + .01)
	var far_gap: float = audio.vocal_in
	check(MonsterSounds.playing(sfx, RakerAudio.PANT) == 1, "Breaths follow the warning")
	actor.current_combat_target = {}
	actor._last_seen_position = player.position
	player.position = actor.position + Vector3.FORWARD * RakerAudio.PANT_DISTANCE.x
	audio._physics_process(far_gap + .01)
	check(audio.vocal_in > RakerAudio.PANT_SECONDS.x * 1.5, "Hidden movement cannot quicken the chase")
	actor._sight_search_remaining = actor.sight_memory_time
	audio._physics_process(.01)
	check(MonsterSounds.playing(sfx, RakerAudio.SNIFF) == 1 and MonsterSounds.playing(sfx, RakerAudio.PANT) == 0,
		"Local search replaces the pant with a sniff")
	actor.current_combat_target = {"node": player}
	actor._sight_search_remaining = -1.0
	audio._physics_process(.01)
	check(MonsterSounds.playing(sfx, RakerAudio.SNIFF) == 0 and MonsterSounds.playing(sfx, RakerAudio.PANT) == 1
		and audio.vocal_in < far_gap, "Reacquiring nearby immediately resumes faster breathing")
	actor.attack_started.emit("attack_left", 1.2)
	check(MonsterSounds.playing(sfx, RakerAudio.WINDUP) == 1 and MonsterSounds.playing(sfx, RakerAudio.PANT) == 0,
		"A sweep clears breathing for its windup tell")
	actor.attack_started.emit("grab_stand_reach", Grab.REACH_DURATION)
	check(MonsterSounds.playing(sfx, RakerAudio.LUNGE) == 1, "A grab reach starts with its lunge tell")
	actor.attack_started.emit("grab_stand_hold", GrabRules.HOLD_DURATION)
	check(MonsterSounds.playing(sfx, RakerAudio.HOLD) == 1 and MonsterSounds.playing(sfx, RakerAudio.LUNGE) == 1,
		"Capture adds a growl without repeating the tell")
	actor.attack_started.emit("grab_low_miss", Grab.DURATIONS[Grab.Phase.MISS])
	check(MonsterSounds.playing(sfx, RakerAudio.SNAP) == 1 and MonsterSounds.playing(sfx, RakerAudio.BITE) == 0,
		"A missed grab only snaps teeth")
	check(RakerAudio.WINDUP.priority > RakerAudio.GROWL.priority and RakerAudio.LUNGE.priority > RakerAudio.STEP.priority,
		"Attack tells outrank vocals and footfalls in a full pool")
	MonsterSounds.stop_all(sfx)
	actor.requires_sight = false
	actor.current_combat_target = {}
	actor.ai_state = Monster.State.WANDER
	audio._physics_process(.01)
	audio.vocal_in = 0.0
	await physics_frame
	check(MonsterSounds.playing(sfx, RakerAudio.GROWL) + MonsterSounds.playing(sfx, RakerAudio.CLICK) == 1
		and audio.vocal_in >= RakerAudio.WANDER_VOCAL_SECONDS.x and audio.vocal_in <= RakerAudio.WANDER_VOCAL_SECONDS.y,
		"A wandering Raker growls or clicks, then waits a wander interval")
	actor.reaction_started.emit()
	check(MonsterSounds.playing(sfx, RakerAudio.HURT) == 1, "Stagger interrupts the idle vocal")
	actor.is_dead = true
	actor.death_started.emit()
	check(MonsterSounds.playing(sfx, RakerAudio.DEATH) == 1 and MonsterSounds.playing(sfx, RakerAudio.HURT) == 0,
		"One dying breath replaces the grunt")
	MonsterSounds.stop_all(sfx)
	audio.vocal_in = 0.0
	await physics_frame
	check(MonsterSounds.playing(sfx, RakerAudio.GROWL) + MonsterSounds.playing(sfx, RakerAudio.CLICK) == 0, "A dead Raker is silent")
	actor.is_dead = false

func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(collision)
	world.add_child(floor_body)
	player = load("res://player/player.tscn").instantiate()
	world.add_child(player)
	actor = load("res://enemies/raker.tscn").instantiate()
	world.add_child(actor)
	actor.loot_drops = {}
	actor.target_player = player
	actor.set_physics_process(false)
	player.set_physics_process(false)
	actor.get_node("BodyMesh").set_process(false)
	var animation: AnimationPlayer = actor.get_node("BodyMesh").animation_player
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	animation.play("game/idle")
	animation.advance(0)
	await physics_frame
	capture(GrabRules.MIN_PRESSES)
	player.god_mode = true
	player.grab_control.immunity = 0
	check(not player.is_grabbed() and actor.grab.victim == null and not player.can_be_grabbed(), "Protection releases both sides and denies recapture")
	player.apply_grab_bite(actor, false)
	player.apply_grab_bite(actor, true)
	check(not player.is_player_dead and player.body_state.has_part(&"left_arm") and player.body_state.has_part(&"head"), "Neither bite can tear the protected player")
	player.god_mode = false
	player.set_physics_process(false)
	reset()
	await check_two_in_reach()
	# Every seed draws one immutable count in the approved range.
	var draws: Dictionary = {}
	for seed_value in 100:
		actor.grab.rng.seed = seed_value
		draws[actor.grab.rng.randi_range(6,10)] = true
	check(draws.size()==5,"RNG covers all five struggle counts")
	for required in range(6,11):
		for presses in range(required+1):
			var expected := 0 if presses==required else (1 if presses*5>=required*3 else 2)
			check(Grab.classify(presses,required)==expected,"Integer outcome %d/%d" % [presses,required])
		var threshold := ceili(required * .6)
		check(GrabRules.minimum_wounded_presses(required) == threshold, "Rounded 60 percent boundary %d" % required)
		capture(required)
		check(player.grab_control.required == required and player.grab_control.remaining == 1.0, "Capture preserves count and starts one-second HUD")
		check(player.grab_control.label.text == "1.0s", "Grab HUD shows remaining time without controls or outcome rules")
		check(is_equal_approx(player.grab_control.threshold_mark.position.x, 264.0), "HUD marker is at 60 percent")
		for i in required:
			key(true)
			key(true,true)
			if i < required-1: key(false)
		check(not player.is_grabbed() and player.current_player_health==100,"Immediate harmless escape %d" % required)
		for part: StringName in PlayerBodyState.PARTS:
			check(player.body_state.has_part(part),"Escape preserves %s" % part)
		check(actor.reaction_remaining==1 and player.grab_control.immunity==3,"Stagger and release immunity")
		check(player.grab_control.jump_release_required,"Final press cannot jump")
		key(false)
		check(not player.grab_control.jump_release_required,"Release re-arms jump")
	for count in [0, 5, 11, 99]:
		capture(count)
		check(player.grab_control.required == clampi(count, 6, 10), "Player clamps external capture counts to 6–10")
	# Exercise the actual REACH draw, not just the RNG in isolation.
	for seed_value in 20:
		reset()
		actor.grab.rng.seed = seed_value
		actor.grab.start(player)
		actor.grab.tick(Grab.REACH_DURATION)
		check(player.is_grabbed() and player.grab_control.required >= 6 and player.grab_control.required <= 10, "Production draw stays within unchanged 6–10 range")
		var drawn: int = player.grab_control.required
		actor.grab.tick(.5)
		check(player.grab_control.required == drawn, "Capture count is immutable during the hold")
	# Every integer rounding boundary chooses the same pose and bite outcome.
	for required in range(6, 11):
		var threshold := ceili(required * .6)
		for presses in [threshold - 1, threshold]:
			capture(required)
			player.grab_control.presses = presses
			actor.grab.tick(.7)
			player.grab_control._update_bite_pull(.18)
			check((player.grab_control.arm_grip_weight > 0) == (presses == threshold), "Arm preparation agrees with 60 percent boundary %d/%d" % [presses, required])
			actor.grab.tick(.3)
			check(actor.grab.phase == Grab.Phase.BITE and actor.grab.outcome == (1 if presses == threshold else 2), "Deadline resolves rounded threshold %d/%d" % [presses, required])
	capture(10)
	key(true)
	for i in 20: key(true,true)
	check(player.grab_control.presses==1,"Held/echo Space counts once")
	key(false)
	for i in 5:
		key(true)
		key(false)
	actor.grab.tick(.99)
	check(actor.grab.phase==Grab.Phase.HOLD and player.body_state.has_part(&"left_arm"),"One-second hold completes before biting")
	actor.grab.tick(.01)
	check(actor.grab.phase==Grab.Phase.BITE and actor.grab.outcome==1,"Exactly 60 percent locks wounded result")
	check(actor.grab.bite_part==&"left_arm","Wounded bite locks the left-arm target")
	key(true)
	check(player.grab_control.presses==6,"Deadline rejects new presses")
	check(animation.current_animation == "game/grab_stand_bite" and is_equal_approx(animation.speed_scale, 1.0), "Bite clip plays at gameplay speed")
	var sfx := root.get_node("Sfx")
	MonsterSounds.stop_all(sfx)
	actor.grab.tick(Grab.BITE_CONTACT - .01)
	check(MonsterSounds.playing(sfx, RakerAudio.BITE) == 0, "No crunch before contact")
	check(not actor.grab.clamped and player.grab_control.impact_remaining == 0.0, "Lunge has not closed the teeth")
	actor.grab.tick(.011)
	check(MonsterSounds.playing(sfx, RakerAudio.BITE) == 1, "Crunch at clamp")
	check(actor.grab.clamped and player.grab_control.impact_remaining > 0.0, "Clamp jolts the victim")
	check(player.current_player_health==100 and player.is_grabbed() and player.body_state.has_part(&"left_arm"), "Clamp neither damages nor severs")
	actor.grab.tick(Grab.BITE_TEAR - .02)
	check(player.current_player_health==100 and player.is_grabbed() and actor.grab.phase == Grab.Phase.BITE, "Thrash holds the victim until the tear")
	# Wrenches start and end at rest and alternate sides; the struggle heaves
	# stop before the wind-up. Clips and runtime share these beats.
	var wrench := func(cycle: float) -> float: return Grab.thrash(Grab.BITE_CONTACT + Grab.BITE_TEAR * cycle / Grab.THRASH_CYCLES)
	check(is_zero_approx(Grab.thrash(Grab.BITE_CONTACT)) and is_zero_approx(Grab.thrash(Grab.BITE_DURATION)), "Wrenches start at the clamp and settle by the tear")
	check(wrench.call(.3) > .3 and wrench.call(1.3) < -.3 and wrench.call(2.3) > wrench.call(.3), "Wrenches alternate sides and grow")
	check(Grab.hold_shake(Grab.HOLD_SHAKES[1].x) > .99 and Grab.hold_shake(Grab.HOLD_SHAKES[2].x) < -.99 and is_zero_approx(Grab.hold_shake(GrabRules.HOLD_DURATION - .3)), "The struggle throws the victim both ways and ends before the wind-up")
	actor.grab.tick(.021)
	check(MonsterSounds.playing(sfx, RakerAudio.TEAR) == 1, "Tear at release")
	check(player.current_player_health==50,"Bite bypasses ordinary hurt cooldown")
	check(not player.body_state.has_part(&"left_arm") and player.body_state.has_part(&"head") and player.body_state.has_part(&"right_arm"),"Wounded contact severs only the left arm")
	check(player.body_state.has_part(&"left_leg") and player.body_state.has_part(&"right_leg"),"Grab bites never remove legs")
	check(not player.is_grabbed() and not player.grab_control.hud.visible and player.grab_control.camera == null,"Bite contact immediately releases input, camera and HUD")
	check(actor.grab.phase == Grab.Phase.RELEASE and actor.grab.victim == null,"Only monster recovery continues after biting")
	actor.grab.tick(.02)
	check(player.current_player_health==50,"One damage at bite contact")
	actor.grab.tick(.25)
	check(not player.is_grabbed(),"Bite releases control")
	# A temporary shoulder-facing POV must never become movement/body yaw.
	# Exercise different world headings so this cannot pass by resetting to zero.
	for facing in [0.0, .65, -1.1]:
		capture(10, facing, facing + .35)
		var body_yaw: float = player.global_rotation.y
		player.grab_control._process(.2)
		check(absf(angle_difference(player.global_rotation.y, body_yaw)) < .0001,"Capture camera aim preserves body yaw %.2f" % facing)
		player.grab_control.presses = 6
		actor.grab.tick(GrabRules.HOLD_DURATION)
		var face_view: Quaternion = player.camera.quaternion
		actor.grab.tick(Grab.BITE_CONTACT * .5)
		player.grab_control._update_bite_pull()
		player.grab_control._process(.01)
		var follow: float = player.camera.quaternion.angle_to(face_view)
		check(follow > .01,"Arm bite view starts following the lunge to the shoulder %.2f" % facing)
		actor.grab.tick(Grab.BITE_CONTACT * .5 + Grab.BITE_TEAR * .5)
		player.grab_control._update_bite_pull()
		player.grab_control._process(.01)
		check(player.is_grabbed() and player.current_player_health == 100,"Victim is still held mid-thrash %.2f" % facing)
		check(player.camera.quaternion.angle_to(face_view) > maxf(.2, follow),"Clamped arm holds the view on the tearing %.2f" % facing)
		check(absf(angle_difference(player.global_rotation.y, body_yaw)) < .0001,"Tearing view preserves body yaw %.2f" % facing)
		# The last wrench settles before the rip, so release starts from it.
		actor.grab.tick(Grab.BITE_TEAR * .5 - .01)
		player.grab_control._update_bite_pull()
		player.grab_control._process(.01)
		var torn_view: Quaternion = player.camera.quaternion
		actor.grab.tick(.011)
		check(player.current_player_health == 50 and not player.is_grabbed(),"Turned POV arm bite survives and releases %.2f" % facing)
		check(not player.grab_control.hud.visible and player.grab_control.camera == null,"Turned POV releases camera and HUD at the tear %.2f" % facing)
		check(absf(angle_difference(player.global_rotation.y, body_yaw)) < .0001,"Arm bite release preserves body yaw %.2f" % facing)
		check(player.camera.quaternion.angle_to(torn_view) < .001,"Release continues from the tearing view without snapping %.2f" % facing)
		player.grab_control._process(.16)
		check(player.camera.quaternion.angle_to(face_view) > .2,"View stays on the torn arm right after release %.2f" % facing)
		player.camera.rotation.x -= .07
		player.rotation.y -= .18
		player.grab_control._process(1.0)
		check(absf(angle_difference(player.global_rotation.y, body_yaw - .18)) < .0001,"Released view recovery preserves mouse yaw %.2f" % facing)
		check(absf(player.camera.rotation.x + .07) < .0001,"Released view recovery preserves mouse pitch %.2f" % facing)
		check(not player.is_grabbed() and player.grab_control.camera == null,"Released view recovery does not reacquire ownership %.2f" % facing)
	capture(10)
	player.grab_control._process(.2)
	actor.grab.tick(GrabRules.HOLD_DURATION - .01)
	player.grab_control._process(.01)
	actor.grab.tick(.01)
	var held_view: Quaternion = player.camera.quaternion
	actor.grab.tick(Grab.BITE_CONTACT * .5)
	player.grab_control._update_bite_pull()
	player.grab_control._process(.01)
	check(actor.grab.bite_part == &"head" and player.camera.quaternion.angle_to(held_view) < .001,"Head bite keeps the face view through the lunge")
	for cancel_view in [false, true]:
		capture(10)
		player.grab_control._process(.2)
		player.grab_control.presses = 6
		actor.grab.tick(GrabRules.HOLD_DURATION)
		actor.grab.tick(Grab.BITE_DURATION)
		player.grab_control._process(.16)
		# Large mouse motion reaches the visible pitch limit while the effect
		# still points down; removing it must not reveal a base above 80 degrees.
		player.camera.rotation.x = deg_to_rad(80)
		if cancel_view: player.grab_control.clear_view_recovery()
		else: player.grab_control._process(1.0)
		check(absf(player.camera.rotation.x) <= deg_to_rad(80) + .0001,"Post-bite view respects pitch limits on completion/cancel %s" % cancel_view)
	capture(10, .4, .75)
	player.grab_control._process(.2)
	player.grab_control.presses = 6
	actor.grab.tick(GrabRules.HOLD_DURATION)
	player.camera.rotation = Vector3(-.5, .9, 0)
	actor.grab.tick(Grab.BITE_DURATION)
	check(player.current_player_health == 50 and not player.is_grabbed(),"World-transition fixture survives the arm bite")
	var destination := Transform3D(Basis(Vector3.UP, -1.25), Vector3(3, .02, -2))
	player.complete_world_transition(destination)
	player.grab_control._process(1.0)
	check(player.camera.rotation.is_equal_approx(Vector3.ZERO),"Old bite recovery cannot rotate a new world's reset camera")
	check(player.global_transform.is_equal_approx(destination),"Old bite recovery preserves the world-transition body transform")
	capture(10)
	player.body_state.sever(&"left_arm")
	player._apply_body_capabilities()
	player.grab_control.presses = 6
	actor.grab.tick(GrabRules.HOLD_DURATION)
	check(actor.grab.outcome==2 and actor.grab.bite_part==&"head","Missing left arm promotes wounded result to fatal head bite")
	actor.grab.tick(Grab.BITE_DURATION)
	check(player.is_player_dead and not player.body_state.has_part(&"head"),"Promoted bite severs the head and follows death cleanup")
	capture(6)
	player.grab_control.presses = 6
	actor.grab.tick(GrabRules.HOLD_DURATION)
	check(actor.grab.phase==Grab.Phase.ESCAPE and not player.is_grabbed() and player.current_player_health==100,"Deadline classification of full struggle also escapes harmlessly")
	check(player.body_state.has_part(&"left_arm") and player.body_state.has_part(&"head"),"Deadline escape has no bite target or severance")
	capture(6)
	var second: Raker = load("res://enemies/raker.tscn").instantiate()
	world.add_child(second)
	second.set_physics_process(false)
	check(not player.begin_grab(second,6),"Single captor ownership")
	check_ground_animation(second)
	second.free()
	key(true)
	actor.grab.cancel()
	check(not player.can_be_grabbed(),"Three-second regrab immunity")
	actor.attack_timer = 0.0
	actor._execute_attack_on_target(actor._build_combat_target(player, "player"))
	check(not actor.grab.busy() and actor.strike_elapsed < 0 and actor.attack_timer == 0.0,
		"Grab immunity cannot trigger a swing or consume the next grab")
	player.grab_control._physics_process(3)
	check(player.can_be_grabbed(),"Immunity expires")
	actor._execute_attack_on_target(actor._build_combat_target(player, "player"))
	check(actor.grab.phase == Grab.Phase.REACH and actor.strike_elapsed < 0,
		"The Raker reaches with both hands as soon as the player is vulnerable")
	reset()
	actor.grab.start(player)
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3,3,.1)
	wall_shape.shape = box
	wall.add_child(wall_shape)
	world.add_child(wall)
	wall.position = Vector3(0,1,-.4)
	await physics_frame
	actor.grab.tick(.6)
	check(not player.is_grabbed() and actor.grab.phase==Grab.Phase.MISS,"New wall/intact panel blocks capture at windup end")
	wall.free()
	await physics_frame
	for low_health in [false,true]:
		capture(10)
		player.current_player_health = 40 if low_health else 100
		player.grab_control.presses = 6 if low_health else 5
		actor.grab.tick(GrabRules.HOLD_DURATION)
		check(actor.grab.bite_part==(&"left_arm" if low_health else &"head"),"Fatal versus wounded result selects the actual bitten part")
		actor.grab.tick(Grab.BITE_DURATION)
		check(player.is_player_dead and player.current_player_health==0 and not player.is_grabbed(),"Fatal/sub-50 HP bite follows death cleanup")
		check(player.grab_control.recovery_camera == null,"Fatal bite does not start a survivor arm turn")
		check(player.body_state.has_part(&"head")==low_health,"Only a fatal head result removes the head")
	reset()
	player.body_state.sever(&"left_leg")
	player.body_state.sever(&"right_leg")
	player._apply_body_capabilities()
	player.damage_cooldown = 0
	var target := actor._build_combat_target(player, "player")
	actor._execute_attack_on_target(target)
	check(actor.strike_elapsed < 0, "A crawling player cannot trigger a claw strike")
	actor._tick_strike(actor.strike_contact)
	check(player.current_player_health == 100, "No swipe damage while crawling")
	reset()
	player.locomotion_state = player.LocomotionState.CLIMBING
	actor._try_auto_attack_touching_targets(player, [player])
	actor._execute_attack_on_target(target)
	check(actor.strike_elapsed < 0, "Contact and pursuit cannot start a swing against a climber")
	player.locomotion_state = player.LocomotionState.NORMAL
	capture(6)
	actor.take_damage(8)
	check(not player.is_grabbed() and actor.grab.phase==Grab.Phase.NONE,"8 damage interrupts")
	capture(6)
	player.complete_world_transition(Transform3D.IDENTITY)
	check(not player.is_grabbed() and not actor.grab.busy(),"World transition clears both owners")
	capture(6)
	actor.grab.had_support = true
	actor.grab.support = null
	actor.grab.tick(.01)
	check(not player.is_grabbed(),"Loss of original shared support cancels")
	capture(6)
	var item_count: int = player.inventory.items.size()
	player.drop_item()
	check(player.inventory.items.size()==item_count and not player.enter_ui_mode(),"Hard control blocks item/UI")
	Input.action_press("move_forward")
	player._process_normal_movement(.016)
	Input.action_release("move_forward")
	check(Vector2(player.velocity.x,player.velocity.z).length()<.01,"WASD is ignored with physics active")
	reset()
	actor.grab.start(player)
	player.position.x = 4
	actor.grab.tick(.6)
	check(actor.grab.phase==Grab.Phase.MISS and not player.is_grabbed(),"Windup rechecks range")
	check_grab_clips(animation)
	check_throat()
	await check_grab_transitions(animation)
	await check_hoist(animation)
	await check_alert(animation)
	await check_foot_pursuit(animation)
	await check_sounds(animation)
	for path in [DisposableLight.FLARE, DisposableLight.LIGHTSTICK]:
		reset()
		player.add_item("Test light", false, path)
		var held := player.held_item_node as DisposableLight
		player._activate_disposable_light(held)
		capture(6)
		held = player.held_item_node as DisposableLight
		player._advance_disposable_lights(.25)
		check(held != null and held.emitter.is_visible_in_tree() and held.condition < 100.0, "%s stays lit and keeps burning in a Raker grab" % path.get_file())
		if path == DisposableLight.FLARE:
			player._advance_disposable_lights(DisposableLight.FLARE_SECONDS)
			check(player.is_grabbed() and player.inventory.items.is_empty(), "A flare that expires mid-grab disappears without releasing the player")
		reset()
		player.consume_active_item()
	capture(6)
	actor.free()
	check(not player.is_grabbed() and not player.grab_control.hud.visible,"Removing monster releases HUD/input")
	world.free()
	if failures.is_empty(): print("PASS: Raker pursuit, gait playback, grab outcomes, ownership and cleanup")
	else:
		for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)
