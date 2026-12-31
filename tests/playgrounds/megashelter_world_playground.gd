extends "res://tests/playgrounds/megashelter_playground.gd"
## Actual seeded relay site, production terrain, navigation and streaming.
## --relay=N picks the Nth nearest Megashelter to the opening (0 = nearest).
## --mix=line,front,fence,grass,wreck picks the nearest from there on whose walk carries everything named.
var site: Dictionary
var play_ready := false
var road_end := false
## Walks to judge, by the ground they cross: the world seed whose first relay group has one.
const WALKS := {"Open grassland": 12, "Canyon": 1, "Marsh": 0, "Birch forest": 65, "Dense conifers": 88, "Burnt forest": 68}
const WALK_WEATHER := {"Overcast": Vector3.ZERO, "Light fog": Vector3(0, 0, WorldWeather.FOG_LIGHT), "Clear": Vector3(1, 0, 0), "Light rain": Vector3(0, 1, 0)}
const WALK_HOURS := {"Day": 14.0, "Dusk": 17.5, "Night": 22.0}
var walk_scenario := ""

func _enter_tree() -> void:
	# The fixture starts at the site, outside the opening and outdoor encounters.
	for path in ["StartRun", "WhiteApparitionEncounter", "BlackApparitionEncounter", "DeviationPressure"]:
		var node := get_node(path)
		remove_child(node)
		node.free()
	var world_seed := 42
	var relay := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--world-seed="): world_seed = arg.trim_prefix("--world-seed=").to_int()
		if arg.begins_with("--relay="): relay = arg.trim_prefix("--relay=").to_int()
	var profile: WorldProfile = $WorldGenerator.profile.duplicate()
	road_end = "--road-end" in OS.get_cmdline_user_args()
	var mix: Array = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mix="): mix = Array(arg.trim_prefix("--mix=").split(",", false))
	walk_scenario = PlaygroundControls.scenario("")
	if walk_scenario in WALKS:
		world_seed = WALKS[walk_scenario]
		road_end = true
	profile.stream_radius = 2 if road_end else 1
	var field := WorldField.new(world_seed, profile)
	if walk_scenario in WALKS: site = field.locations.relay(field.regions.plan(field.regions.relay_key(Vector2i.ZERO))).spawn_data()
	else: site = preload("res://tests/support/open_sites.gd").by_definition(field, "modular_megashelter", relay, 30)
	if walk_scenario not in WALKS and not mix.is_empty():
		for index in range(relay, relay + 24):
			var other := preload("res://tests/support/open_sites.gd").by_definition(field, "modular_megashelter", index, 30)
			if other.is_empty(): break
			var carried := field.grounds(other.plan).carried()
			if not mix.all(func(kind: String) -> bool: return RelayMix.Kind.get(kind.to_upper(), -1) in carried): continue
			site = other
			break
	if site.is_empty() or site.definition_id != "modular_megashelter":
		push_error("No seeded Megashelter found near the opening")
		get_tree().quit(1)
		return
	plan = site.get("exterior_plan", MegashelterPlan.generate(int(site.seed)))
	seed_value = plan.seed
	$WorldGenerator.world_seed = world_seed
	$WorldGenerator.profile = profile
	$Player.transform = site.building * Transform3D(Basis.IDENTITY, plan.access_point + Vector3(7, 0.5, 3))
	$NewRv.transform = site.building * Transform3D(Basis.IDENTITY, Vector3(plan.access_point.x, 1.8, float(plan.depth) * 0.5 + 19))
	if road_end:
		var relay_plan: SitePlan = site.plan
		var park := relay_plan.parking
		$NewRv.position = Vector3(park.x, relay_plan.building.origin.y + 1.8, park.y)
		$Player.position = $NewRv.position + $NewRv.basis * Vector3(4.0, -1.2, -3.0)
		print("RELAY_ROAD_END walk=", relay_plan.walk, " parking=", park)
	var reach: AABB = site.bounds.expand($Player.position)
	$WorldGenerator.restore_keys.assign(ChunkLayout.new().covering(reach, profile, 1))
	get_tree().node_added.connect(_freeze_enemy)

func _ready() -> void:
	if site.is_empty() or site.definition_id != "modular_megashelter": return
	get_window().title = "ApocalypseRV - Scheduled Megashelter"
	# Fixed size for comparable pictures only: in fullscreen it fills just a corner.
	if "--capture" in OS.get_cmdline_user_args(): get_window().size = Vector2i(1280, 800)
	player = $Player
	vehicle = $NewRv/Chassis
	clock = $WorldClock
	clock.running = false
	clock.weather_running = false
	clock.set_time(1, 14)
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_LIGHT) if road_end and walk_scenario not in WALKS else Vector3.ZERO, true)
	if walk_scenario in WALKS: _build_walk_controls()
	camera = Camera3D.new()
	camera.far = 450
	camera.fov = 68
	add_child(camera)
	var deadline := Time.get_ticks_msec() + 90000
	while not _terrain_ready() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not _terrain_ready():
		push_error("Megashelter terrain did not become ready")
		get_tree().quit(1)
		return
	for entry in $WorldGenerator.active_chunks:
		for child in entry.node.get_children():
			if child.get_meta("poi_id", "") == site.id: building = child
	if not is_instance_valid(building):
		push_error("Scheduled megashelter did not stream in")
		get_tree().quit(1)
		return
	if walk_scenario in WALKS: building.set_online(not $WorldGenerator.field.relay_abandoned(site.id))
	var layer := CanvasLayer.new()
	add_child(layer)
	label = Label.new()
	label.position = Vector2(18, 185)
	layer.add_child(label)
	label.text = "SCHEDULED MEGASHELTER / %s\nF2 exterior  F3 entrance  F4 walk  F9 capture  F10 parking" % site.id
	play_ready = true
	if road_end:
		label.hide()
		(player.get("camera") as Camera3D).make_current()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else: _overview()
	print("SCHEDULED_MEGASHELTER_READY ", site.id, " position=", site.building.origin)
	if "--capture" in OS.get_cmdline_user_args():
		await get_tree().create_timer(2).timeout
		if "--floors" in OS.get_cmdline_user_args():
			await _floor_views()
		elif road_end:
			await _walk_views()
		else:
			await _capture("world")
			_entrance()
			await get_tree().create_timer(0.5).timeout
			await _capture("world-entry")
		if "--quit-after-review" in OS.get_cmdline_user_args(): get_tree().quit()
	elif "--replay" in OS.get_cmdline_user_args():
		await get_tree().create_timer(1.0).timeout
		_drive()

## Everything for judging the walk from the RV to the door lives in the Esc menu.
func _build_walk_controls() -> void:
	# The sliders edit a copy, so Restart returns to the profile's values.
	clock.atmosphere = clock.atmosphere.duplicate()
	var look := clock.atmosphere
	var margin := look.relay_margin
	var lead := look.relay_lead
	clock.running = true
	clock.wind.set_override(WorldWind.BREEZE)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.scenarios(WALKS.keys(), walk_scenario)
	controls.note("Leave the RV, walk to the station door and back. Monsters stand still and do not spawn. A dead station has no red light; the compass is not handed out here.")
	controls.section("Relay haze")
	controls.toggle("Haze on the walk", true, func(on: bool) -> void: 
		look.relay_margin = margin if on else -2.0
		look.relay_lead = lead if on else Vector2(-1.0, -1.0))
	var lit := look.lit_mist_depth
	controls.toggle("Lit mist", true, func(on: bool) -> void: look.lit_mist_depth = lit if on else 0.0)
	controls.slider("Mist up close", 0.0, 0.08, 0.005, look.lit_mist_station_density, func(value: float) -> void: look.lit_mist_station_density = value)
	controls.slider("Hidden from, mist (m)", 36.0, 230.0, 1.0, look.relay_mist_reach.y, func(value: float) -> void: look.relay_mist_reach.y = value)
	controls.slider("Hidden from, sand (m)", 36.0, 230.0, 1.0, look.relay_sand_reach.y, func(value: float) -> void: look.relay_sand_reach.y = value)
	controls.slider("Starts earlier or later (x)", 0.5, 2.0, 0.1, 1.0, func(value: float) -> void: look.relay_lead = lead * value)
	controls.section("Sand (dry stations)")
	controls.slider("Between walls", 0.0, 1.0, 0.05, look.relay_dust.x, func(value: float) -> void: look.relay_dust.x = value)
	controls.slider("Seconds between walls", 15.0, 180.0, 5.0, look.relay_wall_every, func(value: float) -> void: look.relay_wall_every = value)
	controls.slider("Sight inside a wall (m)", 5.0, 45.0, 1.0, look.relay_wall_reach.y, func(value: float) -> void: look.relay_wall_reach.y = value)
	controls.readout("Now", func() -> String: return "%s, hidden from %d m, strength %.2f, wall %.2f" % ["no station air" if clock.relay_haze.air == null else ("sand" if clock.relay_haze.air.sand else "mist"), roundi(clock.environment.fog_depth_end), clock.relay_air, clock.relay_wall])
	controls.section("Conditions")
	controls.choice("Weather", PackedStringArray(WALK_WEATHER.keys()), 0, func(index: int) -> void: clock.weather.set_weather(WALK_WEATHER.values()[index], true))
	controls.choice("Wind", PackedStringArray(WorldWind.DESCRIPTIONS), WorldWind.BREEZE, func(index: int) -> void: clock.wind.set_override(index))
	controls.choice("Time", PackedStringArray(WALK_HOURS.keys()), 0, func(index: int) -> void: clock.set_time(1, WALK_HOURS.values()[index]))
	controls.toggle("Station powered", not $WorldGenerator.field.relay_abandoned(site.id), func(on: bool) -> void:
		if is_instance_valid(building): building.set_online(on))

func _walk_views() -> void:
	var relay: SitePlan = site.plan
	var grounds: RelayGrounds = $WorldGenerator.field.grounds(relay)
	var court := grounds.world(grounds.court)
	var views := {
		"road": relay.parking + relay.front * 12.0 - relay.right * 7.0,
		"gap": relay.connection.lerp(court, 0.5),
		"court": court - relay.front * 7.0,
	}
	var shots: Array = []
	var remains := grounds.remains
	if not remains.breaches.is_empty():
		var breach := grounds.world(remains.breaches[0])
		shots.append(["fence", breach + relay.front * 11.0, breach])
		shots.append(["fence-side", breach + relay.front * 5.0 + relay.right * 9.0, breach])
	for solid: Node in $WorldGenerator.find_children("HedgehogSolids", "", true, false):
		var origin: Vector3 = solid.get_child(0).global_position
		var at := Vector2(origin.x, origin.z)
		shots.append(["hedgehog", at + relay.front * 4.0 + relay.right * 2.0, at])
		break
	var front := grounds.front
	if not front.runs.is_empty():
		var run := front.runs[0]
		var over := front.runs[1]
		var across := (relay.connection - relay.door_court).normalized().orthogonal() * front.side
		var middle := grounds.world(front.filled)
		shots.append(["trench-in", grounds.world(run[2]), grounds.world(run[1])])
		shots.append(["trench-over", grounds.world(run[1]) - across * 9.0 + relay.front * 4.0, grounds.world(run[1])])
		shots.append(["trench-gap", middle + relay.front * 16.0, middle])
		shots.append(["trench-far", grounds.world(over[2]) + relay.front * 9.0, grounds.world(over[2])])
		for i in mini(2, front.mines.size()):
			var mine := grounds.world(front.mines[i])
			shots.append(["mine-%d" % i, mine + relay.front * (2.2 if i == 0 else 7.0), mine])
		if not front.craters.is_empty():
			var hole := grounds.world(front.craters[0])
			shots.append(["crater", hole + relay.front * 9.0, hole])
	if not grounds.cover.is_empty():
		var stand := grounds.world(Vector2(grounds.cover[0].x, grounds.cover[0].y))
		shots.append(["cover", stand + relay.front * 15.0, stand])
	for i in grounds.wrecks.items.size():
		var item := grounds.wrecks.items[i]
		var car := grounds.world(item.at)
		var tail := grounds.world(item.at - item.nose) - car
		print("RELAY_WRECK ", i, " ", RelayWrecks.Story.keys()[item.story])
		shots.append(["wreck-%d-far" % i, car + (relay.connection - relay.door_court).normalized() * 24.0, car])
		shots.append(["wreck-%d" % i, car + tail * 5.5 + tail.orthogonal() * 4.5, car])
		shots.append(["wreck-%d-side" % i, car - tail * 3.0 + tail.orthogonal() * 6.0, car])
	var mask := get_viewport().canvas_cull_mask
	get_viewport().canvas_cull_mask = 0
	camera.make_current()
	for view: String in views:
		var p: Vector2 = views[view]
		var back := view == "court"
		var target := relay.connection if back else grounds.world(grounds.door)
		var level := relay.building.origin.y
		camera.global_position = Vector3(p.x, level + (8.0 if view == "road" else 2.4), p.y)
		camera.look_at(Vector3(target.x, level + (8.0 if view == "gap" else 0.0), target.y))
		await RenderingServer.frame_post_draw
		await _capture(view)
	for shot: Array in shots:
		var field: WorldField = $WorldGenerator.field
		camera.global_position = Vector3(shot[1].x, field.height_at(shot[1].x, shot[1].y) + 1.7, shot[1].y)
		camera.look_at(Vector3(shot[2].x, field.height_at(shot[2].x, shot[2].y) + 0.4, shot[2].y))
		await RenderingServer.frame_post_draw
		await _capture(shot[0])
	get_viewport().canvas_cull_mask = mask

## Review the walk in the scheduled station, with the real terrain, RV and sky.
func _floor_views() -> void:
	label.hide()
	var floors: ModularMegashelter.Floors = building.floors
	var top := (floors.levels - 1) * MegashelterFamilies.FLOOR
	camera.make_current()
	camera.fov = 77
	for view in [
		["walk-in", Vector3(-3.85, 1.65, 5.8), Vector3(-3.85, 1.35, -3)],
		["hall", Vector3(0.6, 1.65, 0.8), Vector3(-3.9, 1.5, -1.4)],
		["up", Vector3(1.7, 1.65, 1.05), Vector3(3.5, 2.25, -4)],
		["room", Vector3(-2.9, top + 1.65, 0), Vector3(-2.8, top + 1.25, -5)],
		["court", Vector3(-3.3, top + 1.65, 0.6), Vector3(-1, 1.2, 17)],
		["facade", Vector3(-10, top, 25), Vector3(0, 10, 0)]]:
		camera.look_at_from_position(floors.to_global(view[1]), floors.to_global(view[2]))
		for i in 12: await RenderingServer.frame_post_draw
		await _capture(view[0])


func _terrain_ready() -> bool:
	var generator := $WorldGenerator
	return not generator.building and not generator.active_chunks.is_empty() and generator.active_chunks.all(func(entry): return entry.node.navigation_ready)

func _freeze_enemy(node: Node) -> void:
	if node is Monster: node.process_mode = Node.PROCESS_MODE_DISABLED

func _overview() -> void:
	camera.fov = 90
	camera.global_position = site.building * Vector3(float(plan.width) * 0.65, 8, float(plan.depth) * 0.5 + float(plan.height) * 0.65)
	# The natural hill beyond the flattened apron can rise above the site.
	var surface_height: float = $WorldGenerator.field.height_at(camera.global_position.x, camera.global_position.z)
	camera.global_position.y = maxf(camera.global_position.y, surface_height + 8.0)
	camera.look_at(site.building * Vector3(0, float(plan.height) * 0.44, 0))
	camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("MEGASHELTER_WORLD_VIEW camera=", camera.global_position, " ground=", surface_height, " target=", site.building * Vector3(0, float(plan.height) * 0.44, 0))

func _entrance() -> void:
	camera.fov = 68
	camera.global_position = site.building * Vector3(plan.access_point.x+16, 3.1, float(plan.depth) * 0.5 + 26)
	camera.look_at(site.building * Vector3(plan.access_point.x, 4.2, float(plan.depth) * 0.5+2.2))
	camera.make_current()

func _unhandled_key_input(event: InputEvent) -> void:
	if not play_ready or not event is InputEventKey or not event.pressed or event.echo: return
	match event.keycode:
		KEY_F2: _overview()
		KEY_F3: _entrance()
		KEY_F4:
			(player.get("camera") as Camera3D).make_current()
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		KEY_F9: _capture("world-manual")
		KEY_F10: _drive()

func _drive_leg(reverse: bool, target_z: float) -> bool:
	# Keep both ends of the 12m RV inside the authored clear forecourt.
	if reverse: target_z = minf(target_z, float(plan.depth) * 0.5 + 23.0)
	vehicle.gear = -1 if reverse else 4
	var target: Vector3 = site.building * Vector3(plan.access_point.x, 0, target_z)
	for frame in range(1800):
		var local_position: Vector3 = site.building.affine_inverse() * vehicle.global_position
		var remaining := target_z - local_position.z if reverse else local_position.z - target_z
		if remaining < 1.5: return true
		var speed := vehicle.linear_velocity.length()
		var local: Vector3 = vehicle.global_transform.affine_inverse() * target
		var angle := atan2(local.x, local.z) if reverse else atan2(-local.x, -local.z)
		var steering := clampf(angle * (-1.8 if reverse else 1.8) / vehicle.max_steering, -1, 1)
		vehicle.control_override = {"throttle": clampf((2.5 - speed) * 0.7, 0, 1), "brake": clampf((speed - 3) * 0.5, 0, 1), "steering": steering}
		label.text = "WORLD PARKING / %s / %.1f m / %.1f m/s" % ["depart" if reverse else "approach", remaining, speed]
		await get_tree().physics_frame
	return false
