extends SceneTree
## CPU generation benchmark; headless results do not measure GPU frame rate.
const WAIT := preload("res://tests/support/test_wait.gd")
const FINGERPRINT := preload("res://tests/support/chunk_fingerprint.gd")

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
	for band in [0, 3]:
		var chunk := ChunkGenerator.new()
		chunk.set_meta("skip_actors", true)
		world.add_child(chunk)
		var start := Time.get_ticks_usec()
		await chunk.generate(field, band, POISpawner.new(), true)
		var scenery_ms := (Time.get_ticks_usec() - start) / 1000.0
		if not await WAIT.navigation_ready(self, [chunk]):
			push_error("Streaming benchmark: navigation did not publish for band %d" % band)
			quit(1)
			return
		print("BENCH band=%d cpu_ms=%.2f worker_ms=%.2f max_slice_ms=%.2f wall_ms=%.2f navigation_ready_ms=%.2f" % [
			band, chunk.build_ms, chunk.worker_build_ms, chunk.max_slice_ms, scenery_ms, (Time.get_ticks_usec() - start) / 1000.0])
		if "--fingerprint" in OS.get_cmdline_user_args():
			print("FINGERPRINT band=%d %s" % [band, JSON.stringify(FINGERPRINT.capture(chunk))])
		chunk.queue_free()
		await process_frame
	world.queue_free()
	await process_frame
	quit()

## The constant-speed section is straight and level. The production streamer owns
## band scheduling, generation and retirement; only the camera/anchor is scripted.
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
	camera.position = Vector3(0, 2.2, -75)
	world.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -30, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var generator := preload("res://world/world_generator.gd").new()
	generator.name = "WorldGenerator"
	generator.world_seed = 42
	generator.profile = WorldProfile.new()
	generator.profile.chunks_ahead = 2
	generator.player = camera
	generator.restoring_entities = true
	world.add_child(generator)
	if not await WAIT.generator_idle(self, generator):
		push_error("Streaming warmup timed out")
		quit(1)
		return
	for frame in 30: await process_frame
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
		var station := minf(435.0, 75.0 + 20.0 * (now - start) / 1000000.0)
		camera.transform = generator.field.road_frame(station).translated_local(Vector3.UP * 2.2)
		for entry: Dictionary in generator.active_chunks:
			if entry.key.y > 2:
				max_slice = maxf(max_slice, entry.node.max_slice_ms)
			if entry.key == Vector2i(0, 4) and entry.node.navigation_ready and entry.node.giant_navigation_ready:
				complete = true
		if station >= 435.0 and complete and not generator.building: break
	if not complete or -camera.position.z < 435.0 or generator.building or calls.max() == 0:
		push_error("Route did not finish with rendered frames and the final band ready")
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
