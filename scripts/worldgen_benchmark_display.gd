extends RefCounted

static func configure(tree: SceneTree) -> void:
	var settings := tree.root.get_node("GameSettings")
	# Use the project's display defaults for every run, independent of player preferences.
	settings.load_preferences("res://.godot/worldgen-benchmark-defaults.cfg")
	settings.set_setting(&"window_mode", 0, false)
	settings.set_setting(&"vsync", false, false)
	tree.root.size = Vector2i(1024, 720)
	Engine.max_fps = 0
	print("BENCH_MACHINE cpu=%s ram_bytes=%s gpu=%s method=%s viewport=%s display=%s" % [
		OS.get_processor_name(), OS.get_memory_info().physical, RenderingServer.get_video_adapter_name(),
		RenderingServer.get_current_rendering_method(), tree.root.size, settings.values])
