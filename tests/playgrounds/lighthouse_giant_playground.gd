extends Node3D
## The lighthouse giant at night on open ground with cover: watch the beam from afar,
## get caught on foot or in the RV, shake it off, and take a stomp. Production giant,
## player and RV; everything else is in the Esc Playground tab.
##
## --capture shoots the review views; --cost measures the beam with several giants.

const GIANT := preload("res://enemies/lighthouse_giant/lighthouse_giant.tscn")
const SCENARIOS := ["Far beam", "On foot", "Driver seat", "Stomp on the RV"]
## Distance of the giant from the player, straight ahead.
const DISTANCES := {"Far beam": 420.0, "On foot": 70.0, "Driver seat": 110.0, "Stomp on the RV": 14.0}
const NEAR := 45.0
const FAR := 420.0
const START_HOUR := 23.0
const FIELD := Vector2(900, 1100)
const CAPTURES := "res://.godot/lighthouse-captures"
const TUNING_META := &"lighthouse_giant_tuning"
const LEVEL_META := &"lighthouse_giant_level"
## Slider rows: label, setting, minimum, maximum, step.
const DIFFICULTY_SLIDERS := [
	["Sweep pace (deg/s)", &"sweep_speed_degrees", 5.0, 40.0, 1.0],
	["Swings across a survivor", &"sweep_near_chance", 0.0, 1.0, 0.05],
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
const Gallery := preload("support/gallery_capture.gd")

var controls := PlaygroundControls.new()
var clock: WorldClock
var player: CharacterBody3D
var rv: Chassis
var giant: LighthouseGiant
var giant_map: RID
var scenario := ""
var running := false

func _ready() -> void:
	if Gallery.active(): Gallery.prepare(get_window())
	get_window().title = "ApocalypseRV - Lighthouse giant"
	set_meta("entity_domain", true)
	scenario = PlaygroundControls.scenario(SCENARIOS[0])
	if scenario not in SCENARIOS: scenario = SCENARIOS[0]
	print("PLAYGROUND scenario=%s" % scenario)
	_build_night()
	await _build_ground()
	rv = PlaygroundStage.parked_rv(self, Vector3(0, 1.7, 0))
	for tick in Engine.physics_ticks_per_second: await get_tree().physics_frame
	player = PlaygroundStage.player(self, Vector3(4.5, 0.3, 2))
	await get_tree().physics_frame
	if scenario in ["Driver seat", "Stomp on the RV"]:
		rv.get_node("DriverSeat").interact_hold(player)
	rv.headlights_requested = scenario == "Driver seat"
	spawn(DISTANCES[scenario])
	_build_controls()
	running = true
	if Gallery.active():
		player.set_physics_process(false)
		await _close_views()
	elif "--capture" in OS.get_cmdline_user_args(): _capture()
	elif "--cost" in OS.get_cmdline_user_args(): _measure_cost()

func _exit_tree() -> void:
	if giant_map.is_valid(): NavigationServer3D.free_rid(giant_map)

func _build_night() -> void:
	var holder := WorldEnvironment.new()
	holder.name = "WorldEnvironment"
	holder.environment = Environment.new()
	add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.name = "DirectionalLight3D"
	add_child(sun)
	clock = WorldClock.new()
	clock.name = "WorldClock"
	add_child(clock)
	clock.weather_running = false
	clock.running = false
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.set_time(1, START_HOUR)
	add_child(NightVisionEffect.new())

func _build_ground() -> void:
	giant_map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(giant_map, 0.275)
	NavigationServer3D.map_set_active(giant_map, true)
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.agent_height = SlenderSpeakerSpawns.HEIGHT
	mesh.agent_radius = SlenderSpeakerSpawns.RADIUS
	mesh.agent_max_climb = 0.5
	mesh.cell_size = 0.275
	mesh.cell_height = 0.25
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	region.navigation_mesh = mesh
	add_child(region)
	region.set_navigation_map(giant_map)
	_block(region, Vector3(FIELD.x, 0.4, FIELD.y), Vector3(0, -0.2, -350), Color("4c4f42"), "res://assets/materials/industrial/forest_floor.png", 0.2)
	_block(region, Vector3(8, 0.04, FIELD.y), Vector3(0, 0.0, -350), Color("2c2d2d"))
	# Cover: walls a person can stand behind and sheds an RV can hide behind.
	for at: Vector3 in [Vector3(-16, 1.3, -18), Vector3(18, 1.3, -42), Vector3(-24, 1.3, -80)]:
		_block(region, Vector3(7, 2.6, 0.4), at, Color("6b6c66"))
	for at: Vector3 in [Vector3(22, 3, -5), Vector3(-26, 3, -130), Vector3(28, 3, -220)]:
		_block(region, Vector3(9, 6, 16), at, Color("5c5a50"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1941
	for index in 90:
		var side := -1.0 if index % 2 else 1.0
		_tree(region, Vector3(side * rng.randf_range(34, 130), 0, rng.randf_range(-600, 90)), index, rng)
	region.bake_navigation_mesh(false)
	while NavigationServer3D.map_get_iteration_id(giant_map) == 0: await get_tree().physics_frame

func _block(parent: Node3D, size: Vector3, at: Vector3, color: Color, texture := "", repeat := 0.0) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	if not texture.is_empty():
		material.albedo_texture = load(texture)
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * repeat
	mesh.material = material
	visual.mesh = mesh
	body.add_child(visual)
	body.position = at
	parent.add_child(body)

func _tree(parent: Node3D, at: Vector3, index: int, rng: RandomNumberGenerator) -> void:
	var tree := MeshInstance3D.new()
	tree.mesh = ForestMeshes.tree(ForestMeshes.sample_kind(index))
	tree.position = at
	tree.scale = Vector3(3.1, rng.randf_range(12, 18), 3.1)
	parent.add_child(tree)
	var trunk := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.35
	cylinder.height = 10.0
	shape.shape = cylinder
	trunk.add_child(shape)
	trunk.position = at + Vector3.UP * 5.0
	parent.add_child(trunk)

## Puts a fresh giant this far ahead of the player, facing them.
func spawn(distance: float) -> void:
	if is_instance_valid(giant): giant.free()
	giant = GIANT.instantiate()
	giant.settings = tuning()[level_now()]
	giant.set_giant_navigation_map(giant_map)
	var from := player.global_position.slide(Vector3.UP) if scenario != "Stomp on the RV" else rv.global_position.slide(Vector3.UP)
	giant.position = from + (Vector3(0, 0, -distance) if scenario != "Stomp on the RV" else Vector3(distance, 0, 0))
	giant.position.x = clampf(giant.position.x, -FIELD.x * 0.4, FIELD.x * 0.4)
	giant.position.z = clampf(giant.position.z, -FIELD.y * 0.8, 150.0)
	giant.rotation.y = atan2(giant.position.x - from.x, giant.position.z - from.z)
	WorldEntities.get_container(self).add_child(giant)

func force_lock() -> void:
	var vehicle := LighthouseGiant.vehicle_around(player)
	giant.lock_on(vehicle if vehicle != null else player)

func _build_controls() -> void:
	add_child(controls)
	controls.scenarios(PackedStringArray(SCENARIOS), scenario)
	controls.section("Difficulty")
	var levels: Array = []
	for level: int in Difficulty.Level.values(): levels.append([Difficulty.names()[level].capitalize(), set_level.bind(level)])
	controls.buttons(levels)
	controls.readout("Now", func() -> String: return Difficulty.names()[level_now()].capitalize() + (" (edited)" if not edits(level_now()).is_empty() else ""))
	controls.section("Giant")
	controls.buttons([["Spawn near (%d m)" % int(NEAR), spawn.bind(NEAR)], ["Spawn far (%d m)" % int(FAR), spawn.bind(FAR)], ["Force lock-on", force_lock]])
	controls.readout("State", func() -> String: return giant.debug_text() if is_instance_valid(giant) else "Gone")
	controls.readout("Distance (m)", func() -> String: return str(roundi(giant.global_position.distance_to(player.global_position))) if is_instance_valid(giant) else "-")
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
			if shared or level == level_now(): tuning()[level].set(row[1], value), read)

static func tuning() -> Array:
	if not Engine.has_meta(TUNING_META): Engine.set_meta(TUNING_META, Difficulty.Level.values().map(LighthouseGiantSettings.for_difficulty))
	return Engine.get_meta(TUNING_META)

static func level_now() -> int: return Engine.get_meta(LEVEL_META, Difficulty.current)

func set_level(level: int) -> void:
	Engine.set_meta(LEVEL_META, level)
	if is_instance_valid(giant): giant.settings = tuning()[level]

func reset_level() -> void:
	var designed := LighthouseGiantSettings.for_difficulty(level_now())
	for row: Array in SHARED_SLIDERS: designed.set(row[1], tuning()[level_now()].get(row[1]))
	tuning()[level_now()] = designed
	set_level(level_now())

func reset_all() -> void:
	Engine.remove_meta(TUNING_META)
	set_level(level_now())

## Every slider value of a level that differs from the design, as "name value (designed)".
static func edits(level: int) -> PackedStringArray:
	var changed := PackedStringArray()
	var designed := LighthouseGiantSettings.for_difficulty(level)
	for row: Array in DIFFICULTY_SLIDERS + SHARED_SLIDERS:
		var value: float = tuning()[level].get(row[1])
		if not is_equal_approx(value, designed.get(row[1])): changed.append("%s %s (%s)" % [row[1], snappedf(value, 0.001), snappedf(designed.get(row[1]), 0.001)])
	return changed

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
	scenario = "Far beam"
	for shot in [["far-side", 55.0], ["far-toward", 12.0]]:
		spawn(330.0)
		giant.set_physics_process(false)
		giant.aim_yaw = giant.rotation.y + deg_to_rad(shot[1])
		giant.aim_pitch = deg_to_rad(-6.0)
		for tick in 40:
			giant._aim_lamp()
			await get_tree().physics_frame
		await _shot(shot[0], Vector3(6, 1.7, 14), Vector3(2, 9, -100))
	await _close_views()
	# The beam resting on the parked RV from a middle distance.
	rv.headlights_requested = false
	spawn(65.0)
	giant.set_physics_process(false)
	for tick in 40:
		var offset := rv.global_position + Vector3.UP * 1.5 - giant.beam.global_position
		giant.aim_yaw = atan2(-offset.x, -offset.z)
		giant.aim_pitch = atan2(offset.y, offset.slide(Vector3.UP).length())
		giant._aim_lamp()
		await get_tree().physics_frame
	await _shot("beam-on-rv", rv.global_position + Vector3(14, 2.5, 16), rv.global_position + Vector3(0, 4, -12), 70.0)
	# Stomp on the parked RV with its driver aboard.
	player.set_physics_process(true)
	rv.get_node("DriverSeat").interact_hold(player)
	scenario = "Stomp on the RV"
	rv.headlights_requested = false
	spawn(DISTANCES[scenario])
	for tick in 1200:
		if giant.phase == LighthouseGiant.Phase.STOMP: break
		if tick % 60 == 0: print("STATE ", giant.debug_text().replace("\n", " | "), " gap=", giant._flat_gap(rv.global_position))
		await get_tree().physics_frame
	for moment in [["stomp-raised", 0.9], ["stomp-impact", 1.4], ["stomp-after", 1.9]]:
		while giant.phase == LighthouseGiant.Phase.STOMP and giant.phase_elapsed < moment[1]: await get_tree().physics_frame
		giant.set_physics_process(false)
		await _shot(moment[0], rv.global_position + Vector3(-9, 5.5, -13), rv.global_position + Vector3(1.8, 6.0, -2), 66.0)
		giant.set_physics_process(true)
	print("CAPTURE DONE")
	get_tree().quit()


## Close body in the RV's headlights, seen from the ground.
func _close_views() -> void:
	rv.headlights_requested = true
	spawn(24.0)
	await _wait(1.2)
	giant.set_physics_process(false)
	giant.aim_yaw = giant.rotation.y + deg_to_rad(14.0)
	giant.aim_pitch = deg_to_rad(-22.0)
	for tick in 40:
		giant._aim_lamp()
		await get_tree().physics_frame
	var at := giant.global_position
	await _shot("close-body", at + Vector3(9, 1.7, 13), at + Vector3(0, 7.6, 0), 70.0)
	if Gallery.active(): return
	await _shot("close-side", at + Vector3(17, 5, 3), at + Vector3(0, 7.4, 0), 60.0)


## GPU time of the same view without giants and with one, two and four beams.
func _measure_cost() -> void:
	var viewport := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	giant.free()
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
				extra.position = Vector3(-24.0 + 16.0 * index, 0, -45)
				add_child(extra)
				extra.set_physics_process(false)
				extra.aim_yaw = PI + deg_to_rad(-6.0 + 4.0 * index)
				extra.aim_pitch = deg_to_rad(-13.0)
				giants.append(extra)
			player.camera.look_at(Vector3(0, 6, -45))
			for frame in 60:
				for extra in giants: extra._aim_lamp()
				await get_tree().physics_frame
			var gpu := 0.0
			for frame in 120:
				await RenderingServer.frame_post_draw
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
			print("COST haze=%s giants=%d gpu_ms=%.3f" % [foggy, count, gpu / 120.0])
	get_tree().quit()
