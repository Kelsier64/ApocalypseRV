extends "res://world/world_base.gd"
## The lighthouse giant at night in the generated world: watch the beam from afar, get
## caught on foot or in the RV, shake it off behind real trees and hills, and take a stomp.
## Production terrain, giant, player and RV; everything else is in the Esc Playground tab.
##
## --seed=N picks the world. --capture shoots the review views; --cost measures the beam
## with several giants.

const OPEN_SITES := preload("res://tests/support/open_sites.gd")
const Gallery := preload("support/gallery_capture.gd")
const GIANT := preload("res://enemies/lighthouse_giant/lighthouse_giant.tscn")
## The giant appears where a real run would put it, by the game's own distance and ground rules.
const GAME := "As in the game"
const SCENARIOS := [GAME, "On foot", "Driver seat", "Stomp on the RV"]
## Distance of the giant from the player in the staged scenarios.
const DISTANCES := {"On foot": 70.0, "Driver seat": 110.0, "Stomp on the RV": 14.0}
const NEAR := 45.0
const MIDDLE := 150.0
const START_HOUR := 23.0
const SEED := 42
## The start is this far from the opening station, where the game allows giants.
const START_RING := Vector2(1800.0, 3200.0)
const CAPTURES := "res://.godot/lighthouse-captures"
## Edited slider values per difficulty. Plain numbers only: a scripted resource kept in
## Engine metadata crashes the engine on exit.
const TUNING_META := &"lighthouse_giant_tuning"
const LEVEL_META := &"lighthouse_giant_level"
const SEED_META := &"lighthouse_giant_seed"
## Slider rows: label, setting, minimum, maximum, step.
const DIFFICULTY_SLIDERS := [
	["Sweep pace (deg/s)", &"sweep_speed_degrees", 5.0, 40.0, 1.0],
	["Swings across a survivor", &"sweep_near_chance", 0.0, 1.0, 0.05],
	["Patrol moves your way (m per leg)", &"patrol_drift", 0.0, 200.0, 5.0],
	["Notice light or sound, near (s)", &"notice_near_seconds", 0.1, 3.0, 0.05],
	["Notice light or sound, far (s)", &"notice_far_seconds", 0.5, 6.0, 0.1],
	["Beam stops on dark (s)", &"suspect_dark_seconds", 0.02, 1.0, 0.02],
	["Pause before it turns back (s)", &"suspect_pause", 0.0, 2.0, 0.05],
	["Turning speed while looking (deg/s)", &"investigate_degrees", 10.0, 90.0, 1.0],
	["Width of the search (deg)", &"suspect_comb_degrees", 4.0, 40.0, 1.0],
	["Length of the search (s)", &"suspect_seconds", 2.0, 20.0, 0.5],
	["Lock, light on (s)", &"lock_lit_seconds", 0.1, 4.0, 0.1],
	["Lock, dark (s)", &"lock_dark_seconds", 0.1, 6.0, 0.1],
	["Chase on foot (m/s)", &"foot_chase_speed", 3.0, 9.0, 0.1],
	["Chase RV (m/s)", &"vehicle_chase_speed", 5.0, 20.0, 0.5],
	["Loses you, light on (s)", &"lose_lit_seconds", 1.0, 15.0, 0.5],
	["Loses you, dark (s)", &"lose_dark_seconds", 1.0, 15.0, 0.5],
	["Search after a chase (s)", &"search_seconds", 2.0, 30.0, 1.0],
	["Time to dodge a stomp (s)", &"stomp_foot_lock_seconds", 0.2, 1.2, 0.05],
	["Rest after a stomp (s)", &"stomp_recovery", 0.5, 4.0, 0.05],
	["Roof damage", &"stomp_panel_damage", 20.0, 240.0, 10.0],
]
const SHARED_SLIDERS := [
	["Lamp turn to each side (deg)", &"sweep_degrees", 60.0, 180.0, 5.0],
	["Light view to each side (deg)", &"light_view_degrees", 20.0, 180.0, 5.0],
	["Stomp wind-up (s)", &"stomp_windup", 0.6, 2.5, 0.05],
]

var controls := PlaygroundControls.new()
var start: Transform3D
var giant: LighthouseGiant
var scenario := ""
var _spawn_serial := 0
var _tuning: Array = []

@onready var clock: WorldClock = $WorldClock
@onready var generator: Node3D = $WorldGenerator
@onready var player: CharacterBody3D = $Player
@onready var rv: Chassis = $NewRv/Chassis

func _enter_tree() -> void:
	super._enter_tree()
	var world_seed := SEED
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): world_seed = arg.trim_prefix("--seed=").to_int()
	world_seed = Engine.get_meta(SEED_META, world_seed)
	var profile := WorldProfile.new()
	var field := WorldField.new(world_seed, profile)
	start = _pick_start(field)
	$WorldGenerator.world_seed = world_seed
	$WorldGenerator.profile = profile
	$WorldGenerator.restore_keys.assign(ChunkLayout.new().covering(AABB(start.origin, Vector3.ZERO).grow(60.0), profile))
	$NewRv/Chassis.transform = $NewRv.transform.affine_inverse() * Transform3D(start.basis, start.origin + Vector3.UP * 1.7)
	var beside := start * Vector3(4.5, 0, 2)
	$Player.transform = Transform3D(start.basis, Vector3(beside.x, field.height_at(beside.x, beside.z) + 0.3, beside.z))
	$WorldClock.running = false
	$WorldClock.weather_running = false

## A level stretch of road in giant country.
static func _pick_start(field: WorldField) -> Transform3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([field.world_seed, "lighthouse_giant_playground"])
	var opening := RelayDirectory.opening_point(field)
	var pose := Transform3D.IDENTITY
	for attempt in 60:
		pose = OPEN_SITES.road_pose(field, opening + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(START_RING.x, START_RING.y))
		if Vector2(pose.origin.x, pose.origin.z).distance_to(opening) < START_RING.x: continue
		var ahead := pose * Vector3(0, 0, -20)
		if absf(field.height_at(ahead.x, ahead.z) - pose.origin.y) < 0.6: break
	return pose

func _ready() -> void:
	super._ready()
	if Gallery.active(): Gallery.prepare(get_window())
	get_window().title = "ApocalypseRV - Lighthouse giant"
	scenario = PlaygroundControls.scenario(SCENARIOS[0])
	if scenario not in SCENARIOS: scenario = SCENARIOS[0]
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.set_time(1, START_HOUR)
	rv.current_fuel = rv.max_fuel * 0.65
	rv.current_power = rv.max_power * 0.72
	rv.handbrake = true
	rv.set_gear(0)
	if not await wait_for_play(): return
	for tick in Engine.physics_ticks_per_second: await get_tree().physics_frame
	print("PLAYGROUND scenario=%s seed=%d" % [scenario, generator.world_seed])
	_build_controls()
	if scenario in ["Driver seat", "Stomp on the RV"]:
		rv.get_node("DriverSeat").interact_hold(player)
	rv.headlights_requested = scenario == "Driver seat"
	if Gallery.active():
		player.set_physics_process(false)
		await _close_views()
	elif "--capture" in OS.get_cmdline_user_args(): _capture()
	elif "--cost" in OS.get_cmdline_user_args(): _measure_cost()
	else: await spawn_scenario()

func spawn_scenario() -> void:
	if scenario == GAME: await spawn_as_game()
	else: await spawn(DISTANCES[scenario])

## Where a run would place it: the game's distances and ground, from any side.
func spawn_as_game() -> void:
	await _spawn(func(field: WorldField, _attempt: int) -> Vector3:
		var point := _point(field, randf() * TAU, randf_range(SlenderSpeakerSpawns.FOREST_MIN_DISTANCE, SlenderSpeakerSpawns.FOREST_MAX_DISTANCE))
		return point if LighthouseGiantSpawns.static_valid(field, point) else Vector3.INF)

## A fresh giant about this far away, ahead of the player when the ground there allows.
func spawn(distance: float) -> void:
	await _spawn(func(field: WorldField, attempt: int) -> Vector3:
		var spread := minf(PI, deg_to_rad(4.0 * attempt))
		var side := -PI / 2.0 if scenario == "Stomp on the RV" else 0.0
		# Woods can fill the whole ring, so it widens with every miss.
		var point := _point(field, player.global_rotation.y + side + randf_range(-spread, spread), distance * (1.0 + 0.01 * attempt))
		var ground := field.surface(point.x, point.z)
		if is_finite(float(ground.water_height)) or ground.occupied: return Vector3.INF
		return point)

func _point(field: WorldField, yaw: float, distance: float) -> Vector3:
	var at := player.global_position + Vector3.FORWARD.rotated(Vector3.UP, yaw) * distance
	return Vector3(at.x, field.height_at(at.x, at.z), at.z)

## Replaces the giant. A hidden one holds its place until the terrain under it has streamed in.
func _spawn(choose: Callable) -> void:
	_spawn_serial += 1
	var serial := _spawn_serial
	for attempt in 120:
		var point: Vector3 = choose.call(generator.field, attempt)
		if not point.is_finite() or not LighthouseGiantSpawns.clear_of_trees(generator.field, point): continue
		_place(point)
		giant.visible = false
		giant.process_mode = Node.PROCESS_MODE_DISABLED
		var loaded := await _ground_loaded(point)
		if serial != _spawn_serial: return
		var stand := NavigationServer3D.map_get_closest_point(generator.giant_navigation_map, point)
		if not loaded or stand.distance_to(point) > 1.5: continue
		_place(stand + Vector3.UP * 0.1)
		var away := giant.global_position - player.global_position
		giant.rotation.y = randf() * TAU if scenario == GAME else atan2(away.x, away.z)
		giant.reset_after_restore()
		print("GIANT at %.0f m" % away.slide(Vector3.UP).length())
		return
	push_error("No ground for the giant here")

func _place(point: Vector3) -> void:
	for old in PressureSpawns.giants(generator): old.free()
	giant = GIANT.instantiate()
	giant.settings = tuning()[level_now()]
	giant.set_giant_navigation_map(generator.giant_navigation_map)
	giant.position = point
	WorldEntities.get_container(generator).add_child(giant)

func _ground_loaded(point: Vector3) -> bool:
	var layout: ChunkLayout = generator.layout
	var center := layout.at(point, generator.profile)
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		var missing := layout.span(center, center, 1)
		for entry: Dictionary in generator.active_chunks:
			if entry.node.giant_navigation_ready: missing.erase(entry.key)
		if missing.is_empty():
			# The navigation map takes the new regions in on its next updates.
			for tick in 4: await get_tree().physics_frame
			return true
		await get_tree().physics_frame
	return false

## Another stretch of another world.
func another_place() -> void:
	Engine.set_meta(SEED_META, randi() & 0xffff)
	controls.restart(scenario)

func giant_ready() -> bool: return is_instance_valid(giant) and giant.visible

func force_lock() -> void:
	if not giant_ready(): return
	var vehicle := LighthouseGiant.vehicle_around(player)
	giant.lock_on(vehicle if vehicle != null else player)

func _build_controls() -> void:
	add_child(controls)
	controls.scenarios(PackedStringArray(SCENARIOS), scenario)
	controls.section("Place")
	controls.note("The generated world without the other night encounters. Time and weather stand still.")
	controls.readout("World seed", func() -> String: return str(generator.world_seed))
	controls.button("Another place", another_place)
	controls.section("Difficulty")
	var levels: Array = []
	for level: int in Difficulty.Level.values(): levels.append([Difficulty.names()[level].capitalize(), set_level.bind(level)])
	controls.buttons(levels)
	controls.readout("Now", func() -> String: return Difficulty.names()[level_now()].capitalize() + (" (edited)" if not edits(level_now()).is_empty() else ""))
	controls.section("Giant")
	controls.buttons([["Spawn near (%d m)" % int(NEAR), spawn.bind(NEAR)], ["Spawn farther (%d m)" % int(MIDDLE), spawn.bind(MIDDLE)], ["Spawn as in the game", spawn_as_game], ["Force lock-on", force_lock]])
	controls.readout("State", func() -> String: return giant.debug_text() if giant_ready() else ("Loading the ground there" if is_instance_valid(giant) else "Gone"))
	controls.readout("Distance (m)", func() -> String: return str(roundi(giant.global_position.distance_to(player.global_position))) if giant_ready() else "-")
	controls.section("Lights")
	controls.toggle("Headlights", rv.headlights_requested, func(on: bool): rv.headlights_requested = on)
	controls.toggle("Cabin lights", rv.interior_requested.cabin, func(on: bool): rv.interior_requested.cabin = on)
	controls.button("Give flashlight", func(): player.add_item("Flashlight", false, "res://props/flashlight.tscn"))
	controls.section("Night")
	controls.note("Daylight or fog puts the lamp out and sends the giant away.")
	controls.slider("Hour", 0.0, 23.5, 0.5, START_HOUR, func(hour: float): clock.set_time(1, hour))
	controls.choice("Weather", PackedStringArray(["Overcast", "Clear", "Heavy rain", "Light fog", "Dense fog"]), 0, func(index: int):
		clock.weather.set_weather([Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 2, 0), Vector3(0, 0, WorldWeather.FOG_LIGHT), Vector3(0, 0, WorldWeather.FOG_HEAVY)][index], true))
	_build_tuning()

## Three editable sets of values, one per difficulty. Each starts as designed, keeps its edits
## through respawns and scenario changes, and lasts until the playground closes.
func _build_tuning() -> void:
	controls.section("Values of this difficulty")
	controls.note("These edit only the difficulty chosen above, and act at once.")
	for row in DIFFICULTY_SLIDERS: _tuning_slider(row, false)
	controls.buttons([["Reset this difficulty", reset_level], ["Reset all", reset_all], ["Copy edits", copy_edits]])
	controls.section("Same at every difficulty")
	for row in SHARED_SLIDERS: _tuning_slider(row, true)

func _tuning_slider(row: Array, shared: bool) -> void:
	var read := func() -> float: return tuning()[level_now()].get(row[1])
	controls.slider(row[0], row[2], row[3], row[4], read.call(), func(value: float):
		for level: int in Difficulty.Level.values():
			if shared or level == level_now(): tuning()[level].set(row[1], value)
		_remember_tuning(), read)

func tuning() -> Array:
	if _tuning.is_empty():
		_tuning = Difficulty.Level.values().map(LighthouseGiantSettings.for_difficulty)
		var kept: Array = Engine.get_meta(TUNING_META, [{}, {}, {}])
		for level: int in Difficulty.Level.values():
			for key: StringName in kept[level]: _tuning[level].set(key, kept[level][key])
	return _tuning

func _remember_tuning() -> void:
	Engine.set_meta(TUNING_META, Difficulty.Level.values().map(changes))

static func level_now() -> int: return Engine.get_meta(LEVEL_META, Difficulty.current)

func set_level(level: int) -> void:
	Engine.set_meta(LEVEL_META, level)
	if is_instance_valid(giant): giant.settings = tuning()[level]

func reset_level() -> void:
	var designed := LighthouseGiantSettings.for_difficulty(level_now())
	for row: Array in SHARED_SLIDERS: designed.set(row[1], tuning()[level_now()].get(row[1]))
	tuning()[level_now()] = designed
	_remember_tuning()
	set_level(level_now())

func reset_all() -> void:
	_tuning.clear()
	Engine.remove_meta(TUNING_META)
	set_level(level_now())

## Every slider value of a level that differs from the design.
func changes(level: int) -> Dictionary:
	var changed := {}
	var designed := LighthouseGiantSettings.for_difficulty(level)
	for row: Array in DIFFICULTY_SLIDERS + SHARED_SLIDERS:
		var value: float = tuning()[level].get(row[1])
		if not is_equal_approx(value, designed.get(row[1])): changed[row[1]] = value
	return changed

## The changes as "name value (designed)".
func edits(level: int) -> PackedStringArray:
	var designed := LighthouseGiantSettings.for_difficulty(level)
	var changed := changes(level)
	return PackedStringArray(changed.keys().map(func(key: StringName) -> String: return "%s %s (%s)" % [key, snappedf(changed[key], 0.001), snappedf(designed.get(key), 0.001)]))

## Puts the edits of all levels on the clipboard, to paste into a message.
func copy_edits() -> void:
	var text := "Lighthouse giant"
	for level: int in Difficulty.Level.values():
		var changed := edits(level)
		text += "\n%s: %s" % [Difficulty.names()[level], "as designed" if changed.is_empty() else ", ".join(changed)]
	DisplayServer.clipboard_set(text)
	print(text)

# ------------------------------------------------------------ agent-only runs

func _shot(label: String, from: Vector3, to: Vector3, fov := 60.0) -> void:
	var camera := get_node_or_null("Observer") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Observer"
		add_child(camera)
	camera.cull_mask = player.camera.cull_mask
	camera.fov = fov
	camera.look_at_from_position(from, to)
	camera.make_current()
	for frame in 20: await get_tree().process_frame
	if Gallery.active():
		await Gallery.finish(get_window())
		return
	for frame in 2:
		await RenderingServer.frame_pre_draw
		for layer in get_tree().root.find_children("*", "CanvasLayer", true, false): layer.visible = false
		await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(CAPTURES)
	var path := "%s/%s.png" % [CAPTURES, label]
	get_viewport().get_texture().get_image().save_png(path)
	print("CAPTURE: ", path)

func _wait(seconds: float) -> void:
	for tick in roundi(seconds * Engine.physics_ticks_per_second): await get_tree().physics_frame

func _capture() -> void:
	player.set_physics_process(false)
	rv.headlights_requested = false
	# Far beam from beside the road, sweeping across and then toward the camera.
	for shot in [["far-side", 55.0], ["far-toward", 12.0]]:
		await spawn(330.0)
		giant.set_physics_process(false)
		giant.aim_yaw = giant.rotation.y + deg_to_rad(shot[1])
		giant.aim_pitch = deg_to_rad(-6.0)
		for tick in 40:
			giant._aim_lamp()
			await get_tree().physics_frame
		# From above the trees: from the road, hills and woods hide it about half the time.
		await _shot(shot[0], player.global_position + Vector3.UP * 25.0, giant.global_position + Vector3.UP * 9.0)
	await _close_views()
	# The beam resting on the parked RV from a middle distance.
	rv.headlights_requested = false
	await spawn(65.0)
	giant.set_physics_process(false)
	for tick in 40:
		var offset := rv.global_position + Vector3.UP * 1.5 - giant.beam.global_position
		giant.aim_yaw = atan2(-offset.x, -offset.z)
		giant.aim_pitch = atan2(offset.y, offset.slide(Vector3.UP).length())
		giant._aim_lamp()
		await get_tree().physics_frame
	await _shot("beam-on-rv", rv.global_transform * Vector3(14, 2.5, 16), rv.global_transform * Vector3(0, 4, -12), 70.0)
	# Stomp on the parked RV with its driver aboard.
	player.set_physics_process(true)
	rv.get_node("DriverSeat").interact_hold(player)
	scenario = "Stomp on the RV"
	await spawn(DISTANCES[scenario])
	force_lock()
	for tick in 1200:
		if giant.phase == LighthouseGiant.Phase.STOMP: break
		await get_tree().physics_frame
	for moment in [["stomp-raised", 0.9], ["stomp-impact", 1.4], ["stomp-after", 1.9]]:
		while giant.phase == LighthouseGiant.Phase.STOMP and giant.phase_elapsed < moment[1]: await get_tree().physics_frame
		giant.set_physics_process(false)
		await _shot(moment[0], rv.global_transform * Vector3(-9, 5.5, -13), rv.global_transform * Vector3(1.8, 6.0, -2), 66.0)
		giant.set_physics_process(true)
	print("CAPTURE DONE")
	get_tree().quit()


## Close body in the RV's headlights, seen from the ground.
func _close_views() -> void:
	rv.headlights_requested = true
	await spawn(24.0)
	await _wait(1.2)
	giant.set_physics_process(false)
	giant.aim_yaw = giant.rotation.y + deg_to_rad(14.0)
	giant.aim_pitch = deg_to_rad(-22.0)
	for tick in 40:
		giant._aim_lamp()
		await get_tree().physics_frame
	var at := giant.global_transform
	await _shot("close-body", at * Vector3(-9, 1.7, -13), at * Vector3(0, 7.6, 0), 70.0)
	if Gallery.active(): return
	await _shot("close-side", at * Vector3(-17, 5, -3), at * Vector3(0, 7.4, 0), 60.0)


## GPU time of the same view without giants and with one, two and four beams.
func _measure_cost() -> void:
	var viewport := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	for old in PressureSpawns.giants(generator): old.free()
	var giants: Array[LighthouseGiant] = []
	for foggy in [false, true]:
		# Fog would send the giants off, so only the picture gets it.
		clock.keep_volumetric_fog_active = foggy
		clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_LIGHT - 0.01) if foggy else Vector3.INF
		for count in [0, 1, 2, 4]:
			for old in giants: old.free()
			giants.clear()
			for index in count:
				var extra: LighthouseGiant = GIANT.instantiate()
				extra.transform = start * Transform3D(Basis.IDENTITY, Vector3(-24.0 + 16.0 * index, 0, -45))
				add_child(extra)
				extra.set_physics_process(false)
				extra.aim_yaw = start.basis.get_euler().y + PI + deg_to_rad(-6.0 + 4.0 * index)
				extra.aim_pitch = deg_to_rad(-13.0)
				giants.append(extra)
			player.camera.look_at(start * Vector3(0, 6, -45))
			for frame in 60:
				for extra in giants: extra._aim_lamp()
				await get_tree().physics_frame
			var gpu := 0.0
			for frame in 120:
				await RenderingServer.frame_post_draw
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
			print("COST haze=%s giants=%d gpu_ms=%.3f" % [foggy, count, gpu / 120.0])
	get_tree().quit()
