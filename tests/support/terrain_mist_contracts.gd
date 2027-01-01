extends RefCounted
## Terrain determinism, white-mist plans, forest culling and detail meshes, and
## the clock-driven mist and atmosphere contracts of the open world.
const CONTRACTS = preload("res://tests/support/terrain_contracts.gd")
const WORLD_GENERATOR = preload("res://world/world_generator.gd")
const ATMOSPHERE = preload("res://world/world_atmosphere_profile.tres")
const ATMOSPHERE_CONTRACTS = preload("res://tests/support/atmosphere_contracts.gd")
const MOON_CONTRACTS = preload("res://tests/support/moon_contracts.gd")

class GeneratorStub extends Node:
	var world_seed := 42
	var profile: WorldProfile

class SceneryGeneratorStub extends GeneratorStub:
	var clearance := 80.0
	var last_eye := Vector3.ZERO
	var samples := 0

	func completed_scenery_clearance(eye: Vector3) -> float:
		last_eye = eye
		samples += 1
		return clearance

class FogSettingsStub extends RefCounted:
	var enabled := false

	func volumetric_fog_enabled() -> bool:
		return enabled

static func run(world: Node3D, check: Callable) -> void:
	CONTRACTS.run(check)
	for seed_value: int in CONTRACTS.SEEDS:
		_check_mist_plans(WorldField.new(seed_value, CONTRACTS.profile()), check)
	_check_mist_clock(world, check)
	await _check_streaming_mist_clock(world, check)
	_check_lit_mist(world, check)
	_check_forest_culling(world, check)
	_check_forest_detail(world, check)
	ATMOSPHERE_CONTRACTS.run(world, check)
	MOON_CONTRACTS.run(world, check)

## Mist pockets follow the tile, not the order tiles are requested in.
static func _check_mist_plans(field: WorldField, check: Callable) -> void:
	var keys: Array[Vector2i] = []
	for y in range(-3, 4):
		for x in range(-3, 4): keys.append(Vector2i(x, y))
	var reverse := WorldField.new(field.world_seed, CONTRACTS.profile())
	var reference: Dictionary = {}
	for index in range(keys.size() - 1, -1, -1):
		reference[keys[index]] = ForestFog.plans(reverse, keys[index])
	var deterministic := true
	var legal := true
	var inside := true
	var clear_courts := true
	var ground_count := 0
	for key in keys:
		var plans := ForestFog.plans(field, key)
		deterministic = deterministic and plans == reference[key]
		var rect := field.tiles.rect(key, field.profile).grow(ATMOSPHERE.mist_position_jitter + 0.001)
		for plan: Dictionary in plans:
			if not plan.has_all(["position", "size", "river"]):
				legal = false
				continue
			var point: Vector3 = plan.position
			var size: Vector3 = plan.size
			legal = legal and point.is_finite() and size.is_finite() and size.x > 0.0 and size.y > 0.0 and size.z > 0.0
			inside = inside and rect.has_point(Vector2(point.x, point.z))
			var radius := Vector2(size.x, size.z).length() * 0.5
			for site: Dictionary in field.sites_near(point, radius + ATMOSPHERE.mist_court_clearance):
				clear_courts = clear_courts and field.court_distance(point.x, point.z, site) >= radius + ATMOSPHERE.mist_court_clearance - 0.0001
			if plan.river:
				legal = legal and size == ATMOSPHERE.mist_river_size
				continue
			ground_count += 1
			legal = legal and (size == ATMOSPHERE.mist_near_size or size == ATMOSPHERE.mist_far_size)
			var sample := field.surface(point.x, point.z)
			legal = legal and not sample.reserved and not is_finite(float(sample.water_height))
			legal = legal and float(sample.road.distance) >= float(sample.road.width) * 0.5 + ATMOSPHERE.mist_road_clearance - 0.0001
	var label := "Seed %d: " % field.world_seed
	check.call(deterministic, label + "white-mist pockets are independent of tile query order")
	check.call(legal and ground_count > 0, label + "white-mist plans have positive finite volumes and dry ground anchors clear of roads")
	check.call(inside, label + "every white-mist pocket stays within its own tile and jitter")
	check.call(clear_courts, label + "every white-mist volume keeps its bounding circle outside site courts")

static func _check_mist_clock(world: Node3D, check: Callable) -> void:
	for version: int in [WorldProfile.CURRENT_GENERATION]:
		var host := Node3D.new()
		host.process_mode = Node.PROCESS_MODE_DISABLED
		world.add_child(host)
		var generator := GeneratorStub.new()
		generator.name = "WorldGenerator"
		generator.profile = CONTRACTS.profile()
		host.add_child(generator)
		var holder := WorldEnvironment.new()
		holder.name = "WorldEnvironment"
		holder.environment = Environment.new()
		host.add_child(holder)
		var sun := DirectionalLight3D.new()
		sun.name = "DirectionalLight3D"
		host.add_child(sun)
		var clock := WorldClock.new()
		clock.name = "WorldClock"
		clock.running = false
		clock.weather_running = false
		host.add_child(clock)
		var sky_path := "res://world/terrain/overcast_v14.gdshader"
		check.call(clock.sky_material.shader == load(sky_path) and clock.sky_material.shader.code.contains("render_mode disable_fog;") == false, "v%d sky integrates native distance and volumetric fog" % version)
		check.call(is_equal_approx(clock.environment.fog_sky_affect, 1.0) and is_equal_approx(clock.environment.volumetric_fog_sky_affect, 1.0), "v%d sky receives the expected distance and volumetric fog integration" % version)
		# Inject only this clock's quality view; preserve the real autoload's preferences.
		var quality := FogSettingsStub.new()
		clock.game_settings = quality
		# Still air: wind thins the ground mist, which atmosphere_contracts covers.
		clock.wind.set_override(WorldWind.CALM)
		var material := ShaderMaterial.new()
		material.shader = load("res://world/terrain/white_mist.gdshader") as Shader
		check.call(material.shader != null, "v%d local mist retains its own loadable shader" % version)
		for volumetric: bool in [false, true]:
			quality.enabled = volumetric
			for conditions: Vector3 in [Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 2, 0), Vector3(0, 0, 0.25), Vector3(0.5, 1, 0.25), Vector3(0, 0, WorldWeather.FOG_LIGHT), Vector3(0, 0, WorldWeather.FOG_MEDIUM), Vector3(0, 0, WorldWeather.FOG_HEAVY)]:
				clock.weather.set_weather(conditions, true)
				clock.set_time(1, 12.0)
				# Fixed observable tier values, independent of the atmosphere implementation.
				var densities := {Vector3.ZERO: [0.14, 0.0025], Vector3(1, 0, 0): [0.0, 0.0], Vector3(0, 2, 0): [0.14, 0.0035], Vector3(0, 0, 0.25): [0.07, 0.00125], Vector3(0.5, 1, 0.25): [0.035, 0.00075], Vector3(0, 0, 0.5): [0.0, 0.0], Vector3(0, 0, 1): [0.0, 0.0], Vector3(0, 0, 2): [0.0, 0.0]}
				var expected_density: float = densities[conditions][0]
				var expected_global: float = densities[conditions][1]
				var expected_white := 1.0
				check.call(is_equal_approx(float(ATMOSPHERE.mist(conditions).white_strength), expected_white), "permanent white mist persists through clear skies, rain and every weather fog tier at %s" % conditions)
				var horizon: Color = clock.sky_material.get_shader_parameter("horizon_color")
				check.call(clock.environment.fog_light_color.is_equal_approx(horizon), "fog and sky share the terminal color so distant objects cannot reappear as pale cutouts")
				check.call(clock.environment.volumetric_fog_enabled == (volumetric and expected_global > 0.0), "zero-density weather skips volumetric scattering and low mist restores it without changing distance fog quality")
				clock.register_fog(material)
				var registered := float(material.get_shader_parameter("density"))
				clock.apply_time()
				check.call(is_equal_approx(registered, expected_density) and is_equal_approx(float(material.get_shader_parameter("density")), expected_density), "v%d local mist registration and updates agree at weather %s / volumetric %s" % [version, conditions, volumetric])
				clock.unregister_fog(material)
				var endpoints := {0.0: [24.0, 230.0, 69.0], 0.25: [16.0, 190.0, 57.0], 0.5: [8.0, 150.0, 45.0], 1.0: [8.0, 110.0, 33.0], 2.0: [8.0, 38.0, 11.4]}
				var begin: float = endpoints[conditions.z][0]
				if conditions == Vector3(1, 0, 0): begin = 64.0
				if conditions == Vector3(0.5, 1, 0.25): begin = 26.0
				var end: float = endpoints[conditions.z][1]
				# Lit mist takes over the near and middle distance as weather fog sets in.
				var lit := clampf(conditions.z / WorldWeather.FOG_LIGHT, 0.0, 1.0) if volumetric else 0.0
				var curve := lerpf(1.0, ATMOSPHERE.lit_mist_distance_curve, lit)
				check.call(is_equal_approx(clock.environment.volumetric_fog_length, lerpf(endpoints[conditions.z][2], ATMOSPHERE.lit_mist_length(end), lit)), "scattering integrates before opaque distance haze at weather %s / volumetric %s" % [conditions, volumetric])
				check.call(is_equal_approx(clock.environment.fog_depth_begin, begin) and is_equal_approx(clock.environment.fog_depth_end, end), "v%d depth mist keeps expected endpoints at weather %s / volumetric %s" % [version, conditions, volumetric])
				check.call(is_equal_approx(clock.environment.fog_depth_curve, curve), "v%d distance haze retains its expected curve at every quality/weather setting" % version)
				check.call(is_equal_approx(clock.environment.volumetric_fog_density, expected_global), "v%d global volumetric fog follows its weather contract" % version)
			_check_mist_transition(clock, material, volumetric, check)
			_check_weather_appearance(clock, check)
			clock.keep_volumetric_fog_active = true
			clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_HEAVY), true)
			clock.register_fog(material)
			clock.apply_time()
			check.call(clock.environment.volumetric_fog_enabled == volumetric
				and is_zero_approx(clock.environment.volumetric_fog_density)
				and is_zero_approx(float(material.get_shader_parameter("density"))),
				"Animated capture keeps the fog pass active at zero density when fog quality is on")
			clock.unregister_fog(material)
			clock.keep_volumetric_fog_active = false
		clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_HEAVY), true)
		clock.set_time(1, 12.0)
		var noon := clock.environment.fog_light_color
		clock.set_time(1, 0.0)
		var night := clock.environment.fog_light_color
		var mist_day := clock.atmosphere.heavy_mist_color
		var mist_night := clock.atmosphere.night_mist_color
		check.call(noon.is_equal_approx(mist_day) and night.is_equal_approx(mist_night) and night.get_luminance() < noon.get_luminance() * 0.1, "gray-white daylight haze darkens with the native night lighting (noon %s, night %s)" % [noon.to_html(false), night.to_html(false)])
		host.process_mode = Node.PROCESS_MODE_INHERIT
		_check_thunder(clock, check)
		host.free()

static func _check_thunder(clock: WorldClock, check: Callable) -> void:
	var thunder := clock.thunder
	clock.weather.set_weather(Vector3(0, 1, 0), true)
	clock.apply_time(WeatherThunder.LULL.y)
	check.call(thunder.flash == 0.0 and not thunder.rolling() and not thunder.bolt.visible and not thunder.light.visible, "Light rain stays quiet")
	clock.weather.set_weather(Vector3(0, 2, 0), true)
	clock.apply_time()
	var baseline := clock.environment.fog_light_color
	var ambient := clock.environment.ambient_light_energy
	var segment := clock.weather.capture()
	clock.apply_time(0.01)
	var bearing := 1.0
	thunder.replay(bearing, 0.0)
	clock.apply_time(thunder.next_strike)
	check.call(clock.environment.fog_light_color.get_luminance() > baseline.get_luminance()
		and clock.environment.ambient_light_energy > ambient and thunder.bolt.visible and not thunder.rolling(),
		"A heavy rain strike lights the horizon and ground before the sound arrives")
	var shine := -thunder.light.global_basis.z
	check.call(thunder.light.visible and thunder.light.shadow_enabled and shine.y < 0.0
		and Vector2(shine.x, shine.z).normalized().is_equal_approx(-Vector2(sin(bearing), cos(bearing))),
		"A close strike casts shadows away from its side of the sky")
	clock.apply_time(WeatherThunder.FLASH_DURATION)
	check.call(clock.environment.fog_light_color.is_equal_approx(baseline)
		and is_equal_approx(clock.environment.ambient_light_energy, ambient)
		and not thunder.bolt.visible and not thunder.light.visible,
		"Natural lighting returns after the flash")
	thunder.replay(bearing, 1.0)
	clock.apply_time(thunder.next_strike)
	check.call(thunder.bolt.visible and not thunder.light.visible, "A far strike only lights the clouds")
	clock.apply_time(WeatherThunder.FLASH_DURATION)
	check.call(clock.weather.capture() == segment, "Thunder leaves the weather segment and RNG intact")
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.apply_time(WeatherThunder.SOUND_DELAY.y)
	check.call(thunder.rolling() and is_inf(thunder.next_strike),
		"The delayed roll arrives even if the storm has passed")
	_check_storm_rhythm(check)

## Natural strikes over a long storm, on instances outside the clock.
static func _check_storm_rhythm(check: Callable) -> void:
	var records: Array[Array] = []
	var near := 0
	var far := 0
	var lulls := 0
	var gaps := 0
	var peaks_ok := true
	for run in range(2):
		var thunder := WeatherThunder.new()
		thunder.initialize(42)
		var record := []
		for i in range(400):
			thunder._strike_next()
			var strike: Vector3 = thunder._travelling.pop_back()
			record.append([strike, thunder.next_strike, thunder.light.basis])
			var starts := thunder._strokes.map(func(stroke: Vector3) -> float: return stroke.x + stroke.y)
			peaks_ok = peaks_ok and thunder._strokes.size() <= 3 and starts.max() <= WeatherThunder.FLASH_DURATION
			if run > 0: continue
			if strike.z <= WeatherThunder.NEAR: near += 1
			elif strike.z > LightningBolt.VISIBLE_DISTANCE: far += 1
			if thunder.next_strike >= WeatherThunder.LULL.x: lulls += 1
			elif thunder.next_strike <= WeatherThunder.BURST_GAP.y: gaps += 1
		records.append(record)
		thunder.free()
	check.call(records[0] == records[1], "The same seed repeats the same storm")
	check.call(near > 0 and near < far, "Close strikes happen but stay rarer than far ones (%d near, %d far)" % [near, far])
	check.call(lulls > 0 and gaps > lulls and lulls + gaps == 400, "Strikes come in bursts with lulls between (%d gaps, %d lulls)" % [gaps, lulls])
	check.call(peaks_ok, "A flash blinks at most three times and ends within its duration")

static func _check_weather_appearance(clock: WorldClock, check: Callable) -> void:
	var look := clock.atmosphere
	var hazy_sun := look.overcast_sun_energy * (1.0 - WorldWeather.FOG_LIGHT / WorldWeather.FOG_HEAVY * look.fog_sun_dimming)
	check.call(look.clear_sun_energy > look.overcast_sun_energy and look.overcast_sun_energy > hazy_sun and look.clear_ambient_energy < look.clear_sun_energy and look.overcast_ambient_energy < look.overcast_sun_energy, "daylight keeps the sun above the shade fill and weakens it from clear to overcast to fog")
	for fixture: Array in [[Vector3(1, 0, 0), look.clear_day_color, look.clear_sun_energy], [Vector3.ZERO, look.overcast_day_color, look.overcast_sun_energy], [Vector3(0, 0, WorldWeather.FOG_LIGHT), look.day_mist_color, hazy_sun]]:
		clock.weather.set_weather(fixture[0], true)
		clock.set_time(1, 12.0)
		check.call(clock.environment.fog_light_color.is_equal_approx(fixture[1]) and is_equal_approx(clock.sun.light_energy, fixture[2]), "sunny, overcast and light fog have distinct daytime terminal tones and sun strengths at %s" % fixture[0])
		var saved := clock.weather.capture()
		clock.set_deviation_fog(WorldWeather.FOG_LIGHT)
		check.call(clock.environment.fog_light_color.is_equal_approx(look.day_mist_color) and is_equal_approx(clock.environment.fog_depth_end, 150.0) and clock.weather.capture() == saved, "deviation light fog uses the same white haze and cap without changing natural weather or RNG")
		clock.set_deviation_fog(0.0)
		check.call(clock.environment.fog_light_color.is_equal_approx(fixture[1]) and is_equal_approx(clock.sun.light_energy, fixture[2]) and clock.weather.capture() == saved, "clearing deviation restores the natural weather's terminal tone and sun strength")
	clock.weather.set_weather(Vector3(1, 0, 0), true)
	clock.weather.set_weather(Vector3.ZERO)
	clock.weather.advance(WorldWeather.TRANSITION * 0.5)
	var saved := clock.weather.capture()
	clock.apply_time()
	check.call(is_equal_approx(clock.environment.fog_depth_begin, 44.0) and is_equal_approx(clock.environment.fog_depth_end, 230.0) and clock.environment.fog_light_color.is_equal_approx(look.overcast_day_color.lerp(look.clear_day_color, 0.5)) and is_equal_approx(clock.sun.light_energy, lerpf(look.overcast_sun_energy, look.clear_sun_energy, 0.5)) and clock.weather.capture() == saved, "a natural clear-to-overcast midpoint blends onset, terminal tone and sun energy without a render-time RNG draw")

static func _check_mist_transition(clock: WorldClock, material: ShaderMaterial, _volumetric: bool, check: Callable) -> void:
	for fixture: Array in [[0.625, 140.0], [0.75, 130.0], [1.5, 74.0]]:
		var profile := ATMOSPHERE.mist(Vector3(0, 0, fixture[0]))
		check.call(is_equal_approx(float(profile.depth_end), fixture[1]) and is_equal_approx(float(profile.white_strength), 1.0) and is_zero_approx(float(profile.global_density)) and is_zero_approx(float(profile.local_density)), "distance haze strengthens while scattering volumes remain absent above light fog at strength %.3f" % fixture[0])
	clock.set_deviation_fog(0.0)
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_LIGHT))
	clock.weather.advance(WorldWeather.TRANSITION * 0.5)
	clock.apply_time()
	clock.register_fog(material)
	var midpoint_end := 190.0
	check.call(clock.weather.sample().is_equal_approx(Vector3(0, 0, 0.25)) and clock.weather.target.z == WorldWeather.FOG_LIGHT, "natural fog transition retains its source/target and produces the halfway sample")
	check.call(clock.environment.fog_light_color.is_equal_approx(clock.atmosphere.overcast_day_color.lerp(clock.atmosphere.day_mist_color, 0.5)), "natural light-fog midpoint blends the overcast and white terminal tones")
	check.call(is_equal_approx(clock.environment.fog_depth_end, midpoint_end) and is_equal_approx(clock.environment.volumetric_fog_density, 0.00125) and is_equal_approx(float(material.get_shader_parameter("density")), 0.07), "global and newly registered local mist use the interpolated weather sample")
	var saved := clock.weather.capture()
	var restored := WorldWeather.new()
	check.call(restored.restore(saved) and restored.capture() == saved and restored.sample() == clock.weather.sample(), "weather round trip preserves transition source, target, progress, duration and RNG state")
	clock.weather = restored
	clock.apply_time()
	check.call(is_equal_approx(clock.environment.fog_depth_end, midpoint_end) and is_equal_approx(float(material.get_shader_parameter("density")), 0.07), "restored weather reproduces the same global and local mist")
	clock.set_deviation_fog(WorldWeather.FOG_MEDIUM)
	check.call(clock.effective_visual_weather().z == WorldWeather.FOG_MEDIUM and is_equal_approx(clock.environment.fog_depth_end, 110.0) and is_zero_approx(clock.environment.volumetric_fog_density) and is_zero_approx(float(material.get_shader_parameter("density"))), "deviation fog strengthens distance haze and suppresses scattering volumes at medium fog")
	check.call(clock.weather.capture() == saved, "visual deviation fog preserves natural weather transition and RNG")
	clock.set_deviation_fog(0.0)
	check.call(is_equal_approx(clock.environment.fog_depth_end, midpoint_end) and is_equal_approx(float(material.get_shader_parameter("density")), 0.07), "clearing deviation fog resumes the unchanged natural weather blend")
	clock.unregister_fog(material)

static func _check_forest_culling(world: Node3D, check: Callable) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(8, 20, 6)
	# Two widely separated, scaled and rotated instances exercise the whole
	# cell's nearest geometry rather than a single plant's origin or mesh size.
	var poses: Array = [Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3(1.5, 1, 0.8)), Vector3(1, 0, 1)), Transform3D(Basis(Vector3.UP, -0.4).scaled(Vector3(0.9, 1.8, 1.2)), Vector3(47, 8, 47))]
	var bounds: AABB = poses[0] * mesh.get_aabb()
	for index in range(1, poses.size()): bounds = bounds.merge(poses[index] * mesh.get_aabb())
	var radius := bounds.size.length() * 0.5
	for version: int in [WorldProfile.CURRENT_GENERATION]:
		var chunk := ChunkGenerator.new()
		chunk.field = WorldField.new(42, CONTRACTS.profile())
		world.add_child(chunk)
		for title: String in ["ForestBrush0", "ForestTree0"]:
			var instances := ForestScenery.batch(chunk, title, mesh, poses)
			var node: MultiMeshInstance3D = instances[poses[0].origin].node
			var base_end := 160.0 if title.begins_with("ForestBrush") else 340.0
			check.call(instances.size() == 2 and instances[poses[1].origin].node == node and is_equal_approx(node.visibility_range_end_margin, 16.0), "v%d %s fixture shares one bounded cell with 16m hysteresis" % [version, title])
			check.call(node.multimesh.custom_aabb.size.is_equal_approx(bounds.size), "%s explicit batch AABB contains every scaled and rotated source mesh, including headless" % title)
			check.call(node.visibility_range_end >= base_end and node.visibility_range_end - node.visibility_range_end_margin - radius >= 238.0 - 0.0001, "%s nearest geometry stays beyond 230m terminal fog and 8m buffer through both culling directions" % title)
			if DisplayServer.get_name() != "headless":
				check.call(node.multimesh.get_aabb().size.is_equal_approx(bounds.size), "%s renderer uses the complete explicit batch bounds" % title)
		chunk.free()

static func _check_streaming_mist_clock(world: Node3D, check: Callable) -> void:
	var tree := world.get_tree()
	var previous_paused := tree.paused
	var previous := world.get_viewport().get_camera_3d()
	for version: int in [WorldProfile.CURRENT_GENERATION]:
		var host := Node3D.new()
		host.position = Vector3(50, 30, -100)
		host.process_mode = Node.PROCESS_MODE_DISABLED
		world.add_child(host)
		var generator := SceneryGeneratorStub.new()
		generator.name = "WorldGenerator"
		generator.profile = CONTRACTS.profile()
		host.add_child(generator)
		var holder := WorldEnvironment.new()
		holder.name = "WorldEnvironment"
		holder.environment = Environment.new()
		host.add_child(holder)
		var sun := DirectionalLight3D.new()
		sun.name = "DirectionalLight3D"
		host.add_child(sun)
		var camera := Camera3D.new()
		camera.position = Vector3(2, 4, -5)
		host.add_child(camera)
		camera.make_current()
		var clock := WorldClock.new()
		clock.running = false
		clock.weather_running = false
		host.add_child(clock)
		clock.game_settings = FogSettingsStub.new()
		clock.weather.set_weather(Vector3.ZERO, true)
		clock.set_time(1, 12.0)
		var saved := clock.weather.capture()
		check.call(generator.last_eye.is_equal_approx(camera.global_position) and is_equal_approx(clock.environment.fog_depth_end, 72.0), "streaming guard samples the actual viewport camera and hides incomplete scenery with an 8m buffer")
		camera.position += Vector3(9, 0, -12)
		generator.clearance = 40.0
		clock.apply_time()
		check.call(generator.last_eye.is_equal_approx(camera.global_position) and is_equal_approx(clock.environment.fog_depth_end, 32.0) and is_equal_approx(clock.environment.fog_depth_begin, 16.0), "camera offsets immediately tighten both fog endpoints before missing scenery is exposed")
		check.call(is_equal_approx(clock.environment.volumetric_fog_length, 9.6), "near streaming guard shortens scattering integration ahead of the opaque haze")
		generator.clearance = 400.0
		clock.apply_time()
		check.call(is_equal_approx(clock.environment.fog_depth_end, 32.0), "a zero-delta weather or settings refresh cannot reveal a completed tile abruptly")
		clock.apply_time(0.5)
		check.call(is_equal_approx(clock.environment.fog_depth_end, 42.0), "completed scenery opens at only 20m per real second")
		clock.advance(0.5)
		check.call(is_equal_approx(clock.environment.fog_depth_end, 52.0) and clock.weather.capture() == saved, "clock advancement passes real frame time to scenery recovery without changing paused natural weather or RNG")
		check.call(is_equal_approx(clock.environment.volumetric_fog_length, 15.6), "scattering integration follows gradual distance fog recovery")
		clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_HEAVY), true)
		clock.apply_time(50.0)
		check.call(is_equal_approx(clock.environment.fog_depth_end, 38.0), "completed coverage never weakens the heavy weather fog cap")
		clock.weather.set_weather(Vector3(1, 0, 0), true)
		clock.apply_time()
		check.call(is_equal_approx(clock.environment.fog_depth_end, 230.0), "fully recovered clear skies retain the permanent 230m fog cap")
		generator.clearance = 40.0
		clock.apply_time()
		check.call(is_equal_approx(clock.environment.fog_depth_end, 32.0) and is_equal_approx(clock.environment.fog_depth_begin, 16.0), "the later sunny onset tightens to half the terminal distance as soon as completed coverage contracts")
		generator.clearance = 6.0
		clock.apply_time()
		check.call(is_equal_approx(clock.environment.fog_depth_end, 1.0) and is_equal_approx(clock.environment.fog_depth_begin, 0.5), "an uncovered eye clamps the guard to a positive, ordered near fog interval")
		check.call(is_equal_approx(clock.environment.volumetric_fog_length, 0.3), "minimum streaming clearance retains a positive scattering integration length")
		var frozen_clock := clock.capture()
		var frozen_weather := clock.weather.capture()
		generator.clearance = 400.0
		clock._process(0.5)
		check.call(is_equal_approx(clock.environment.fog_depth_end, 11.0) and clock.capture() == frozen_clock and clock.weather.capture() == frozen_weather, "frozen simulation still reveals completed scenery at 20m per real second without advancing time or weather")
		generator.clearance = 6.0
		clock._process(0.5)
		check.call(is_equal_approx(clock.environment.fog_depth_end, 1.0), "frozen simulation immediately conceals newly incomplete scenery")
		generator.clearance = 400.0
		var samples := generator.samples
		tree.paused = false
		for frame in range(2): await tree.process_frame
		check.call(generator.samples == samples and is_equal_approx(clock.environment.fog_depth_end, 1.0), "disabled checkpoint staging does not sample coverage or reveal scenery")
		host.process_mode = Node.PROCESS_MODE_INHERIT
		for frame in range(2): await tree.process_frame
		check.call(generator.samples > samples and clock.environment.fog_depth_end > 1.0 and clock.capture() == frozen_clock and clock.weather.capture() == frozen_weather and not clock.running and not clock.weather_running, "actual process frames recover visibility while opening time and weather remain frozen")
		tree.paused = true
		samples = generator.samples
		var paused_depth := clock.environment.fog_depth_end
		for frame in range(2): await tree.process_frame
		check.call(generator.samples == samples and is_equal_approx(clock.environment.fog_depth_end, paused_depth), "scene pause stops inherited visual processing as well as simulation")
		host.process_mode = Node.PROCESS_MODE_DISABLED
		tree.paused = previous_paused
		camera.clear_current()
		host.free()
	if is_instance_valid(previous): previous.make_current()

## Lit mist changes the picture inside the haze, never where the haze ends.
static func _check_lit_mist(world: Node3D, check: Callable) -> void:
	var previous := world.get_viewport().get_camera_3d()
	var host := Node3D.new()
	host.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(host)
	var holder := WorldEnvironment.new()
	holder.name = "WorldEnvironment"
	holder.environment = Environment.new()
	host.add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.name = "DirectionalLight3D"
	host.add_child(sun)
	var camera := Camera3D.new()
	host.add_child(camera)
	camera.make_current()
	var clock := WorldClock.new()
	clock.running = false
	clock.weather_running = false
	host.add_child(clock)
	var quality := FogSettingsStub.new()
	clock.game_settings = quality
	var mist := clock.get_node("WeatherMist") as WeatherMist
	for fov: float in [60.0, 75.0, 100.0]:
		for aspect: float in [16.0 / 9.0, 21.0 / 9.0]:
			var corner := WorldAtmosphereProfile.view_corner(fov, aspect)
			check.call(ATMOSPHERE.lit_mist_length(38.0, corner) * corner < 38.0, "Lit mist ends inside the opaque haze at the corners of a %d degree view" % roundi(fov))
	for level: float in [WorldWeather.FOG_LIGHT, WorldWeather.FOG_MEDIUM, WorldWeather.FOG_HEAVY]:
		clock.weather.set_weather(Vector3(0, 0, level), true)
		quality.enabled = false
		clock.set_time(1, 12.0)
		var plain := Vector2(clock.environment.fog_depth_begin, clock.environment.fog_depth_end)
		check.call(clock.lit_mist_density() == 0.0 and not clock.environment.volumetric_fog_enabled, "Distance fog alone draws no lit mist at fog %.1f" % level)
		quality.enabled = true
		clock.apply_time()
		check.call(clock.lit_mist_density() > 0.0 and mist.volume.visible and clock.environment.volumetric_fog_enabled, "Weather fog %.1f has a body that light falls into" % level)
		check.call(plain.is_equal_approx(Vector2(clock.environment.fog_depth_begin, clock.environment.fog_depth_end)), "Lit mist leaves the haze where gameplay reads it at fog %.1f" % level)
		var day: Vector3 = mist.material.get_shader_parameter("glow")
		clock.set_time(1, 0.0)
		var night: Vector3 = mist.material.get_shader_parameter("glow")
		check.call(day.length() > 0.0 and night.length() < day.length() * 0.01, "Lit mist does not glow by itself at night at fog %.1f" % level)
	# Heavy fog lights the ground from all sides, or it reads as a black floor against a white wall.
	var ambient := []
	for level: float in [WorldWeather.FOG_NONE, WorldWeather.FOG_MEDIUM, WorldWeather.FOG_HEAVY]:
		clock.weather.set_weather(Vector3(0, 0, level), true)
		clock.set_time(1, 12.0)
		ambient.append(clock.environment.ambient_light_energy)
	clock.set_time(1, 0.0)
	check.call(is_equal_approx(ambient[0], ambient[1]) and ambient[2] > ambient[1] and is_zero_approx(clock.environment.ambient_light_energy), "Only heavy fog by day adds light from all sides")
	_check_cabin_mist(host, clock, mist, check)
	_check_cabin_dust(host, clock, check)
	clock.weather.set_weather(Vector3(1, 0, 0), true)
	clock.apply_time()
	check.call(clock.lit_mist_density() == 0.0 and not mist.volume.visible, "Clear air away from a station holds no lit mist")
	camera.clear_current()
	host.free()
	if is_instance_valid(previous): previous.make_current()

static func _check_forest_detail(world: Node3D, check: Callable) -> void:
	var kinds := {}
	for biome in BiomeCatalog.biomes():
		for kind in BiomeCatalog.meshes(biome): kinds[kind] = true
	for kind: int in kinds:
		var full := ForestMeshes.tree(kind)
		var reduced := ForestMeshes.tree(kind, true)
		var health := BiomeCatalog.kind_health(kind)
		if health not in [TreeSpecies.Health.LIVING, TreeSpecies.Health.DYING]:
			check.call(reduced == ForestMeshes.tree(kind, true) and full.get_surface_count() == 1 and reduced.get_surface_count() == 1,
				"Leafless tree %d keeps one bark surface at both distances" % kind)
			check.call(full.get_faces().size() > reduced.get_faces().size(), "Leafless tree %d adds twigs only to its close mesh" % kind)
			check.call(reduced.get_aabb().grow(0.05).encloses(full.get_aabb()) or full.get_aabb().grow(0.05).encloses(reduced.get_aabb()),
				"Leafless tree %d keeps its silhouette across detail levels" % kind)
			continue
		check.call(reduced == ForestMeshes.tree(kind, true) and reduced.get_faces().size() < full.get_faces().size(),
			"Leafy tree %d has a smaller cached distant mesh" % kind)
		check.call(reduced.surface_get_material(1) == full.surface_get_material(1)
			and TreeFall._is_foliage(reduced.surface_get_material(1)), "Both levels share cutout foliage for kind %d" % kind)
	var shrub := FloraMeshes.ground(FloraMeshes.WOODY_SHRUB)
	var distant := FloraMeshes.ground(FloraMeshes.WOODY_SHRUB, true)
	check.call(shrub.get_surface_count() == 1 and distant.get_faces().size() < shrub.get_faces().size(),
		"Brush retains a single surface and reduces leaf detail at range")
	var body := ForestTrunks.new()
	world.add_child(body)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = shrub
	batch.instance_count = 1
	var center := Vector3(205, 7, -215)
	body.track_detail(batch, center, distant)
	var edge := center + Vector3.RIGHT * ForestTrunks.DETAIL_DISTANCE
	var step := Vector3.RIGHT * (ForestTrunks.DETAIL_MARGIN + 2.0)
	body.update_detail(center)
	body.update_detail(edge)
	check.call(batch.mesh == shrub, "Approaching the threshold from inside keeps full foliage")
	body.update_detail(edge + step)
	check.call(batch.mesh == distant, "Leaving the outer margin switches to reduced foliage")
	body.update_detail(edge)
	check.call(batch.mesh == distant, "Returning to the same threshold keeps the distant mesh")
	body.update_detail(edge - step)
	check.call(batch.mesh == shrub, "Crossing the inner margin restores full foliage")
	body.free()

class RoofStub extends Node3D:
	var working := true
	func can_operate() -> bool: return working

## Blown sand stays out of the whole cabin, including under an open roof hatch.
static func _check_cabin_dust(host: Node3D, clock: WorldClock, check: Callable) -> void:
	var roof := RoofStub.new()
	for side: float in [-1.5, 1.5]:
		var piece := CollisionShape3D.new()
		piece.shape = BoxShape3D.new()
		piece.shape.size = Vector3(1.0, 0.2, 4.0)
		piece.position.x = side
		roof.add_child(piece)
	var air := Node3D.new()
	air.set_script(load("res://rv/cabin_air.gd"))
	roof.add_child(air)
	roof.transform = Transform3D(Basis.from_euler(Vector3(0.1, 0.9, -0.05)), Vector3(30.0, 5.0, -12.0))
	host.add_child(roof)
	var dust := clock.get_node("WeatherDust") as WeatherDust
	dust._keep_out_of_cabins()
	var kept_out := true
	for material in dust.materials:
		var half: Vector3 = material.get_shader_parameter("cabin_half")[0]
		var rows := ["cabin_x", "cabin_y", "cabin_z"].map(func(row: String) -> Vector4: return material.get_shader_parameter(row)[0])
		var inside := func(local: Vector3) -> bool:
			var world := roof.global_transform * local
			var point := Vector4(world.x, world.y, world.z, 1.0)
			return absf(rows[0].dot(point)) <= half.x and absf(rows[1].dot(point)) <= half.y and absf(rows[2].dot(point)) <= half.z
		kept_out = kept_out and material.get_shader_parameter("cabin_count") == 1 and inside.call(Vector3(0, -1, 0)) and inside.call(Vector3(1.9, -2.5, 1.9))
		kept_out = kept_out and not inside.call(Vector3(2.2, -1, 0)) and not inside.call(Vector3(0, 1, 0))
	check.call(kept_out and not air.shelters(Vector3(0, -1, 0)), "Blown sand stays out of the whole cabin, also under the open hatch")
	roof.working = false
	dust._keep_out_of_cabins()
	check.call(dust.materials.all(func(material: ShaderMaterial) -> bool: return material.get_shader_parameter("cabin_count") == 0), "A broken roof lets blown sand in")
	roof.free()

## The lit mist glows, and a CabinAir volume cannot cancel glow, so the mist shader needs every cabin box.
static func _check_cabin_mist(host: Node3D, clock: WorldClock, mist: WeatherMist, check: Callable) -> void:
	var roof := RoofStub.new()
	var solid := CollisionShape3D.new()
	solid.shape = BoxShape3D.new()
	solid.shape.size = Vector3(4.0, 0.2, 6.0)
	roof.add_child(solid)
	var air := Node3D.new()
	air.set_script(load("res://rv/cabin_air.gd"))
	roof.add_child(air)
	roof.transform = Transform3D(Basis.from_euler(Vector3(0.1, 0.9, -0.05)), Vector3(30.0, 5.0, -12.0))
	host.add_child(roof)
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_MEDIUM), true)
	clock.set_time(1, 12.0)
	var count: int = mist.material.get_shader_parameter("cabin_count")
	var half: Vector3 = mist.material.get_shader_parameter("cabin_half")[0]
	var rows := ["cabin_x", "cabin_y", "cabin_z"].map(func(row: String) -> Vector4: return mist.material.get_shader_parameter(row)[0])
	var agrees := true
	for local: Vector3 in [Vector3(0, -1, 0), Vector3(1.9, -2.5, 2.9), Vector3(-2.2, -1, 0), Vector3(0, 1, 0), Vector3(0, -1, 3.3)]:
		var world := roof.global_transform * local
		var point := Vector4(world.x, world.y, world.z, 1.0)
		var inside := absf(rows[0].dot(point)) <= half.x and absf(rows[1].dot(point)) <= half.y and absf(rows[2].dot(point)) <= half.z
		agrees = agrees and inside == air.shelters(local)
	check.call(count == 1 and agrees, "Lit mist stays out of the box under a tilted RV roof")
	roof.working = false
	clock.apply_time()
	check.call(mist.material.get_shader_parameter("cabin_count") == 0, "A broken roof lets the lit mist in")
	roof.free()
