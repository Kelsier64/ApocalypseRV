extends "res://tests/playgrounds/production_gas_station_playground.gd"
## Uses the same wheel-driven approach controller as the production station fixture.
const Gallery := preload("support/gallery_capture.gd")
var minor_seed := 0
var minor_index := 0
var minor_site := ""

func _enter_tree() -> void:
	# Intentionally bypass the station fixture's Orbit plaza setup.
	# --index=N picks the Nth nearest roadside walk-in site to the opening, and
	# --site=roadside_shed_0 (or any prefix) limits the choice to that definition,
	# and --site=bunker picks bunker entrances instead.
	set_meta("entity_domain", true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): minor_seed = arg.trim_prefix("--seed=").to_int()
		if arg.begins_with("--index="): minor_index = arg.trim_prefix("--index=").to_int()
		if arg.begins_with("--site="): minor_site = arg.trim_prefix("--site=")
	var profile := WorldProfile.new()
	var field := WorldField.new(minor_seed, profile)
	site = _find_site(field)
	while site.is_empty() and minor_seed < 40:
		minor_seed += 1
		field = WorldField.new(minor_seed, profile)
		site = _find_site(field)
	if site.is_empty(): push_error("No roadside site matches --site=%s" % minor_site)
	$WorldGenerator.world_seed = minor_seed
	$WorldGenerator.profile = profile
	$WorldGenerator.restore_keys.assign(ChunkLayout.new().covering(site.bounds.grow(60.0), profile))
	$Player.position = site.building * Vector3(0, 0.3, 10)
	$NewRv/Chassis.transform = OPEN_SITES.approach(field, site, 35.0)
	$NewRv/Chassis.position.y += 1.8
	# Keep AI out of the parking measurement; the production encounters remain enabled.
	get_tree().node_added.connect(_freeze_fixture_enemy)

## The Nth nearest match, or nothing when this seed has none near the opening.
func _find_site(field: WorldField) -> Dictionary:
	if minor_site == "bunker": return OPEN_SITES.bunker(field, minor_index)
	var seen := [0]
	return OPEN_SITES.find(field, func(candidate: Dictionary) -> bool:
		if candidate.placement != "roadside": return false
		if candidate.kind != "walk_in" or str(candidate.definition_id) in ["orbit_plaza", "mile_end"] or not str(candidate.definition_id).begins_with(minor_site): return false
		seen[0] += 1
		return seen[0] > minor_index, 30)

func _freeze_fixture_enemy(node: Node) -> void:
	if node is Monster: node.process_mode = Node.PROCESS_MODE_DISABLED

func _ready() -> void:
	await super._ready()
	get_window().title = "ApocalypseRV - Production Roadside POI"
	status.text = "%s / seed %d / index %d\nF2 overview / F3 walk / F5 wheel-driven entry and exit / F7 capture" % [site.definition_id, minor_seed, minor_index]
	print("PRODUCTION_MINOR_READY ", site.definition_id, " id=", site.id)
	if Gallery.active():
		Gallery.prepare(get_window())
		status.hide()
		$WorldClock.running = false
		$WorldClock.weather_running = false
		$WorldClock.set_time(1, 14.0)
		$WorldClock.weather.set_weather(Vector3.ZERO, true)
		observer.cull_mask = $Player.camera.cull_mask
		observer.look_at_from_position(site.building * Vector3(-5, 1.7, 10), site.building * Vector3(0, 1.6, -2))
		await get_tree().create_timer(2.0).timeout
		await Gallery.finish(get_window())
	elif "--capture" in OS.get_cmdline_user_args(): await _capture_views()

## Overview, the approach and a view from the forecourt, without the interface.
func _capture_views() -> void:
	var folder := "res://.godot/production-minor-captures"
	DirAccess.make_dir_recursive_absolute(folder)
	var views := {"overview": [Vector3(17, 11, 17), Vector3(0, 0.5, -3)], "approach": [Vector3(2, 1.7, 24), Vector3(0, 1.6, -3)],
		"left": [Vector3(-9, 1.7, 8), Vector3(1, 1.3, -6)], "right": [Vector3(9, 1.7, 8), Vector3(-1, 1.3, -6)]}
	$WorldClock.set_time(1, 14.0)
	observer.cull_mask = $Player.camera.cull_mask
	observer.make_current()
	for frame in 120: await get_tree().process_frame
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false): layer.visible = false
	for view: String in views:
		observer.position = site.building * (views[view][0] as Vector3)
		observer.look_at(site.building * (views[view][1] as Vector3))
		for frame in 30: await get_tree().process_frame
		for frame in 2: await RenderingServer.frame_post_draw
		var path := "%s/%s-%d-%d-%s.png" % [folder, site.definition_id, minor_seed, minor_index, view]
		get_viewport().get_texture().get_image().save_png(path)
		print("CAPTURE ", path)
	get_tree().quit()

func _view() -> void:
	observer.position = site.building * Vector3(24, 17, 32)
	observer.look_at(site.building * Vector3(0, 1, 0))
	observer.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _capture() -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://.godot/production-minor-%d-%d.png" % [minor_seed, minor_index])

func _drive() -> void:
	await super._drive()
	if not status.text.begins_with("PASS:"):
		if "--quit-after-replay" in OS.get_cmdline_user_args(): get_tree().quit(1)
		return
	driving = true
	var vehicle: Chassis = $NewRv/Chassis
	vehicle.handbrake = false
	vehicle.gear = -1
	$NewRv/Chassis/DriverSeat.interact_hold($Player)
	observer.make_current()
	var leg := 0
	var points: Array[Vector3] = []
	# Reverse along the clear approach instead of attempting a 12m-RV U-turn.
	for depth in [8.0, 20.0, 30.0]: points.append(_site_point(depth))
	for frame in range(3000):
		var target := points[leg]
		var offset := vehicle.global_position - target
		offset.y = 0
		if offset.length() < 3.5:
			leg += 1
			if leg == points.size(): break
			target = points[leg]
		var local := vehicle.global_transform.affine_inverse() * target
		var angle := atan2(local.x, local.z)
		var speed := vehicle.linear_velocity.length()
		var limit := lerpf(vehicle.max_steering, vehicle.max_steering * 0.3, clampf(speed / vehicle.max_speed, 0, 1))
		vehicle.control_override = {"throttle": clampf((2.5 - speed) * 0.6, 0, 1), "brake": clampf((speed - 3.5) * 0.3, 0, 1), "steering": clampf(-angle * 1.8 / limit, -1, 1)}
		status.text = "EXIT / waypoint %d / %.1f m/s" % [leg + 1, speed]
		await get_tree().physics_frame
	# Once back on the access road, drive away in forward gear. Continuing to
	# reverse uphill tests reverse torque rather than the site's access route.
	var departed := false
	if leg == points.size():
		vehicle.control_override = {"throttle": 0.0, "brake": 1.0, "steering": 0.0}
		for frame in range(90): await get_tree().physics_frame
		vehicle.gear = 4
		var road := OPEN_SITES.road_pose($WorldGenerator.field, site.plan.connection)
		var departure: Vector3 = road.origin - road.basis.z * 40.0
		for frame in range(1500):
			var offset := vehicle.global_position - departure
			offset.y = 0
			if offset.length() < 4:
				departed = true
				break
			var local := vehicle.global_transform.affine_inverse() * departure
			var angle := atan2(-local.x, -local.z)
			var speed := vehicle.linear_velocity.length()
			var limit := lerpf(vehicle.max_steering, vehicle.max_steering * 0.3, clampf(speed / vehicle.max_speed, 0, 1))
			vehicle.control_override = {"throttle": clampf((4.0 - speed) * 0.6, 0, 1), "brake": clampf((speed - 5.0) * 0.3, 0, 1), "steering": clampf(angle * 1.8 / limit, -1, 1)}
			status.text = "DEPART / %.1f m/s" % speed
			await get_tree().physics_frame
	vehicle.control_override = {}
	vehicle.handbrake = true
	driving = false
	status.text = "PASS: minor POI wheel-driven entry and exit" if departed else "FAIL: minor POI exit route blocked"
	print(status.text, " seed=", minor_seed, " index=", minor_index)
	print("MINOR_EXIT leg=", leg, " site_local=", site.building.affine_inverse() * vehicle.global_position, " speed=", vehicle.linear_velocity.length())
	if DisplayServer.get_name() != "headless": await _capture()
	if "--quit-after-replay" in OS.get_cmdline_user_args(): get_tree().quit(0 if departed else 1)
