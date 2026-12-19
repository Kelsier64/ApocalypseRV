extends Node3D
## The automatic route uses a moving probe. The interactive scene uses the real RV.
const Streamer := preload("res://tests/support/grid_streamer.gd")
const Wait := preload("res://tests/support/test_wait.gd")
const SCENARIOS := ["Open", "Forest", "Fog", "Empty"]
const START := Vector3(75, 0, -75)
const OPEN_START := Vector2(0, -59)
const LOCATION := &"open_terrain_target"
const BOOKMARKS := {
	"Shelter": OPEN_START, "River": Vector2(-181, -286), "Basin": Vector2(-1290, -30),
	"Ridge": Vector2(-1470, -1050), "Cliffs": Vector2(750, 90), "Wetland": Vector2(90, 1830),
	"Canyon": Vector2(1110, -450), "Trunk": Vector2(-61.6, -134),
	"Bridge": Vector2(-3562.519, -1224.025), "Culvert": Vector2(893.23, 1416.285),
	"Ford": Vector2(-490.814, -5119.628), "Cut": Vector2(-32.875, -3626.505),
	"Winch": Vector2(116.317, 752.3215),
	"Mud": Vector2(134, 396), "Gully": Vector2(-2511, -99), "Shallow line": Vector2(-2495, -99),
	"County": Vector2(87.19, 649.06), "Dirt": Vector2(-323.7, -199), "Relay road": Vector2(-32, -2363)
}
var stream: Node3D
var probe := Node3D.new()
var destination := Vector2.INF
var fixture := {}
var driving := false
var survey_time := WorldClock.DEFAULT_TIME

# The static preview has no weather clock. Time advances even with the antenna off.
func _physics_process(delta: float) -> void:
	survey_time += delta * WorldClock.DAY_SECONDS / (30.0 * 60.0)

var rv: Chassis
var driver: CharacterBody3D
var _lines: ShaderMaterial
var _park_yaw := 0.0

func _open_controls(controls: PlaygroundControls) -> void:
	if Engine.has_meta(LOCATION):
		destination = Engine.get_meta(LOCATION)
		Engine.remove_meta(LOCATION)
	elif not destination.is_finite():
		destination = OPEN_START
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--at="):
				var pair := arg.trim_prefix("--at=").split(",")
				if pair.size() == 2 and PlaygroundControls.valid_coordinate(pair[0]) and PlaygroundControls.valid_coordinate(pair[1]):
					destination = Vector2(pair[0].to_float(), pair[1].to_float())
				else:
					push_warning("Expected --at=X,Z in metres. Starting at the shelter.")
	controls.readout("Position X / Z", func():
		var p: Vector3 = stream.player.global_position
		return "%.1f / %.1f m" % [p.x, p.z])
	controls.readout("Region / access", func():
		var p: Vector3 = stream.player.global_position
		var planner: RegionPlanner = stream.field.regions
		var region := planner.plan(planner.at(Vector2(p.x, p.z)))
		var terrain := planner.blend(Vector2(p.x, p.z)).dominant()
		return "%s  %s  /  %s" % [region.key, TerrainLandforms.KINDS[terrain], RegionPlanner.ACCESS_NAMES[region.access]])
	controls.readout("Road", func():
		var p: Vector3 = stream.player.global_position
		var road: Dictionary = stream.field.road_query(p.x, p.z)
		if not road.has("kind"): return "Off road"
		return "%s  /  %.1f m to centre" % [OpenRoad.Kind.keys()[road.kind].capitalize(), road.distance])
	controls.readout("Tyres FL / FR / RL / RR", func():
		if not is_instance_valid(rv): return "Waiting for RV"
		var h := rv.wheel_health
		return "%.1f / %.1f / %.1f / %.1f" % [h[1], h[0], h[3], h[2]])
	controls.toggle("Show tiles (cyan) and regions (orange)", false, _boundaries)
	controls.section("Restart near a location")
	controls.note("Restarts on nearby clear ground. No progress is saved.")
	controls.coordinates(destination, _jump.bind(controls))
	if stream.world_seed == 42:
		var choices := []
		for title in BOOKMARKS: choices.append([title, _jump.bind(BOOKMARKS[title], controls)])
		controls.buttons(choices)
	var preview := WorldField.new(stream.world_seed, stream.profile)
	var relay_key := preview.regions.relay_key(Vector2i.ZERO)
	for site in preview.locations.plan(relay_key):
		controls.button("Visit " + site.definition.display_name, _jump.bind(site.parking, controls))

func _jump(point: Vector2, controls: PlaygroundControls) -> void:
	Engine.set_meta(LOCATION, point)
	controls.restart("Open")

func _boundaries(enabled: bool) -> void:
	_lines = null
	if enabled:
		_lines = ShaderMaterial.new()
		_lines.shader = preload("res://tests/playgrounds/support/grid_bounds.gdshader")
		_lines.set_shader_parameter("spacing", Vector2(stream.profile.chunk_length, stream.profile.region_size))
	for entry in stream.active_chunks: entry.node.get_node("Ground").material_overlay = _lines
	set_process(enabled)

func _process(_delta: float) -> void:
	for entry in stream.active_chunks:
		var ground := entry.node.get_node("Ground") as MeshInstance3D
		if ground.material_overlay != _lines: ground.material_overlay = _lines


func _ready() -> void:
	set_process(false)
	set_meta("entity_domain", true)
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	print("PLAYGROUND scenario=", scenario)
	var open := scenario == "Open"
	stream = WorldGenerator.new() if open else Streamer.new()
	stream.world_seed = 42
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): stream.world_seed = arg.trim_prefix("--seed=").to_int()
	if not fixture.is_empty():
		destination = fixture.position
		stream.world_seed = fixture.seed
		stream.profile.region_size = fixture.region_size
		stream.profile.relay_group_side = fixture.relay_group_side
		stream.profile.wilderness_share = fixture.wilderness_share
		stream.profile.trunk_share = fixture.trunk_share
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	if open:
		controls.note("Park with the handbrake on and right-click the Survey Tablet. Click a peak. Use left/right to select a digit and up/down to tune. Press Enter at LOCK. Click a log row to recall. B selects Bearing. Drive across the bearing, park and log again. Drag the dial to aim. Press S to scan terrain. C selects first gear. Space releases the brake. At Winch, spin the wheels, park, then use E at the left front bumper and a tree. Return to the seat and hold E to pull.")
		var instances := PoiInstanceManager.new()
		instances.name = "PoiInstances"
		add_child(instances)
		_open_controls(controls)
	else:
		controls.note("Drive across the grid. Fog adds a distant Slender Speaker.")
	controls.readout("Cell", func(): return str(stream.layout.at(stream.player.global_position, stream.profile)))
	controls.readout("Loaded / queued", func(): return "%d / %d" % [stream.active_chunks.size(), stream.queued.size()])
	controls.readout("Nearest gap", func(): return "%.1f m" % stream.completed_scenery_clearance(stream.player.global_position))
	var sky := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("aec3cd")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cbd5dc")
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 25 if scenario == "Fog" else 90
	env.fog_depth_end = stream.visibility
	env.fog_density = 1.0
	env.fog_light_color = env.background_color
	sky.environment = env
	add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -28, 0)
	sun.shadow_enabled = true
	add_child(sun)
	if open:
		var mist := preload("res://world/world_atmosphere_profile.tres")
		var sky_shader := ShaderMaterial.new()
		sky_shader.shader = preload("res://world/terrain/overcast_v14.gdshader")
		sky_shader.set_shader_parameter("horizon_color", mist.overcast_day_color)
		sky_shader.set_shader_parameter("sun_direction", sun.global_basis.z)
		env.sky = Sky.new()
		env.sky.sky_material = sky_shader
		env.background_mode = Environment.BG_SKY
		env.ambient_light_color = Color("9ba9b0")
		env.ambient_light_energy = 0.24
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.fog_depth_begin = mist.landscape_begin
		env.fog_light_color = mist.overcast_day_color
		env.fog_sky_affect = mist.fog_sky_affect
		sun.light_energy = mist.overcast_sun_energy
		sun.light_color = Color("dedbcc")
		sun.directional_shadow_max_distance = 140.0
	add_child(probe)
	probe.position = Vector3(destination.x, 0, destination.y) if open else START
	if "--replay" in OS.get_cmdline_user_args(): probe.position = START
	stream.name = "WorldGenerator"
	if not open:
		stream.empty = scenario == "Empty"
		stream.fog = scenario == "Fog"
	stream.player = probe
	if open and destination == BOOKMARKS.Winch: _clear_winch_corridor()
	add_child(stream)
	if not await Wait.generator_idle(get_tree(), stream):
		push_error("FAIL: grid did not initialize")
		get_tree().quit(1)
		return
	var survey := "--survey" in OS.get_cmdline_user_args()
	if survey or "--replay" in OS.get_cmdline_user_args():
		var route := preload("res://tests/support/grid_route.gd").new()
		await route.replay(stream, probe, survey)
		return
	var parking: Vector3 = await _parking() if open else START + Vector3.UP * stream.field.height_at(START.x, START.z)
	if not parking.is_finite():
		if not fixture.is_empty() or "--headless-check" in OS.get_cmdline_user_args() or destination == OPEN_START:
			push_error("No clear ground near requested location")
			get_tree().quit(1)
		else:
			push_warning("No safe parking near target. Returning to the shelter.")
			_jump(OPEN_START, controls)
		return
	rv = PlaygroundStage.parked_rv(self, parking + Vector3.UP * 1.8)
	if open:
		var winch: RecoveryWinch = load("res://equipment/recovery_winch.tscn").instantiate()
		winch.position = Vector3(-1.31, -0.19, -6.29)
		rv.add_child(winch)
		var antenna: SurveyAntenna = preload("res://equipment/survey_antenna.tscn").instantiate()
		antenna.position = rv.get_node("RoofFront").position + Vector3.UP * 0.1
		antenna.initial_support = NodePath("../RoofFront")
		antenna.freeze = true
		rv.add_child(antenna)
		if not is_zero_approx(_park_yaw): rv.global_rotation.y = _park_yaw
	for i in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var aisle := rv.to_global(Vector3(0.25, rv.get_node("Audio").CABIN.position.y + 0.1, 1.65))
	driver = PlaygroundStage.player(self, aisle, rv.global_rotation.y)
	stream.player = driver
	if open:
		_install_displays(rv.get_node("DriverSeat"), rv.get_node("SurveyAntenna"))
	await get_tree().physics_frame
	rv.get_node("DriverSeat").interact_hold(driver)
	await get_tree().physics_frame
	if not fixture.is_empty():
		# The driver's seat can be in the next tile. Restore the vehicle only
		# after its battery is connected and the actual driver's window is ready.
		if not await Wait.until(get_tree(), window_ready, 60000, true):
			push_error("Driver window did not publish")
			get_tree().quit(1)
			return
		rv.current_fuel = rv.max_fuel * fixture.fuel
		rv.current_power = rv.max_power * fixture.power
	rv.set_engine_running(true)
	driving = rv.is_player_driving and driver.seated_in == rv.get_node("DriverSeat") and not driver.is_gameplay_input_blocked()
	print("GRID_DRIVER ready=", driving, " player=", driver.global_position, " rv=", rv.global_position)
	if "--capture" in OS.get_cmdline_user_args():
		await _capture()
		return
	if "--headless-check" in OS.get_cmdline_user_args():
		var ready := await Wait.until(get_tree(), func(): return driving and not stream.building and stream.queued.is_empty() and (scenario != "Fog" or not stream.generated_giant_segments.is_empty()), 30000, true)
		print("GRID_CHECK ready=", ready, " loaded=", stream.active_chunks.size())
		get_tree().quit(0 if ready else 1)

func _install_displays(seat: Node3D, antenna: SurveyAntenna) -> void:
	var dash := preload("res://props/survey_tablet.tscn").instantiate() as SurveyTablet
	dash.name = "DashTablet"
	rv.add_child(dash)
	var bracket := preload("res://rv/visuals/survey_bracket.tscn").instantiate()
	seat.get_node("CockpitVisual").add_child(bracket)
	dash.confirm_placement(bracket.get_node("TabletPose").global_transform, rv, seat)
	dash.pair(antenna)

	# Leave the driver's hands free until they select the portable in slot one.
	if driver.add_item("Survey Tablet", false, SurveyTablet.SCENE):
		var portable := driver.held_item_node as SurveyTablet
		portable.pair(antenna)
		driver.inventory.select_slot(1)
		driver.refresh_inventory()

## Bogging needs a clear cable line from the winch to a tree ahead. Shrubs are
## scatter that moves with any sampling change, so the Winch bookmark knocks
## down those in the corridor ahead before its tiles build, as the RV would.
func _clear_winch_corridor() -> void:
	if stream.profile == null: stream.profile = WorldProfile.new()
	var field := WorldField.new(stream.world_seed, stream.profile)
	var start: Vector2 = BOOKMARKS.Winch
	var corridor := Rect2(start.x - 3.0, start.y - 20.0, 6.0, 20.0)
	var box := AABB(Vector3(corridor.position.x, 0.0, corridor.position.y), Vector3(corridor.size.x, 0.0, corridor.size.y))
	for key in field.tiles.covering(box, stream.profile):
		var brush: Array[Transform3D] = ChunkGenerator.plan(field, key).brush
		for index in brush.size():
			if corridor.has_point(Vector2(brush[index].origin.x, brush[index].origin.z)):
				stream.destroyed_trees[TreeImpact.shrub_id(key, index)] = true

func window_ready() -> bool:
	var generator := stream as WorldGenerator
	if generator == null or generator.building or not generator.queued.is_empty(): return false
	var key := generator.layout.at(driver.global_position, generator.profile)
	var pending := generator.layout.window(key, generator.profile)
	for entry in generator.active_chunks:
		if entry.node.navigation_ready and entry.node.giant_navigation_ready: pending.erase(entry.key)
	return pending.is_empty()

func _parking() -> Vector3:
	var box := BoxShape3D.new()
	box.size = Vector3(5.4, 4.8, 15)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1
	# Leave space for the wider crowns beyond the breakable stems, including
	# the first few metres in front of the windscreen.
	var brush := PhysicsShapeQueryParameters3D.new()
	var clearance := BoxShape3D.new()
	clearance.size = box.size + Vector3(2.0, 0, 4.0)
	brush.shape = clearance
	brush.collision_mask = TreeImpact.SHRUB_LAYER
	var space := get_world_3d().direct_space_state
	# Search outward from the requested point. Even a submerged target can
	# normally reach a bank within the initial window. Keep all four wheels dry.
	for ring in 31:
		if ring % 5 == 0: await get_tree().physics_frame
		for index in maxi(1, ring * 6):
			var point := destination + Vector2.from_angle(index * TAU / maxi(1, ring * 6)) * ring * 5
			var at := Vector3(point.x, 0, point.y)
			var road: Dictionary = stream.field.road_query(point.x, point.y)
			_park_yaw = 0.0
			if fixture.is_empty() and road.distance <= road.width * 0.5:
				var forward: Vector2 = road.direction
				if destination == BOOKMARKS["Relay road"]: forward = -forward
				_park_yaw = atan2(-forward.x, -forward.y)
			elif stream.world_seed == 42 and destination == BOOKMARKS["Shallow line"]:
				_park_yaw = -atan2(11.0, 55.0)
			query.transform.basis = Basis(Vector3.UP, _park_yaw)
			brush.transform.basis = query.transform.basis
			var valid := true
			var high := -INF
			var low := INF
			for offset: Vector2 in [Vector2.ZERO, Vector2(2,-7), Vector2(-2,-7), Vector2(2,7), Vector2(-2,7)]:
				var p := point + offset.rotated(-_park_yaw)
				var sample: Dictionary = stream.field.surface(p.x, p.y)
				if is_finite(sample.water_height):
					valid = false
					break
				high = maxf(high, sample.height)
				low = minf(low, sample.height)
			# The level clearance box intersects the uphill verge at the
			# surveyed starts. Keep testing all scenery and structural colliders.
			var surveyed: bool = ring == 0 and stream.world_seed == 42 and destination in [BOOKMARKS.Gully, BOOKMARKS["Shallow line"], BOOKMARKS.Winch]
			if not valid or high - low > (1.2 if surveyed else 0.95): continue
			at.y = high
			query.transform.origin = at + Vector3.UP * (box.size.y / 2 + 0.08)
			if surveyed:
				for hit in space.intersect_shape(query):
					if hit.collider.get_parent().name != "Ground": valid = false
				if not valid: continue
				at.y = stream.field.height_at(point.x, point.y)
			elif not space.intersect_shape(query, 1).is_empty(): continue
			brush.transform.origin = query.transform.origin - query.transform.basis.z
			if space.intersect_shape(brush, 1).is_empty(): return at
	return Vector3.INF

func _capture() -> void:
	var prefix := "res://.godot/open-%d-%d" % [probe.position.x, probe.position.z]
	for frame in 8: await RenderingServer.frame_post_draw
	if stream is WorldGenerator:
		var eye := get_viewport().get_camera_3d().get_camera_transform()
		print("SIGHT eye=", eye, " ", preload("res://tests/support/terrain_sightlines.gd").measure(stream, eye))
	get_viewport().get_texture().get_image().save_png(prefix + "-cab.png")
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_position = rv.global_position + Vector3(10, 8, 17)
	camera.look_at(rv.global_position + Vector3(0, 1, -14))
	if destination == OPEN_START:
		camera.global_position = rv.global_position + Vector3(21, 11, -23)
		camera.look_at(Vector3(0, 2, -38))
	elif destination == BOOKMARKS.Basin:
		camera.global_position = rv.global_position + Vector3(-4, 5, 10)
		camera.look_at(rv.global_position + Vector3(0, 1, -8))
	camera.current = true
	for layer in driver.find_children("*", "CanvasLayer", true, false): layer.visible = false
	for frame in 4: await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(prefix + ".png")
	if "--bounds" in OS.get_cmdline_user_args():
		_boundaries(true)
		camera.global_position = rv.global_position + Vector3(40, 95, 40)
		camera.look_at(rv.global_position)
		for frame in 4: await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(prefix + "-bounds.png")
	get_tree().quit()
