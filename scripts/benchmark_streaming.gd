extends SceneTree
## CPU generation benchmark; headless results do not measure GPU frame rate.
const WAIT := preload("res://tests/support/test_wait.gd")
const FINGERPRINT := preload("res://tests/support/chunk_fingerprint.gd")

func _init() -> void:
	run.call_deferred()

func run() -> void:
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
