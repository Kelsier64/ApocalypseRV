extends Node
class_name WorldClock
## One simulation clock per outdoor world, including time spent inside POIs.
signal minute_changed(day: int, hour: int, minute: int)
const DAY_SECONDS := 86400.0
const HOUR_SECONDS := 3600.0
const DEFAULT_TIME := 8.0 * 3600.0
const REPLICA_BUFFER := 0.25 ## Leaves two host samples around the time being shown.
@export_range(1.0, 1440.0) var day_length_minutes := 30.0
@export var atmosphere: WorldAtmosphereProfile = preload("res://world/world_atmosphere_profile.tres")
var elapsed_seconds := DEFAULT_TIME
var running := true
var weather := WorldWeather.new()
## Derived from the weather segment and game time; ready after _ready.
var wind := WorldWind.new()
var thunder: WeatherThunder
## Derived like the wind; its light falls through `sun` once the sun is down.
var moon := WorldMoon.new()
var _moon_sky: MoonSky
var _rain: WeatherRain
var _lit_mist: WeatherMist
## Presentation samples at the active camera, refreshed by apply_time; never saved.
## Visuals and sound read these instead of sampling the wind themselves.
## `dust` follows the gusts (particles); `haze_dust` uses the mean wind, so the
## haze, sky and sunlight do not pump with every gust.
var dust := 0.0
var haze_dust := 0.0
## Day colour of the dust at the camera, from the biome.
var dust_color := Color.BLACK
var dry_haze := 0.0
## 0 to 1: the slow swell of a dust storm at the camera (WorldWind.surge).
var dust_surge := 0.0
var wind_velocity := Vector3.ZERO
## The air of a relay station's walk, sampled at the camera; how much of it is
## there by daylight, how sandy it is, and the sand wall passing through it.
var relay_haze := RelayHaze.new()
var relay_air := 0.0
var relay_sand := 0.0
var relay_wall := 0.0
## Travel of the blowing dust: the wind, or a station's own drift where that is faster.
var dust_velocity := Vector3.ZERO
## Playground hook: a TerrainLandforms.KINDS index replaces the ground under the camera.
var landform_override := -1
var deviation_fog := 0.0
var weather_running := true
## Shots with animated weather keep the fog pass active through zero density.
var keep_volumetric_fog_active := false
var fog_materials: Array[ShaderMaterial] = []
## Ground mist offset carried by the wind, in meters; presentation only.
var mist_drift := Vector3.ZERO
var mist_torn := 0.0
var environment: Environment
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var _last_minute := -1
var _stream_visibility := WorldStreamVisibility.new()
var _replica := false
var _samples: Array[Dictionary] = []
@onready var game_settings = get_node("/root/GameSettings")

func _ready() -> void:
	_replica = Coop.guest()
	# Inherit the owning world's pause/staging state; an explicit PAUSABLE
	# mode would keep advancing even under a disabled checkpoint candidate.
	process_mode = Node.PROCESS_MODE_INHERIT
	var holder := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	sun = get_parent().get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if holder != null:
		environment = holder.environment.duplicate(true) as Environment
		environment.background_mode = Environment.BG_SKY
		environment.fog_enabled = true
		environment.fog_mode = Environment.FOG_MODE_DEPTH
		environment.fog_density = atmosphere.fog_density
		environment.fog_height_density = atmosphere.fog_height_density
		environment.fog_sun_scatter = atmosphere.fog_sun_scatter
		environment.fog_sky_affect = atmosphere.fog_sky_affect
		environment.volumetric_fog_sky_affect = atmosphere.volume_sky_affect
		environment.fog_light_energy = atmosphere.fog_light_energy
		if game_settings.supports_volumetric_fog():
			# Concentrate froxels near the camera so fog behind a door does not bleed over it.
			environment.volumetric_fog_detail_spread = atmosphere.volume_detail_spread
			environment.volumetric_fog_anisotropy = atmosphere.volume_anisotropy
			environment.volumetric_fog_ambient_inject = atmosphere.volume_ambient_inject
			# Moving flashlights/headlights need current-frame scattering. History
			# blending leaves their old beams in the fog after turning or switching off.
			environment.volumetric_fog_temporal_reprojection_enabled = atmosphere.volume_temporal_reprojection
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		environment.sky = Sky.new()
		# Matte surfaces do not need a full-resolution reflection cubemap.
		environment.sky.radiance_size = Sky.RADIANCE_SIZE_32
		sky_material = ShaderMaterial.new()
		sky_material.shader = preload("res://world/terrain/overcast_v14.gdshader")
		environment.sky.sky_material = sky_material
		holder.environment = environment
	if sun != null:
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 140.0
	var generator := get_parent().get_node_or_null("WorldGenerator")
	var world_seed: int = generator.world_seed if generator != null else 42
	weather.initialize(world_seed)
	wind.initialize(weather, world_seed)
	_rain = WeatherRain.new()
	_rain.name = "WeatherRain"
	_rain.clock = self
	add_child(_rain)
	_lit_mist = WeatherMist.new()
	_lit_mist.name = "WeatherMist"
	add_child(_lit_mist)
	thunder = WeatherThunder.new()
	thunder.replica = _replica
	thunder.initialize(world_seed)
	add_child(thunder)
	moon.initialize(world_seed)
	_moon_sky = MoonSky.new()
	add_child(_moon_sky)
	var dust_field := WeatherDust.new()
	dust_field.name = "WeatherDust"
	dust_field.clock = self
	dust_field.rain = _rain
	add_child(dust_field)
	var ambience := WorldAmbience.new()
	ambience.name = "WorldAmbience"
	ambience.clock = self
	add_child(ambience)
	var wind_audio := WorldWindAudio.new()
	wind_audio.name = "WorldWindAudio"
	wind_audio.clock = self
	wind_audio.ambience = ambience
	add_child(wind_audio)
	var air_audio := WorldAirAudio.new()
	air_audio.name = "WorldAirAudio"
	air_audio.clock = self
	air_audio.ambience = ambience
	add_child(air_audio)
	apply_time()
	_last_minute = -1
	_notify_minute()
	game_settings.setting_changed.connect(_on_video_setting_changed)

func _on_video_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"fog_quality": apply_time()

func _process(delta: float) -> void:
	if _replica:
		_show_host_time(delta)
	elif running:
		advance(delta)
	else:
		# Opening preparation freezes simulation, not camera/scenery visibility.
		# Inherit scene processing so pause and disabled staging still stop both.
		apply_time(delta)

func advance(real_seconds: float) -> void:
	advance_game_seconds(real_seconds * game_seconds_per_real_second(), real_seconds)

func game_seconds_per_real_second() -> float:
	return DAY_SECONDS / (maxf(1.0, day_length_minutes) * 60.0)

func advance_game_seconds(seconds: float, visual_delta: float) -> void:
	if _replica: return
	if not is_finite(seconds) or seconds < 0.0: return
	elapsed_seconds += seconds
	if weather_running: weather.advance(seconds)
	apply_time(visual_delta)
	_notify_minute()

func net_state() -> Dictionary:
	var segment := weather.capture()
	segment.transition_elapsed = snappedf(segment.transition_elapsed, 0.01)
	segment.remaining = snappedf(segment.remaining, 0.01)
	return {"stamp": Coop.session.bodies.clock, "time": snappedf(elapsed_seconds, 0.01),
		"running": running, "weather_running": weather_running, "pace": day_length_minutes,
		"weather": segment, "wind": wind.net_segment(), "fog": snappedf(deviation_fog, 0.001)}

func apply_net_state(changed: Dictionary) -> void:
	var sample: Dictionary = {} if _samples.is_empty() else _samples.back().duplicate()
	sample.merge(changed, true)
	_samples.append(sample)

func _show_host_time(delta: float) -> void:
	if not _samples.is_empty():
		var play: float = Coop.session.bodies.link_of(Coop.session.HOST).play - REPLICA_BUFFER
		if is_nan(play): play = _samples[0].stamp
		while _samples.size() > 1 and _samples[1].stamp <= play: _samples.pop_front()
		var from := _samples[0]
		var to := _samples[1] if _samples.size() > 1 else from
		var weight := clampf(inverse_lerp(from.stamp, to.stamp, play), 0.0, 1.0) if from != to else 0.0
		running = from.running
		weather_running = from.weather_running
		day_length_minutes = from.pace
		elapsed_seconds = lerpf(from.time, to.time, weight)
		deviation_fog = lerpf(from.fog, to.fog, weight)
		var next_segment: bool = to.weather.rng_state != from.weather.rng_state and elapsed_seconds >= to.time - to.weather.transition_elapsed
		var segment: Dictionary = to.weather if next_segment else from.weather
		weather.source = segment.source
		weather.target = segment.target
		weather.rng.state = segment.rng_state
		var drift: float = elapsed_seconds - (to.time if next_segment else from.time) if weather_running else 0.0
		weather.transition_elapsed = clampf(segment.transition_elapsed + drift, 0.0, WorldWeather.TRANSITION)
		weather.remaining = maxf(0.01, segment.remaining - drift)
		wind.apply_net_segment(to.wind if next_segment else from.wind)
	apply_time(delta)
	_notify_minute()

func show_lightning(bearing: float, distance: float, seed_state: int) -> void:
	thunder.show_strike(bearing, distance, seed_state)

## The clock of the world `from` belongs to. Interior viewports sit under their outdoor
## world's instance manager, so walking up through them finds that run's clock indoors.
static func find(from: Node) -> WorldClock:
	var node := from
	while node != null:
		var clock := node.get_node_or_null("WorldClock") as WorldClock
		if clock != null: return clock
		node = node.get_parent()
	return null

func day_number() -> int:
	return floori(elapsed_seconds / DAY_SECONDS) + 1

func hour_of_day() -> float:
	return fposmod(elapsed_seconds, DAY_SECONDS) / 3600.0

func set_time(day: int, hour: float) -> void:
	if day < 1 or not is_finite(hour) or hour < 0.0 or hour >= 24.0: return
	elapsed_seconds = (day - 1) * DAY_SECONDS + hour * 3600.0
	moon.settle()
	apply_time()
	_notify_minute()

func _notify_minute() -> void:
	var minute := floori(elapsed_seconds / 60.0)
	if minute == _last_minute: return
	_last_minute = minute
	minute_changed.emit(day_number(), (minute % 1440) / 60, minute % 60)

func capture() -> Dictionary:
	return {"elapsed_seconds": elapsed_seconds, "day_length_minutes": day_length_minutes}

static func valid_state(data: Variant) -> bool:
	if not data is Dictionary or not data.has_all(["elapsed_seconds", "day_length_minutes"]): return false
	for key in ["elapsed_seconds", "day_length_minutes"]:
		if not (data[key] is float or data[key] is int) or not is_finite(float(data[key])): return false
	return data.elapsed_seconds >= 0.0 and data.elapsed_seconds < DAY_SECONDS * 1000000.0 and data.day_length_minutes >= 1.0 and data.day_length_minutes <= 1440.0

func restore(data: Dictionary) -> bool:
	if not valid_state(data): return false
	elapsed_seconds = float(data.elapsed_seconds)
	day_length_minutes = float(data.day_length_minutes)
	moon.settle()
	apply_time()
	_notify_minute()
	return true

func sun_direction() -> Vector3:
	# +X sunrise at 06:00, -X sunset at 18:00, peak elevation ~58 degrees.
	var angle := (hour_of_day() - 6.0) / 24.0 * TAU
	return Vector3(cos(angle), sin(angle) * 0.85, sin(angle) * 0.526783).normalized()

## 0 at night to 1 in full day, from the sun's height; lighting and ambience share it.
func daylight() -> float:
	return smoothstep(-0.16, 0.22, sun_direction().y)

func apply_time(real_delta: float = 0.0) -> void:
	if environment == null or not is_instance_valid(sun): return
	var volumetric: bool = game_settings.volumetric_fog_enabled()
	var conditions := effective_visual_weather()
	var clear := conditions.x
	var rain := conditions.y / 2.0
	var mist := conditions.z / 2.0
	thunder.advance(real_delta, weather.sample().y, _rain.shelter)
	var direction := sun_direction()
	var daylight := self.daylight()
	# Only physical lighting/weather depend on the clock. Display adaptation reads
	# the resulting brightness independently, including daytime shadows/interiors.
	var warmth := (1.0 - smoothstep(0.02, 0.42, absf(direction.y))) * daylight
	var horizon := atmosphere.night_mist_color.lerp(Color("a4aca9"), daylight).lerp(Color("a08b78"), warmth * 0.55)
	var zenith := atmosphere.night_mist_color.lerp(Color("7f9298"), daylight)
	horizon = horizon.lerp(Color("b3c8d4"), clear * daylight * 0.7) * (1.0 - rain * atmosphere.rain_horizon_dimming)
	zenith = zenith.lerp(Color("557f9f"), clear * daylight * 0.8) * (1.0 - rain * atmosphere.rain_zenith_dimming)
	var light_mist := minf(conditions.z / WorldWeather.FOG_LIGHT, 1.0)
	_sample_wind()
	var profile := atmosphere.mist(conditions, haze_dust, dust_surge)
	if relay_haze.air != null: atmosphere.relay_mist(profile, relay_air, relay_haze.air.sand, relay_wall)
	var wind_speed := wind_velocity.length()
	mist_drift += wind.direction(elapsed_seconds) * atmosphere.mist_drift_speed(wind_speed) * real_delta
	mist_torn = atmosphere.mist_torn(wind_speed)
	# Dry forest fog takes the local sand tint without changing visibility,
	# weather fog level, encounter eligibility or wind-driven particles.
	var dust_mix: float = lerpf(profile.dust_mix, 1.0, dry_haze * mist)
	# Quality controls scattering only; all qualities retain the same haze.
	var has_scattering: bool = profile.global_density > 0.0 or profile.local_density > 0.0
	var weather_end: float = profile.weather_end
	# The nearest haze sets how much of the view the lit mist fills.
	var lit_volume := volumetric and atmosphere.lit_mist_depth > 0.0
	var lit_mist := maxf(light_mist, relay_air) if lit_volume else 0.0
	environment.fog_depth_end = minf(profile.depth_end, _completed_scenery_mist_limit(real_delta))
	environment.fog_depth_begin = minf(profile.depth_begin, environment.fog_depth_end * atmosphere.fog_begin_limit_ratio)
	environment.fog_depth_curve = lerpf(profile.depth_curve, atmosphere.lit_mist_distance_curve, lit_mist)
	# Weather haze and sky remain native lighting, independent of gray fill.
	horizon = horizon.lerp(atmosphere.night_mist_color.lerp(atmosphere.fog_horizon_color, daylight), mist)
	zenith = zenith.lerp(horizon, mist * atmosphere.fog_zenith_blend)
	var white_mist := atmosphere.night_mist_color.lerp(atmosphere.day_color(conditions), daylight)
	# Lit white haze during the day; no emissive veil over dark nights.
	horizon = horizon.lerp(white_mist, profile.white_strength)
	zenith = zenith.lerp(white_mist, atmosphere.sky_white_blend * profile.white_strength)
	# Dust browns the haze and the sky together, by its share against the fog.
	var dust_tint := atmosphere.night_mist_color.lerp(dust_color, daylight)
	horizon = horizon.lerp(dust_tint, dust_mix)
	zenith = zenith.lerp(horizon, dust_mix * 0.5)
	# A station's air has its own color, which weather fog and a real storm replace.
	var station := atmosphere.night_mist_color.lerp(atmosphere.relay_air_color(conditions, relay_sand, dust_color), daylight)
	var station_share := relay_air * (1.0 - light_mist) * (1.0 - dust_mix)
	horizon = horizon.lerp(station, station_share)
	zenith = zenith.lerp(station, station_share)
	environment.volumetric_fog_albedo = atmosphere.base_volume_albedo.lerp(atmosphere.white_volume_albedo, profile.white_strength).lerp(dust_color.darkened(0.12), dust_mix)
	environment.volumetric_fog_density = profile.global_density
	var local_density := _ground_mist_density(profile)
	for material in fog_materials:
		_apply_fog(material, local_density)
	# The fogged sky and fully hidden geometry must share one color, or distant
	# objects reappear as white silhouettes against the darker sky.
	# The strike's own side of the sky is brighter; WeatherThunder adds that light.
	horizon = horizon.lerp(WeatherThunder.FLASH_COLOR, thunder.flash * WeatherThunder.SKY_SHARE)
	zenith = zenith.lerp(WeatherThunder.FLASH_COLOR, thunder.flash * WeatherThunder.SKY_SHARE)
	environment.fog_light_color = horizon
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var station_end := atmosphere.relay_reach(relay_haze.air != null and relay_haze.air.sand).y
	var bank := daylight if lit_volume and relay_haze.site != null else 0.0
	var corner := WorldAtmosphereProfile.view_corner(camera.fov, get_viewport().get_visible_rect().size.aspect()) if camera != null else 1.0
	# Eased, so the plain scattering does not jump when a station comes into reach.
	var lit_range := maxf(light_mist if lit_volume else 0.0, bank * (1.0 - smoothstep(atmosphere.lit_mist_bank_sight.x, atmosphere.lit_mist_bank_sight.y, relay_haze.away)))
	environment.volumetric_fog_length = lerpf(atmosphere.volume_length(environment.fog_depth_end, haze_dust), atmosphere.lit_mist_length(environment.fog_depth_end, corner), lit_range)
	var tint := atmosphere.white_volume_albedo.lerp(dust_color, relay_sand * relay_air * atmosphere.relay_tint)
	var lit := _lit_mist.present(self, camera, conditions.z, light_mist if lit_volume else 0.0, bank, Vector2(weather_end, station_end), tint)
	environment.volumetric_fog_enabled = volumetric and (has_scattering or lit or keep_volumetric_fog_active)
	environment.volumetric_fog_anisotropy = lerpf(atmosphere.volume_anisotropy, atmosphere.lit_mist_anisotropy, lit_mist)
	environment.ambient_light_color = Color("7a8da5").lerp(Color("9ba9b0"), daylight)
	environment.ambient_light_energy = (lerpf(atmosphere.overcast_ambient_energy, atmosphere.clear_ambient_energy, clear) - rain * atmosphere.rain_ambient_dimming + atmosphere.heavy_fog_ambient * atmosphere.heavy_fog(conditions.z)) * daylight + thunder.flash * WeatherThunder.AMBIENT_ENERGY
	thunder.present(environment, conditions.z, daylight)
	sun.light_color = Color("e4ad7d").lerp(Color("dedbcc"), smoothstep(0.0, 0.48, direction.y))
	sun.light_energy = lerpf(atmosphere.overcast_sun_energy, atmosphere.clear_sun_energy, clear) * smoothstep(0.0, 0.32, direction.y) * (1.0 - rain * atmosphere.rain_sun_dimming) * (1.0 - mist * atmosphere.fog_sun_dimming) * (1.0 - haze_dust * atmosphere.dust_sun_dimming)
	sun.light_volumetric_fog_energy = lerpf(atmosphere.mist_sun_scattering * lerpf(1.0, atmosphere.fog_sun_min_scattering, mist), atmosphere.lit_mist_sunlight, lit_mist)
	# The light emits along -Z; the visible disk sits in the opposite direction.
	sun.global_basis = Basis.looking_at(-direction, Vector3.UP)
	moon.update(atmosphere, elapsed_seconds, direction, conditions, wind, haze_dust, real_delta)
	var moon_direction := WorldMoon.direction(direction)
	if direction.y < 0.0:
		# One node carries both lights: each is at zero when they change places.
		sun.light_color = atmosphere.moon_color
		sun.light_energy = moon.light_energy(atmosphere)
		# Mist must not glow in moonlight, or it would show what the dark hides.
		sun.light_volumetric_fog_energy = 0.0
		sun.global_basis = Basis.looking_at(-moon_direction, Vector3.UP)
	_moon_sky.present(moon, moon_direction, atmosphere, environment)
	sky_material.set_shader_parameter("horizon_color", horizon)
	sky_material.set_shader_parameter("zenith_color", zenith)
	sky_material.set_shader_parameter("sun_direction", direction)
	sky_material.set_shader_parameter("sun_color", sun.light_color)
	sky_material.set_shader_parameter("cloud_cover", (1.0 - clear) * (0.7 + rain * atmosphere.rain_cloud_cover))
	sky_material.set_shader_parameter("fog_cover", light_mist)
	sky_material.set_shader_parameter("sun_strength", smoothstep(-0.035, 0.10, direction.y) * (1.0 - rain * atmosphere.rain_sun_disk_dimming) * (1.0 - mist) * (1.0 - haze_dust * atmosphere.dust_sun_dimming))

## Wind and dust where the camera is. Without terrain (flat playgrounds, tests)
## there is no ground to raise dust, unless a landform override names one.
func _sample_wind() -> void:
	var biome: BiomeMap.BiomeBlend
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if landform_override >= 0 or (camera != null and camera.get_world_3d() == get_viewport().world_3d):
		biome = biome_at(camera.global_position if camera != null else Vector3.ZERO)
	_sample_relay_haze(camera if biome != null and landform_override < 0 else null)
	relay_air = relay_haze.amount * daylight()
	relay_sand = 0.0
	relay_wall = 0.0
	if biome == null:
		dry_haze = 0.0
		dust = 0.0
		haze_dust = 0.0
		dust_color = atmosphere.dust_day_color
		dust_surge = 0.0
		wind_velocity = wind.velocity(elapsed_seconds)
		dust_velocity = wind_velocity
		return
	wind_velocity = wind.velocity(elapsed_seconds, WorldWind.exposure_for(biome))
	dust = wind.dust_at(elapsed_seconds, biome)
	haze_dust = wind.mean_dust_at(biome)
	dust_color = biome.dust_color()
	dry_haze = biome.amount(&"dry_haze")
	dust_surge = wind.surge(elapsed_seconds) if haze_dust > 0.0 else 0.0
	dust_velocity = wind_velocity
	if relay_haze.air == null or not relay_haze.air.sand: return
	# A dry station blows its own sand in any wind. Rain and weather fog lay it;
	# haze_dust, and with it the sun and every threshold, keeps following the weather.
	var conditions := effective_visual_weather()
	relay_sand = (1.0 - clampf(conditions.y, 0.0, 1.0)) * (1.0 - clampf(conditions.z / WorldWeather.FOG_LIGHT, 0.0, 1.0))
	relay_wall = RelayHaze.wall(elapsed_seconds / game_seconds_per_real_second(), relay_haze.air.phase, atmosphere) * relay_sand * relay_air
	dust = maxf(dust, lerpf(atmosphere.relay_dust.x, atmosphere.relay_dust.y, relay_wall) * relay_sand * relay_air)
	var travel := lerpf(atmosphere.relay_dust_speed.x, atmosphere.relay_dust_speed.y, relay_wall) * relay_sand * relay_air
	if travel > wind_velocity.length(): dust_velocity = wind.direction(elapsed_seconds) * travel

func _sample_relay_haze(camera: Camera3D) -> void:
	var generator := get_parent().get_node_or_null("WorldGenerator") if camera != null else null
	if generator == null:
		relay_haze.clear()
		return
	relay_haze.sample(generator.field, Vector2(camera.global_position.x, camera.global_position.z), atmosphere, camera.global_position.y)

## Extinction per metre of the lit mist where the camera is.
func lit_mist_density() -> float:
	return _lit_mist.density if _lit_mist != null else 0.0

## A flat playground has no terrain unless a native biome is selected.
func biome_at(world_position: Vector3) -> BiomeMap.BiomeBlend:
	if landform_override >= 0: return BiomeMap.BiomeBlend.single(landform_override)
	var generator := get_parent().get_node_or_null("WorldGenerator") if get_parent() != null else null
	if generator == null or generator.get("field") == null: return null
	return generator.field.biome_at(Vector2(world_position.x, world_position.z))

func wind_at(world_position: Vector3) -> Vector3:
	var biome := biome_at(world_position)
	return wind.velocity(elapsed_seconds, WorldWind.exposure_for(biome) if biome != null else 1.0)

func _completed_scenery_mist_limit(real_delta: float) -> float:
	var generator := get_parent().get_node_or_null("WorldGenerator")
	var camera := get_viewport().get_camera_3d()
	var clearance := INF
	if generator != null and generator.has_method("completed_scenery_clearance") and camera != null and camera.get_world_3d() == get_viewport().world_3d:
		clearance = generator.completed_scenery_clearance(camera.global_position)
	return _stream_visibility.update(clearance, real_delta, atmosphere)

func register_fog(material: ShaderMaterial) -> void:
	fog_materials.append(material)
	var conditions := effective_visual_weather()
	_apply_fog(material, _ground_mist_density(atmosphere.mist(conditions)))

## Wind tears the low ground mist, and a station's own air takes its place, so the two never pile up.
func _ground_mist_density(sample: Dictionary) -> float:
	return sample.local_density * (1.0 - atmosphere.mist_tear * mist_torn) * (1.0 - relay_air)

func _apply_fog(material: ShaderMaterial, density: float) -> void:
	material.set_shader_parameter("density", density)
	material.set_shader_parameter("drift", mist_drift)
	material.set_shader_parameter("torn", mist_torn)

func unregister_fog(material: ShaderMaterial) -> void:
	fog_materials.erase(material)

func effective_visual_weather() -> Vector3:
	return WorldAtmosphereProfile.visual_conditions(weather.sample(), deviation_fog)

func set_deviation_fog(strength: float) -> void:
	if not is_finite(strength): return
	strength = clampf(strength, 0.0, WorldWeather.FOG_MEDIUM)
	if is_equal_approx(deviation_fog, strength): return
	deviation_fog = strength
	apply_time()
