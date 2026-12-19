extends SceneTree
## CPU generation benchmark; headless results do not measure GPU frame rate.
const WAIT := preload("res://tests/support/test_wait.gd")
const FINGERPRINT := preload("res://tests/support/chunk_fingerprint.gd")
const ROUTE_START := 75.0
const ROUTE_LENGTH := 360.0

func _init() -> void:
	run.call_deferred()

func run() -> void:
	if "--route" in OS.get_cmdline_user_args():
		await route()
		return
	var world := preload("res://tests/support/terrain_host.gd").new()
	root.add_child(world)
	current_scene = world
	NavigationServer3D.map_set_merge_rasterizer_cell_scale(world.get_world_3d().navigation_map, 0.1)
	var field := WorldField.new(42)
	# The opening tile and an ordinary tile with roads and forest.
	for key in [Vector2i.ZERO, Vector2i(3, 2)]:
		var chunk := ChunkGenerator.new()
		chunk.set_meta("skip_actors", true)
		chunk.key = key
		world.add_child(chunk)
		var start := Time.get_ticks_usec()
		await chunk.generate(field, POISpawner.new(), true)
		var scenery_ms := (Time.get_ticks_usec() - start) / 1000.0
		if not await WAIT.navigation_ready(self, [chunk]):
			push_error("Streaming benchmark: navigation did not publish for tile %s" % key)
			quit(1)
			return
		print("BENCH tile=%d,%d cpu_ms=%.2f worker_ms=%.2f max_slice_ms=%.2f wall_ms=%.2f navigation_ready_ms=%.2f" % [
			key.x, key.y, chunk.build_ms, chunk.worker_build_ms, chunk.max_slice_ms, scenery_ms, (Time.get_ticks_usec() - start) / 1000.0])
		if "--fingerprint" in OS.get_cmdline_user_args():
			print("FINGERPRINT tile=%s %s" % [key, JSON.stringify(FINGERPRINT.capture(chunk))])
		chunk.queue_free()
		await process_frame
	world.queue_free()
	await process_frame
	quit()

## The camera follows the opening's nearest road away from the shelter at
## 20 m/s for ROUTE_LENGTH. The production streamer owns tile scheduling,
## generation and retirement; only the camera/anchor is scripted.
func route() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The route benchmark requires a renderer for draw calls")
		quit(1)
		return
	seed(42)
	preload("res://scripts/worldgen_benchmark_display.gd").configure(self)
	var world := Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	var camera := Camera3D.new()
	world.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -30, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var generator := preload("res://world/world_generator.gd").new()
	generator.name = "WorldGenerator"
	generator.world_seed = 42
	generator.profile = WorldProfile.new()
	var preview := WorldField.new(42, generator.profile)
	var query := preview.road_query(0.0, -ROUTE_START)
	var road: OpenRoad
	for link: OpenRoad in preview.locations.roads_in(Rect2(-300, -300, 600, 600)):
		if link.id == query.id: road = link
	if road == null:
		push_error("No road leaves the opening")
		quit(1)
		return
	var from: float = query.station
	var heading := 1.0 if road.along[-1] - from >= from else -1.0
	if (road.along[-1] - from if heading > 0.0 else from) < ROUTE_LENGTH:
		push_error("The opening road is shorter than the route")
		quit(1)
		return
	camera.transform = road.pose_at(from).translated_local(Vector3.UP * 2.2)
	generator.player = camera
	generator.restoring_entities = true
	world.add_child(generator)
	if not await WAIT.generator_idle(self, generator):
		push_error("Streaming warmup timed out")
		quit(1)
		return
	for frame in 30: await process_frame
	var warm := generator.active_chunks.map(func(entry: Dictionary) -> Vector2i: return entry.key)
	var final_point := road.pose_at(from + heading * ROUTE_LENGTH).origin
	var final_key: Vector2i = generator.layout.at(final_point, generator.profile)
	var frames: Array[float] = []
	var calls: Array[int] = []
	var max_slice := 0.0
	var start := Time.get_ticks_usec()
	var previous := start
	var complete := false
	while Time.get_ticks_usec() - start < 90000000:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - previous) / 1000.0)
		previous = now
		calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		var travelled := minf(ROUTE_LENGTH, 20.0 * (now - start) / 1000000.0)
		var pose := road.pose_at(from + heading * travelled)
		if heading < 0.0: pose.basis = pose.basis.rotated(Vector3.UP, PI)
		camera.transform = pose.translated_local(Vector3.UP * 2.2)
		for entry: Dictionary in generator.active_chunks:
			if entry.key not in warm:
				max_slice = maxf(max_slice, entry.node.max_slice_ms)
			if entry.key == final_key and entry.node.navigation_ready and entry.node.giant_navigation_ready:
				complete = true
		if travelled >= ROUTE_LENGTH and complete and not generator.building: break
	if not complete or generator.building or calls.max() == 0:
		push_error("Route did not finish with rendered frames and the final tile ready")
		quit(1)
		return
	frames.sort()
	calls.sort()
	print("ROUTE_RESULT frames=%d p95_ms=%.2f max_slice_ms=%.2f p95_draw_calls=%d peak_draw_calls=%d" % [
		frames.size(), frames[ceili(frames.size() * 0.95) - 1], max_slice,
		calls[ceili(calls.size() * 0.95) - 1], calls.back()])
	world.queue_free()
	await process_frame
	quit()
