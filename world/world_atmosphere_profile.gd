extends Resource
class_name WorldAtmosphereProfile
## Outdoor presentation: landscape mist, weather haze, rain and streaming visibility.
## Natural weather probabilities, clocks and saved RNG belong to WorldWeather.

@export_group("Landscape Mist")
@export_range(0.0, 500.0, 0.5, "suffix:m") var landscape_begin := 24.0
@export_range(0.0, 500.0, 0.5, "suffix:m") var clear_begin := 64.0
@export_range(1.0, 1000.0, 0.5, "suffix:m") var landscape_end := 230.0
@export_range(0.01, 4.0, 0.01) var distance_curve := 1.0
@export_range(0.0, 1.0, 0.01) var white_strength := 1.0
@export var night_mist_color := Color.BLACK
@export var day_mist_color := Color("c3cbc8")
## Heavy fog is grayer: less daylight comes through it, and the ground nearby stands in the same light.
@export var heavy_mist_color := Color("b4bcb9")
@export var overcast_day_color := Color("879192")
@export var clear_day_color := Color("d0cbb8")
@export_range(0.0, 1.0, 0.01) var sky_white_blend := 0.16

@export_group("Daylight")
@export_range(0.0, 4.0, 0.01) var overcast_sun_energy := 0.95
@export_range(0.0, 4.0, 0.01) var clear_sun_energy := 1.9
## Fill in the shade. Kept low against the sun so shadows give the ground shape.
@export_range(0.0, 1.0, 0.01) var overcast_ambient_energy := 0.21
@export_range(0.0, 1.0, 0.01) var clear_ambient_energy := 0.26
## Share of the sun that lights the mist, so a strong sun does not wash it out.
@export_range(0.0, 1.0, 0.01) var mist_sun_scattering := 0.5

@export_group("Moonlight")
## Paused: off in play, where nights have no moon. The weather playground turns it on.
@export var moon_enabled := false
## The sun's node lights the ground as the moon after sunset. No ambient light goes
## with it: shade, walk-in rooms and covered nights stay as dark as without a moon.
@export_range(0.0, 1.0, 0.005) var moon_energy := 0.1
@export var moon_color := Color("a9bddb")
@export_range(0.0, 2.0, 0.01) var moon_disc_energy := 0.75
@export_range(0.0, 0.5, 0.005) var moon_glow_energy := 0.12
## Cloud cover of the clearest and the cloudiest night, in clear weather and under
## a dry overcast. A cover of 1 leaves next to no gap.
@export var moon_clear_cover := Vector2(0.1, 0.45)
@export var moon_overcast_cover := Vector2(0.4, 1.0)
## Width of a cloud's edge, as a share of the cover.
@export_range(0.01, 0.5, 0.01) var moon_cloud_softness := 0.12
## The light needs at least this long to go from full to none.
@export_range(0.1, 60.0, 0.5, "suffix:s") var moon_fade_seconds := 12.0
## Cloud drift in sky-plane units per game hour, and what each m/s of wind adds.
@export_range(0.0, 4.0, 0.05) var moon_drift_floor := 0.2
@export_range(0.0, 0.5, 0.005) var moon_drift_share := 0.025

@export_group("Weather Haze")
@export_range(0.0, 500.0, 0.5, "suffix:m") var weather_begin := 8.0
@export_range(1.0, 1000.0, 0.5, "suffix:m") var light_end := 150.0
@export_range(1.0, 1000.0, 0.5, "suffix:m") var medium_end := 110.0
@export_range(1.0, 1000.0, 0.5, "suffix:m") var heavy_end := 38.0

@export_group("Volumetric Mist")
@export_range(0.0, 1.0, 0.0001) var global_density := 0.0025
@export_range(0.0, 1.0, 0.0001) var rain_density := 0.0005
@export_range(0.0, 1.0, 0.01) var local_density := 0.14
@export var base_volume_albedo := Color(0.28, 0.31, 0.30)
@export var white_volume_albedo := Color("c3cdc8")
@export_range(0.1, 500.0, 0.5, "suffix:m") var volume_max_length := 160.0
@export_range(0.01, 1.0, 0.01) var volume_end_ratio := 0.3
## Ground mist rides the wind: it drifts downwind at a floor speed plus a share
## of the local wind speed, and wind between the tear speeds thins it to wisps.
## Only the local FogVolumes move; the distance haze gameplay reads never does.
@export_range(0.0, 2.0, 0.01, "suffix:m/s") var mist_drift_floor := 0.3
@export_range(0.0, 0.5, 0.01) var mist_drift_share := 0.1
@export_range(0.0, 40.0, 0.5, "suffix:m/s") var mist_tear_start := 4.0
@export_range(0.0, 40.0, 0.5, "suffix:m/s") var mist_tear_full := 15.0
@export_range(0.0, 1.0, 0.01) var mist_tear := 0.85

@export_group("Lit Mist")
## Weather fog and station air with volumetric fog on (WeatherMist): the near and middle
## distance is patchy mist that light falls into, and the distance fog closes in behind it.
## Mean optical depth from the camera to where the distance fog hides everything; 0 turns it off.
## Keep it low: this mist veils a wall over the last 15 m, and a thick one clears off it as the player walks up.
@export_range(0.0, 5.0, 0.05) var lit_mist_depth := 0.45
## The same in heavy weather fog, whose bright edge would otherwise ring the dark ground nearby.
@export_range(0.0, 5.0, 0.05) var lit_mist_heavy_depth := 1.0
## Volumetric range as a share of that distance; a wide view gets less (lit_mist_length).
@export_range(0.01, 1.0, 0.01) var lit_mist_end_ratio := 0.55
## Curve of the distance fog behind the mist; higher leaves more of the middle to it.
@export_range(0.01, 4.0, 0.01) var lit_mist_distance_curve := 2.0
## Metres across a tile of large, middle and small patches, and gap and patch density against the mean.
@export var lit_mist_patches := Vector3(170.0, 58.0, 21.0)
@export var lit_mist_contrast := Vector2(0.0, 2.6)
## The same in heavy fog, whose gaps never clear down to the bare ground.
@export var lit_mist_heavy_contrast := Vector2(0.15, 2.3)
## The walk to a station has its own density per metre, so a far-reaching forest walk is as thick
## up close as an open one. Blowing sand and heavy weather fog keep their own, which already veil the near.
@export_range(0.0, 0.2, 0.001) var lit_mist_station_density := 0.04
## Gaps never clear completely there, or everything near the player stands in clean air.
@export var lit_mist_station_contrast := Vector2(0.5, 1.7)
## Metres from the building over which that mist gathers, and the share left at its walls. The
## last steps stay thin, or the wall would clear as a whole while the player walks up to it.
@export_range(1.0, 100.0, 1.0, "suffix:m") var lit_mist_wall_clear := 30.0
@export_range(0.0, 1.0, 0.05) var lit_mist_wall_share := 0.25
## How much brighter the thick of a patch is than its mean, and the gaps darker. Without it
## patches vanish against open fog of their own color.
@export_range(0.0, 1.0, 0.05) var lit_mist_shade := 0.5
## How much faster ink outlines pale with distance in heavy fog than the mist itself.
@export_range(1.0, 8.0, 0.1) var lit_mist_heavy_ink := 3.5
## Share of the distance fog's own color inside the mist; the sun and the lamps add the rest.
@export_range(0.0, 1.0, 0.01) var lit_mist_skylight := 0.75
@export_range(0.0, 8.0, 0.05) var lit_mist_sunlight := 1.4
## Above 0 the mist glows towards the light.
@export_range(-0.9, 0.9, 0.05) var lit_mist_anisotropy := 0.35
## Metres over which the bank around a station thins out.
@export_range(1.0, 200.0, 1.0, "suffix:m") var lit_mist_bank_edge := 45.0
## Metres outside a station's ground over which the volumetric range opens to show its bank.
## Keep y within relay_lead, the distance at which a station is looked up.
@export var lit_mist_bank_sight := Vector2(100.0, 140.0)

@export_group("Dust")
## Haze at full dust (a gale over bare, dry ground): a faint brown backdrop.
## The sheets block the view up close; the haze only shortens the horizon and
## keeps the weather's own curve. Dust only pulls the haze in.
## Depth fog has no shelter, so the haze begins past the RV cabin's length.
@export_range(0.0, 500.0, 0.5, "suffix:m") var dust_begin := 10.0
## Apparitions cap their spawn distance at the haze end; keep it above
## WhiteApparition.SPAWN_MIN.
@export_range(1.0, 1000.0, 0.5, "suffix:m") var dust_end := 120.0
## Below 1, light dust already shortens the view noticeably.
@export_range(0.05, 4.0, 0.01) var dust_curve := 0.6
## At the peak of a storm surge (WorldWind.surge) the dust haze end comes this
## share closer; keep dust_end * (1 - this) above WhiteApparition.SPAWN_MIN.
@export_range(0.0, 0.9, 0.01) var dust_surge_reach := 0.35
## Dust colour where no landform is known (flat playgrounds, tests); on terrain
## the colour comes from Biome.dust_color.
@export var dust_day_color := Color("a28b6b")
## Just enough scattering for headlight and lamp beams; the depth haze does the rest.
@export_range(0.0, 1.0, 0.0001) var dust_volume_density := 0.008
@export_range(0.0, 1.0, 0.01) var dust_sun_dimming := 0.35
## Scales the opacity of the rolling dust clouds.
@export_range(0.0, 8.0, 0.05) var dust_cloud_opacity := 2.0
## Clouds fade out closer than this to the camera, so none sits on the lens.
@export_range(0.0, 20.0, 0.1, "suffix:m") var dust_cloud_near := 2.0
## Dense sheets streaming past close up in strong dust.
@export_range(0.0, 8.0, 0.05) var dust_sheet_opacity := 1.0
@export_range(0.0, 20.0, 0.1, "suffix:m") var dust_sheet_near := 0.8
## 0 to 1: how far the sheets thin between passing walls of thick dust.
@export_range(0.0, 1.0, 0.01) var dust_sheet_clump := 0.7
## Extra sheet opacity at the peak of a strong gust; the gaps between sheets
## close too, so a wall of dust sweeps over and then opens again.
@export_range(0.0, 4.0, 0.05) var dust_gust_wall := 1.2
## Sunlight the sheets and clouds scatter: brighter and warmer in sun, dull
## under cloud, none at night.
@export_range(0.0, 2.0, 0.01) var dust_sun_glow := 0.2
## Volumetric billows (Forward+ with volumetric fog): peak extinction per
## metre, the share of the air they fill, their size and height falloff.
## The cabin's CabinAir volumes cancel up to 1.0 in total.
@export_range(0.0, 0.9, 0.01) var dust_billow_density := 0.35
@export_range(0.0, 1.0, 0.01) var dust_billow_coverage := 0.45
@export_range(2.0, 80.0, 0.5, "suffix:m") var dust_billow_scale := 18.0
@export_range(0.2, 20.0, 0.1, "suffix:m") var dust_billow_height := 3.0
## At full dust the volumetric range reaches this share of the haze end, so
## billows show from farther out than the default scattering range.
@export_range(0.01, 1.0, 0.01) var dust_volume_end_ratio := 0.45

@export_group("Relay Haze")
## The air around a relay station with a walk (RelayHaze), apart from the weather.
## Where it starts and where it hides everything (x to y). Trees already cut the
## view, so a wooded walk stays more open: its trunks should fade one behind the
## other, not vanish together. It goes with the daylight, because a night is dark
## enough. Keep both ends above WhiteApparition.SPAWN_MIN after relay_reach_spread,
## or no apparition can stand in it.
@export var relay_open := Vector2(3.0, 45.0)
@export var relay_forest := Vector2(6.0, 75.0)
## How far a station's own seed moves those distances either way.
@export_range(0.0, 0.5, 0.01) var relay_reach_spread := 0.12
## Mean trunk chance around the walk that counts as open ground and as forest.
@export var relay_forest_trees := Vector2(0.15, 0.25)
## The air fills the station's own ground, its lot and its walk, and this far around it.
@export_range(0.0, 100.0, 1.0, "suffix:m") var relay_margin := 15.0
## How far out from that ground it starts to gather, for the shortest walk (x)
## and the longest (y): a bigger station announces itself earlier.
@export var relay_lead := Vector2(55.0, 140.0)
## Mist color, and how much of a clear day's extra brightness the air takes on.
@export var relay_color := Color("8f9896")
@export_range(0.0, 1.0, 0.01) var relay_clear_glow := 0.35
@export_range(0.0, 1.0, 0.01) var relay_rain_dimming := 0.35
## Mean dryness (WorldWind.dryness_for) of the walk from which sand blows there.
@export_range(0.0, 1.0, 0.01) var relay_sand_dryness := 0.5
## Share of the local dust color in the sandy air. It never darkens it.
@export_range(0.0, 1.0, 0.01) var relay_tint := 0.42
## Dust and its speed in m/s between the walls (x) and inside one (y).
@export var relay_dust := Vector2(0.55, 1.0)
@export var relay_dust_speed := Vector2(5.0, 16.0)
## Seconds between sand walls, and how long one closes in, stays and clears.
@export_range(5.0, 600.0, 1.0, "suffix:s") var relay_wall_every := 45.0
@export var relay_wall_time := Vector3(3.5, 5.0, 6.0)
## Like relay_open, at the height of a wall.
@export var relay_wall_reach := Vector2(1.0, 16.0)
## Wind tier (WorldWind.CALM to GALE) a wall is heard as.
@export_range(0.0, 3.0, 0.05) var relay_wall_sound := 2.6

@export_group("Streaming Visibility")
@export_range(0.0, 100.0, 0.5, "suffix:m") var stream_margin := 8.0
@export_range(0.0, 100.0, 0.5, "suffix:m/s") var stream_reveal_speed := 20.0
@export_range(0.0, 100.0, 0.5, "suffix:m") var cull_buffer := 8.0

@export_group("Rain Fields")
@export var rain_near_count := 24576
@export var rain_far_count := 49152
@export var rain_near_radius := 24.0
@export var rain_far_radius := 96.0
@export var rain_near_height := 32.0
@export var rain_far_height := 48.0
@export var rain_near_seed := 4371
@export var rain_far_seed := 9481
@export var rain_wind_response := 1.5
@export var rain_count_curve := 1.6
@export var rain_density_full := 0.15
@export var rain_active_threshold := 0.001
@export var rain_cull_padding := 1.0
@export var rain_speed := Vector2(10.0, 17.0)
@export var rain_width := Vector2(0.022, 0.048)
@export var rain_streak_length := Vector2(0.18, 0.46)
@export var rain_far_width_multiplier := 1.8
@export var rain_near_fade := Vector2(0.6, 1.8)
@export var rain_far_fade := Vector2(14.0, 23.0)
@export var rain_radius_fade_start := 0.78
@export var rain_height_fade := Vector2(0.38, 0.5)
@export var rain_opacity := Vector2(0.24, 0.54)
@export var rain_taper_power := 0.7
@export var rain_line_width := Vector2(0.12, 0.32)
@export var rain_line_min_aa := 0.02
@export var rain_albedo := Vector3(0.63, 0.67, 0.69)
@export var rain_roughness := 1.0
@export var rain_backlight := 0.5

@export_group("Weather Shelter")
@export var cover_near_cell := 0.75
@export var cover_far_cell := 3.0
@export var cover_near_extent := 22.0
@export var cover_near_budget := 256
@export var cover_far_budget := 128
@export var cover_reset_height := 32.0
@export var cover_reset_distance := 48.0
@export var cover_roof_padding := 16.0

@export_group("Rain Splashes")
@export var splash_seed := 73813
@export var splash_queries := 8
@export var splash_count := 64
@export var splash_lifetime := 0.18
@export var splash_query_radius := 10.0
@export var splash_probe_above := 64.0
@export var splash_probe_below := 32.0
@export var splash_max_distance := 12.0
@export var splash_min_normal_y := 0.5
@export var splash_size := Vector2(0.07, 0.16)
@export var splash_initial_scale := 0.3
@export var splash_surface_offset := 0.015
@export var splash_ring_radius := 0.32
@export var splash_ring_width := Vector2(0.025, 0.10)
@export var splash_spoke_count := 5.0
@export var splash_spoke_power := 4.0
@export var splash_spoke_range := Vector2(0.4, 0.6)
@export var splash_albedo := Vector3(0.57, 0.61, 0.63)
@export var splash_roughness := 1.0
@export var splash_backlight := 0.5
@export var splash_opacity := 0.32

@export_group("Rain Audio")
@export var rain_start_db := -80.0
@export var rain_listener_height := 1.7
@export var rain_roof_probe := 80.0
@export var rain_roof_shelter := 0.85
@export var rain_shelter_speed := 2.0
@export var rain_open_cutoff_hz := 16000.0
@export var rain_sheltered_cutoff_hz := 1100.0
@export var rain_sheltered_gain := 0.2
@export var rain_gain := 0.7
@export var rain_gain_floor := 0.0001
## Light and heavy beds, in crossfade order.
@export var rain_loops: Array[AudioStream] = [preload("res://assets/audio/weather/rain_light.wav"), preload("res://assets/audio/weather/rain_heavy.wav")]

@export_group("Weather Ambience")
@export var ambience_fog_wait := 1.0
@export var ambience_rain_wait := 1.0
@export var ambience_fog_distance := 0.5
@export var ambience_fog_gain_db := -6.0

@export_group("Outdoor Fog")
@export var fog_density := 1.0
@export var fog_height_density := 0.0
@export var fog_sun_scatter := 0.0
@export var fog_sky_affect := 1.0
@export var fog_light_energy := 1.0
@export var volume_sky_affect := 1.0
@export var volume_detail_spread := 2.0
@export var volume_anisotropy := 0.0
@export var volume_ambient_inject := 0.08
@export var volume_temporal_reprojection := false
@export var fog_begin_limit_ratio := 0.5
@export var fog_horizon_color := Color("535c5b")
@export var fog_zenith_blend := 0.7
@export var fog_sun_dimming := 0.85
## Daylight that heavy fog scatters onto everything from all sides, added to the ambient light.
@export var heavy_fog_ambient := 0.45
@export var fog_sun_min_scattering := 0.15
@export var rain_horizon_dimming := 0.2
@export var rain_zenith_dimming := 0.3
@export var rain_ambient_dimming := 0.04
@export var rain_sun_dimming := 0.90
@export var rain_cloud_cover := 0.3
@export var rain_sun_disk_dimming := 0.95

@export_group("Local Mist Volumes")
## Candidate puffs per tile side. Each candidate is dropped on reserved
## ground, roads and site lots, or becomes a river puff over water.
@export_range(1, 4) var mist_grid := 2
@export var mist_position_jitter := 9.0
@export var mist_road_clearance := 12.0
## Puffs within this distance of a road use the near size.
@export var mist_near_road := 60.0
@export var mist_near_size := Vector3(70, 16, 78)
@export var mist_far_size := Vector3(100, 20, 100)
@export var mist_height_probe := 16.0
@export var mist_ground_offset := 4.0
@export var mist_river_offset := 3.0
@export var mist_river_size := Vector3(160, 18, 90)
@export var mist_court_clearance := 4.0
@export var mist_border_start := 0.12
@export var mist_height_fade := Vector2(0.18, 0.98)
@export var mist_noise_scale := Vector3(0.035, 0.09, 0.035)
@export var mist_noise_speed := 0.006
@export var mist_wisp_threshold := Vector2(0.20, 0.78)
@export var mist_torn_threshold_shift := Vector2(0.35, 0.1)
@export var mist_wisp_density := Vector2(0.18, 0.80)
@export var mist_wetness_density := Vector2(0.65, 1.0)
@export var mist_albedo := Vector3(0.66, 0.72, 0.69)

## Deviation changes presentation without creating natural fog or consuming RNG.
static func visual_conditions(natural: Vector3, deviation: float) -> Vector3:
	var conditions := natural
	conditions.x *= 1.0 - clampf(deviation / WorldWeather.FOG_LIGHT, 0.0, 1.0)
	conditions.z = maxf(conditions.z, deviation)
	return conditions

## Weather can thicken the permanent haze, never extend its visibility horizon.
## Dust (0 to 1, from WorldWind at the camera) works the same way: the nearer
## of the fog and dust ends wins, and `dust_mix` is dust's share of the color.
## A storm surge (0 to 1) pulls the dust end in further; without dust it does nothing.
## This sample is independent of camera, rendering quality and simulation state.
func mist(conditions: Vector3, dust := 0.0, surge := 0.0) -> Dictionary:
	var clear := clampf(conditions.x, 0.0, 1.0)
	var fog := clampf(conditions.z, WorldWeather.FOG_NONE, WorldWeather.FOG_HEAVY)
	var light := clampf(fog / WorldWeather.FOG_LIGHT, 0.0, 1.0)
	var medium := clampf((fog - WorldWeather.FOG_LIGHT) / (WorldWeather.FOG_MEDIUM - WorldWeather.FOG_LIGHT), 0.0, 1.0)
	var heavy := heavy_fog(fog)
	# Local drifting mist fades before the denser weather haze takes over, so
	# scattering cannot reveal geometry already concealed by distance fog.
	var volume_weight := (1.0 - clear) * (1.0 - light)
	var dust_level := clampf(dust, 0.0, 1.0)
	var dust_pull := pow(dust_level, dust_curve)
	var weather_begin_at := lerpf(lerpf(landscape_begin, clear_begin, clear), weather_begin, light)
	var weather_end_at := minf(landscape_end, lerpf(lerpf(lerpf(landscape_end, light_end, light), medium_end, medium), heavy_end, heavy))
	var fog_share := fog / WorldWeather.FOG_HEAVY
	return {
		"depth_begin": minf(weather_begin_at, lerpf(weather_begin_at, dust_begin, dust_pull)),
		"depth_end": minf(weather_end_at, lerpf(landscape_end, dust_end * (1.0 - dust_surge_reach * clampf(surge, 0.0, 1.0)), dust_pull)),
		"weather_end": weather_end_at,
		"depth_curve": distance_curve,
		"white_strength": white_strength,
		# Dust scattering lets headlights and lamps draw beams in a dust storm.
		"global_density": (global_density + conditions.y * rain_density) * volume_weight + dust_volume_density * dust_level,
		"local_density": local_density * volume_weight,
		"dust_mix": 0.0 if dust_level <= 0.0 else dust_level * dust_level / (dust_level + fog_share),
	}

## Pulls a mist() sample in around a relay station; the nearer haze always wins.
## `scale` is the station's own reach and `wall` a passing sand wall.
func relay_mist(sample: Dictionary, amount: float, forest: float, scale := 1.0, wall := 0.0) -> void:
	var reach := relay_reach(forest, scale).lerp(relay_wall_reach, clampf(wall, 0.0, 1.0))
	var near := clampf(amount, 0.0, 1.0)
	sample.depth_begin = minf(sample.depth_begin, lerpf(sample.depth_begin, reach.x, near))
	sample.depth_end = minf(sample.depth_end, lerpf(landscape_end, reach.y, near))

## Start and end of the haze at a station's own reach, before any sand wall.
func relay_reach(forest: float, scale := 1.0) -> Vector2:
	return relay_open.lerp(relay_forest, clampf(forest, 0.0, 1.0)) * scale

## Daylight color of the air around a relay station. The place sets the hue; the
## sky only makes it a little brighter or darker, so the air never seems to glow.
func relay_air_color(conditions: Vector3, sand: float, dust: Color) -> Color:
	var hue := relay_color.lerp(dust * (relay_color.get_luminance() / maxf(dust.get_luminance(), 0.001)), sand * relay_tint)
	var light := lerpf(overcast_day_color.get_luminance(), clear_day_color.get_luminance(), clampf(conditions.x, 0.0, 1.0) * relay_clear_glow)
	light *= 1.0 - clampf(conditions.y / 2.0, 0.0, 1.0) * relay_rain_dimming
	return Color(hue * (light / maxf(hue.get_luminance(), 0.001)), 1.0)

## All weather keeps an opaque terminal horizon, but its daylight color and
## foreground illumination still identify clear skies, cloud cover and fog.
func day_color(conditions: Vector3) -> Color:
	var clear := clampf(conditions.x, 0.0, 1.0)
	var light := clampf(conditions.z / WorldWeather.FOG_LIGHT, 0.0, 1.0)
	return overcast_day_color.lerp(clear_day_color, clear).lerp(day_mist_color, light).lerp(heavy_mist_color, heavy_fog(conditions.z))

## 0 up to medium weather fog, 1 at heavy.
static func heavy_fog(fog: float) -> float:
	return clampf((fog - WorldWeather.FOG_MEDIUM) / (WorldWeather.FOG_HEAVY - WorldWeather.FOG_MEDIUM), 0.0, 1.0)

## Volume depth is view-axis based; keep its integration inside radial haze,
## including wide-angle screen corners and a temporarily shortened horizon.
## Dust lengthens it toward dust_volume_end_ratio; it stays inside the haze end.
## Downwind speed of the ground mist in m/s for a local wind speed.
func mist_drift_speed(wind_speed: float) -> float:
	return mist_drift_floor + mist_drift_share * maxf(wind_speed, 0.0)

## How torn the ground mist is, 0 (still air) to 1, for a local wind speed.
func mist_torn(wind_speed: float) -> float:
	return smoothstep(mist_tear_start, maxf(mist_tear_full, mist_tear_start + 0.01), wind_speed)

## The lit mist reaches farther than the plain scattering. The range is measured along the
## view axis and the haze from the eye: `corner` is how much farther the view's corners look,
## and past the haze end the mist would draw hidden shapes there.
func lit_mist_length(depth_end: float, corner := 1.0) -> float:
	return maxf(0.1, minf(volume_max_length, depth_end * minf(lit_mist_end_ratio, 0.98 / maxf(corner, 1.0))))

static func view_corner(fov: float, aspect: float) -> float:
	var up := tan(deg_to_rad(fov) * 0.5)
	return Vector3(1.0, up, up * aspect).length()

func volume_length(depth_end: float, dust := 0.0) -> float:
	var ratio := lerpf(volume_end_ratio, maxf(volume_end_ratio, dust_volume_end_ratio), clampf(dust, 0.0, 1.0))
	return maxf(0.1, minf(volume_max_length, depth_end * ratio))
