extends SceneTree

const ApparitionScene := preload("res://enemies/white_apparition/white_apparition.tscn")
const Apparition := preload("res://enemies/white_apparition/white_apparition.gd")
const LightExposure := preload("res://core/apparition_light_exposure.gd")
const BlackApparition := preload("res://enemies/black_apparition/black_apparition.gd")
const MonsterSounds := preload("res://tests/support/monster_sound_probe.gd")
const WhiteAudio := preload("res://enemies/white_apparition/white_apparition_audio.gd")
const BlackAudio := preload("res://enemies/black_apparition/black_apparition_audio.gd")
const WhiteEncounter := preload("res://world/white_apparition_encounter.gd")

class EncounterWorld extends Node3D:
	var play_ready := true

class SeedSource extends Node:
	var field: WorldField
	var profile: WorldProfile
	var restoring_entities := false

class Survivor extends CharacterBody3D:
	var controls: PlayerControls
	var camera: Camera3D
	var seated_in: Node3D
	var in_ui_mode := false
	var is_player_dead := false
	var blocked := false
	var grabbed := false
	var lethal_contacts := 0
	var survival := PlayerSurvival.new()

	func _init() -> void:
		add_to_group(Groups.PLAYER)

	func is_gameplay_input_blocked() -> bool:
		return blocked

	func is_grabbed() -> bool:
		return grabbed

	func drain_san(amount: float) -> void:
		survival.drain_san(amount)

	func execution_contact_position() -> Vector3:
		return to_global(Vector3.UP * 1.55)

	func blame(_source: String) -> void: pass
	func kill() -> void:
		lethal_contacts += 1
		is_player_dead = true

class Seat extends Node3D:
	var seat_camera: Camera3D

var _failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if ok: return
	_failures.append(label)
	push_error(label)

func _run() -> void:
	_check_visual_motion()
	_check_drain_rates()
	_check_refresh_chances()
	await _check_encounter()
	await _check_black_apparition()
	await _check_sounds()
	if _failures.is_empty():
		print("PASS: White and black apparition encounter behavior")
	quit(0 if _failures.is_empty() else 1)

func _check_visual_motion() -> void:
	var visual = load("res://enemies/white_apparition/white_apparition_visual.gd").new()
	root.add_child(visual)
	visual.set_process(false)
	visual._rng.seed = 2026
	visual.begin_appearance()
	visual.position = Vector3(4, 0, -7)
	visual.rotation.y = 0.6
	visual._clock = 0.0
	var skeleton: Skeleton3D = visual._skeletons[0]
	var feet: Array[int] = [skeleton.find_bone("FootL"), skeleton.find_bone("FootR")]
	var ankles: Array[Vector3] = []
	for foot in feet:
		ankles.append(skeleton.get_bone_global_rest(foot).origin)
	var start_head: Vector3 = visual.gaze_points()[1]
	var max_head_motion := 0.0
	var max_foot_drift := 0.0
	var max_anchor_step := 0.0
	var previous_gaze := PackedVector3Array()
	for phrase in 6:
		visual._phrase = phrase
		visual._phrase_time = 0.0
		visual._phrase_duration = 4.0 if phrase < 5 else 0.22
		# The shudder runs through its full envelope and returns to a sustained phrase.
		for tick in 240:
			visual._process(1.0 / 60.0)
			var gaze: PackedVector3Array = visual.gaze_points()
			if gaze.size() != 2 or not gaze[0].is_finite() or not gaze[1].is_finite():
				_check(false, "Animated gaze anchors stay finite through phrase %d" % phrase)
				visual.free()
				return
			for anchor in previous_gaze.size():
				max_anchor_step = maxf(max_anchor_step, gaze[anchor].distance_to(previous_gaze[anchor]))
			previous_gaze = gaze
			max_head_motion = maxf(max_head_motion, gaze[1].distance_to(start_head))
			for side in feet.size():
				max_foot_drift = maxf(max_foot_drift, skeleton.get_bone_global_pose(feet[side]).origin.distance_to(ankles[side]))
	_check(max_head_motion > 0.3, "Head gaze anchor follows substantial body contortion in world space")
	_check(max_anchor_step < 0.16, "Gaze anchors move without snapping through phrase transitions")
	_check(max_foot_drift < 0.02, "Both ankles remain planted throughout all motion phrases")
	visual.free()

func _check_drain_rates() -> void:
	for sample: Vector2 in [Vector2(0, 220), Vector2(8, 100), Vector2(15, 50), Vector2(25, 15), Vector2(40, 5.859375)]:
		_check(is_equal_approx(Apparition._san_drain_rate(sample.x), sample.y), "SAN drain is %.3f per second at %.1f m" % [sample.y, sample.x])
	var previous := Apparition._san_drain_rate(0.0)
	for distance in range(1, 121):
		var rate := Apparition._san_drain_rate(float(distance))
		_check(rate > 0.0 and rate < previous, "SAN drain remains positive and falls with distance at %d m" % distance)
		previous = rate

func _check_refresh_chances() -> void:
	_check(is_equal_approx(Apparition._refresh_chance(0.0), 0.1), "Refresh chance is 10% before 30 m")
	_check(is_equal_approx(Apparition._refresh_chance(30.0 * 60.0 - 0.001), 0.1), "Refresh chance stays 10% below 30 m")
	_check(is_equal_approx(Apparition._refresh_chance(30.0 * 60.0), 0.3), "Refresh chance becomes 30% at 30 m")
	_check(is_equal_approx(Apparition._refresh_chance(60.0 * 60.0 - 0.001), 0.3), "Refresh chance stays 30% below 60 m")
	_check(is_equal_approx(Apparition._refresh_chance(60.0 * 60.0), 0.6), "Refresh chance becomes 60% at 60 m")

func _check_encounter() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.own_world_3d = true
	root.add_child(viewport)
	var world := EncounterWorld.new()
	world.set_meta("entity_domain", true)
	viewport.add_child(world)
	var chunk := ChunkGenerator.new()
	world.add_child(chunk)
	var surface := MeshInstance3D.new()
	surface.name = "Ground"
	chunk.add_child(surface)
	_static_box(surface, Vector3(0, -0.5, 0), Vector3(120, 1, 120))
	var roof := _static_box(world, Vector3(29, 3.0, -14), Vector3(4, 0.4, 4))
	var head_occluder := _static_box(world, Vector3(0, 1.8, -7.5), Vector3(0.4, 0.1, 0.4))
	var player := Survivor.new()
	player.name = "Player"
	player.camera = Camera3D.new()
	player.camera.position = Vector3(0, 1.55, 0)
	player.add_child(player.camera)
	var player_shape := _box(player, Vector3(0, 1.55, 0), Vector3.ONE)
	world.add_child(player)
	player.camera.make_current()
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	clock.set_process(false)
	world.add_child(clock)
	await physics_frame
	await physics_frame
	_check_seeded_outdoor_encounters(world, player, clock)
	clock.elapsed_seconds = 14.0 * 3600.0
	var apparition := ApparitionScene.instantiate() as Apparition
	world.add_child(apparition)
	apparition.set_physics_process(false)
	apparition.get_node("Visual").set_process(false)
	apparition.configure(player, clock)
	apparition._rng.seed = 2026
	await physics_frame
	await physics_frame
	apparition._physics_process(0.0)

	var chest := Vector3(0.0, 1.55, -15.0)
	var head := Vector3(0.0, 2.05, -15.0)
	_check(not apparition._can_confirm(player.camera, chest, head), "Hidden apparitions cannot confirm a sighting")
	apparition.show()
	_check(not apparition._can_confirm(player.camera, chest, head), "Occluding just the head breaks the sighting")
	head_occluder.position.y = 1.55
	await physics_frame
	await physics_frame
	_check(not apparition._can_confirm(player.camera, chest, head), "Occluding just the chest breaks the sighting")
	head_occluder.queue_free()
	await physics_frame
	await physics_frame
	_check(apparition._can_confirm(player.camera, chest, head), "Clear center rays ignore the observer's own collision RID")
	for screen_position in [Vector2(0.71, 0.5), Vector2(0.5, 0.71)]:
		var edge := player.camera.project_position(screen_position * Vector2(viewport.size), 15.0)
		_check(not apparition._can_confirm(player.camera, edge, edge + Vector3.UP * 0.5), "Peripheral horizontal or vertical screen projection does not count")
	_check(not apparition._can_confirm(player.camera, chest - Vector3.FORWARD * 30.0, head - Vector3.FORWARD * 30.0), "Points behind the camera do not count")
	_check(apparition._can_confirm(player.camera, chest + Vector3.FORWARD * 30.0, head + Vector3.FORWARD * 30.0), "Clear center gaze beyond 40 m can confirm")
	var camera_far := player.camera.far
	player.camera.far = 34.0
	_check(not apparition._can_confirm(player.camera, chest + Vector3.FORWARD * 30.0, head + Vector3.FORWARD * 30.0), "The camera far plane still bounds gaze")
	_check(not apparition._find_emergence(player.camera).is_finite(), "The spawn band respects the camera far plane")
	player.camera.far = camera_far
	var fog := Environment.new()
	fog.fog_enabled = true
	fog.fog_mode = Environment.FOG_MODE_DEPTH
	fog.fog_density = 1.0
	fog.fog_depth_end = 34.0
	player.camera.environment = fog
	_check(not apparition._find_emergence(player.camera).is_finite(), "Opaque depth fog bounds emergence")
	player.camera.environment = null
	var space := world.get_world_3d().direct_space_state
	_check(not apparition._grounded_position(space, roof.position, 4.0, 8.0).is_finite(), "A roof cannot support an emergence")
	_check(apparition._grounded_position(space, Vector3(0, 0, -15), 4.0, 8.0).is_finite(), "Streamed ground supports an emergence")

	var other_camera := Camera3D.new()
	world.add_child(other_camera)
	other_camera.make_current()
	_check(apparition._active_player_camera() == null, "An unrelated current camera cannot score for the player")
	var seat := Seat.new()
	seat.seat_camera = other_camera
	world.add_child(seat)
	player.seated_in = seat
	_check(apparition._active_player_camera() == other_camera, "The player's current driving camera is eligible")
	player.seated_in = null
	player.camera.make_current()
	player.in_ui_mode = true
	_check(apparition._active_player_camera() == null, "Player UI excludes gaze")
	player.in_ui_mode = false
	player.blocked = true
	_check(apparition._active_player_camera() == null, "Settings and captured release input exclude gaze")
	player.blocked = false
	player.grabbed = true
	_check(apparition._active_player_camera() == null, "Grab execution views exclude gaze")
	player.grabbed = false
	apparition.hide()

	_check_spawn_bands(apparition, player.camera)
	_check_outdoor_schedule(apparition, player, clock)
	var edge_chest := player.camera.project_position(Vector2(1288, 360), 35.0)
	_check(not player.camera.is_position_in_frustum(edge_chest), "Edge fixture puts the chest just outside the viewport")
	_check(not apparition._body_outside_view(edge_chest - Apparition.CHEST, player.camera.get_frustum()), "An offscreen chest can still leave part of the silhouette in view")

	_check(apparition._try_emerge(player.camera), "A daytime fixture can force a valid emergence")
	_check(apparition._phase == Apparition.Phase.VISIBLE and apparition.get_node("Visual").is_visible_in_tree(), "An emergence is active on its first tick")
	_check(apparition._body_outside_view(apparition.global_position, player.camera.get_frustum()), "An emergence starts entirely outside the current view")
	apparition._time_left = 0.0
	apparition._physics_process(1.0 / 60.0)
	_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.get_node("Visual").is_visible_in_tree(), "An unconfirmed appearance disappears on the expiry tick")
	_check(player.survival.san == PlayerSurvival.MAX_SAN, "An unseen apparition does not rapidly drain SAN")

	_check(apparition._try_emerge(player.camera), "The apparition can emerge again after going unseen")
	player.camera.look_at(apparition.to_global(Apparition.CHEST))
	apparition._physics_process(0.59)
	_check(apparition._phase == Apparition.Phase.VISIBLE, "A glance shorter than 0.6 seconds does not confirm")
	player.camera.rotate_y(PI)
	apparition._physics_process(0.01)
	player.camera.look_at(apparition.to_global(Apparition.CHEST))
	apparition._physics_process(0.59)
	_check(apparition._phase == Apparition.Phase.VISIBLE, "An interruption restarts the gaze dwell")
	apparition._physics_process(0.02)
	_check(apparition._phase == Apparition.Phase.CONFIRMED, "The first uninterrupted gaze confirms the apparition")
	var visual = apparition.get_node("Visual")
	var pose: PackedVector3Array = visual.gaze_points()
	visual._process(1.0 / 60.0)
	_check(visual.gaze_points() != pose, "White apparition keeps animating after confirmation")

	await _check_confirmed_encounter(apparition, player, world, clock)
	await _check_lethal_pursuit(apparition, player, world, clock)
	await _check_seated_contact(apparition, player, player_shape, world)
	player.seated_in = null
	player.is_player_dead = false
	player_shape.disabled = false
	await _check_white_company(apparition, player, world, clock)
	viewport.free()

## A teammate's body, with eyes that are never on this screen.
func _teammate(world: Node3D, at: Vector3) -> Survivor:
	var mate := Survivor.new()
	mate.controls = RemoteControls.new()
	mate.camera = Camera3D.new()
	mate.camera.position = Vector3(0, 1.55, 0)
	mate.add_child(mate.camera)
	_box(mate, Vector3(0, 1.55, 0), Vector3.ONE)
	mate.position = at
	world.add_child(mate)
	return mate

func _check_white_company(apparition: Apparition, player: Survivor, world: Node3D, clock: WorldClock) -> void:
	const TICK := 1.0 / 60.0
	clock.elapsed_seconds = 14.0 * 3600.0
	player.camera.look_at(Vector3(0, 1.55, 1))
	var mate := _teammate(world, Vector3(10, 0, -15))
	await physics_frame
	await physics_frame
	apparition.configure(player, clock)
	apparition._physics_process(0.0)
	_check(apparition._try_emerge(player.camera), "The shared fixture can force an emergence")
	var place := Vector3(0, 0.04, -15)
	apparition.global_position = place
	var chest := apparition.to_global(Apparition.CHEST)
	mate.camera.look_at(chest)
	var san := player.survival.san
	apparition._update_visible(player.camera, Apparition.GAZE_SECONDS)
	_check(apparition._phase == Apparition.Phase.CONFIRMED, "A teammate's gaze confirms the apparition")
	apparition._update_visible(player.camera, 0.1)
	var drain := Apparition._san_drain_rate(mate.camera.global_position.distance_to(chest)) * 0.1
	_check(is_equal_approx(mate.survival.san, PlayerSurvival.MAX_SAN - drain) and player.survival.san == san, "Only the one looking at it loses SAN")
	mate.camera.rotate_y(deg_to_rad(35.0))
	apparition._update_visible(player.camera, 0.1)
	_check(apparition.global_position == place, "It does not move while a teammate still has it in view")
	mate.camera.rotate_y(deg_to_rad(145.0))
	apparition._update_visible(player.camera, 0.1)
	_check(apparition.global_position != place, "It moves once nobody sees it")

	# Back to back, the two see most of the ground around them.
	mate.global_position = Vector3(2, 0, 0)
	mate.camera.look_at(Vector3(2, 1.55, -1))
	await physics_frame
	for attempt in 6:
		var point := apparition._find_emergence(player.camera)
		_check(not point.is_finite() or not apparition._seen_by_others(point), "It never appears in a teammate's view")
	mate.camera.look_at(Vector3(2, 1.55, 1))
	var exposed := 0
	for attempt in 6:
		var point := apparition._find_emergence(player.camera)
		mate.camera.look_at(Vector3(2, 1.55, -1))
		exposed += int(point.is_finite() and apparition._seen_by_others(point))
		mate.camera.look_at(Vector3(2, 1.55, 1))
	_check(exposed > 0, "Those places would show it to a teammate who looked there")

	mate.global_position = Vector3(0, 0, -4)
	apparition.global_position = Vector3(0, 0.04, -6)
	await physics_frame
	await physics_frame
	apparition._phase = Apparition.Phase.VISIBLE
	apparition._time_left = 10.0
	for tick in 120:
		apparition._physics_process(TICK)
		if mate.is_player_dead: break
	_check(mate.lethal_contacts == 1 and not player.is_player_dead, "It kills a teammate in its way, and nobody else")
	_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.visible, "Killing a teammate ends the appearance")
	mate.free()

## One encounter of each kind, around one player at a time.
func _check_shared_encounters(world: Node3D, player: Survivor) -> void:
	var white := WhiteEncounter.new()
	var black := BlackApparitionEncounter.new()
	world.add_child(white)
	world.add_child(black)
	var mate := _teammate(world, Vector3(5, 0, 0))
	var tick := func() -> void:
		white._physics_process(0.0)
		if white._apparition.is_physics_processing(): white._apparition._physics_process(0.0)
		black._physics_process(0.0)
	tick.call()
	_check(white._apparition._player == player and black._player == player, "An encounter starts with the local player")
	var apparition: WhiteApparition = white._apparition
	var wait := apparition._time_left
	var inside := SubViewport.new()
	inside.own_world_3d = true
	root.add_child(inside)
	player.reparent(inside)
	tick.call()
	_check(white._apparition == apparition and apparition._player == mate and apparition.is_physics_processing(), "With one player indoors it turns to a teammate outdoors")
	_check(apparition._time_left == wait, "The wait goes on around the next player")
	_check(black._player == mate and black._delay > 0.0, "So does the Black apparition")
	player.reparent(world)
	player.camera.make_current()
	tick.call()
	_check(apparition._player == mate and black._player == mate, "It keeps its player while they stay")
	mate.is_player_dead = true
	tick.call()
	_check(apparition._player == player and black._player == player, "When that player dies it turns to the other")
	mate.reparent(inside)
	player.reparent(inside)
	wait = apparition._time_left
	tick.call()
	_check(is_instance_valid(white._apparition) and not apparition.is_physics_processing() and apparition._time_left == wait, "With nobody outdoors the wait is kept")
	_check(black._player == null, "With nobody outdoors the Black apparition is cleared")
	player.reparent(world)
	player.camera.make_current()
	inside.free()
	WorldEntities.get_container(world).free()
	white.free()
	black.free()

func _check_spawn_bands(apparition: Apparition, camera: Camera3D) -> void:
	var frustum := camera.get_frustum()
	for attempt in 8:
		var point := apparition._find_emergence(camera)
		var distance := camera.global_position.distance_to(point + Apparition.CHEST)
		_check(point.is_finite() and distance >= 35.0 and distance <= 55.0, "Emergence is between 35 m and 55 m")
		_check(point.is_finite() and apparition._body_outside_view(point, frustum), "Emergence is entirely offscreen")

func _check_outdoor_schedule(apparition: Apparition, player: Survivor, clock: WorldClock) -> void:
	var camera := player.camera
	clock.elapsed_seconds = 5.99 * 3600.0
	var prior_refresh := apparition._refresh_elapsed
	var prior_wait := apparition._time_left
	_check(prior_wait >= 900.0 and prior_wait <= 2100.0, "First emergence waits 15–35 minutes")
	apparition._physics_process(1.0)
	_check(apparition._phase == Apparition.Phase.HIDDEN and apparition._refresh_elapsed == prior_refresh and apparition._time_left == prior_wait, "Night suspends refresh and emergence timers")
	clock.elapsed_seconds = 6.0 * 3600.0
	apparition._physics_process(1.0)
	_check(apparition._refresh_elapsed > prior_refresh, "Daylight advances the refresh timer")
	var preserved_wait := apparition._time_left
	var preserved_refresh := apparition._refresh_elapsed
	apparition.suspend_outdoors()
	_check(not apparition.visible and not apparition.is_physics_processing(), "Leaving outdoors hides and suspends the apparition")
	_check(apparition._time_left == preserved_wait and apparition._refresh_elapsed == preserved_refresh, "Suspending a hidden encounter preserves its timers")
	_check(apparition._try_emerge(camera), "The outdoor suspension fixture can force an emergence")
	apparition.suspend_outdoors()
	_check(not apparition.visible and apparition._time_left >= 900.0 and apparition._time_left <= 2100.0, "Suspending an active actor clears it and starts a fresh wait")
	_check_refresh_retries(apparition, camera)
	_check_active_dusk(apparition, player, clock)

func _check_refresh_retries(apparition: Apparition, camera: Camera3D) -> void:
	var camera_far := camera.far
	var probe := RandomNumberGenerator.new()
	for roll_passes: bool in [false, true]:
		var found_seed := false
		for candidate in 32:
			probe.seed = candidate
			if (probe.randf() < 0.6) != roll_passes: continue
			apparition._rng.seed = candidate
			found_seed = true
			break
		_check(found_seed, "The seeded fixture supplies a known refresh roll")
		# Use clear terrain for a failed roll and a too-short view for a passed roll.
		camera.far = 34.0 if roll_passes else camera_far
		apparition._refresh_elapsed = 3600.0
		apparition._time_left = 0.0
		apparition._physics_process(1.0)
		_check(not apparition.visible and apparition._refresh_elapsed == 3601.0, "A missed refresh preserves elapsed daytime")
		_check(apparition._time_left >= 300.0 and apparition._time_left <= 900.0, "A missed refresh retries in 5–15 minutes")
	camera.far = camera_far

func _check_active_dusk(apparition: Apparition, player: Survivor, clock: WorldClock) -> void:
	var camera := player.camera
	clock.elapsed_seconds = 14.0 * 3600.0
	_check(apparition._try_emerge(camera), "The dusk fixture can force a daytime emergence")
	apparition.global_position = Vector3(0.0, 0.04, -15.0)
	clock.elapsed_seconds = 18.0 * 3600.0
	apparition._time_left = 0.0
	apparition._physics_process(0.0)
	_check(apparition._phase == Apparition.Phase.VISIBLE and apparition.visible, "A dusk transition preserves an unconfirmed figure still in frame")
	var daytime_view := camera.basis
	camera.rotate_y(PI)
	apparition._physics_process(0.0)
	_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.visible, "Dusk removes an active silhouette while it is fully offscreen")
	_check(apparition._time_left >= 900.0 and apparition._time_left <= 2100.0, "Dusk starts a fresh 15–35 minute eligible-time wait")
	_check(apparition._refresh_elapsed == 0.0, "Dusk despawn resets elapsed daytime for the next encounter")
	camera.basis = daytime_view
	clock.elapsed_seconds = 14.0 * 3600.0

func _check_confirmed_encounter(apparition: Apparition, player: Survivor, world: Node3D, clock: WorldClock) -> void:
	var camera := player.camera
	var visual = apparition.get_node("Visual")
	var distant := Vector3(0.0, 0.04, -45.0)
	apparition.global_position = distant
	camera.look_at(apparition.to_global(Apparition.CHEST))
	var distance := camera.global_position.distance_to(distant + Apparition.CHEST)
	var san := player.survival.san
	apparition._update_visible(camera, 0.5)
	_check(is_equal_approx(player.survival.san, san - Apparition._san_drain_rate(distance) * 0.5), "Centered confirmed gaze drains SAN at 45 m")
	var confirmed_position := Vector3(0.0, 0.04, -15.0)
	apparition.global_position = confirmed_position
	apparition._appearance_origin = confirmed_position
	camera.look_at(apparition.to_global(Apparition.CHEST))
	distance = camera.global_position.distance_to(confirmed_position + Apparition.CHEST)
	san = player.survival.san
	apparition._update_visible(camera, 1.5)
	_check(is_equal_approx(player.survival.san, san - Apparition._san_drain_rate(distance) * 1.5), "Confirmed SAN drain uses the fixed chest distance")
	san = player.survival.san
	var pose: PackedVector3Array = visual.gaze_points()
	visual._process(0.25)
	_check(visual.gaze_points() != pose, "The drain fixture advances the apparition pose")
	apparition._update_visible(camera, 1.5)
	_check(is_equal_approx(player.survival.san, san - Apparition._san_drain_rate(distance) * 1.5) and player.survival.san < 0.0, "Moving gaze anchors leave the drain rate fixed and SAN can go below zero")
	san = player.survival.san
	world.set_meta("checkpoint_staging", true)
	apparition._physics_process(1.0)
	_check(player.survival.san == san, "Staged simulation cannot drain SAN")
	world.remove_meta("checkpoint_staging")

	var chest: Vector3 = visual.gaze_points()[0]
	camera.look_at(chest)
	camera.rotate_y(deg_to_rad(33.0))
	_check(camera.is_position_in_frustum(chest) and not apparition._point_in_frame(camera, chest, Apparition.CENTER), "Peripheral fixture places the chest in frame outside the center")
	apparition._physics_process(1.0 / 60.0)
	var departure := apparition.global_position
	var peripheral_stride := departure.z - confirmed_position.z
	_check(is_equal_approx(peripheral_stride, 3.0 / 60.0) and player.survival.san == san, "The apparition advances at 3 m/s in peripheral view without teleporting or draining SAN")
	camera.look_at(chest)
	camera.rotate_y(PI)
	apparition._physics_process(1.0 / 60.0)
	var destination := apparition.global_position
	chest = visual.gaze_points()[0]
	_check(destination.distance_to(departure) >= 10.0, "Leaving the frame teleports at least 10 m on the first tick")
	_check(apparition._body_outside_view(destination, camera.get_frustum()) and not camera.is_position_in_frustum(chest), "The teleport cannot introduce the apparition into the frame")
	apparition._physics_process(0.1)
	var unseen_position := apparition.global_position
	var unseen_stride := (unseen_position - destination).slide(Vector3.UP).length()
	_check(unseen_position.length() < destination.length() and is_equal_approx(unseen_stride, 3.0 * 0.1) and player.survival.san == san, "The apparition advances at 3 m/s out of view without another teleport or SAN drain")
	camera.look_at(visual.gaze_points()[0])
	distance = camera.global_position.distance_to(unseen_position + Apparition.CHEST)
	apparition._physics_process(0.1)
	var watched_position := apparition.global_position
	var watched_stride := (watched_position - unseen_position).slide(Vector3.UP).length()
	_check(watched_position.length() < unseen_position.length() and is_equal_approx(watched_stride, 5.5 * 0.1), "The apparition immediately resumes 5.5 m/s when watched directly")
	_check(is_equal_approx(player.survival.san, san - Apparition._san_drain_rate(distance) * 0.1), "Looking back resumes drain on the first tick")
	san = player.survival.san
	camera.rotate_y(PI)
	apparition._physics_process(1.0 / 60.0)
	_check(apparition.global_position.distance_to(watched_position) >= 10.0 and player.survival.san == san, "Looking away after reacquiring the apparition triggers another jump without draining SAN")
	camera.look_at(visual.gaze_points()[0])
	apparition._physics_process(0.0)
	await _check_cover_despawn(apparition, player, world)
	await _check_look_away_despawn(apparition, player, world)

	_check(apparition._try_emerge(camera), "The later confirmation fixture can force an emergence")
	camera.look_at(apparition.to_global(Apparition.CHEST))
	apparition._physics_process(0.61)
	_check(apparition._phase == Apparition.Phase.CONFIRMED, "A later emergence can be confirmed again")
	san = player.survival.san
	player.is_player_dead = true
	apparition._physics_process(0.01)
	_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.visible and player.survival.san == san, "Death clears the transient encounter and stops rapid drain")
	var replacement := Survivor.new()
	world.add_child(replacement)
	apparition.configure(replacement, clock)
	apparition._physics_process(1.0)
	_check(replacement.survival.san == PlayerSurvival.MAX_SAN and not apparition.visible, "A different observer never inherits a confirmed sighting")

func _check_cover_despawn(apparition: Apparition, player: Survivor, world: Node3D) -> void:
	var camera := player.camera
	var anchors: PackedVector3Array = apparition.get_node("Visual").gaze_points()
	var chest := anchors[0]
	var head := anchors[1]
	var start := apparition.global_position
	var san := player.survival.san
	var occluder := _static_box(world, camera.global_position.lerp(head, 0.5), Vector3.ONE * 0.08)
	await physics_frame
	await physics_frame
	_check(not apparition._can_confirm(camera, chest, head), "Occluder blocks the centered head ray")
	apparition._update_visible(camera, Apparition.COVER_DESPAWN_SECONDS + 1.0)
	_check(apparition._phase == Apparition.Phase.CONFIRMED and apparition.visible and player.survival.san == san, "A clear chest alone keeps the apparition visible without rapid drain")
	var chest_occluder := _static_box(world, camera.global_position.lerp(chest, 0.5), Vector3.ONE * 0.08)
	await physics_frame
	await physics_frame
	camera.rotate_y(deg_to_rad(33.0))
	apparition._update_visible(camera, Apparition.COVER_DESPAWN_SECONDS - 0.11)
	_check(apparition._phase == Apparition.Phase.CONFIRMED and apparition.visible and player.survival.san == san, "Full cover starts the grace period without draining SAN")
	_check(apparition.global_position == start, "Full cover prevents a pending peripheral relocation")
	camera.look_at(chest)
	occluder.position.y += 1.0
	await physics_frame
	await physics_frame
	apparition._update_visible(camera, 0.2)
	occluder.position.y -= 1.0
	await physics_frame
	await physics_frame
	apparition._update_visible(camera, Apparition.COVER_DESPAWN_SECONDS - 0.11)
	_check(apparition._phase == Apparition.Phase.CONFIRMED and apparition.visible, "Breaking full cover restarts the three-second timer")
	player.in_ui_mode = true
	apparition._physics_process(4.0)
	player.in_ui_mode = false
	player.grabbed = true
	apparition._physics_process(4.0)
	player.grabbed = false
	_check(apparition._phase == Apparition.Phase.CONFIRMED and apparition.visible and player.survival.san == san, "Ineligible cameras pause the cover timer and drain")
	apparition._update_visible(camera, 0.09)
	_check(apparition._phase == Apparition.Phase.CONFIRMED and apparition.visible, "The apparition remains present just before three seconds of cover")
	apparition._physics_process(0.03)
	_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.visible and player.survival.san == san, "Three seconds of full cover trigger abrupt despawn")
	_check(apparition._time_left >= 900.0 and apparition._time_left <= 2100.0, "Despawn starts a new 15–35 minute eligible-time wait")
	occluder.queue_free()
	chest_occluder.queue_free()
	await physics_frame
	await physics_frame

func _check_look_away_despawn(apparition: Apparition, player: Survivor, world: Node3D) -> void:
	var camera := player.camera
	# Occupy both of the closest candidate points without covering the original.
	var blockers: Array[StaticBody3D] = []
	for angle: float in [-60.0, 60.0]:
		var candidate := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(angle)) * 12.0
		blockers.append(_static_box(world, candidate + Vector3.UP * 0.25, Vector3.ONE))
	await physics_frame
	await physics_frame
	for distance: float in [4.5, 15.0, 45.0]:
		var start := Vector3(0.0, 0.04, -distance)
		camera.look_at(start + Apparition.CHEST)
		_check(apparition._try_emerge(camera), "The relocation fixture can force an emergence")
		apparition.global_position = start
		apparition._update_visible(camera, 0.61)
		_check(apparition._phase == Apparition.Phase.CONFIRMED, "The relocation fixture confirms with clear chest and head rays")
		var san := player.survival.san
		camera.rotate_y(PI)
		var tick := 1.0 / 60.0
		apparition._physics_process(tick)
		var end := apparition.global_position
		var bearing_change := start.slide(Vector3.UP).angle_to(end.slide(Vector3.UP))
		_check(end.distance_to(start) >= 10.0 and bearing_change >= deg_to_rad(59.0), "Turning away from %.1f m immediately produces a large change in position and bearing" % distance)
		_check(apparition._body_outside_view(end, camera.get_frustum()), "Turning away cannot cause an apparition to enter the current view")
		_check(is_equal_approx(end.y, start.y), "The teleport ends on the ground")
		for blocker in blockers:
			_check(end.distance_to(blocker.position) > 1.0, "The teleport skips obstructed destinations")
		apparition._update_visible(camera, 29.99 - tick)
		_check(apparition._phase == Apparition.Phase.CONFIRMED and apparition.visible and player.survival.san == san, "Looking away preserves SAN and keeps the apparition present just before 30 seconds")
		_check(apparition.global_position == end, "Relocation does not repeat during the look-away")
		apparition._physics_process(0.03)
		_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.visible and player.survival.san == san, "30 seconds of continuous look-away trigger abrupt despawn")

func _check_lethal_pursuit(apparition: Apparition, player: Survivor, world: Node3D, clock: WorldClock) -> void:
	player.is_player_dead = false
	apparition.configure(player, clock)
	player.camera.make_current()
	player.camera.look_at(Vector3(0, 1.55, 1))
	apparition._physics_process(0.0)
	_check(apparition._try_emerge(player.camera), "The lethal pursuit fixture can force an emergence")
	apparition.global_position = Vector3(0, 0.04, -2.0)
	_check(apparition._phase == Apparition.Phase.VISIBLE, "The lethal pursuit fixture starts unconfirmed")
	var wall := _static_box(world, Vector3(0, 1.5, -0.65), Vector3(8, 3, 0.08))
	await physics_frame
	await physics_frame
	for tick in 60:
		apparition._physics_process(1.0 / 60.0)
	_check(apparition.global_position.z > -2.0 and apparition.global_position.z < -1.1, "The unseen apparition advances up to the wall")
	_check(not player.is_player_dead, "A solid wall blocks lethal contact")
	wall.queue_free()
	await physics_frame
	await physics_frame
	for tick in 60:
		apparition._physics_process(1.0 / 60.0)
	_check(player.is_player_dead and player.lethal_contacts == 1, "An unseen, unconfirmed apparition kills exactly once on body contact")
	_check(apparition._phase == Apparition.Phase.HIDDEN and not apparition.visible, "Lethal contact clears the encounter")

func _check_seated_contact(apparition: Apparition, player: Survivor, player_shape: CollisionShape3D, world: Node3D) -> void:
	player.is_player_dead = false
	var seat := Seat.new()
	seat.seat_camera = player.camera
	world.add_child(seat)
	player.seated_in = seat
	player_shape.disabled = true
	var panel := _static_box(world, Vector3(0, 1.5, -0.14), Vector3(2, 3, 0.08))
	await physics_frame
	await physics_frame
	apparition._physics_process(0.0)
	_check(apparition._try_emerge(player.camera), "The seated contact fixture can force an emergence")
	apparition.global_position = Vector3(0, 0.04, -0.64)
	apparition._physics_process(1.0 / 60.0)
	_check(not player.is_player_dead, "A solid panel blocks the seated torso contact even within reach")
	panel.queue_free()
	await physics_frame
	await physics_frame
	apparition._physics_process(1.0 / 60.0)
	_check(player.is_player_dead and player.lethal_contacts == 2, "A physically exposed seated torso can be touched without a locomotion capsule")

func _check_seeded_outdoor_encounters(world: Node3D, player: Survivor, clock: WorldClock) -> void:
	var generator := SeedSource.new()
	generator.name = "WorldGenerator"
	world.add_child(generator)
	var instances := PoiInstanceManager.new()
	instances.name = "PoiInstances"
	world.add_child(instances)
	var start := StartRun.new()
	start.name = "StartRun"
	start.phase = "sealed"
	world.add_child(start)
	clock.elapsed_seconds = 23.0 * 3600.0

	generator.field = WorldField.new(42)
	var first := _seeded_outdoor_encounters(world, player)
	var replay := _seeded_outdoor_encounters(world, player, true)
	generator.field = WorldField.new(45)
	var other_seed := _seeded_outdoor_encounters(world, player)
	for type in ["white", "black"]:
		_check(first[type].point.is_finite() and other_seed[type].point.is_finite(), type + " has real placement candidates")
		_check(first[type] == replay[type], type + " repeats its delay and position independently of other draws")
		_check(first[type].delay != other_seed[type].delay and first[type].point != other_seed[type].point,
			type + " varies both delay and position with the world seed")
	_check_shared_encounters(world, player)
	start.free()
	instances.free()
	generator.free()

func _seeded_outdoor_encounters(world: Node3D, player: Survivor, advance_white := false) -> Dictionary:
	var white := WhiteEncounter.new()
	world.add_child(white)
	white._physics_process(0.0)
	var apparition: WhiteApparition = white._apparition
	apparition._physics_process(0.0)
	var white_sample := {"delay": apparition._time_left, "point": apparition._find_emergence(player.camera)}
	if advance_white: apparition._find_emergence(player.camera)

	var black := BlackApparitionEncounter.new()
	world.add_child(black)
	black._physics_process(0.0)
	var delay := black._delay
	black._physics_process(delay)
	var actor := black._actor
	var black_sample := {"delay": delay, "point": actor.global_position if is_instance_valid(actor) else Vector3.INF,
		"relocation": actor._relocation_time if is_instance_valid(actor) else 0.0}
	WorldEntities.get_container(world).free()
	white.free()
	black.free()
	return {"white": white_sample, "black": black_sample}

func _check_black_apparition() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.own_world_3d = true
	root.add_child(viewport)
	var world := Node3D.new()
	world.set_meta("entity_domain", true)
	viewport.add_child(world)
	var floor := _static_box(world, Vector3(0, -0.5, 0), Vector3(30, 1, 30))
	var player := Survivor.new()
	player.camera = Camera3D.new()
	player.camera.position = Vector3(0, 1.55, 0)
	player.add_child(player.camera)
	_box(player, Vector3(0, 1.55, 0), Vector3.ONE)
	world.add_child(player)
	player.camera.make_current()
	var black: BlackApparition = load("res://enemies/black_apparition/black_apparition.tscn").instantiate()
	world.add_child(black)
	black.set_physics_process(false)
	black.get_node("Visual").set_process(false)
	await physics_frame
	await physics_frame
	black.configure(player, true)
	var spawn := Vector3(0, 0.04, -6.0)
	black.emerge(spawn, player.camera)
	player.camera.look_at(spawn + Vector3.UP * 1.55)
	var san := player.survival.san
	black._physics_process(1.0)
	_check(black.phase == BlackApparition.Phase.OBSERVING and black.global_position == spawn, "Black apparition remains stationary before two seconds of gaze")
	player.camera.rotate_y(PI)
	black._physics_process(0.1)
	player.camera.look_at(spawn + Vector3.UP * 1.55)
	black._physics_process(1.0)
	_check(black.phase != BlackApparition.Phase.FRENZIED, "Looking away resets the uninterrupted gaze dwell")
	black._physics_process(1.1)
	_check(black.phase == BlackApparition.Phase.FRENZIED, "Two uninterrupted seconds of centered gaze trigger frenzy")
	_check(player.survival.san == san, "Black apparition observation leaves survivor SAN unchanged")
	black.emerge(spawn, player.camera)

	var target := PackedVector3Array([spawn + Vector3.UP * 1.4])
	var chunk := Node3D.new()
	var streamed_light := OmniLight3D.new()
	streamed_light.position = target[0] + Vector3.RIGHT
	streamed_light.light_energy = 5.0
	chunk.add_child(streamed_light)
	viewport.add_child(chunk)
	_check(not LightExposure.active_lights(black).has(streamed_light), "A same-World3D light outside the apparition domain is excluded")
	chunk.reparent(world)
	_check(LightExposure.is_exposed(black, target, LightExposure.active_lights(black)), "A streamed-in light immediately exposes the apparition")
	streamed_light.set_meta(&"first_person_light_copy", true)
	_check(not LightExposure.active_lights(black).has(streamed_light), "First-person light copies remain excluded")
	streamed_light.remove_meta(&"first_person_light_copy")
	world.remove_child(chunk)
	_check(not LightExposure.active_lights(black).has(streamed_light), "A streamed-out light leaves the active set")
	world.add_child(chunk)
	_check(LightExposure.active_lights(black).count(streamed_light) == 1, "A reloaded chunk's light is indexed once")
	chunk.free()

	var beam := SpotLight3D.new()
	beam.spot_range = 12.0
	beam.spot_angle = 40.0
	beam.light_energy = 35.0
	beam.visible = true
	player.camera.add_child(beam)
	beam.position = Vector3.ZERO
	beam.look_at(spawn + Vector3.UP * 1.4)
	beam.look_at(beam.global_position + Vector3.RIGHT)
	_check(not LightExposure.is_exposed(black, target, LightExposure.active_lights(black)), "A flashlight outside its cone does not expose the apparition")
	beam.look_at(spawn + Vector3.UP * 1.4)
	var blocker := _static_box(world, Vector3(0, 1.5, -3.0), Vector3(2.0, 2.0, 0.15))
	await physics_frame
	await physics_frame
	_check(not LightExposure.is_exposed(black, target, LightExposure.active_lights(black)), "A wall blocks flashlight exposure")
	blocker.queue_free()
	await physics_frame
	await physics_frame
	beam.hide()
	player.camera.rotate_y(PI)
	for path in [DisposableLight.FLARE, DisposableLight.LIGHTSTICK]:
		var lamp := (load(path) as PackedScene).instantiate() as DisposableLight
		lamp.restore_item_state({"enabled": true})
		lamp.freeze = true
		world.add_child(lamp)
		var reach := lamp.emitter.omni_range
		var fixture_origin := target[0] - lamp.emitter.position
		lamp.global_position = fixture_origin + Vector3.RIGHT * (reach * 1.02)
		black.emerge(spawn, player.camera)
		black._physics_process(BlackApparition.LIGHT_INTERVAL)
		_check(black.phase == BlackApparition.Phase.OBSERVING, "%s stays outside the apparition's range check" % path.get_file())
		lamp.global_position = fixture_origin + Vector3.RIGHT * (reach * .92)
		var partition := _static_box(world, target[0] + Vector3.RIGHT * (reach * .45), Vector3(.15, 3, 2))
		await physics_frame
		await physics_frame
		black._physics_process(BlackApparition.LIGHT_INTERVAL)
		_check(black.phase == BlackApparition.Phase.OBSERVING, "A partition occludes %s from the apparition" % path.get_file())
		partition.queue_free()
		await physics_frame
		await physics_frame
		black._physics_process(BlackApparition.LIGHT_INTERVAL)
		_check(black.phase == BlackApparition.Phase.FRENZIED, "Unobstructed %s triggers frenzy near its nominal range, even when the player looks away" % path.get_file())
		lamp.queue_free()
		await process_frame

	black.emerge(spawn, player.camera)
	player.camera.look_at(spawn + Vector3.UP * 1.55)
	beam.show()
	_check(LightExposure.is_exposed(black, target, LightExposure.active_lights(black)), "A clear flashlight cone exposes the apparition")
	black._physics_process(1.0 / 60.0)
	_check(black.phase == BlackApparition.Phase.FRENZIED, "Direct light exposure triggers frenzy")
	_check(player.survival.san == san, "Frenzy and pursuit do not drain survivor SAN")
	for tick in 180:
		black._physics_process(1.0 / 60.0)
		if player.is_player_dead:
			break
	_check(player.is_player_dead and player.lethal_contacts == 1, "Frenzied pursuit kills exactly once on contact")
	beam.queue_free()
	await _check_black_company(black, player, world)
	floor.queue_free()
	viewport.free()

func _check_black_company(black: BlackApparition, player: Survivor, world: Node3D) -> void:
	var sfx := root.get_node("Sfx")
	sfx.set_listener_viewport(world.get_viewport())
	var spawn := Vector3(0, 0.04, -6.0)
	var mate := _teammate(world, Vector3(5, 0, -6))
	player.is_player_dead = false
	player.camera.look_at(Vector3(0, 1.55, 1))
	await physics_frame
	await physics_frame
	sfx._chase_wait = 0.0
	black.emerge(spawn, player.camera)
	mate.camera.look_at(spawn + Vector3.UP * 1.55)
	black._physics_process(BlackApparition.GAZE_SECONDS * 0.6)
	_check(black.phase == BlackApparition.Phase.OBSERVING, "A teammate's glance leaves it standing")
	black._physics_process(BlackApparition.GAZE_SECONDS * 0.6)
	_check(black.phase == BlackApparition.Phase.FRENZIED and black.is_pursuing(mate) and not black.is_pursuing(player), "A teammate's stare turns it on them")
	_check(sfx._chase_wait == 0.0, "A teammate's chase leaves this screen without the sting")
	for tick in 180:
		black._physics_process(1.0 / 60.0)
		if mate.is_player_dead: break
	_check(mate.lethal_contacts == 1 and not player.is_player_dead, "It kills the one who stared")
	black._player = player
	black.emerge(spawn, player.camera)
	player.camera.look_at(spawn + Vector3.UP * 1.55)
	for step in 2: black._physics_process(BlackApparition.GAZE_SECONDS * 0.6)
	_check(black.is_pursuing(player) and sfx._chase_wait > 0.0, "The local player's own chase has its sting")
	sfx._chase_wait = 0.0
	sfx._music.stop()
	sfx.set_listener_viewport(root)
	mate.free()

func _check_sounds() -> void:
	var sfx := root.get_node("Sfx")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.own_world_3d = true
	root.add_child(viewport)
	sfx.set_listener_viewport(viewport)
	var world := Node3D.new()
	viewport.add_child(world)
	var chunk := ChunkGenerator.new()
	world.add_child(chunk)
	var surface := MeshInstance3D.new()
	surface.name = "Ground"
	chunk.add_child(surface)
	_static_box(surface, Vector3(0, -0.5, 0), Vector3(120, 1, 120))
	var player := Survivor.new()
	player.camera = Camera3D.new()
	player.camera.position = Vector3(0, 1.55, 0)
	player.add_child(player.camera)
	_box(player, Vector3(0, 1.55, 0), Vector3.ONE)
	world.add_child(player)
	player.camera.make_current()
	var clock := WorldClock.new()
	clock.set_process(false)
	world.add_child(clock)
	clock.elapsed_seconds = 14.0 * 3600.0
	var white := ApparitionScene.instantiate() as Apparition
	world.add_child(white)
	white.set_physics_process(false)
	white.get_node("Visual").set_process(false)
	white.configure(player, clock)
	var presence: SoundLoop = white.get_node("Audio").presence
	await _frames(3)
	_check(not presence.playing and MonsterSounds.playing(sfx, WhiteAudio.APPEAR) == 0, "A hidden white apparition is silent")
	_check(white._try_emerge(player.camera), "The white apparition finds a place to appear for the sound check")
	_check(MonsterSounds.playing(sfx, WhiteAudio.APPEAR) == 1, "Appearing plays the white apparition's cue")
	await _frames(10)
	_check(presence.playing, "The whisper hangs on a present white apparition")
	white.suspend_outdoors()
	var protected := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	world.add_child(protected)
	protected.god_mode = true
	white.configure(protected, clock)
	white._phase = Apparition.Phase.VISIBLE
	white.show()
	white._touch_player()
	_check(not protected.is_player_dead and white._phase == Apparition.Phase.HIDDEN and not white.visible and white._time_left > 0.0, "A protected contact ends the apparition and schedules a fresh encounter")
	protected.free()
	player.camera.make_current()
	await _frames(ceili(WhiteAudio.FADE_OUT_SECONDS * Engine.physics_ticks_per_second) + 4)
	_check(not presence.playing, "The whisper fades out when the white apparition leaves")
	white.queue_free()
	MonsterSounds.stop_all(sfx)

	var black: BlackApparition = load("res://enemies/black_apparition/black_apparition.tscn").instantiate()
	world.add_child(black)
	black.set_physics_process(false)
	black.get_node("Visual").set_process(false)
	await _frames(2)
	black.configure(player, false)
	var breathing: SoundLoop = black.get_node("Audio").breathing
	_check(not breathing.playing, "A hidden black apparition is silent")
	var spawn := Vector3(0, 0.04, -12.0)
	black.emerge(spawn, player.camera)
	await _frames(10)
	_check(breathing.playing and breathing.max_distance < 10.0, "A watching black apparition breathes, audible only up close")
	black._frenzy()
	await _frames(2)
	_check(MonsterSounds.playing(sfx, BlackAudio.SHRIEK) == 1 and not breathing.playing, "Rage swaps the breathing for one shriek")
	var stepping := 0
	for tick in 60:
		black._physics_process(1.0 / 60.0)
		await physics_frame
		if MonsterSounds.playing(sfx, BlackAudio.STEP) > 0: stepping += 1
		if player.is_player_dead: break
	_check(stepping > 0, "The enraged black apparition's running lands footfalls")
	black._retire()
	MonsterSounds.stop_all(sfx)
	await _frames(3)
	_check(not breathing.playing and MonsterSounds.playing(sfx, BlackAudio.STEP) == 0, "A retired black apparition is silent")
	MonsterSounds.stop_all(sfx)
	sfx.set_listener_viewport(root)
	viewport.free()

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _static_box(parent: Node3D, center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	parent.add_child(body)
	_box(body, Vector3.ZERO, size)
	return body

func _box(body: CollisionObject3D, center: Vector3, size: Vector3) -> CollisionShape3D:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.position = center
	body.add_child(collision)
	return collision
