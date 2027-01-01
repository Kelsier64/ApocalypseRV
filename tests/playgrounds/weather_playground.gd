extends Node3D
## Judge the weather in the generated world: rain, fog, sky and time of day,
## the roof keeping rain and dust out of the cabin, rain leaning in the wind,
## and the dust haze, grit and clouds a strong wind raises. Play with the
## normal controls; everything else is in the Esc Playground tab.

const SCENARIOS := ["Roadside", "Cabin", "Driver seat", "Dust storm", "Thunderstorm", "Moonlit drive", "Forest to sand", "Deadwood", "Deadwood fog"]
## Seed 42, facing the same riverbank. The fog start is inside the spawn
## distance band of the natural encounter in cell (3, -5).
const SAND_ROUTE := {
	"Forest to sand": Vector2(5216, 6260),
	"Deadwood": Vector2(5136, 6637),
	"Deadwood fog": Vector2(5176, 6451),
}
const WEATHERS := RVTerminalCommands.WEATHER_PRESETS
const START_WEATHER := "overcast"
const START_HOUR := 12.0
const METRICS_SECONDS := 5.0
## Playground tab rows: label, profile property, min, max, step.
const DUST_TUNING := [
	["Haze reach (m)", &"dust_end", 42.0, 230.0, 1.0],
	["Surge pull-in", &"dust_surge_reach", 0.0, 0.7, 0.05],
	["Beam haze", &"dust_volume_density", 0.0, 0.05, 0.001],
	["Sheet opacity", &"dust_sheet_opacity", 0.0, 4.0, 0.1],
	["Sheet gaps", &"dust_sheet_clump", 0.0, 1.0, 0.05],
	["Gust wall", &"dust_gust_wall", 0.0, 4.0, 0.1],
	["Sun glow", &"dust_sun_glow", 0.0, 1.5, 0.05],
	["Billow density", &"dust_billow_density", 0.0, 0.9, 0.01],
	["Billow coverage", &"dust_billow_coverage", 0.0, 1.0, 0.05],
	["Billow size (m)", &"dust_billow_scale", 4.0, 60.0, 1.0],
	["Billow height (m)", &"dust_billow_height", 0.5, 10.0, 0.25],
	["Cloud opacity", &"dust_cloud_opacity", 0.0, 8.0, 0.25],
]
## Ground mist rides the wind; same row layout as DUST_TUNING.
const MIST_TUNING := [
	["Mist drift floor (m/s)", &"mist_drift_floor", 0.0, 2.0, 0.05],
	["Mist drift share", &"mist_drift_share", 0.0, 0.5, 0.01],
	["Mist tears from (m/s)", &"mist_tear_start", 0.0, 20.0, 0.5],
	["Mist torn at (m/s)", &"mist_tear_full", 1.0, 30.0, 0.5],
	["Mist tear", &"mist_tear", 0.0, 1.0, 0.05],
]
## Moonlight; same row layout as DUST_TUNING.
const MOON_TUNING := [
	["Moonlight", &"moon_energy", 0.0, 0.4, 0.005],
	["Glow in the cloud", &"moon_glow_energy", 0.0, 0.4, 0.005],
	["Slowest fade (s)", &"moon_fade_seconds", 1.0, 40.0, 1.0],
	["Cloud drift", &"moon_drift_floor", 0.0, 4.0, 0.05],
	["Drift per m/s", &"moon_drift_share", 0.0, 0.5, 0.005],
]
## Crosswind rows on the RV handling profile; same row layout as DUST_TUNING.
const CROSSWIND_TUNING := [
	["Side area (m²)", &"crosswind_side_area", 0.0, 60.0, 1.0],
	["Side coefficient", &"crosswind_coefficient", 0.0, 2.0, 0.05],
	["Force cap (N)", &"crosswind_max_force", 0.0, 30000.0, 500.0],
	["Wheel shake (rad)", &"crosswind_shake_angle", 0.0, 0.2, 0.005],
]
## Playground "Dust style": sheets, clouds and billows on or off; the first
## matches the game. The haze and the grit are always on.
const DUST_STYLES := {"Sheets only": [true, true, false], "Sheets and billows": [true, true, true], "Billows only": [false, false, true], "Haze only": [false, false, false]}
## Thunderstorm buttons: distance from overhead (0) to the edge of the storm (1).
const STRIKES := {"Close strike": 0.05, "Strike in view": 0.4, "Distant strike": 0.85}
## Agent-only --capture: distances in metres from which to shoot the RV's side.
const CAPTURE_DISTANCES := [6.0, 12.0, 20.0]
const Gallery := preload("support/gallery_capture.gd")

var controls := PlaygroundControls.new()
var main: Node3D
var clock: WorldClock
var rv: Chassis
var player: CharacterBody3D
var _weather := WEATHERS.keys().find(START_WEATHER)
var _moon_cover := 0.3
var _metrics_elapsed := 0.0
var _frames := 0
var _frame_total := 0.0
var _max_rays := 0


func _ready() -> void:
	if Gallery.active(): Gallery.prepare(get_window())
	get_window().title = "ApocalypseRV - Weather"
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	var world_seed := 42
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="): world_seed = argument.trim_prefix("--seed=").to_int()
	if scenario in SAND_ROUTE: world_seed = 42
	print("PLAYGROUND scenario=%s seed=%d" % [scenario, world_seed])
	main = load("res://world/test_world.tscn").instantiate()
	var generator := main.get_node("WorldGenerator")
	generator.world_seed = world_seed
	generator.profile = WorldProfile.new()
	# Park on the road and stream the world around the RV from the first frame.
	var field := WorldField.new(world_seed, generator.profile)
	var frame: Transform3D
	if scenario in SAND_ROUTE:
		var p: Vector2 = SAND_ROUTE[scenario]
		frame = Transform3D(Basis(Vector3.UP, deg_to_rad(168.0)), Vector3(p.x, field.height_at(p.x, p.y), p.y))
		for child in main.get_children():
			if child is Item: child.free()
	else:
		frame = preload("res://tests/support/open_road_probe.gd").frame(field, 12.0)
	main.get_node("NewRv").transform = Transform3D.IDENTITY
	rv = main.get_node("NewRv/Chassis")
	# Crosswind sliders edit a copy, so Restart returns to the profile's values.
	rv.handling_profile = rv.handling_profile.duplicate()
	rv.transform = frame
	rv.position.y += 1.8
	player = main.get_node("Player")
	player.position = rv.position + frame.basis.x * 4.0
	if scenario != "Deadwood fog": get_tree().node_added.connect(_remove_monster)
	add_child(main)
	clock = main.get_node("WorldClock")
	# Tuning sliders edit a copy, so Restart returns to the profile's values.
	clock.atmosphere = clock.atmosphere.duplicate()
	# Weather stays where the Playground tab puts it. The clock runs so gusts move.
	clock.weather_running = false
	clock.set_time(1, 17.5 if scenario == "Thunderstorm" else START_HOUR)
	# Weather presets start a new segment, which would reroll natural wind.
	clock.wind.set_override(WorldWind.STRONG)
	if scenario == "Thunderstorm":
		_weather = WEATHERS.keys().find("heavy_rain")
	elif scenario == "Moonlit drive":
		_weather = WEATHERS.keys().find("clear")
		clock.wind.set_override(WorldWind.BREEZE)
		clock.atmosphere.moon_enabled = true
		clock.moon.override_cover = _moon_cover
	elif scenario == "Deadwood fog":
		_weather = WEATHERS.keys().find("medium_fog")
		clock.wind.set_override(WorldWind.BREEZE)
	elif scenario == "Dust storm":
		# Clear and dry: a gale over the driest landform, wherever the RV parked.
		_weather = WEATHERS.keys().find("clear")
		clock.wind.set_override(WorldWind.GALE)
		clock.landform_override = _driest_landform()
	_apply_weather()
	# After the weather, so the night opens with its moonlight already there. On the
	# default seed the moon stands in a gap at this hour of the second night.
	if scenario == "Moonlit drive": clock.set_time(2, 22.0)
	rv.handbrake = true
	rv.set_gear(0)
	if scenario != "Deadwood fog":
		for enemy in get_tree().get_nodes_in_group(Groups.MONSTERS): enemy.queue_free()
	_build_controls(scenario)
	await main.wait_for_play()
	# Let the chassis settle on its wheels before placing the player on or in it.
	for i in range(Engine.physics_ticks_per_second): await get_tree().physics_frame
	await _place_player("Driver seat" if scenario in ["Moonlit drive", "Forest to sand", "Deadwood fog"] else scenario)
	if scenario in SAND_ROUTE: print("SAND_ROUTE start=", rv.global_position, " ground=", _landform_text())
	if Gallery.active():
		rv.headlights_requested = true
		_stand_beside(8.5)
		await get_tree().create_timer(3.0).timeout
		await Gallery.finish(get_window())
	elif "--capture" in OS.get_cmdline_user_args(): _capture()


func _place_player(scenario: String) -> void:
	var aisle := rv.to_global(Vector3(0.25, rv.get_node("Audio").CABIN.position.y + 0.1, 1.65))
	player.velocity = Vector3.ZERO
	match scenario:
		"Cabin", "Driver seat":
			player.global_position = aisle
			player.rotation.y = rv.global_rotation.y
			if scenario == "Driver seat":
				await get_tree().physics_frame
				rv.set_engine_running(true)
				rv.get_node("DriverSeat").interact_hold(player)
		"Deadwood":
			_stand_beside(4.5)
			player.rotation.y = rv.global_rotation.y - PI / 4.0
		"Thunderstorm":
			_stand_beside(12.0)
		_:
			_stand_beside(3.6)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Stands the player on the ground this far out from the RV's side, facing it.
func _stand_beside(distance: float) -> void:
	var beside := rv.to_global(Vector3(distance, 0.0, 1.65))
	var ground: float = main.get_node("WorldGenerator").field.height_at(beside.x, beside.z)
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(beside.x, ground + 0.1, beside.z)
	player.rotation.y = rv.global_rotation.y + PI / 2.0


func _build_controls(scenario: String) -> void:
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	if scenario in SAND_ROUTE:
		controls.note("Seed 42. Follow the starting heading toward the riverbank at X 5066, Z 6969. Stop before the drop. Select Deadwood fog for a fresh approach with monsters enabled. Other scenarios remove monsters.")
		controls.readout("RV X / Z", func(): return "%.0f / %.0f" % [rv.global_position.x, rv.global_position.z])
	else:
		controls.note("Walk, board the RV or drive. Monsters are removed. Turn on Natural weather to let the weather change.")
	controls.section("Weather")
	controls.choice("Weather", PackedStringArray(WEATHERS.keys().map(func(key: String) -> String: return key.capitalize())), _weather, func(index: int) -> void:
		_weather = index
		_apply_weather())
	if scenario == "Thunderstorm":
		controls.note("Each button strikes one second later, in front of where you look. Close the menu to see it. Left alone, strikes come in bursts with lulls of a minute or two. Needs heavy rain.")
		for strike: String in STRIKES:
			controls.button(strike, func() -> void: _replay_strike(STRIKES[strike]))
		controls.button("Close strike behind you", func() -> void: _replay_strike(STRIKES["Close strike"], PI))
	controls.toggle("Natural weather", false, func(on: bool) -> void: clock.weather_running = on)
	controls.button("Next weather segment", func() -> void:
		clock.weather.advance(clock.weather.remaining)
		clock.apply_time())
	controls.readout("Now", func() -> String: return clock.weather.description())
	controls.section("Time")
	controls.toggle("Clock runs", true, func(on: bool) -> void: clock.running = on)
	controls.slider("Hour", 0.0, 24.0, 0.25, clock.hour_of_day(), func(hour: float) -> void: clock.set_time(clock.day_number(), fmod(hour, 24.0)))
	controls.readout("Clock", func() -> String: return "Day %d, %02d:%02d" % [clock.day_number(), floori(clock.hour_of_day()), floori(fmod(clock.hour_of_day(), 1.0) * 60.0)])
	controls.section("Moon")
	if scenario == "Moonlit drive": controls.note("Starts at 22:00 with the headlights off. Drive slowly by the outline of the road, and look up to see the next cloud coming.")
	controls.toggle("Moonlight on (off in the game)", clock.atmosphere.moon_enabled, func(on: bool) -> void: clock.atmosphere.moon_enabled = on)
	controls.choice("Cloud over the moon", PackedStringArray(["Natural", "Set by the slider"]), int(clock.moon.override_cover >= 0.0), func(index: int) -> void:
		clock.moon.override_cover = _moon_cover if index == 1 else -1.0)
	controls.slider("Cloud cover", 0.0, 1.0, 0.05, _moon_cover, func(value: float) -> void:
		_moon_cover = value
		if clock.moon.override_cover >= 0.0: clock.moon.override_cover = value)
	controls.button("Next night", func() -> void: clock.set_time(clock.day_number() + 1, 22.0))
	for row: Array in MOON_TUNING:
		var moon_property: StringName = row[1]
		controls.slider(row[0], row[2], row[3], row[4], clock.atmosphere.get(moon_property), func(value: float) -> void: clock.atmosphere.set(moon_property, value))
	controls.readout("Moon", func() -> String: return "%.0f deg up, cover %.2f, open %.2f, light on the ground %.2f" % [rad_to_deg(asin(WorldMoon.direction(clock.sun_direction()).y)), clock.moon.cover, clock.moon.gap, clock.moon.light()])
	controls.section("Wind")
	controls.note("Wind starts overridden so weather changes do not reroll it. Landform sets the ground the dust reads, wherever you are. Natural strength follows the weather's fog: medium and heavy fog keep it at a breeze or less. Wind across the RV pushes it toward the lee side and leans it, and gusts shake the steering wheel; drive straight, corner and park across the wind to feel it.")
	var tiers := PackedStringArray(["Natural"])
	for tier: String in WorldWind.DESCRIPTIONS: tiers.append(tier)
	controls.choice("Strength", tiers, clock.wind.override_tier + 1, func(index: int) -> void:
		clock.wind.set_override(index - 1)
		clock.apply_time())
	controls.slider("Heading (deg)", 0.0, 359.0, 1.0, 0.0, func(value: float) -> void: clock.wind.override_heading = deg_to_rad(value))
	controls.button("Natural heading", func() -> void: clock.wind.override_heading = NAN)
	var kinds := PackedStringArray(["Where you are"])
	for kind: String in TerrainLandforms.KINDS: kinds.append(kind.capitalize())
	controls.choice("Landform", kinds, clock.landform_override + 1, func(index: int) -> void: clock.landform_override = index - 1)
	controls.readout("Wind", func() -> String: return "%s (strength %.2f)" % [clock.wind.description(), clock.wind.strength()])
	controls.readout("Speed / gust", func() -> String: return "%.1f m/s / %.2f" % [clock.wind_velocity.length(), clock.wind.gust(clock.elapsed_seconds)])
	controls.readout("Heading", func() -> String: return "%03d deg" % (roundi(rad_to_deg(clock.wind.heading(clock.elapsed_seconds))) % 360))
	controls.readout("Ground", _landform_text)
	controls.readout("RV crosswind", func() -> String: return "%.1f kN, lean %.1f deg, wheel shake %.2f" % [rv.wind_load.force.length() / 1000.0, rad_to_deg(asin(clampf(rv.global_basis.x.y, -1.0, 1.0))), rv.wind_load.shake])
	controls.readout("Dust", func() -> String: return "%.2f with gusts, haze %.2f, haze ends at %d m, surge %.2f, gust wall %.2f" % [clock.dust, clock.haze_dust, roundi(clock.environment.fog_depth_end), clock.dust_surge, (clock.get_node("WeatherDust") as WeatherDust).wall])
	controls.readout("Ground mist", func() -> String: return "torn %.2f, drifts %.1f m/s" % [clock.mist_torn, clock.atmosphere.mist_drift_speed(clock.wind_velocity.length())])
	var lit := clock.atmosphere.lit_mist_depth
	controls.toggle("Lit mist in weather fog", true, func(on: bool) -> void: clock.atmosphere.lit_mist_depth = lit if on else 0.0)
	controls.section("Ground mist tuning")
	controls.note("Low white mist banks off the road, only with Forward+ and fog quality on, and only under cloud without fog (Overcast, Rain, Heavy rain). They drift downwind and the wind tears them into wisps. The distance haze never moves with the wind.")
	for row: Array in MIST_TUNING:
		var mist_property: StringName = row[1]
		controls.slider(row[0], row[2], row[3], row[4], clock.atmosphere.get(mist_property), func(value: float) -> void: clock.atmosphere.set(mist_property, value))
	controls.section("Dust tuning")
	controls.note("The haze is a faint brown backdrop; the sheets block the view close up and the clouds roll past farther out. Billows are rolling 3D dust you can stand in, only with Forward+ and fog quality on. A strong gust thickens the sheets into a wall. The storm comes in waves a little over a minute apart: in a surge the haze closes in and walls come more often. Dust colour follows the biome. Haze only leaves just the haze and the grit. Values are at full dust and last until Restart; Log values prints them to the log so they can go into the atmosphere profile.")
	controls.choice("Dust style", PackedStringArray(DUST_STYLES.keys()), 0, _set_dust_style)
	var profile := clock.atmosphere
	for row: Array in DUST_TUNING:
		var property: StringName = row[1]
		controls.slider(row[0], row[2], row[3], row[4], profile.get(property), func(value: float) -> void: profile.set(property, value))
	controls.button("Log values", func() -> void: print("DUST TUNING ", _dust_tuning_text()))
	controls.section("Crosswind tuning")
	controls.note("Side force grows with the square of the wind across the RV, up to the cap. Push height above the floor leans the body; push ahead of the centre (negative) turns the nose downwind. Values last until Restart; Log values prints them for the handling profile.")
	var handling := rv.handling_profile
	for row: Array in CROSSWIND_TUNING:
		var handling_property: StringName = row[1]
		controls.slider(row[0], row[2], row[3], row[4], handling.get(handling_property), func(value: float) -> void: handling.set(handling_property, value))
	controls.slider("Push height (m)", -0.5, 3.0, 0.05, handling.crosswind_center.y, func(value: float) -> void: handling.crosswind_center.y = value)
	controls.slider("Push ahead/behind (m)", -3.0, 3.0, 0.1, handling.crosswind_center.z, func(value: float) -> void: handling.crosswind_center.z = value)
	controls.button("Log crosswind values", func() -> void:
		var parts := PackedStringArray()
		for row: Array in CROSSWIND_TUNING: parts.append("%s=%s" % [row[1], snappedf(handling.get(row[1]), 0.001)])
		parts.append("crosswind_center=%s" % handling.crosswind_center)
		print("CROSSWIND TUNING ", " ".join(parts)))
	controls.section("RV")
	controls.note("A broken roof lets rain and dust into the cabin. It stays broken; Restart brings it back.")
	controls.button("Break middle roof", func() -> void:
		var roof := rv.get_node_or_null("RoofMiddle")
		if roof != null: roof.take_damage(100000.0))
	controls.section("Rain cost")
	controls.readout("Drops submitted", func() -> String: return str(_rain().visible_drops))
	controls.readout("Dust particles", func() -> String: return str((clock.get_node("WeatherDust") as WeatherDust).visible_particles))
	controls.readout("Cover rays", func() -> String: return str(_rain().rays_last_tick))
	controls.readout("Frame", func() -> String: return "%.1f ms" % (1000.0 / maxf(Engine.get_frames_per_second(), 1.0)))


func _dust_tuning_text() -> String:
	var parts := PackedStringArray()
	for row: Array in DUST_TUNING + MIST_TUNING: parts.append("%s=%s" % [row[1], snappedf(clock.atmosphere.get(row[1]), 0.001)])
	return " ".join(parts)


## Shoots each --dust-tune variant into .godot/weather-captures and quits: the
## RV's side from each CAPTURE_DISTANCES, then the cabin forward and aft.
## A variant lists the DUST_TUNING values in order, comma separated; variants
## are separated by semicolons. Without one it shoots the profile as is.
## --hour=H sets the time of day first; --dust-style=N picks a DUST_STYLES entry.
func _capture() -> void:
	if PlaygroundControls.scenario(SCENARIOS[0]) == "Thunderstorm":
		await _capture_strikes()
		return
	var variants: Array = [[]]
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--dust-tune="):
			variants = Array(argument.trim_prefix("--dust-tune=").split(";")).map(func(text: String) -> PackedFloat64Array: return text.split_floats(","))
		if argument.begins_with("--hour="):
			clock.set_time(1, argument.trim_prefix("--hour=").to_float())
		if argument.begins_with("--dust-style="):
			_set_dust_style(argument.trim_prefix("--dust-style=").to_int())
	var folder := ProjectSettings.globalize_path("res://.godot/weather-captures")
	DirAccess.make_dir_recursive_absolute(folder)
	await get_tree().create_timer(3.0).timeout
	# All outside shots first: boarding once keeps the RV where it settled.
	for index in range(variants.size()):
		_set_dust_tuning(variants[index])
		for shot in range(CAPTURE_DISTANCES.size()):
			_stand_beside(CAPTURE_DISTANCES[shot])
			await _shoot(folder, index, shot)
		print("CAPTURE %02d dust=%.2f haze_end=%.1f %s" % [index, clock.dust, clock.environment.fog_depth_end, _dust_tuning_text()])
	await _place_player("Cabin")
	for index in range(variants.size()):
		_set_dust_tuning(variants[index])
		player.rotation.y = rv.global_rotation.y
		await _shoot(folder, index, CAPTURE_DISTANCES.size())
		player.rotation.y = rv.global_rotation.y + PI
		await _shoot(folder, index, CAPTURE_DISTANCES.size() + 1)
	get_tree().quit()


## turn is measured from the view, so 0 strikes in front and PI behind.
func _replay_strike(distance: float, turn := 0.0) -> void:
	if clock.weather.sample().y < WeatherThunder.HEAVY_RAIN: return
	var view := -get_viewport().get_camera_3d().global_basis.z
	clock.thunder.replay(atan2(view.x, view.z) + turn, distance)


## Three strikes at each distance at the peak of the flash, then one from behind
## and one from the cabin, by --hour= or the scenario's dusk.
func _capture_strikes() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hour="): clock.set_time(1, argument.trim_prefix("--hour=").to_float())
	var folder := ProjectSettings.globalize_path("res://.godot/weather-captures")
	DirAccess.make_dir_recursive_absolute(folder)
	await get_tree().create_timer(3.0).timeout
	var shots: Array[Vector2] = []
	for distance: float in STRIKES.values():
		for i in range(3): shots.append(Vector2(distance, 0.0))
	shots.append(Vector2(STRIKES["Close strike"], PI))
	shots.append(Vector2(STRIKES["Close strike"], 0.5))
	for i in range(shots.size()):
		if i == shots.size() - 1:
			await _place_player("Cabin")
			await get_tree().create_timer(1.0).timeout
		_replay_strike(shots[i].x, shots[i].y)
		while clock.thunder.flash > 0.0: await get_tree().process_frame
		if i == 0: await _save_frame(folder.path_join("strike_before.png"))
		while clock.thunder.flash <= 0.0: await get_tree().process_frame
		await _save_frame(folder.path_join("strike_%02d.png" % i))
		print("CAPTURE strike %02d distance=%.2f flash=%.2f" % [i, shots[i].x, clock.thunder.flash])
	get_tree().quit()


func _save_frame(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _set_dust_tuning(values: PackedFloat64Array) -> void:
	for i in range(mini(values.size(), DUST_TUNING.size())): clock.atmosphere.set(DUST_TUNING[i][1], values[i])


func _set_dust_style(index: int) -> void:
	var style: Array = DUST_STYLES.values()[index]
	var dust := clock.get_node("WeatherDust") as WeatherDust
	dust.show_sheets = style[0]
	dust.show_clouds = style[1]
	dust.show_billows = style[2]


func _shoot(folder: String, variant: int, shot: int) -> void:
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join("%02d_%d.png" % [variant, shot]))


func _apply_weather() -> void:
	clock.weather.set_weather(WEATHERS.values()[_weather], true)
	clock.apply_time()


func _rain() -> WeatherRain:
	return clock.get_node("WeatherRain") as WeatherRain


func _remove_monster(node: Node) -> void:
	if node is Monster: node.queue_free.call_deferred()


func _driest_landform() -> int:
	var driest := 0
	for kind in range(TerrainLandforms.KINDS.size()):
		if WorldWind.dryness_for(BiomeMap.BiomeBlend.single(kind)) > WorldWind.dryness_for(BiomeMap.BiomeBlend.single(driest)): driest = kind
	return driest


func _landform_text() -> String:
	var viewer := get_viewport().get_camera_3d()
	if viewer == null: return "-"
	var biome := clock.biome_at(viewer.global_position)
	if biome == null: return "-"
	var kind := BiomeCatalog.biomes()[biome.dominant()].display_name
	return "%s, dryness %.2f, exposure %.2f" % [kind, WorldWind.dryness_for(biome), WorldWind.exposure_for(biome)]


## Logs rain cost every few seconds so runs can be compared from the log.
func _process(delta: float) -> void:
	if clock == null: return
	_metrics_elapsed += delta
	_frames += 1
	_frame_total += delta
	_max_rays = maxi(_max_rays, _rain().rays_last_tick)
	if _metrics_elapsed < METRICS_SECONDS: return
	print("WEATHER METRICS ", clock.weather.description(), " dust=", snappedf(clock.dust, 0.01), " haze_dust=", snappedf(clock.haze_dust, 0.01), " submitted_particles=", _rain().visible_drops, " dust_particles=", (clock.get_node("WeatherDust") as WeatherDust).visible_particles, " max_rays=", _max_rays, " frame_ms=", snappedf(_frame_total * 1000.0 / _frames, 0.01))
	_metrics_elapsed = 0.0
	_frames = 0
	_frame_total = 0.0
	_max_rays = 0


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_remove_monster): get_tree().node_added.disconnect(_remove_monster)
