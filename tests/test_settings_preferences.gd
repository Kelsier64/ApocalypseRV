extends SceneTree

var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)

## The filter follows the current camera and leaves nothing behind when it is off.
func check_scene_filter(settings: Node) -> void:
	check(settings.DEFAULTS.scene_filter == SceneFilter.Style.INK_BANKS, "Ink and Fog Banks is the default picture")
	check(not settings.set_setting(&"scene_filter", SceneFilter.Style.size(), false), "An unknown filter style is rejected")
	var filter := SceneFilter.new()
	var first := Camera3D.new()
	var second := Camera3D.new()
	root.add_child(first)
	root.add_child(second)
	filter.follow(first, SceneFilter.Style.INK_BANKS, 1.0)
	check(first.compositor != null, "The filter attaches to the current camera")
	filter.follow(second, SceneFilter.Style.INK_LAYERED, 1.0)
	check(first.compositor == null and second.compositor != null, "A camera change moves the filter")
	filter.follow(second, SceneFilter.Style.INK_BANKS, 0.0)
	check(second.compositor == null, "Zero strength removes the filter")
	filter.follow(second, SceneFilter.Style.INK_BANKS, 1.0)
	filter.release()
	check(second.compositor == null, "Releasing the filter clears the camera")
	first.free()
	second.free()
	var style: int = settings.get_setting(&"scene_filter")
	var strength: float = settings.get_setting(&"filter_strength")
	settings.set_setting(&"scene_filter", SceneFilter.Style.ORIGINAL)
	check(settings.scene_filter_strength() == 0.0, "The original picture draws no pen marks on the ground")
	settings.set_setting(&"scene_filter", SceneFilter.Style.INK_BANKS)
	check(settings.scene_filter_strength() == (strength if settings.supports_scene_filter() else 0.0), "Pen marks follow the filter strength")
	settings.set_setting(&"scene_filter", style)

func run() -> void:
	var settings := root.get_node("GameSettings")
	var directory := "res://.godot/settings-test-%d" % OS.get_process_id()
	var path := directory.path_join("preferences.cfg")
	check(DirAccess.make_dir_recursive_absolute(directory) == OK, "Create an isolated preferences directory")
	var config := ConfigFile.new()
	config.set_value("display", "window_mode", 0)
	config.set_value("input", "sensitivity", -1.0)
	config.set_value("audio", "captions", true)
	check(config.save(path) == OK and settings.load_preferences(path) == OK, "Read the preferences fixture")
	check(settings.get_setting(&"sensitivity") == settings.DEFAULTS.sensitivity and settings.get_setting(&"captions"),
		"Invalid sensitivity falls back and valid captions survive")
	check(settings.begin_window_preview(1) and settings.get_setting(&"window_mode") == 1, "Window preview changes the active value")
	settings.set_setting(&"captions", false)
	check(settings.flush() == OK and config.load(path) == OK and config.get_value("display", "window_mode") == 0,
		"Flushing other settings retains the committed window mode during preview")
	settings.cancel_window_preview()
	check(settings.get_setting(&"window_mode") == 0, "Cancel restores the committed window mode")
	var retry_directory := directory.path_join("retry")
	settings.storage_path = retry_directory.path_join("preferences.cfg")
	settings.set_setting(&"captions", true)
	check(settings.flush() != OK, "Saving without a destination directory fails")
	check(DirAccess.make_dir_recursive_absolute(retry_directory) == OK and settings.flush() == OK and config.load(settings.storage_path) == OK,
		"Retry writes the pending changes after the destination becomes available")
	check(config.get_value("display", "window_mode") == 0 and config.get_value("audio", "captions"),
		"Retry persists the rolled-back window mode and pending caption setting")
	await check_scene_filter(settings)
	DirAccess.remove_absolute(settings.storage_path)
	DirAccess.remove_absolute(retry_directory)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	if failures.is_empty(): print("PASS: preferences validation, preview rollback and write retry")
	quit(0 if failures.is_empty() else 1)
