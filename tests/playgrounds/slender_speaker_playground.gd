extends Node3D
## Live production AI and real wheel-powered RV. Only starting layouts/input
## differ by mode; acquisition, animation, ownership, cuts and death stay live.
const GIANT := preload("res://enemies/slender_speaker/slender_speaker.tscn")
const PLAYER := preload("res://player/player.tscn")
const RV := preload("res://rv/new_rv.tscn")
const VehicleSettle := preload("res://tests/support/vehicle_settle.gd")
const MODE_NAMES := ["Free play", "Third-person execution", "Wheel-driven straight chase", "Wheel-driven bend chase", "One-panel smash", "Moving RV one-panel smash", "Steady cruise / wider gap", "Local shell opening / chassis smash", "Parked RV / roof removal / driver grab"]
## `--liveness`: free play starts on a ledge the giant can see but not walk onto.
const LIVENESS_LEDGE := Vector3(40, 3.0, 55)
const LIVENESS_LEDGE_SIZE := Vector3(14, 3, 14)
var liveness_review := false
var actors: Node3D
var giant: SlenderSpeaker
var player: CharacterBody3D
var rv: Chassis
var observer: Camera3D
var hud: Label
var nav_region: NavigationRegion3D
var giant_map: RID
var mode := 0
var giant_enabled := false
var controls: Node
var generation := 0
var elapsed := 0.0
var running := false
var setup_error := ""
var vehicle_settle: RefCounted
var paused := false
var headless_check := false
var capture_requested := false
var capture_directory := ""
var capture_pending := false
var capture_time := 0.0
var captured_frames := 0
var capture_files: Array[Dictionary] = []
var capture_sources: Dictionary = {}
var last_phase := -1
var phase_seen: Dictionary = {}
var execution_seen := false
var death_seen := false
var music_during_execution := false
var max_player_height := 0.0
var max_giant_speed := 0.0
var vehicle_start := Vector3.ZERO
var vehicle_distance := 0.0
var vehicle_lowest_y := INF
var giant_distance := 0.0
var giant_start := Vector3.ZERO
var broken_before := 0
var observer_enabled := false
var completed := false
var last_valid := false
var previous_yaw := 0.0
var previous_giant_speed := 0.0
var fast_yaw_rate := 0.0
var near_yaw_rate := 0.0
var chase_samples: Array[Dictionary] = []
var next_chase_sample := 0.0
var vehicle_body_contacts := 0
var moving_attack_distance := 0.0
var moving_recovery_distance := 0.0
var previous_giant_position := Vector3.ZERO
var peak_follow_braking := 0.0
var first_braking_gap := -1.0
var chassis_hits := 0
var chassis_hit_health: Array[float] = []
var chassis_review_parked := false
var chassis_review_gear := 2
var chassis_review_stop_after_hit := false
var chassis_hits_after_stop := 0
## Every finished swing, and the shell panel each landed swing took durability from.
var smash_swings := 0
var shell_hits: Array[Dictionary] = []
var panel_removed_at := -1.0

class SlenderControls extends Node:
	var playground: Node
	func _input(event: InputEvent) -> void:
		playground.handle_playground_input(event)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_window().title = "ApocalypseRV - Slender Speaker Runtime"
	set_meta("entity_domain", true)
	actors = WorldEntities.get_container(self)
	actors.process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_environment()
	await _build_navigation_forest()
	observer = Camera3D.new()
	observer.far = 1000.0
	observer.fov = 60.0
	add_child(observer)
	var canvas := CanvasLayer.new()
	canvas.layer = 40
	add_child(canvas)
	hud = Label.new()
	hud.position = Vector2(16, 130)
	hud.add_theme_font_size_override("font_size", 20)
	hud.add_theme_color_override("font_shadow_color", Color.BLACK)
	hud.add_theme_constant_override("shadow_offset_x", 2)
	hud.add_theme_constant_override("shadow_offset_y", 2)
	canvas.add_child(hud)
	var arguments := OS.get_cmdline_user_args()
	chassis_review_parked = "--parked" in arguments
	chassis_review_gear = 1 if "--first-gear" in arguments else 2
	chassis_review_stop_after_hit = "--stop-after-hit" in arguments
	headless_check = "--headless-check" in arguments
	capture_requested = "--capture" in arguments
	for argument in arguments:
		if argument.begins_with("--mode="): mode = clampi(int(argument.get_slice("=", 1)), 0, 8)
	if capture_requested:
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(1440, 900)
	await select_mode(mode)
	if "--review-wait" in arguments: set_paused(true)

func _build_environment() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("24313b")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("a1b3c0")
	environment.environment.ambient_light_energy = .65
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.8
	sun.shadow_enabled = true
	add_child(sun)

func _build_navigation_forest() -> void:
	giant_map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_up(giant_map, Vector3.UP)
	NavigationServer3D.map_set_cell_size(giant_map, .275)
	NavigationServer3D.map_set_active(giant_map, true)
	nav_region = NavigationRegion3D.new()
	var nav := NavigationMesh.new()
	nav.agent_height = 15.0
	nav.agent_radius = 1.1
	nav.agent_max_climb = .5
	nav.cell_size = .275
	nav.cell_height = .25
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_region.navigation_mesh = nav
	add_child(nav_region)
	nav_region.set_navigation_map(giant_map)
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(150, .3, 700)
	collision.shape = shape
	floor_body.add_child(collision)
	nav_region.add_child(floor_body)
	floor_body.position = Vector3(0, -.15, -275)
	var surface := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(150, 700)
	surface.mesh = plane
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color("53564a")
	floor_material.albedo_texture = load("res://assets/materials/industrial/forest_floor.png")
	floor_material.uv1_scale = Vector3(35, 160, 1)
	floor_material.roughness = 1.0
	surface.material_override = floor_material
	floor_body.add_child(surface)
	surface.position.y = .151
	# Side aprons carry a fast RV past the floor's edge. They stay out of the
	# navigation region so the giant's map is unchanged.
	for side in [-1.0, 1.0]:
		var apron := StaticBody3D.new()
		var apron_collision := CollisionShape3D.new()
		var apron_shape := BoxShape3D.new()
		apron_shape.size = Vector3(225, .3, 700)
		apron_collision.shape = apron_shape
		apron.add_child(apron_collision)
		var apron_mesh := MeshInstance3D.new()
		var apron_plane := PlaneMesh.new()
		apron_plane.size = Vector2(225, 700)
		apron_mesh.mesh = apron_plane
		var apron_material: StandardMaterial3D = floor_material.duplicate()
		apron_material.uv1_scale = Vector3(52.5, 160, 1)
		apron_mesh.material_override = apron_material
		apron_mesh.position.y = .151
		apron.add_child(apron_mesh)
		add_child(apron)
		apron.position = Vector3(side * 187.5, -.15, -275)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9102026
	for index in 72:
		var tree := MeshInstance3D.new()
		tree.mesh = ForestMeshes.tree(ForestMeshes.sample_kind(index))
		tree.position = Vector3(rng.randf_range(22, 68) * (-1 if index % 2 else 1), 0, rng.randf_range(-560, 45))
		tree.scale = Vector3(3.1, rng.randf_range(13, 21), 3.1)
		tree.rotation.y = rng.randf_range(-PI, PI)
		nav_region.add_child(tree)
		var trunk := StaticBody3D.new()
		var trunk_collision := CollisionShape3D.new()
		var trunk_shape := CylinderShape3D.new()
		trunk_shape.radius = .45
		trunk_shape.height = 16.0
		trunk_collision.shape = trunk_shape
		trunk.add_child(trunk_collision)
		nav_region.add_child(trunk)
		trunk.position = tree.position + Vector3.UP * 8.0
	liveness_review = "--liveness" in OS.get_cmdline_user_args()
	if liveness_review:
		# Baked as an obstacle: its top is a separate island beyond the step height.
		var ledge := StaticBody3D.new()
		var ledge_collision := CollisionShape3D.new()
		var ledge_shape := BoxShape3D.new()
		ledge_shape.size = LIVENESS_LEDGE_SIZE
		ledge_collision.shape = ledge_shape
		ledge.add_child(ledge_collision)
		var ledge_mesh := MeshInstance3D.new()
		var ledge_box := BoxMesh.new()
		ledge_box.size = LIVENESS_LEDGE_SIZE
		ledge_mesh.mesh = ledge_box
		var ledge_material := StandardMaterial3D.new()
		ledge_material.albedo_color = Color("7b7c78")
		ledge_material.roughness = 1.0
		ledge_mesh.material_override = ledge_material
		ledge.add_child(ledge_mesh)
		nav_region.add_child(ledge)
		ledge.position = LIVENESS_LEDGE - Vector3.UP * LIVENESS_LEDGE_SIZE.y * .5
	nav_region.bake_navigation_mesh(false)
	for frame in 60:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(giant_map) > 0: break
	print("SLENDER_RUNTIME giant_nav_iteration=%d polygons=%d agent_height=15 radius=1.1" % [NavigationServer3D.map_get_iteration_id(giant_map), nav.get_polygon_count()])

func select_mode(next: int) -> bool:
	generation += 1
	var ticket := generation
	running = false
	setup_error = ""
	vehicle_settle = null
	set_paused(false)
	actors.process_mode = Node.PROCESS_MODE_PAUSABLE
	for child in actors.get_children(): child.queue_free()
	await get_tree().physics_frame
	await get_tree().process_frame
	if ticket != generation: return false
	mode = next
	elapsed = 0.0
	completed = false
	last_valid = false
	fast_yaw_rate = 0.0
	near_yaw_rate = 0.0
	previous_giant_speed = 0.0
	chase_samples.clear()
	next_chase_sample = 0.0
	vehicle_body_contacts = 0
	moving_attack_distance = 0.0
	moving_recovery_distance = 0.0
	peak_follow_braking = 0.0
	first_braking_gap = -1.0
	chassis_hits = 0
	chassis_hits_after_stop = 0
	chassis_hit_health.clear()
	smash_swings = 0
	shell_hits.clear()
	panel_removed_at = -1.0
	last_phase = -1
	phase_seen.clear()
	execution_seen = false
	death_seen = false
	music_during_execution = false
	max_player_height = 0.0
	max_giant_speed = 0.0
	vehicle_distance = 0.0
	vehicle_lowest_y = INF
	giant_distance = 0.0
	player = null
	rv = null
	giant = null
	capture_time = 0.0
	captured_frames = 0
	capture_files.clear()
	capture_directory = "res://.godot/slender-runtime-captures/mode-%d-%d" % [mode, roundi(Time.get_unix_time_from_system() * 1000)]
	if capture_requested and DisplayServer.get_name() != "headless": DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(capture_directory))
	player = PLAYER.instantiate()
	actors.add_child(player)
	if mode == 1:
		player.global_position = Vector3(0, .05, -2.5)
		player.rotation.y = PI
		player.camera.rotation.x = deg_to_rad(-65)
		player.camera.make_current()
		observer_enabled = false
	else:
		var vehicle: Node3D = RV.instantiate()
		actors.add_child(vehicle)
		vehicle.position = Vector3(0, 1.8, -14 if mode in [4, 5] else -25)
		rv = vehicle.get_node("Chassis")
		rv.allow_test_controls = mode != 0
		rv.handbrake = true
		if not await _wait_for_vehicle_settle(ticket): return false
		player.global_position = rv.to_global(Vector3(0, .6, -3))
		var seat: Node3D = rv.get_node("DriverSeat")
		seat.interact_hold(player)
		if seat.current_driver != player:
			_fail_setup("SLENDER_RUNTIME production driver seat entry failed")
			rv.get_parent().queue_free()
			return false
		rv.gear = 1 if mode == 0 else chassis_review_gear
		rv.set_engine_running(true)
		rv.handbrake = mode == 0
		rv.control_override = {} if mode == 0 else {"throttle": 1.0, "steering": 0.0}
		vehicle_start = rv.global_position
		if mode == 8:
			rv.set_engine_running(false)
			rv.handbrake = true
			rv.control_override = {"brake": 1.0}
			if not await _wait_for_vehicle_settle(ticket): return false
			vehicle_start = rv.global_position
		if mode == 7:
			# Open the rear half; the cab/front shell remains intact.
			for part in rv.find_children("*", "RigidBody3D", true, false):
				if part is RVStructurePanel and rv.to_local(part.global_position).z > 1.0:
					part.take_damage(part.current_health)
			if chassis_review_parked:
				rv.set_engine_running(false)
				rv.handbrake = true
				rv.control_override = {"brake": 1.0}
				# Let the suspension settle after removing the rear shell before
				# presenting a genuinely stationary first encounter to the giant.
				if not await _wait_for_vehicle_settle(ticket): return false
				vehicle_start = rv.global_position
		broken_before = _broken_panels()
		observer_enabled = true
		observer.make_current()
	giant = GIANT.instantiate()
	actors.add_child(giant)
	giant.global_position = Vector3(0, .02, 0)
	if mode == 8:
		giant.global_position = rv.to_global(Vector3(-9, 0, -4.02))
		giant.global_position.y = .02
		var facing: Vector3 = (player.execution_contact_position() - giant.global_position).slide(Vector3.UP).normalized()
		giant.rotation.y = atan2(-facing.x, -facing.z)
		if "--pov" in OS.get_cmdline_user_args():
			observer_enabled = false
			player.seated_in.seat_camera.make_current()
		else:
			observer.global_position = rv.global_position + Vector3(24, 16, 18)
			observer.look_at(giant.global_position.lerp(rv.global_position, .5) + Vector3.UP * 5)
	if mode == 0:
		giant.global_position = rv.to_global(Vector3(-18, 0, -4.02))
		giant.global_position.y = .02
		giant.rotation.y = -PI * .5
		observer_enabled = false
		player.seated_in.seat_camera.make_current()
		if liveness_review:
			rv.get_node("DriverSeat").exit_seat(true)
			player.global_position = LIVENESS_LEDGE + Vector3.UP * .3
			player.velocity = Vector3.ZERO
			player.rotation.y = PI * .5
			player.camera.make_current()
			giant.global_position = Vector3(LIVENESS_LEDGE.x - 40.0, .02, LIVENESS_LEDGE.z)
	giant.set_giant_navigation_map(giant_map)
	giant.attack_landed.connect(_record_attack)
	giant_start = giant.global_position
	previous_giant_position = giant.global_position
	previous_yaw = giant.rotation.y
	capture_sources = _source_hashes()
	running = true
	set_giant_enabled(mode != 0 or liveness_review)
	if controls == null:
		controls = SlenderControls.new()
		controls.playground = self
		controls.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(controls)
	# Handle playground function keys before gameplay grab/menu input consumes them.
	move_child(controls, get_child_count() - 1)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if observer_enabled else Input.MOUSE_MODE_CAPTURED)
	print("SLENDER_RUNTIME_READY mode=%d %s capture=%s" % [mode, MODE_NAMES[mode], capture_directory])
	if mode == 8: hud.text = "PARKED RV / ROOF REMOVAL / DRIVER GRAB\nF7 start or pause · F6 camera · F11 reset · Esc exit"
	return true

func _wait_for_vehicle_settle(ticket: int) -> bool:
	var wait := VehicleSettle.new()
	vehicle_settle = wait
	var stable := await wait.wait_for_vehicle(get_tree(), rv, func() -> bool: return ticket == generation)
	if ticket != generation: return false
	if not stable:
		_fail_setup("SLENDER_RUNTIME vehicle settle timeout mode=%d generation=%d %s" % [mode, ticket, wait.diagnostic()])
		return false
	print("SLENDER_RUNTIME_VEHICLE_SETTLED mode=%d %s" % [mode, wait.diagnostic()])
	return true

func _fail_setup(message: String) -> void:
	setup_error = message
	running = false
	push_error(message)
	if is_instance_valid(hud): hud.text = message
	if headless_check: get_tree().quit(1)

func _physics_process(delta: float) -> void:
	if not running or paused or not is_instance_valid(giant): return
	elapsed += delta
	if mode == 0:
		_update_free_play()
		return
	var yaw_rate := rad_to_deg(absf(wrapf(giant.rotation.y - previous_yaw, -PI, PI))) / maxf(delta, .0001)
	if previous_giant_speed > 7.0: fast_yaw_rate = maxf(fast_yaw_rate, yaw_rate)
	else: near_yaw_rate = maxf(near_yaw_rate, yaw_rate)
	previous_yaw = giant.rotation.y
	var speed_change := (giant.velocity.slide(Vector3.UP).length() - previous_giant_speed) / delta
	if is_instance_valid(rv) and giant.phase in [SlenderSpeaker.Phase.CHASE, SlenderSpeaker.Phase.SMASH, SlenderSpeaker.Phase.RECOVER]:
		peak_follow_braking = maxf(peak_follow_braking, -speed_change)
		if first_braking_gap < 0.0 and speed_change < -.2 and previous_giant_speed > rv.road_speed() + .5:
			first_braking_gap = giant._follow_plan.get("clearance", -1.0)
	previous_giant_speed = giant.velocity.slide(Vector3.UP).length()
	var travel := giant.global_position.distance_to(previous_giant_position)
	previous_giant_position = giant.global_position
	if giant.phase == SlenderSpeaker.Phase.SMASH: moving_attack_distance += travel
	if giant.phase == SlenderSpeaker.Phase.RECOVER and giant._recovery_source == SlenderSpeaker.Phase.SMASH: moving_recovery_distance += travel
	for contact in giant.get_slide_collision_count():
		if RVConnection.resolve(giant.get_slide_collision(contact).get_collider()) == rv and is_instance_valid(rv): vehicle_body_contacts += 1
	if elapsed >= next_chase_sample:
		next_chase_sample += .1
		chase_samples.append({"time": elapsed, "phase": SlenderSpeaker.Phase.keys()[int(giant.phase)], "speed_kmh": previous_giant_speed * 3.6, "yaw_deg_per_sec": yaw_rate, "rv_speed_kmh": rv.road_speed() * 3.6 if is_instance_valid(rv) else 0.0, "clearance_m": giant._follow_plan.get("clearance", -1.0), "relative_speed_mps": giant._follow_plan.get("relative_speed", -1.0), "gait_phase": giant._gait_phase})
		chase_samples.back()["acceleration_mps2"] = speed_change
		chase_samples.back()["pelvis_height_m"] = giant._bone_position("pelvis").y - giant.global_position.y
	phase_seen[int(giant.phase)] = true
	max_giant_speed = maxf(max_giant_speed, giant.velocity.slide(Vector3.UP).length())
	giant_distance = maxf(giant_distance, giant.global_position.distance_to(giant_start))
	if int(giant.phase) != last_phase:
		last_phase = int(giant.phase)
		if giant.phase == SlenderSpeaker.Phase.RECOVER and giant._recovery_source == SlenderSpeaker.Phase.SMASH: smash_swings += 1
		if mode == 7 and giant.phase == SlenderSpeaker.Phase.RECOVER:
			print("SLENDER_CHASSIS_REACH ", JSON.stringify({"aim": str(giant._strike_point), "socket": str(giant._bone_position("socket_strike_R")), "shoulder": str(giant._bone_position("upper_arm.R")), "wrist": str(giant._bone_position("hand.R")), "correction": str(giant._strike_correction), "contact": str(giant._strike_contact_collider), "clearance": giant._follow_plan.get("clearance", -1.0), "rv_y": rv.global_position.y}))
		print("SLENDER_RUNTIME_PHASE t=%.3f phase=%s player=%s contact=%s giant=%s correction=%s hands=%s/%s" % [elapsed, SlenderSpeaker.Phase.keys()[last_phase], player.global_position, player.execution_contact_position(), giant.global_position, giant.grab.correction, giant.visual.bone_world("hand.R").origin, giant.visual.bone_world("hand.L").origin])
		if elapsed < .1:
			for index in giant.get_slide_collision_count():
				var hit := giant.get_slide_collision(index)
				print("SLENDER_RUNTIME initial_slide=", hit.get_collider(), " normal=", hit.get_normal(), " point=", hit.get_position())
	if is_instance_valid(player):
		execution_seen = execution_seen or player.is_executing()
		death_seen = death_seen or player.is_player_dead
		max_player_height = maxf(max_player_height, player.global_position.y)
		if player.is_executing(): music_during_execution = music_during_execution or giant.patrol_music.playing
	if is_instance_valid(rv):
		vehicle_lowest_y = minf(vehicle_lowest_y, rv.global_position.y)
		vehicle_distance = maxf(vehicle_distance, rv.global_position.distance_to(vehicle_start))
		var steering := .35 if mode == 3 and elapsed > 4.0 and elapsed < 10.0 else 0.0
		var driving := not (mode == 4 and phase_seen.has(int(SlenderSpeaker.Phase.CONFIRM)))
		var throttle := clampf(.65 + (18.0 - rv.road_speed()) * .12, 0.0, 1.0)
		# Held at a cruise, the nearest panel stays the same from one swing to the next.
		if mode in [5, 6, 7]: throttle = clampf((8.0 - rv.road_speed()) * .8, 0.0, 1.0)
		rv.control_override = {"throttle": throttle, "steering": steering} if driving else {"brake": 1.0}
		if mode == 7 and chassis_review_parked: rv.control_override = {"brake": 1.0}
		if mode == 8: rv.control_override = {"brake": 1.0}
		if mode == 7 and chassis_review_stop_after_hit and chassis_hits > 0:
			rv.control_override = {"brake": 1.0}
			rv.handbrake = true
		if observer_enabled:
			# Fit both complete actors even when a fast RV opens a long gap.
			# The framing follows physics positions, never moves either actor.
			var giant_center := giant.global_position + Vector3.UP * 7.5
			var rv_center := rv.global_position + Vector3.UP * 1.8
			var midpoint := (giant_center + rv_center) * .5
			var radius := maxf(midpoint.distance_to(giant_center) + 8.0, midpoint.distance_to(rv_center) + 7.0)
			var distance := maxf(32.0, radius * 1.1 / sin(deg_to_rad(observer.fov * .5)))
			var review_direction := Vector3(30, 9, 8) if "--side-review" in OS.get_cmdline_user_args() else Vector3(22, 13, 25)
			observer.global_position = midpoint + review_direction.normalized() * distance
			observer.look_at(midpoint)
	elif observer_enabled:
		observer.global_position = Vector3(17, 10, 14)
		observer.look_at(giant.global_position + Vector3.UP * 8.0)
	hud.text = "SLENDER SPEAKER / %s\n%s  %.2f s  | giant %.1f / 45 km/h  | RV %.1f km/h\nF1 execution · F2 straight chase · F3 bend · F4 smash · F5 moving smash\nF6 camera · F7 pause · F8 capture · F11 reset · F12 free play · Esc exit" % [MODE_NAMES[mode], SlenderSpeaker.Phase.keys()[int(giant.phase)], elapsed, giant.velocity.slide(Vector3.UP).length() * 3.6, rv.road_speed() * 3.6 if is_instance_valid(rv) else 0.0]
	hud.text += "\n" + giant.encounter_debug_text()
	if mode == 6: hud.text += "\nBody-to-chassis gap: %.2f m  | braking %.2f m/s2" % [float(giant._follow_plan.get("clearance", 0.0)), maxf(0.0, -speed_change)]
	if mode == 7: hud.text += "\nChassis hits: %d | Engine: %.0f | Surviving panels: %d | Gear: %d%s" % [chassis_hits, rv.get_engine().health, _intact_panels(), rv.gear, " PARKED" if chassis_review_parked else ""]
	if mode == 8: hud.text += "\nAutonomous roof -> bend -> hand contact -> lift | panels removed %d | player HP %.0f" % [_broken_panels() - broken_before, player.current_player_health]
	if capture_requested and not completed and DisplayServer.get_name() != "headless" and elapsed >= capture_time and not capture_pending:
		capture_time += 1.0 / 30.0
		capture_pending = true
		_save_frame.call_deferred()
	if not completed and ((mode == 1 and death_seen and elapsed > 6.5) or (mode == 8 and death_seen and elapsed > 15.0) or (mode in [4, 5] and panel_removed_at >= 0.0 and elapsed > panel_removed_at + 2.95) or elapsed > (35.0 if mode == 8 else 24.0 if mode in [2, 3, 4, 5, 7] else 18.0 if mode == 6 else 14.0)):
		completed = true
		_finish_check()

func _broken_panels() -> int:
	var total := 0
	if not is_instance_valid(rv): return total
	for node in rv.find_children("*", "RigidBody3D", true, false):
		if node is RVStructurePanel and node.is_destroyed: total += 1
	return total

func _intact_panels() -> int:
	var total := 0
	if not is_instance_valid(rv): return total
	for node in rv.find_children("*", "RigidBody3D", true, false):
		if node is RVStructurePanel and not node.is_destroyed: total += 1
	return total

## Smashes that take one intact panel off: a panel survives its first hits.
func _hits_per_panel(panel: RVStructurePanel) -> int:
	return ceili(panel.max_health / giant.settings.smash_wall_damage)

## Durability missing from each damaged panel, whatever took it.
func _shell_damage() -> Dictionary:
	var damage := {}
	for node in rv.find_children("*", "RigidBody3D", true, false):
		if node is RVStructurePanel and node.current_health < node.max_health: damage[node] = node.max_health - node.current_health
	return damage

## One panel came off, by landed swings on that panel alone; the rest is untouched.
func _one_panel_smashed() -> bool:
	if shell_hits.is_empty() or _broken_panels() != broken_before + 1: return false
	var panel: RVStructurePanel = shell_hits[0].panel
	return panel.is_destroyed and shell_hits.size() == _hits_per_panel(panel) \
		and shell_hits.all(func(hit: Dictionary) -> bool: return hit.panel == panel) and _shell_damage().keys() == [panel]

## Every swing of a chase landed, enough of them to remove a panel, and the shell
## lost exactly what they deal. The nearest panel changes as the RV pulls away, so
## a chase does not promise that they all fall on the same one.
func _every_swing_landed() -> bool:
	if shell_hits.is_empty() or shell_hits.size() != smash_swings: return false
	var lost := 0.0
	for amount: float in _shell_damage().values(): lost += amount
	return shell_hits.size() >= _hits_per_panel(shell_hits[0].panel) \
		and is_equal_approx(lost, shell_hits.size() * giant.settings.smash_wall_damage)

func _record_attack(collider: Node, _kind: String) -> void:
	if collider is RVStructurePanel:
		shell_hits.append({"panel": collider, "time": elapsed, "rv_speed": rv.road_speed()})
		if collider.is_destroyed and panel_removed_at < 0.0: panel_removed_at = elapsed
		print("SLENDER_SHELL_HIT ", JSON.stringify({"time": elapsed, "panel": collider.name, "health": collider.current_health, "rv_speed": rv.road_speed()}))
	if collider != rv: return
	chassis_hits += 1
	if chassis_review_stop_after_hit and rv.road_speed() < .25: chassis_hits_after_stop += 1
	chassis_hit_health.append(rv.get_engine().health)
	print("SLENDER_CHASSIS_HIT ", JSON.stringify({"time": elapsed, "engine_health": rv.get_engine().health, "surviving_panels": _intact_panels(), "rv_speed": rv.road_speed()}))

func _finish_check() -> void:
	# Native image writes finish after rendering, so flush the pending frame
	# before publishing its manifest or terminating the fixture.
	while capture_pending: await get_tree().process_frame
	var valid := NavigationServer3D.map_get_iteration_id(giant_map) > 0
	if mode == 1: valid = valid and execution_seen and death_seen and music_during_execution and max_player_height > 9.0
	elif mode in [2, 3]: valid = valid and vehicle_distance > 20.0 and giant_distance > 10.0 and max_giant_speed > 8.0 and max_giant_speed <= giant.settings.chase_speed + .01 and phase_seen.has(int(SlenderSpeaker.Phase.CHASE)) and fast_yaw_rate <= 45.01 and near_yaw_rate <= 90.01
	elif mode == 4: valid = valid and _one_panel_smashed()
	# The first swing starts beside an RV still pulling away from rest, which may outrun it.
	elif mode == 5: valid = valid and _one_panel_smashed() and smash_swings <= shell_hits.size() + 1 and moving_attack_distance > 1.0 and moving_recovery_distance > 1.0
	elif mode == 8:
		valid = valid and execution_seen and death_seen and music_during_execution and _broken_panels() == broken_before + 1 and vehicle_body_contacts == 0 and vehicle_distance < .25
		print("SLENDER_PARKED_GRAB_CHECK ", JSON.stringify({"valid": valid, "panels_removed": _broken_panels() - broken_before, "execution": execution_seen, "death": death_seen, "blocked_hands": giant.grab.blocking_hits}))
	elif mode == 7:
		valid = valid and chassis_hits >= 2 and _intact_panels() > 0 and vehicle_body_contacts == 0
		if not chassis_review_parked: valid = valid and moving_attack_distance > 1.0 and moving_recovery_distance > 1.0
		else: valid = valid and vehicle_distance < .25
		if chassis_review_stop_after_hit: valid = valid and chassis_hits_after_stop >= 2
		print("SLENDER_CHASSIS_CHECK ", JSON.stringify({"valid": valid, "hits": chassis_hits, "health_after_hits": chassis_hit_health, "surviving_panels": _intact_panels(), "gear": rv.gear, "parked": chassis_review_parked, "hits_after_stop": chassis_hits_after_stop}))
	if mode == 2: valid = valid and _every_swing_landed()
	if mode == 6: valid = valid and _broken_panels() > broken_before
	if mode in [2, 5, 6]: valid = valid and vehicle_body_contacts == 0 and moving_attack_distance > 1.0 and moving_recovery_distance > 1.0
	if mode == 6:
		valid = valid and peak_follow_braking <= 2.01 and first_braking_gap > 8.0
		print("SLENDER_GENTLE_APPROACH ", JSON.stringify({"peak_braking_mps2": peak_follow_braking, "first_braking_gap_m": first_braking_gap}))
	# The floor's top is at y = 0; a chassis below it has left the floor.
	valid = valid and (mode == 1 or vehicle_lowest_y > 0.0)
	last_valid = valid
	print("SLENDER_RUNTIME_CHECK ", JSON.stringify({"mode": mode, "valid": valid, "execution": execution_seen, "death": death_seen, "music_during_execution": music_during_execution, "max_player_height": max_player_height, "max_giant_speed": max_giant_speed, "fast_yaw_deg_per_sec": fast_yaw_rate, "near_yaw_deg_per_sec": near_yaw_rate, "vehicle_distance": vehicle_distance, "vehicle_lowest_y": vehicle_lowest_y if rv != null else 0.0, "giant_distance": giant_distance, "broken_panels": _broken_panels(), "smash_swings": smash_swings, "shell_hits": shell_hits.size(), "phase_seen": phase_seen.keys(), "capture_frames": captured_frames, "vehicle_body_contacts": vehicle_body_contacts, "moving_attack_distance": moving_attack_distance, "moving_recovery_distance": moving_recovery_distance}))
	if capture_requested:
		var file := FileAccess.open(capture_directory.path_join("manifest.json"), FileAccess.WRITE)
		if file != null:
			var sources_after := _source_hashes()
			file.store_string(JSON.stringify({"model_sha256": capture_sources["res://assets/models/slender_speaker/slender_speaker_rigged.glb"], "source_sha256": capture_sources, "source_sha256_after": sources_after, "sources_unchanged": capture_sources == sources_after, "engine": Engine.get_version_info(), "rendering_method": RenderingServer.get_current_rendering_method(), "rendering_driver": RenderingServer.get_current_rendering_driver_name(), "viewport_size": str(get_viewport().get_visible_rect().size), "mode": mode, "valid": valid, "chase_samples": chase_samples, "frames": capture_files}, "\t"))
	if headless_check or "--quit-after-review" in OS.get_cmdline_user_args(): get_tree().quit(0 if valid else 1)

func _source_hashes() -> Dictionary:
	var sources := {}
	for source in ["res://assets/models/slender_speaker/slender_speaker_rigged.glb", "res://enemies/slender_speaker/slender_speaker.gd", "res://enemies/slender_speaker/slender_speaker_settings.gd", "res://enemies/slender_speaker/slender_speaker_vehicle_follow.gd", "res://enemies/slender_speaker/slender_speaker_arm_ik.gd", "res://enemies/slender_speaker/slender_speaker_grab.gd", "res://player/player.gd", "res://player/player_grab.gd", "res://tests/playgrounds/slender_speaker_playground.gd"]:
		sources[source] = FileAccess.get_sha256(source)
	sources["res://enemies/slender_speaker/slender_speaker_parked_attack.gd"] = FileAccess.get_sha256("res://enemies/slender_speaker/slender_speaker_parked_attack.gd")
	return sources

func _save_frame() -> void:
	var ticket := generation
	await RenderingServer.frame_post_draw
	if not is_inside_tree() or ticket != generation or not running or not is_instance_valid(giant) or DisplayServer.get_name() == "headless":
		capture_pending = false
		return
	var path := capture_directory.path_join("frame_%05d.png" % captured_frames)
	var image := get_viewport().get_texture().get_image()
	if image.save_png(path) == OK:
		capture_files.append({"file": path.get_file(), "time": elapsed, "phase": SlenderSpeaker.Phase.keys()[int(giant.phase)], "player_y": player.global_position.y, "camera": str(get_viewport().get_camera_3d().get_path()), "sha256": FileAccess.get_sha256(path)})
		captured_frames += 1
	capture_pending = false

func set_giant_enabled(enabled: bool) -> void:
	giant_enabled = enabled
	if not is_instance_valid(giant): return
	if not enabled:
		giant.grab.cancel(giant, "playground_giant_paused")
		giant.reset_after_restore()
		giant.velocity = Vector3.ZERO
		giant._sample("idle_play", 0.0)
	giant.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
	if enabled: giant._start_patrol_music()
	elif giant.patrol_music != null: giant.patrol_music.halt()

func set_paused(value: bool) -> void:
	paused = value
	get_tree().paused = value
	if value:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		if hud != null: hud.text = "Paused · F7 Resume · F11 Reset · F12 Free Mode"
	elif is_instance_valid(player):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if observer_enabled else Input.MOUSE_MODE_CAPTURED)

func _update_free_play() -> void:
	# Normal player/seat/chassis input exclusively owns motion. No replay commands,
	# timed validation exit, forced re-seating or automatic brake writes here.
	if observer_enabled:
		var center := rv.global_position + Vector3.UP * 4 if is_instance_valid(rv) else player.global_position
		observer.global_position = center + Vector3(22, 15, 22)
		observer.look_at(center)
	var state: String = SlenderSpeaker.Phase.keys()[int(giant.phase)] if giant_enabled else "Paused"
	hud.text = "Free Test · Giant %s · Vehicle %.1f km/h\nW Forward / S Reverse · Hold Opposite Key to Brake and Change Direction · A/D Steer\nE Exit Seat/Interact · Hold E to Enter Seat · Space Handbrake · B Engine · R/T Shift · X Neutral\nF2 Toggle Giant · F6 Observer Camera · F7 Pause · F11 Reset All\nEsc Settings · Ctrl+F12 End Test" % [state, rv.road_speed() * 3.6 if is_instance_valid(rv) else 0.0]
	hud.text += "\n" + giant.encounter_debug_text()
	if liveness_review: hud.text += "\nLiveness review: the ledge is visible to the giant but outside its navigation."
	if player.is_player_dead: hud.text += "\nPlayer is dead: use the usual respawn button or F11 to reset the scene."
	if capture_requested and elapsed >= capture_time and not capture_pending and DisplayServer.get_name() != "headless":
		capture_time = elapsed + 1.0 / 30.0
		capture_pending = true
		_save_frame.call_deferred()

func handle_playground_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	var handled := true
	if key == KEY_F12 and event.ctrl_pressed: get_tree().quit()
	elif key == KEY_F12: select_mode.call_deferred(0)
	elif key == KEY_F11: select_mode.call_deferred(mode)
	elif key == KEY_F7: set_paused(not paused)
	elif key == KEY_F2 and mode == 0: set_giant_enabled(not giant_enabled)
	elif key == KEY_F6:
		if not is_instance_valid(player) or player.is_grabbed(): return
		observer_enabled = not observer_enabled
		if observer_enabled: observer.make_current()
		elif is_instance_valid(player.seated_in): player.seated_in.seat_camera.make_current()
		else: player.camera.make_current()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if observer_enabled else Input.MOUSE_MODE_CAPTURED)
	elif key == KEY_F8:
		capture_requested = true
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(capture_directory))
	elif mode != 0 and key in [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5]: select_mode.call_deferred(key - KEY_F1 + 1)
	elif mode != 0 and key == KEY_F9: select_mode.call_deferred(6)
	elif mode != 0 and key == KEY_F10: select_mode.call_deferred(8)
	elif mode != 0 and key == KEY_ESCAPE: get_tree().quit()
	else: handled = false
	if handled: get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	if giant_map.is_valid(): NavigationServer3D.free_rid(giant_map)
