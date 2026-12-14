extends SceneTree
## Use -- --fixtures once, then one fresh process per station in STATIONS.
const STATIONS := [675, 60075, 180075]
var fixture_pattern := "res://.godot/worldgen-f9-%d.save"

var last_tick := 0
var max_gap := 0
var peak_bytes := 0

func _init() -> void:
	run.call_deferred()

func tick() -> void:
	var now := Time.get_ticks_usec()
	max_gap = maxi(max_gap, now - last_tick)
	last_tick = now
	peak_bytes = maxi(peak_bytes, OS.get_static_memory_usage())

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[1].is_valid_filename():
		fixture_pattern = "res://.godot/worldgen-bench/%s/worldgen-f9-%%d.save" % args[1]
		args.resize(1)
	if args.size() != 1 or (args[0] != "--fixtures" and (not args[0].is_valid_int() or args[0].to_int() not in STATIONS)):
		push_error("Use -- --fixtures or pass one of " + str(STATIONS))
		quit(1)
		return
	seed(42)
	preload("res://scripts/worldgen_benchmark_display.gd").configure(self)
	var world: Node3D = load("res://world/main_world.tscn").instantiate()
	world.get_node("WorldGenerator").world_seed = 42
	root.add_child(world)
	current_scene = world
	if not await world.wait_for_play(90000):
		push_error("Opening world did not become ready")
		quit(1)
		return
	var checkpoint := root.get_node("Checkpoint")
	if args[0] == "--fixtures":
		quit(0 if write_fixtures(checkpoint, world) else 1)
		return
	var station := args[0].to_int()
	await process_frame
	var start := Time.get_ticks_usec()
	last_tick = start
	var initial_bytes := OS.get_static_memory_usage()
	var prior_high_water := OS.get_static_memory_peak_usage()
	process_frame.connect(tick)
	var ok: bool = await checkpoint.load_world(world, fixture_pattern % station)
	tick() # Includes synchronous disk read/staging and the final actor commit.
	process_frame.disconnect(tick)
	var elapsed := (last_tick - start) / 1000.0
	if not ok or current_scene == world or not current_scene.play_ready:
		push_error("F9 failed: " + str(checkpoint.last_error))
		quit(1)
		return
	var loaded := current_scene.get_node("WorldGenerator")
	var center: Vector2i = loaded.layout.at(Vector3(0, 0, -station), loaded.profile)
	var expected: Array = loaded.layout.window(center, loaded.profile)
	for entry in loaded.active_chunks:
		if entry.node.navigation_ready and entry.node.giant_navigation_ready: expected.erase(entry.key)
	if loaded.building or not expected.is_empty() or loaded.world_seed != 42:
		push_error("F9 did not publish the destination grid")
		quit(1)
		return
	var player := current_scene.get_node("Player") as CharacterBody3D
	if absf(-player.global_position.z - station) > 1 or player.is_gameplay_input_blocked():
		push_error("Loaded player did not arrive ready for input")
		quit(1)
		return
	print("F9_RESULT station=%d elapsed_ms=%.2f max_frame_ms=%.2f peak_static_mib=%.2f initial_static_mib=%.2f high_water_mib=%.2f prior_high_water_mib=%.2f" % [
		station, elapsed, max_gap / 1000.0, peak_bytes / 1048576.0, initial_bytes / 1048576.0,
		OS.get_static_memory_peak_usage() / 1048576.0, prior_high_water / 1048576.0])
	quit()

func write_fixtures(checkpoint: Node, world: Node3D) -> bool:
	var data: Dictionary = checkpoint.capture_world(world, false)
	if data.is_empty():
		push_error("Capture failed: " + str(checkpoint.last_error))
		return false
	var generator := world.get_node("WorldGenerator")
	data.start_state.phase = "started"
	data.start_state.tutorial.status = "skipped"
	data.start_state.tutorial.departure_started = true
	# Keep the same starter vehicle, inventory and ownership graph at each distance.
	for station: int in STATIONS:
		var frame: Transform3D = generator.field.road_frame(station)
		data.player.transform = frame.translated_local(Vector3(0, 1.2, 0))
		data.vehicles[0].transform = frame.translated_local(Vector3(0, 1.8, 9))
		var band := floori(station / float(generator.profile.chunk_length))
		data.chunk_keys.assign(generator.layout.window(Vector2i(0, band), generator.profile))
		data.generated_keys.assign(data.chunk_keys)
		var invalid: String = checkpoint.validation_error(data)
		if not invalid.is_empty() or not checkpoint.write_checkpoint(fixture_pattern % station, data):
			push_error("Invalid F9 fixture: " + invalid + str(checkpoint.last_error))
			return false
	print("F9_FIXTURES ", STATIONS)
	return true
