extends RefCounted
## Atmosphere tuning and streamed visibility must not become weather state.
const DEFAULT = preload("res://world/world_atmosphere_profile.tres")
const GUARD = preload("res://world/stream_visibility_guard.gd")
const TERRAIN = preload("res://tests/support/terrain_contracts.gd")
const WIND = preload("res://tests/support/wind_contracts.gd")

static func run(world: Node3D, check: Callable) -> void:
	_check_profile(check)
	_check_guard(check)
	_check_weather(check)
	WIND.run(check)
	_check_weather_presentation(world, check)
	_check_owners(world, check)
	_check_dust_haze(world, check)
	_check_relay_haze(world, check)
	_check_mist_wind(world, check)

static func _check_profile(check: Callable) -> void:
	var custom := DEFAULT.duplicate() as WorldAtmosphereProfile
	custom.landscape_begin = 40.0
	custom.clear_begin = 80.0
	custom.landscape_end = 300.0
	custom.weather_begin = 10.0
	custom.light_end = 250.0
	custom.medium_end = 120.0
	custom.heavy_end = 50.0
	custom.distance_curve = 1.5
	custom.white_strength = 0.7
	custom.global_density = 0.004
	custom.rain_density = 0.001
	custom.local_density = 0.2
	var clear := custom.mist(Vector3.ZERO)
	var rain := custom.mist(Vector3(0, 2, 0.25))
	check.call(is_equal_approx(clear.depth_begin, 40.0) and is_equal_approx(clear.depth_end, 300.0) and is_equal_approx(clear.depth_curve, 1.5) and is_equal_approx(clear.white_strength, 0.7), "Atmosphere resource controls landscape interval, curve and white strength")
	check.call(is_equal_approx(custom.mist(Vector3(1, 0, 0)).depth_begin, 80.0) and is_equal_approx(custom.mist(Vector3(0.5, 0, 0.25)).depth_begin, 35.0), "Sunny onset is separately tunable and blends continuously into weather haze")
	check.call(is_equal_approx(rain.depth_begin, 25.0) and is_equal_approx(rain.depth_end, 275.0) and is_equal_approx(rain.global_density, 0.003) and is_equal_approx(rain.local_density, 0.1), "Atmosphere resource preserves weather interpolation while tuning rain and local scattering")
	check.call(is_equal_approx(custom.mist(Vector3(0, 0, 1)).depth_end, 120.0) and is_equal_approx(custom.mist(Vector3(0, 0, 2)).depth_end, 50.0), "Atmosphere resource controls medium and heavy weather endpoints")
	custom.light_end = 500.0
	check.call(is_equal_approx(custom.mist(Vector3(0, 0, 0.5)).depth_end, 300.0), "Weather tuning cannot expose scenery beyond the landscape terminal cap")
	custom.volume_max_length = 80.0
	custom.volume_end_ratio = 0.4
	check.call(is_equal_approx(custom.volume_length(150.0), 60.0) and is_equal_approx(custom.volume_length(300.0), 80.0) and is_equal_approx(custom.volume_length(0.0), 0.1), "Atmosphere resource controls scattering integration with a positive minimum and maximum")
	check.call(DEFAULT.day_color(Vector3.ZERO).is_equal_approx(DEFAULT.overcast_day_color) and DEFAULT.day_color(Vector3(1, 0, 0)).is_equal_approx(DEFAULT.clear_day_color) and DEFAULT.day_color(Vector3(0, 0, WorldWeather.FOG_LIGHT)).is_equal_approx(DEFAULT.day_mist_color)
		and not DEFAULT.overcast_day_color.is_equal_approx(DEFAULT.clear_day_color) and not DEFAULT.overcast_day_color.is_equal_approx(DEFAULT.day_mist_color) and not DEFAULT.clear_day_color.is_equal_approx(DEFAULT.day_mist_color), "Overcast, sunny and light-fog daytime terminal colors remain distinct")
	custom.overcast_day_color = Color("405060")
	custom.clear_day_color = Color("c0a080")
	custom.day_mist_color = Color("e0e8e0")
	custom.heavy_mist_color = Color("a0a8a0")
	var halfway_color := Color("405060").lerp(Color("c0a080"), 0.5).lerp(Color("e0e8e0"), 0.5)
	check.call(custom.day_color(Vector3(0.5, 2, 0.25)).is_equal_approx(halfway_color) and custom.day_color(Vector3(1, 0, 1)).is_equal_approx(Color("e0e8e0")) and custom.day_color(Vector3(1, 0, 2)).is_equal_approx(Color("a0a8a0")), "Authored day colors blend clear and fog transitions without changing with rainfall")
	var bounded := true
	for clear_weight: float in [0.0, 0.5, 1.0]:
		var previous_end := INF
		for fog: float in [0.0, 0.25, 0.5, 0.625, 0.75, 1.0, 1.5, 2.0]:
			var sample := DEFAULT.mist(Vector3(clear_weight, 0, fog))
			bounded = bounded and sample.depth_begin >= 0.0 and sample.depth_begin < sample.depth_end and sample.depth_end <= 230.0 and sample.depth_end <= previous_end
			previous_end = sample.depth_end
	check.call(bounded, "Sunny, overcast and interpolated fog profiles retain ordered intervals and only shorten the permanent terminal cap")
	for strength: float in [0.5, 1.0, 2.0]:
		var before := DEFAULT.mist(Vector3(0, 0, strength - 0.00001))
		var after := DEFAULT.mist(Vector3(0, 0, strength + 0.00001))
		var before_color: Color = DEFAULT.day_color(Vector3(0, 0, strength - 0.00001))
		var after_color: Color = DEFAULT.day_color(Vector3(0, 0, strength + 0.00001))
		check.call(absf(before.depth_begin - after.depth_begin) < 0.01 and absf(before.depth_end - after.depth_end) < 0.01 and before_color.is_equal_approx(after_color), "Fog onset, terminal distance and day color remain continuous across tier %.1f" % strength)
	for fixture: Array in [[Vector3(1, 2, 0), 0.25, Vector3(0.5, 2, 0.25)], [Vector3(1, 0, 0), 1.0, Vector3(0, 0, 1)], [Vector3(0, 1, 2), 0.5, Vector3(0, 1, 2)]]:
		check.call(WorldAtmosphereProfile.visual_conditions(fixture[0], fixture[1]).is_equal_approx(fixture[2]), "Visual deviation blends clear skies and fog without weakening stronger natural weather")
	check.call(is_equal_approx(DEFAULT.landscape_end, 230.0) and is_equal_approx(DEFAULT.local_density, 0.14), "Duplicated atmosphere tuning leaves the shared default resource unchanged")

static func _check_guard(check: Callable) -> void:
	var custom := DEFAULT.duplicate() as WorldAtmosphereProfile
	custom.landscape_end = 420.0
	custom.stream_margin = 12.0
	custom.stream_reveal_speed = 7.0
	var guard := GUARD.new()
	check.call(is_inf(guard.limit) and is_equal_approx(guard.update(INF, 0.0, custom), 420.0), "Fresh visibility guard adopts the owning profile cap without a hidden 230m ceiling")
	check.call(is_equal_approx(guard.update(100.0, NAN, custom), 88.0), "Visibility guard closes immediately even when frame delta is invalid")
	for invalid: float in [0.0, -1.0, INF, NAN]:
		check.call(is_equal_approx(guard.update(INF, invalid, custom), 88.0), "Visibility guard never reveals coverage with zero, negative or nonfinite real delta")
	check.call(is_equal_approx(guard.update(INF, 0.5, custom), 91.5) and is_equal_approx(guard.update(INF, 100.0, custom), 420.0), "Missing camera or coverage opens gradually at the profile's real-time speed and stops at its cap")
	check.call(is_equal_approx(guard.update(NAN, 1.0, custom), 1.0), "Invalid coverage fails closed to positive minimum visibility")
	check.call(is_equal_approx(guard.update(-INF, 1.0, custom), 1.0) and is_equal_approx(guard.update(0.0, 1.0, custom), 1.0), "Negative or uncovered clearance cannot invert the fog interval")
	check.call(is_equal_approx(guard.update(80.0, 2.0, custom), 15.0) and is_equal_approx(guard.update(20.0, 0.0, custom), 8.0), "Visibility guard recovers in real seconds and tightens again without waiting for a frame")
	custom.landscape_end = 5.0
	check.call(is_equal_approx(guard.update(INF, 0.0, custom), 5.0), "Reducing a live profile cap closes the visibility guard immediately")
	var one_step := GUARD.new()
	var split_steps := GUARD.new()
	one_step.update(12.0, 0.0, DEFAULT)
	split_steps.update(12.0, 0.0, DEFAULT)
	for _index in range(10): split_steps.update(INF, 0.1, DEFAULT)
	check.call(is_equal_approx(one_step.update(INF, 1.0, DEFAULT), split_steps.limit), "Splitting real frame time preserves the visibility recovery rate")

static func _check_weather(check: Callable) -> void:
	# Independent RNG oracle pins draw order, duration and natural weather tiers.
	# Rendering/profile sampling may be repeated between transitions freely.
	for seed_value: int in [42, 314159]:
		var weather := WorldWeather.new()
		weather.initialize(seed_value)
		# Wind listens to every segment change; the oracle below proves it never draws.
		var wind := WorldWind.new()
		wind.initialize(weather, seed_value)
		var oracle := RandomNumberGenerator.new()
		oracle.seed = seed_value ^ 0x57454154484552
		var duration := oracle.randf_range(8640.0, 17280.0)
		check.call(weather.capture() == {"source": Vector3.ZERO, "target": Vector3.ZERO, "transition_elapsed": 720.0, "remaining": duration, "rng_state": oracle.state}, "Weather capture keeps the exact five-field format, initialization duration and isolated RNG seed")
		for _cycle in range(8):
			var saved := weather.capture()
			for sample_index in range(4):
				var conditions := WorldAtmosphereProfile.visual_conditions(weather.sample(), sample_index * 0.25)
				DEFAULT.mist(conditions)
				DEFAULT.day_color(conditions)
				wind.velocity(sample_index * 97.0, 0.5)
				wind.dust_at(sample_index * 97.0, BiomeMap.BiomeBlend.single(sample_index))
				wind.description()
			check.call(weather.capture() == saved, "Atmosphere, weather and wind sampling do not consume natural RNG or transition time")
			# The outgoing transition completes before its duration expires.
			var previous := weather.target
			var clear_roll := oracle.randf()
			var rain_roll := oracle.randf()
			var fog_roll := oracle.randf()
			var target := Vector3(1, 0, 0) if clear_roll < 0.05 else Vector3(0, 0 if rain_roll < 0.5 else (1 if rain_roll < 0.8 else 2), 0 if fog_roll < 0.2 else (0.5 if fog_roll < 0.6 else (1 if fog_roll < 0.85 else 2)))
			duration = oracle.randf_range(8640.0, 17280.0)
			weather.advance(weather.remaining)
			check.call(weather.capture() == {"source": previous, "target": target, "transition_elapsed": 0.0, "remaining": duration, "rng_state": oracle.state}, "Natural weather preserves exact RNG draw order, selected tiers and timing across atmosphere queries")
			var restored := WorldWeather.new()
			check.call(restored.restore(weather.capture()), "Weather capture remains directly restorable without atmosphere fields")
			weather.advance(360.0)
			restored.advance(360.0)
			check.call(weather.capture() == restored.capture() and weather.sample().is_equal_approx(previous.lerp(target, 0.5)), "Weather save/restore continues the unchanged 720-second transition exactly")

static func _owner(world: Node3D, atmosphere: WorldAtmosphereProfile) -> Node3D:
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
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	clock.atmosphere = atmosphere
	clock.running = false
	clock.weather_running = false
	host.add_child(clock)
	clock.set_time(1, 12.0)
	return host

static func _check_weather_presentation(world: Node3D, check: Callable) -> void:
	var profile := DEFAULT.duplicate() as WorldAtmosphereProfile
	# Override a representative setting for each consumer to catch hard-coded defaults.
	profile.rain_near_count += 1
	profile.rain_speed *= 1.1
	profile.cover_far_cell *= 1.1
	profile.splash_opacity *= 0.9
	profile.rain_start_db += 2.0
	profile.fog_sky_affect *= 0.9
	profile.mist_noise_scale *= 1.1
	var host := _owner(world, profile)
	var clock := host.get_node("WorldClock") as WorldClock
	var rain := clock.get_node("WeatherRain") as WeatherRain
	var dust := clock.get_node("WeatherDust") as WeatherDust
	check.call(rain.profile == profile and rain.fields.size() == 2, "Both rain fields use the clock's atmosphere resource")
	var counts := [profile.rain_near_count, profile.rain_far_count]
	var radii := [profile.rain_near_radius, profile.rain_far_radius]
	var heights := [profile.rain_near_height, profile.rain_far_height]
	for i in range(rain.fields.size()):
		var field := rain.fields[i]
		var material := field.multimesh.mesh.material as ShaderMaterial
		check.call(field.multimesh.instance_count == counts[i]
			and is_equal_approx(material.get_shader_parameter("radius"), radii[i])
			and is_equal_approx(material.get_shader_parameter("field_height"), heights[i])
			and material.get_shader_parameter("fall_speed") == profile.rain_speed
			and material.get_shader_parameter("drop_albedo") == profile.rain_albedo,
			"Rain field %d uses the resource's geometry and shading" % i)
		check.call(is_equal_approx(material.get_shader_parameter("near_cell"), profile.cover_near_cell)
			and is_equal_approx(material.get_shader_parameter("far_cell"), profile.cover_far_cell),
			"Rain field %d samples the profile's cover grid" % i)
	check.call(is_equal_approx(rain.near_cover.cell_size, profile.cover_near_cell)
		and is_equal_approx(rain.far_cover.cell_size, profile.cover_far_cell)
		and is_equal_approx(dust.materials[WeatherDust.GRIT].get_shader_parameter("cover_cell"), profile.cover_near_cell)
		and is_equal_approx(dust.materials[WeatherDust.CLOUDS].get_shader_parameter("cover_cell"), profile.cover_far_cell),
		"Rain cover and dust agree on both cache cell sizes")
	var splashes := rain.splash_instance.multimesh
	var splash := splashes.mesh.material as ShaderMaterial
	check.call(splashes.instance_count == profile.splash_count
		and splash.get_shader_parameter("ring_width") == profile.splash_ring_width
		and is_equal_approx(splash.get_shader_parameter("splash_opacity"), profile.splash_opacity),
		"Splash instances and shader read the profile")
	check.call(rain.voices.size() == profile.rain_loops.size(), "Rain has one voice per loop in the profile")
	for i in range(rain.voices.size()):
		check.call(rain.voices[i].stream == profile.rain_loops[i]
			and is_equal_approx(rain.voices[i].volume_db, profile.rain_start_db)
			and rain.voices[i].bus == &"Rain", "Rain voice %d starts with its profiled loop and gain" % i)
	check.call(is_equal_approx(clock.environment.fog_density, profile.fog_density)
		and is_equal_approx(clock.environment.fog_sky_affect, profile.fog_sky_affect)
		and is_equal_approx(clock.environment.volumetric_fog_sky_affect, profile.volume_sky_affect),
		"The outdoor Environment reads its fog settings from the profile")
	var fog := ForestFog.make_material(profile, 0.5)
	check.call(fog.get_shader_parameter("noise_scale") == profile.mist_noise_scale
		and fog.get_shader_parameter("mist_albedo") == profile.mist_albedo
		and is_equal_approx(fog.get_shader_parameter("density"), profile.local_density),
		"The ForestFog material starts with the profile's appearance and density")
	clock.register_fog(fog)
	var density: float = profile.mist(clock.effective_visual_weather()).local_density
	check.call(is_equal_approx(fog.get_shader_parameter("density"), density * (1.0 - profile.mist_tear * clock.mist_torn)),
		"The clock updates ForestFog density from the same profile")
	host.free()

## Dust shortens the view like fog but is never weather: it cannot push the
## haze out, cannot write the fog amount, and the sky horizon keeps the haze color.
static func _check_dust_haze(world: Node3D, check: Callable) -> void:
	var nearer := true
	var unchanged := true
	var mixing := true
	for conditions: Vector3 in [Vector3(1, 0, 0), Vector3.ZERO, Vector3(0, 1, WorldWeather.FOG_LIGHT), Vector3(0, 0, WorldWeather.FOG_MEDIUM), Vector3(0, 2, WorldWeather.FOG_HEAVY)]:
		var still := DEFAULT.mist(conditions)
		unchanged = unchanged and DEFAULT.mist(conditions, 0.0) == still and is_zero_approx(float(still.dust_mix)) and is_equal_approx(float(still.depth_curve), DEFAULT.distance_curve)
		var previous := still
		for step in range(1, 11):
			var sample := DEFAULT.mist(conditions, step / 10.0)
			nearer = nearer and sample.depth_end <= previous.depth_end + 0.0001 and sample.depth_begin <= previous.depth_begin + 0.0001 and sample.depth_end <= still.depth_end + 0.0001
			mixing = mixing and sample.dust_mix >= previous.dust_mix - 0.0001 and sample.dust_mix <= 1.0
			previous = sample
	check.call(nearer, "Dust only pulls the haze nearer, never past the weather or landscape end")
	check.call(unchanged, "Without dust the haze is exactly the weather haze")
	check.call(mixing, "Dust's share of the haze color grows with dust and stays within 0 to 1")
	var storm := DEFAULT.mist(Vector3.ZERO, 1.0)
	check.call(is_equal_approx(float(storm.depth_end), minf(DEFAULT.dust_end, DEFAULT.landscape_end)) and is_equal_approx(float(storm.dust_mix), 1.0), "Full dust without fog reaches the profile's dust end and color")
	check.call(is_equal_approx(float(storm.depth_curve), DEFAULT.distance_curve), "Dust keeps the weather's haze curve; the sheets block the view up close")
	check.call(storm.depth_begin >= DEFAULT.dust_begin - 0.0001 and storm.depth_end > storm.depth_begin, "Full dust haze begins at the profile's dust begin")
	var volume_ok := is_equal_approx(DEFAULT.volume_length(storm.depth_end, 0.0), DEFAULT.volume_length(storm.depth_end))
	for step in range(11):
		var length := DEFAULT.volume_length(storm.depth_end, step / 10.0)
		volume_ok = volume_ok and length >= DEFAULT.volume_length(storm.depth_end) - 0.0001 and length <= storm.depth_end
	check.call(volume_ok, "Dust lengthens volumetric scattering but keeps it inside the haze end")
	var surged := DEFAULT.mist(Vector3.ZERO, 1.0, 1.0)
	check.call(surged.depth_end < storm.depth_end and DEFAULT.mist(Vector3.ZERO, 0.0, 1.0) == DEFAULT.mist(Vector3.ZERO), "A storm surge pulls the dust haze in, and does nothing without dust")
	check.call(surged.depth_end > WhiteApparition.SPAWN_MIN, "The haze end at a full surge stays beyond the white apparition's nearest spawn")
	check.call(DEFAULT.dust_billow_density < 1.0, "Dust billows stay below what the cabin's CabinAir volumes cancel")
	check.call(DEFAULT.mist(Vector3(0, 0, WorldWeather.FOG_HEAVY), 1.0).dust_mix < storm.dust_mix, "Fog takes a share of the haze color from dust")
	var driest := 0
	for kind in range(TerrainLandforms.KINDS.size()):
		if WorldWind.dryness_for(BiomeMap.BiomeBlend.single(kind)) > WorldWind.dryness_for(BiomeMap.BiomeBlend.single(driest)): driest = kind
	var host := _owner(world, DEFAULT)
	var clock := host.get_node("WorldClock") as WorldClock
	clock.weather.set_weather(Vector3(1, 0, 0), true)
	clock.wind.set_override(WorldWind.GALE)
	clock.landform_override = driest
	var weather := clock.weather.capture()
	var sample := clock.weather.sample()
	clock.apply_time()
	var weather_end: float = DEFAULT.mist(clock.effective_visual_weather()).depth_end
	check.call(clock.dust > 0.0 and clock.environment.fog_depth_end < weather_end, "A gale over the driest ground raises dust that pulls the haze in")
	check.call(clock.environment.fog_light_color.is_equal_approx(clock.sky_material.get_shader_parameter("horizon_color")), "The dusty sky horizon and the haze share one color")
	check.call(clock.weather.capture() == weather and clock.weather.sample() == sample and clock.effective_visual_weather() == sample, "Dust never writes the weather or its fog amount")
	# Gusts move the particles' dust, never the haze: it follows the mean wind
	# and the slow storm surge, so it may drift but never pumps with a gust.
	# A strong wind leaves the haze part-way, so a pumping haze would show.
	clock.wind.set_override(WorldWind.STRONG)
	clock.apply_time()
	var haze_end := clock.environment.fog_depth_end
	var conditions := clock.effective_visual_weather()
	var swing: float = clock.atmosphere.mist(conditions, clock.haze_dust, 0.0).depth_end - clock.atmosphere.mist(conditions, clock.haze_dust, 1.0).depth_end
	var steady := swing > 0.0
	var gusty := false
	var first_dust := clock.dust
	for step in range(1, 40):
		clock.elapsed_seconds += 23.0
		clock.apply_time()
		var expected: float = clock.atmosphere.mist(conditions, clock.haze_dust, clock.wind.surge(clock.elapsed_seconds)).depth_end
		steady = steady and is_equal_approx(clock.environment.fog_depth_end, expected) and absf(clock.environment.fog_depth_end - haze_end) <= swing * 0.15
		haze_end = clock.environment.fog_depth_end
		gusty = gusty or not is_equal_approx(clock.dust, first_dust)
	check.call(steady and gusty, "Gusts change the blowing dust; the haze follows only the mean wind and the slow surge")
	clock.weather.set_weather(Vector3(0, 1, 0), true)
	clock.apply_time()
	check.call(clock.dust == 0.0, "Rain lays the dust")
	host.free()

class Ground extends Node:
	var field: WorldField

class VolumetricStub extends RefCounted:
	func volumetric_fog_enabled() -> bool:
		return true

## The clock hangs the haze of a station's walk around the camera, by day only.
static func _check_relay_haze(world: Node3D, check: Callable) -> void:
	var host := _owner(world, DEFAULT)
	var clock := host.get_node("WorldClock") as WorldClock
	var ground := Ground.new()
	ground.name = "WorldGenerator"
	# The first dry station with a walk, so its sand can be checked too.
	var site: SitePlan
	for value in 40:
		ground.field = WorldField.new(value)
		site = ground.field.locations.relay(ground.field.regions.plan(ground.field.regions.relay_key(Vector2i.ZERO)))
		if site.walk > 0.0 and RelayHaze.air_of(ground.field, site, DEFAULT).sand: break
	host.add_child(ground)
	var previous := world.get_viewport().get_camera_3d()
	var camera := Camera3D.new()
	host.add_child(camera)
	camera.make_current()
	var middle := site.door_court.lerp(site.connection, 0.5)
	var away := site.connection + site.door_court.direction_to(site.connection) * (RelayHaze.lead(site, DEFAULT) + 1.0)
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.wind.set_override(WorldWind.CALM)
	var weather := clock.weather.capture()
	camera.global_position = Vector3(middle.x, 0, middle.y)
	# Between two sand walls, and later inside one.
	var still := clock.elapsed_seconds
	var phase := RelayHaze.air_of(ground.field, site, DEFAULT).phase
	var real := clock.game_seconds_per_real_second()
	while RelayHaze.wall(clock.elapsed_seconds / real, phase, DEFAULT) > 0.0: clock.elapsed_seconds += real
	clock.apply_time()
	var reach := DEFAULT.relay_open.lerp(DEFAULT.relay_forest, clock.relay_haze.forest) * clock.relay_haze.air.reach
	check.call(site.walk > 0.0 and is_equal_approx(clock.environment.fog_depth_end, reach.y) and is_equal_approx(clock.environment.fog_depth_begin, reach.x), "The clock closes the haze in on the walk to a station")
	check.call(clock.weather.capture() == weather and clock.effective_visual_weather() == clock.weather.sample(), "The haze of a walk never writes the weather")
	var low := ForestFog.make_material(DEFAULT, 0.5)
	clock.register_fog(low)
	check.call(clock.relay_air > 0.99 and is_zero_approx(low.get_shader_parameter("density")), "Low ground mist makes way for a station's own air")
	check.call(clock.dust > 0.0 and clock.haze_dust == 0.0 and clock.dust_velocity.length() > clock.wind_velocity.length(), "A dry station blows its own sand in still air without a dust storm")
	var bare_end := clock.environment.fog_depth_end
	while RelayHaze.wall(clock.elapsed_seconds / real, phase, DEFAULT) < 1.0: clock.elapsed_seconds += real * 0.25
	clock.apply_time()
	check.call(clock.relay_wall > 0.99 and clock.environment.fog_depth_end < bare_end, "A sand wall closes the clock's haze in")
	for wet: Vector3 in [Vector3(0, 2, 0), Vector3(0, 0, WorldWeather.FOG_LIGHT)]:
		clock.weather.set_weather(wet, true)
		clock.apply_time()
		check.call(is_zero_approx(clock.dust) and clock.relay_wall == 0.0 and clock.relay_sand == 0.0, "Rain and weather fog lay a station's sand")
	_check_station_mist(clock, check)
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.elapsed_seconds = still
	clock.set_time(1, 0.0)
	clock.apply_time()
	check.call(is_equal_approx(clock.environment.fog_depth_end, DEFAULT.mist(Vector3.ZERO).depth_end), "The haze of a walk goes with the daylight")
	clock.set_time(1, 12.0)
	camera.global_position = Vector3(away.x, 0, away.y)
	clock.apply_time()
	check.call(clock.relay_haze.amount == 0.0 and clock.relay_sand == 0.0, "The road to a station keeps the weather's view")
	check.call(low.get_shader_parameter("density") > 0.0, "Low ground mist returns away from the station")
	clock.unregister_fog(low)
	host.free()
	if previous != null: previous.make_current()

## The body of a mist walk has its own thickness, which sand and heavy weather fog replace.
static func _check_station_mist(clock: WorldClock, check: Callable) -> void:
	var settings: Variant = clock.game_settings
	clock.game_settings = VolumetricStub.new()
	var body: Array[float] = []
	var ends: Array[float] = []
	for sky: Vector3 in [Vector3(0, 0, WorldWeather.FOG_LIGHT), Vector3.ZERO, Vector3(0, 0, WorldWeather.FOG_HEAVY)]:
		clock.weather.set_weather(sky, true)
		clock.apply_time()
		body.append((clock.get_node("WeatherMist") as WeatherMist).material.get_shader_parameter("station_density"))
		ends.append(clock.environment.fog_depth_end)
	check.call(is_equal_approx(body[0], DEFAULT.lit_mist_station_density), "A mist walk is as thick up close whatever its reach")
	check.call(body[1] < body[0] and body[2] < body[0], "Blowing sand and heavy fog keep their own body on a walk")
	clock.game_settings = settings
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_LIGHT), true)
	clock.apply_time()
	check.call(is_equal_approx(clock.environment.fog_depth_end, ends[0]), "The mist on a walk never moves the haze gameplay reads")

static func _check_owners(world: Node3D, check: Callable) -> void:
	var default_clock := WorldClock.new()
	var another_default := WorldClock.new()
	check.call(default_clock.atmosphere == DEFAULT and another_default.atmosphere == DEFAULT, "Default clocks reference the same authored atmosphere resource")
	default_clock.free()
	another_default.free()
	var first_profile := DEFAULT.duplicate() as WorldAtmosphereProfile
	first_profile.landscape_end = 420.0
	first_profile.cull_buffer = 23.0
	first_profile.day_mist_color = Color("a1b2c3")
	first_profile.overcast_day_color = Color("a1b2c3")
	first_profile.clear_day_color = Color("a1b2c3")
	first_profile.night_mist_color = Color("010203")
	first_profile.local_density = 0.22
	first_profile.overcast_sun_energy = 0.31
	var second_profile := DEFAULT.duplicate() as WorldAtmosphereProfile
	var first := _owner(world, first_profile)
	var second := _owner(world, second_profile)
	var shared := _owner(world, first_profile)
	var clock := first.get_node("WorldClock") as WorldClock
	var other := second.get_node("WorldClock") as WorldClock
	var shared_clock := shared.get_node("WorldClock") as WorldClock
	check.call(is_equal_approx(clock.environment.fog_depth_end, 420.0) and is_equal_approx(other.environment.fog_depth_end, 230.0) and clock.environment.fog_light_color.is_equal_approx(Color("a1b2c3")) and is_equal_approx(clock.sun.light_energy, 0.31) and is_equal_approx(other.sun.light_energy, second_profile.overcast_sun_energy), "Each clock uses its own atmosphere resource for the terminal interval, daylight color and sun energy")
	clock.set_time(1, 0.0)
	check.call(clock.environment.fog_light_color.is_equal_approx(Color("010203")), "Clock uses the owning atmosphere's night color")
	clock.set_time(1, 12.0)
	var saved := clock.weather.capture()
	var material := ShaderMaterial.new()
	material.shader = load("res://world/terrain/white_mist.gdshader") as Shader
	clock.register_fog(material)
	check.call(is_equal_approx(float(material.get_shader_parameter("density")), 0.22), "Mist registration reads the owning profile's local density")
	clock.set_deviation_fog(1.0)
	clock.set_deviation_fog(0.0)
	first_profile.local_density = 0.18
	clock.apply_time()
	check.call(clock.weather.capture() == saved and is_equal_approx(float(material.get_shader_parameter("density")), 0.18), "Render refresh, profile tuning and deviation leave natural weather capture and RNG untouched")
	clock.unregister_fog(material)
	first_profile.landscape_end = 390.0
	clock.apply_time()
	shared_clock.apply_time()
	other.apply_time()
	check.call(is_equal_approx(clock.environment.fog_depth_end, 390.0) and is_equal_approx(shared_clock.environment.fog_depth_end, 390.0) and is_equal_approx(other.environment.fog_depth_end, 230.0) and is_equal_approx(DEFAULT.landscape_end, 230.0), "Explicitly shared profiles update both owners while independently duplicated profiles and defaults stay isolated")
	var mesh := BoxMesh.new()
	mesh.size = Vector3(8, 20, 6)
	var poses: Array = [Transform3D(Basis.IDENTITY, Vector3(1, 0, 1))]
	for host: Node3D in [first, second]:
		var chunk := ChunkGenerator.new()
		chunk.field = WorldField.new(42, TERRAIN.profile())
		host.add_child(chunk)
		var instances := ForestScenery.batch(chunk, "ForestBrush0", mesh, poses)
		var node: MultiMeshInstance3D = instances[poses[0].origin].node
		var expected := 390.0 + 23.0 if host == first else 238.0
		var radius := mesh.get_aabb().size.length() * 0.5
		check.call(is_equal_approx(node.visibility_range_end - radius - node.visibility_range_end_margin, expected), "Forest culling resolves its owning clock's atmosphere terminal cap and buffer")
	first.free()
	second.free()
	shared.free()

## Ground mist rides the wind and tears in strong wind; the distance haze that
## gameplay reads does not move with the wind.
static func _check_mist_wind(world: Node3D, check: Callable) -> void:
	var rising := DEFAULT.mist_drift_speed(0.0) > 0.0 and is_zero_approx(DEFAULT.mist_torn(0.0))
	for tier in range(1, WorldWind.SPEEDS.size()):
		var speed: float = WorldWind.SPEEDS[tier]
		var below: float = WorldWind.SPEEDS[tier - 1]
		rising = rising and DEFAULT.mist_drift_speed(speed) > DEFAULT.mist_drift_speed(below) and DEFAULT.mist_torn(speed) >= DEFAULT.mist_torn(below) and DEFAULT.mist_torn(speed) <= 1.0
	check.call(rising, "Ground mist drifts even in still air and drifts faster and thinner as the wind rises")
	check.call(DEFAULT.mist_torn(WorldWind.SPEEDS[WorldWind.GALE]) > DEFAULT.mist_torn(WorldWind.SPEEDS[WorldWind.BREEZE]), "A gale tears the ground mist more than a breeze")
	var host := _owner(world, DEFAULT)
	var clock := host.get_node("WorldClock") as WorldClock
	clock.weather.set_weather(Vector3.ZERO, true)
	var material := ShaderMaterial.new()
	material.shader = load("res://world/terrain/white_mist.gdshader") as Shader
	clock.register_fog(material)
	clock.wind.set_override(WorldWind.CALM)
	clock.apply_time(1.0)
	var calm_density := float(material.get_shader_parameter("density"))
	var calm_end := clock.environment.fog_depth_end
	var weather := clock.weather.capture()
	var start: Vector3 = material.get_shader_parameter("drift")
	clock.wind.set_override(WorldWind.GALE)
	clock.apply_time(1.0)
	var moved: Vector3 = material.get_shader_parameter("drift") - start
	var downwind := clock.wind.direction(clock.elapsed_seconds)
	check.call(is_equal_approx(calm_density, float(DEFAULT.mist(Vector3.ZERO).local_density)) and calm_density > 0.0, "Still air leaves the ground mist at the weather's density")
	check.call(float(material.get_shader_parameter("density")) < calm_density and float(material.get_shader_parameter("torn")) > 0.0, "A gale thins the ground mist")
	check.call(moved.length() > DEFAULT.mist_drift_speed(0.0) and moved.normalized().dot(downwind) > 0.99, "The ground mist moves downwind, faster in a gale")
	check.call(is_equal_approx(clock.environment.fog_depth_end, calm_end) and clock.weather.capture() == weather, "Wind without dust leaves the distance haze and the weather unchanged")
	clock.unregister_fog(material)
	host.free()
