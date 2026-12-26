extends RefCounted
## Moonlight comes from the clock, the seed and the weather. It fades with the cloud
## in the sky, never reaches through fog, and is no lamp to the monsters.
const CLEAR := Vector3(1, 0, 0)
const FRAME := 1.0 / 60.0


static func run(world: Node3D, check: Callable) -> void:
	_check_nights(check)
	_check_field(check)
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
	clock.running = false
	clock.weather_running = false
	host.add_child(clock)
	_check_paused(clock, check)
	clock.atmosphere = clock.atmosphere.duplicate()
	clock.atmosphere.moon_enabled = true
	_check_clock(clock, check)
	_check_limits(clock, check)
	_check_monsters(clock, check)
	_check_gradual(clock, check)
	host.free()


## Without the switch the clearest midnight has no moon and no light.
static func _check_paused(clock: WorldClock, check: Callable) -> void:
	clock.atmosphere = clock.atmosphere.duplicate()
	clock.atmosphere.moon_enabled = false
	clock.weather.set_weather(CLEAR, true)
	clock.moon.override_cover = 0.0
	clock.set_time(2, 0.0)
	check.call(clock.sun.light_energy == 0.0 and not (clock.get_node("MoonSky") as MoonSky).visible, "A switched-off moon neither shows nor lights the ground")


static func _check_nights(check: Callable) -> void:
	var midnight := WorldClock.DAY_SECONDS
	check.call(WorldMoon.night_of(midnight - 6.0 * WorldClock.HOUR_SECONDS) == WorldMoon.night_of(midnight + 5.0 * WorldClock.HOUR_SECONDS)
		and WorldMoon.night_of(midnight + 18.0 * WorldClock.HOUR_SECONDS) == WorldMoon.night_of(midnight) + 1, "One night runs from evening past midnight to the morning")
	var profile := WorldAtmosphereProfile.new()
	var rolls: Array[float] = []
	var same := true
	for night in range(12):
		var roll := WorldMoon.night_roll(42, night)
		same = same and roll == WorldMoon.night_roll(42, night) and roll >= 0.0 and roll < 1.0
		rolls.append(roll)
	check.call(same and rolls.max() - rolls.min() > 0.3 and rolls != range(12).map(func(night: int) -> float: return WorldMoon.night_roll(43, night)), "Cloudiness is seeded per night and differs between nights and seeds")
	check.call(WorldMoon.cover_for(profile, 0.5, CLEAR) < WorldMoon.cover_for(profile, 0.5, Vector3.ZERO), "Clear weather leaves more open sky than overcast")
	for conditions: Vector3 in [Vector3(0, 1, 0), Vector3(0, 0, WorldWeather.FOG_LIGHT)]:
		check.call(WorldMoon.cover_for(profile, 0.0, conditions) >= 1.0, "Rain and fog close the sky on the clearest night: %s" % conditions)


## The share of dark sky follows the cover, and the field moves downwind as one piece.
static func _check_field(check: Callable) -> void:
	var profile := WorldAtmosphereProfile.new()
	var moon := WorldMoon.new()
	var previous := -1.0
	var grows := true
	for cover: float in [0.0, 0.3, 0.6, 1.0 + profile.moon_cloud_softness]:
		moon.cover = cover
		var total := 0.0
		for index in range(400): total += moon.cloud_at(profile, Vector3(index % 20 - 9.5, 12.0, index / 20 - 9.5).normalized())
		grows = grows and total > previous
		previous = total
	check.call(grows and is_equal_approx(previous, 400.0), "Cloud grows with the cover until no gap is left")
	moon.cover = 0.5
	var overhead := moon.cloud_at(profile, Vector3.UP)
	var later := Vector3(0.3, 1.0, 0.1).normalized()
	moon.drift += Vector2(later.x, later.z) / (later.y + WorldMoon.PLANE_LIFT)
	check.call(absf(moon.cloud_at(profile, later) - overhead) < 0.001, "Clouds drift across the sky with the wind")


static func _check_clock(clock: WorldClock, check: Callable) -> void:
	clock.weather.set_weather(CLEAR, true)
	clock.moon.override_cover = 0.0
	var weather := clock.weather.capture()
	var heights: Array[float] = []
	for hour: float in [19.0, 21.0, 0.0, 3.0, 5.0]:
		clock.set_time(2, hour)
		heights.append(WorldMoon.direction(clock.sun_direction()).y)
	check.call(heights.min() > 0.0 and heights.max() == heights[2], "The moon is up through the night and highest at midnight")
	clock.set_time(2, 0.0)
	check.call(clock.sun.light_energy > 0.0 and is_equal_approx(clock.sun.light_energy, clock.moon.light_energy(clock.atmosphere)) and clock.sun.light_energy < clock.atmosphere.overcast_sun_energy
		and clock.sun.global_basis.z.is_equal_approx(WorldMoon.direction(clock.sun_direction())) and clock.sun.shadow_enabled, "At night the light comes from the moon, with shadows, far below daylight")
	check.call((clock.get_node("MoonSky") as MoonSky).visible, "The moon shows in a clear night sky")
	var handover := true
	for hour: float in [6.0, 18.0]:
		for offset: float in [-0.05, 0.05]:
			clock.set_time(2, hour + offset)
			handover = handover and clock.sun.light_energy < clock.atmosphere.moon_energy * 0.1
	check.call(handover, "The one light is dark when the sun and the moon change places")
	clock.set_time(2, 12.0)
	check.call(clock.moon.light() == 0.0 and not (clock.get_node("MoonSky") as MoonSky).visible and is_equal_approx(clock.sun.light_energy, clock.atmosphere.clear_sun_energy), "The moon adds nothing by day")
	clock.moon.override_cover = -1.0
	clock.set_time(3, 0.0)
	clock.advance(30.0)
	clock.set_time(3, 0.0)
	var drift := clock.moon.drift
	var cover := clock.moon.cover
	clock.set_time(6, 0.0)
	check.call(clock.moon.drift != drift, "Another night starts with other clouds")
	clock.set_time(3, 0.0)
	check.call(clock.moon.drift == drift and clock.moon.cover == cover, "Coming back to a night brings back its clouds")
	check.call(clock.weather.capture() == weather, "The moon neither draws from the weather's RNG nor changes it")


## Everything the player could see farther or indoors with stays as without a moon.
static func _check_limits(clock: WorldClock, check: Callable) -> void:
	var profile := clock.atmosphere
	for conditions: Vector3 in [Vector3(0, 0, WorldWeather.FOG_LIGHT), Vector3(0, 0, WorldWeather.FOG_MEDIUM), Vector3(0, 0, WorldWeather.FOG_HEAVY), Vector3(0, 1, 0), Vector3(0, 2, WorldWeather.FOG_HEAVY)]:
		clock.weather.set_weather(conditions, true)
		clock.moon.override_cover = 0.0
		clock.set_time(2, 0.0)
		check.call(clock.sun.light_energy == 0.0 and not (clock.get_node("MoonSky") as MoonSky).visible, "No moonlight gets through rain or fog: %s" % conditions)
	clock.weather.set_weather(CLEAR, true)
	var seen: Array = []
	for cover: float in [1.0, 0.0]:
		clock.moon.override_cover = cover
		clock.set_time(2, 0.0)
		var environment := clock.environment
		seen.append([environment.fog_depth_begin, environment.fog_depth_end, environment.fog_light_color, environment.ambient_light_energy, clock.sky_material.get_shader_parameter("horizon_color")])
		if cover == 1.0: check.call(clock.sun.light_energy == 0.0, "Closed cloud leaves no moonlight")
	check.call(seen[0] == seen[1] and seen[1][2].is_equal_approx(profile.night_mist_color), "Moonlight leaves the haze distance and its night color alone")
	check.call(seen[1][3] == 0.0, "Moonlight has no ambient share, so roofed rooms get none")
	check.call(clock.sun.light_volumetric_fog_energy == 0.0, "Mist does not glow in moonlight")
	clock.set_deviation_fog(WorldWeather.FOG_LIGHT)
	check.call(clock.sun.light_energy == 0.0, "Presentation fog hides the moon like weather fog")
	clock.set_deviation_fog(0.0)


static func _check_monsters(clock: WorldClock, check: Callable) -> void:
	clock.moon.override_cover = 0.0
	clock.set_time(2, 0.0)
	var observer := Node3D.new()
	clock.get_parent().add_child(observer)
	check.call(clock.sun.light_energy > 0.0 and not clock.sun.is_in_group(Groups.LOCAL_LIGHTS)
		and not ApparitionLightExposure.active_lights(observer).has(clock.sun), "A moonlit monster is not exposed: only lamps count as light")
	check.call(clock.daylight() == 0.0, "Moonlight does not count as daylight for encounters")
	observer.free()


## A whole evening frame by frame under broken cloud.
static func _check_gradual(clock: WorldClock, check: Callable) -> void:
	clock.moon.override_cover = 0.5
	clock.wind.set_override(WorldWind.STRONG)
	clock.set_time(2, 20.0)
	# The light may follow the cloud and the moon's climb, not jump.
	var limit := 1.5 * FRAME / clock.atmosphere.moon_fade_seconds
	var largest := 0.0
	var brightest := 0.0
	var darkest := 1.0
	var previous := clock.moon.light()
	for _frame in range(ceili(8.0 * WorldClock.HOUR_SECONDS / clock.game_seconds_per_real_second() / FRAME)):
		clock.advance(FRAME)
		var light := clock.moon.light()
		largest = maxf(largest, absf(light - previous))
		brightest = maxf(brightest, light)
		darkest = minf(darkest, light)
		previous = light
	check.call(largest > 0.0 and largest <= limit, "Moonlight changes gradually (largest step %.5f, limit %.5f)" % [largest, limit])
	check.call(brightest > 0.8 and darkest < 0.1, "Passing cloud takes the night between bright and dark (%.2f to %.2f)" % [darkest, brightest])
	# A weather change still eases in instead of cutting the light.
	clock.moon.override_cover = 0.0
	clock.set_time(2, 0.0)
	clock.moon.override_cover = 1.0
	clock.advance(FRAME)
	check.call(clock.moon.light() > 0.9, "A sudden cover needs time to take the light")
	clock.moon.override_cover = -1.0
	clock.wind.set_override(-1)
