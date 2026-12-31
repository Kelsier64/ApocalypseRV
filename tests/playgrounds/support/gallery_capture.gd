extends RefCounted
## Opt-in still captures. Call prepare before the scripted shot, then finish once.

const RESOLUTION := Vector2i(1920, 1080)
const Settings := preload("res://core/game_settings.gd")


static func option(key: String) -> String:
	var prefix := "--%s=" % key
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix): return arg.trim_prefix(prefix)
	return ""


static func active() -> bool:
	return not option("gallery-shot").is_empty()


static func prepare(window: Window, hud := false) -> void:
	seed(0)
	# Redirect even a delayed settings save into the scratch capture directory.
	var settings := window.get_node("GameSettings") as Settings
	settings.load_preferences(option("gallery-output").get_base_dir().path_join("capture-preferences.cfg"))
	var preset: Dictionary = Settings.PRESETS[0 if option("gallery-shot").ends_with("-default") else 3]
	for key: String in preset:
		settings.set_setting(StringName(key), preset[key], false)
	settings.set_setting(&"window_mode", 0, false)
	settings.set_setting(&"vsync", false, false)
	window.size = RESOLUTION
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_size = RESOLUTION
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if not hud and not HUDVisibility.hud_hidden: HUDVisibility.toggle(window.get_tree())


static func aim(player: CharacterBody3D, target: Vector3, fov: float) -> void:
	player.look_at(Vector3(target.x, player.global_position.y, target.z))
	player.camera.look_at(target)
	player.camera.fov = fov
	player.reset_physics_interpolation()


static func stand(player: CharacterBody3D, position: Vector3, target: Vector3, fov: float, ticks := 10) -> void:
	player.global_position = position
	player.velocity = Vector3.ZERO
	for i in ticks: await player.get_tree().physics_frame
	aim(player, target, fov)


static func finish(window: Window) -> void:
	if await save_frame(window): window.get_tree().quit.call_deferred()


static func save_frame(window: Window) -> bool:
	for i in 5: await RenderingServer.frame_post_draw
	var image := window.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var path := option("gallery-output")
	var error := image.save_png(path)
	if error != OK:
		fail(window.get_tree(), "could not save %s: %s" % [path, error_string(error)])
		return false
	print("GALLERY_CAPTURE ", path, " ", image.get_size())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


static func fail(tree: SceneTree, message: String) -> void:
	push_error("Gallery: " + message)
	tree.quit(1)
