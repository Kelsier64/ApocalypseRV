extends SceneTree
## Use -- --fixtures once, then one fresh process per destination in TARGETS.
## The destinations match the open load benchmark: clear ground near the
## opening, a tile seam and a far corner, all at negative coordinates but near.
const TARGETS := {"near": Vector2(652.15, -64.83), "seam": Vector2(-60035, -59998),
	"far": Vector2(-180069.8, -180055.7)}
var fixture_pattern := "res://.godot/worldgen-f9-%s.save"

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
		fixture_pattern = "res://.godot/worldgen-bench/%s/worldgen-f9-%%s.save" % args[1]
		args.resize(1)
	if args.size() != 1 or (args[0] != "--fixtures" and not TARGETS.has(args[0])):
		push_error("Use -- --fixtures or pass one of " + str(TARGETS.keys()))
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
	var destination: String = args[0]
	var target: Vector2 = TARGETS[destination]
	await process_frame
	var start := Time.get_ticks_usec()
	last_tick = start
	var initial_bytes := OS.get_static_memory_usage()
	var prior_high_water := OS.get_static_memory_peak_usage()
	process_frame.connect(tick)
	var ok: bool = await checkpoint.load_world(world, fixture_pattern % destination)
	tick() # Includes synchronous disk read/staging and the final actor commit.
	process_frame.disconnect(tick)
	var elapsed := (last_tick - start) / 1000.0
	if not ok or current_scene == world or not current_scene.play_ready:
		push_error("F9 failed: " + str(checkpoint.last_error))
		quit(1)
		return
	var loaded := current_scene.get_node("WorldGenerator")
	var center: Vector2i = loaded.layout.at(Vector3(target.x, 0, target.y), loaded.profile)
	var expected: Array = loaded.layout.window(center, loaded.profile)
	for entry in loaded.active_chunks:
		if entry.node.navigation_ready and entry.node.giant_navigation_ready: expected.erase(entry.key)
	if loaded.building or not expected.is_empty() or loaded.world_seed != 42:
		push_error("F9 did not publish the destination grid")
		quit(1)
		return
	var player := current_scene.get_node("Player") as CharacterBody3D
	if Vector2(player.global_position.x, player.global_position.z).distance_to(target) > 1 or player.is_gameplay_input_blocked():
		push_error("Loaded player did not arrive ready for input")
		quit(1)
		return
	print("F9_RESULT x=%.2f z=%.2f elapsed_ms=%.2f max_frame_ms=%.2f peak_static_mib=%.2f initial_static_mib=%.2f high_water_mib=%.2f prior_high_water_mib=%.2f" % [
		target.x, target.y, elapsed, max_gap / 1000.0, peak_bytes / 1048576.0, initial_bytes / 1048576.0,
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
	# Keep the same starter vehicle, inventory and ownership graph at each destination.
	var field: WorldField = generator.field
	for destination: String in TARGETS:
		var target: Vector2 = TARGETS[destination]
		var ground := Vector3(target.x, field.height_at(target.x, target.y), target.y)
		data.player.transform = Transform3D(Basis.IDENTITY, ground + Vector3(0, 1.2, 0))
		var parking := ground + Vector3(0, 0, 9)
		parking.y = field.height_at(parking.x, parking.z)
		data.vehicles[0].transform = Transform3D(Basis.IDENTITY, parking + Vector3(0, 1.8, 0))
		data.chunk_keys.assign(generator.layout.window(generator.layout.at(ground, generator.profile), generator.profile))
		data.generated_keys.assign(data.chunk_keys)
		var invalid: String = checkpoint.validation_error(data)
		if not invalid.is_empty() or not checkpoint.write_checkpoint(fixture_pattern % destination, data):
			push_error("Invalid F9 fixture: " + invalid + str(checkpoint.last_error))
			return false
	print("F9_FIXTURES ", TARGETS.keys())
	return true
