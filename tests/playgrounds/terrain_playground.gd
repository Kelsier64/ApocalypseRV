extends Node3D
## Tour every landform of the generated world: meadow, cliff, wetland, ridge,
## canyon and basin, plus a river crossing and a road cutting. Each scenario
## parks the RV on a road inside that terrain; walk out or drive on to see it
## and the blend into the next landform.

const SCENARIOS := ["Meadow", "Cliff", "Wetland", "Ridge", "Canyon", "Basin", "River", "Valley"]
const DEFAULT_SEED := 42
const START_HOUR := 12.0
## Landform poses: a road point where the ground is a single landform for this
## far along the road either way, and no crossing is this close.
const SCAN_REACH := 6000.0
const SCAN_STEP := 20.0
const PURE_MARGIN := 150.0
const CROSSING_CLEARANCE := 320.0
## Prefer a pose this far from any site court.
const SITE_CLEARANCE := 120.0
## River (a ford, culvert or bridge) and Valley (a cutting) park this far
## short of the crossing, facing it.
const RIVER_APPROACH := 110.0
const VALLEY_APPROACH := 260.0
const STARTER_PROPS := ["OilBarrel", "Scrap", "Scrap2", "Scrap3", "GasolineCan", "SpareBattery", "Flashlight"]
const WEATHERS := ["clear", "overcast", "fog", "rain"]
const Gallery := preload("support/gallery_capture.gd")
const GalleryTerrain := preload("support/gallery_terrain.gd")

var controls := PlaygroundControls.new()
var main: Node3D
var clock: WorldClock
var field: WorldField
var rv: Chassis
var player: CharacterBody3D
var world_seed := DEFAULT_SEED
var parked := Transform3D.IDENTITY


func _ready() -> void:
	get_window().title = "ApocalypseRV - Terrain"
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	if scenario not in SCENARIOS: scenario = SCENARIOS[0]
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="): world_seed = argument.trim_prefix("--seed=").to_int()
	var profile := WorldProfile.new()
	field = WorldField.new(world_seed, profile)
	var shot := Gallery.option("gallery-shot")
	if Gallery.active(): Gallery.prepare(get_window(), shot == "driving-hud")
	if not shot.is_empty() and not shot.begins_with("rv-exterior"):
		parked = GalleryTerrain.road_pose(field, shot)
	else:
		parked = pose_for(field, scenario)
	var here := field.landform_at(parked.origin.x, parked.origin.z)
	print("PLAYGROUND scenario=%s seed=%d at=%s kind=%s" % [scenario, world_seed, parked.origin.round(), TerrainLandforms.KINDS[int(here.x)]])
	main = load("res://world/test_world.tscn").instantiate()
	var generator := main.get_node("WorldGenerator")
	generator.world_seed = world_seed
	generator.profile = profile
	var layout := ChunkLayout.new()
	generator.restore_keys.assign(layout.window(layout.at(parked.origin, profile), profile))
	# The fixture's starter items belong to the origin, which is not loaded here.
	for title: String in STARTER_PROPS:
		var prop := main.get_node_or_null(title)
		if prop != null: prop.free()
	var frame := parked
	main.get_node("NewRv").transform = Transform3D.IDENTITY
	rv = main.get_node("NewRv/Chassis")
	rv.transform = frame
	rv.position.y += 1.8
	player = main.get_node("Player")
	player.position = rv.position + frame.basis.x * 4.0
	get_tree().node_added.connect(_remove_monster)
	add_child(main)
	clock = main.get_node("WorldClock")
	clock.running = false
	clock.weather_running = false
	clock.set_time(1, START_HOUR)
	_set_weather(0)
	rv.handbrake = true
	rv.set_gear(0)
	for enemy in get_tree().get_nodes_in_group(Groups.MONSTERS): enemy.queue_free()
	_build_controls(scenario)
	await main.wait_for_play()
	# Let the chassis settle on its wheels before standing the player beside it.
	for i in range(Engine.physics_ticks_per_second): await get_tree().physics_frame
	var beside := rv.to_global(Vector3(3.6, 0.0, 1.65))
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(beside.x, field.height_at(beside.x, beside.z) + 0.1, beside.z)
	player.rotation.y = rv.global_rotation.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("TERRAIN_READY scenario=%s ground=%s" % [scenario, _ground_text()])
	if Gallery.active(): await GalleryTerrain.shoot(self, shot)


## Road pose where the scenario parks the RV, derived from the seed's plan.
## Roads nearest the opening are searched first.
static func pose_for(source: WorldField, scenario: String) -> Transform3D:
	var roads := source.locations.roads_in(Rect2(-SCAN_REACH, -SCAN_REACH, SCAN_REACH * 2.0, SCAN_REACH * 2.0))
	roads.sort_custom(func(a: OpenRoad, b: OpenRoad) -> bool: return a.bounds.get_center().length() < b.bounds.get_center().length())
	if scenario in ["River", "Valley"]:
		var kinds := [OpenRoad.Crossing.CUT] if scenario == "Valley" else [OpenRoad.Crossing.FORD, OpenRoad.Crossing.CULVERT, OpenRoad.Crossing.BRIDGE]
		var approach := VALLEY_APPROACH if scenario == "Valley" else RIVER_APPROACH
		for road: OpenRoad in roads:
			for span: Dictionary in road.crossings:
				if span.kind not in kinds: continue
				var s: float = road.along[span.first] - approach
				if s > 0.0: return _ground_pose(source, road.pose_at(s))
		push_warning("No %s crossing within %.0f m; parking at the origin" % [scenario, SCAN_REACH])
		return _ground_pose(source, Transform3D.IDENTITY)
	var kind := TerrainLandforms.KINDS.find(scenario.to_lower())
	var fallback := Transform3D(Basis.IDENTITY, Vector3.INF)
	for road: OpenRoad in roads:
		var s := PURE_MARGIN
		while s < road.along[-1] - PURE_MARGIN:
			var pose := road.pose_at(s)
			if _pure(source, pose.origin, kind) and _pure(source, road.pose_at(s - PURE_MARGIN).origin, kind) \
					and _pure(source, road.pose_at(s + PURE_MARGIN).origin, kind) and road.clear_of_crossings(s, CROSSING_CLEARANCE):
				if _site_distance(source, pose.origin) >= SITE_CLEARANCE: return _ground_pose(source, pose)
				if not fallback.origin.is_finite(): fallback = pose
			s += SCAN_STEP
	if not fallback.origin.is_finite():
		push_warning("No clean %s road within %.0f m; parking at the origin" % [scenario, SCAN_REACH])
		fallback = Transform3D.IDENTITY
	return _ground_pose(source, fallback)


static func _ground_pose(source: WorldField, pose: Transform3D) -> Transform3D:
	pose.origin.y = source.height_at(pose.origin.x, pose.origin.z)
	return pose


static func _pure(source: WorldField, point: Vector3, kind: int) -> bool:
	var a := source.landform_at(point.x, point.z)
	return int(a.x) == kind and a.z < 0.02


static func _site_distance(source: WorldField, point: Vector3) -> float:
	var nearest := INF
	for site: Dictionary in source.sites_near(point, SITE_CLEARANCE):
		nearest = minf(nearest, source.court_distance(point.x, point.z, site))
	return nearest


func _build_controls(scenario: String) -> void:
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.note("Play normally: walk out from the road, board the RV and drive on to see the next landform blend in. Landforms are regions about a kilometre across. Monsters are removed and the clock is stopped at noon in clear weather. Pass --seed=N on the command line for another world; the landform order changes with the seed.")
	controls.choice("Weather", PackedStringArray(WEATHERS.map(func(key: String) -> String: return key.capitalize())), 0, _set_weather)
	controls.slider("Hour", 0.0, 24.0, 0.25, START_HOUR, func(hour: float) -> void: clock.set_time(clock.day_number(), fmod(hour, 24.0)))
	controls.toggle("Clock runs", false, func(on: bool) -> void: clock.running = on)
	controls.readout("Ground", _ground_text)
	controls.readout("Position", func() -> String: return "%s (parked at %s)" % [_viewer().round(), parked.origin.round()])
	controls.readout("Next landform", _next_landform_text)
	controls.readout("Seed", func() -> String: return str(world_seed))


func _set_weather(index: int) -> void:
	clock.weather.set_weather(RVTerminalCommands.WEATHER_PRESETS[WEATHERS[index]], true)
	# Presets reroll natural wind; keep it calm so dust does not hide the ground.
	clock.wind.set_override(WorldWind.CALM)
	clock.apply_time()


func _viewer() -> Vector3:
	var viewer := get_viewport().get_camera_3d()
	return viewer.global_position if viewer != null else parked.origin


func _ground_text() -> String:
	var at := _viewer()
	var a := field.landform_at(at.x, at.z)
	var text: String = TerrainLandforms.KINDS[int(a.x)].capitalize()
	if a.z > 0.0: text += " > %s %.0f%%" % [TerrainLandforms.KINDS[int(a.y)].capitalize(), a.z * 100.0]
	var weights := TerrainLandforms.material_weights(a)
	return "%s, rock %.2f, moisture %.2f" % [text, weights.x, weights.y]


## The next landform straight ahead of the camera.
func _next_landform_text() -> String:
	var viewer := get_viewport().get_camera_3d()
	if viewer == null: return "-"
	var at := viewer.global_position
	var ahead := (-viewer.global_basis.z).slide(Vector3.UP).normalized()
	if ahead.length() < 0.5: return "-"
	var here := int(field.landform_at(at.x, at.z).x)
	var distance := 0.0
	while distance < 3000.0:
		distance += SCAN_STEP
		var point := at + ahead * distance
		var kind := int(field.landform_at(point.x, point.z).x)
		if kind != here: return "%s in %.0f m ahead" % [TerrainLandforms.KINDS[kind].capitalize(), distance]
	return "None within 3 km ahead"


func _remove_monster(node: Node) -> void:
	if node is Monster: node.queue_free.call_deferred()


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_remove_monster): get_tree().node_added.disconnect(_remove_monster)
