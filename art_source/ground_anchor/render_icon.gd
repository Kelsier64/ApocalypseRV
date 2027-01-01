extends SceneTree
## Renders the anchor's inventory icon from the item scene.
const TARGET := "res://assets/inventory/ground_anchor.png"

func _initialize() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(1024, 1024)
	view.transparent_bg = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.86, 0.92, 0.95)
	environment.environment.ambient_light_energy = 1.3
	view.add_child(environment)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, 205, 0)
	key.light_energy = 2.4
	view.add_child(key)
	var anchor: GroundAnchor = load(GroundAnchor.SCENE).instantiate()
	anchor.presentation_only = true
	anchor.freeze = true
	view.add_child(anchor)
	anchor.rotation_degrees.z = -24.0
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 0.94
	view.add_child(camera)
	camera.look_at_from_position(Vector3(-0.9, 1.1, -2.0), Vector3(0.03, 0.06, 0))
	camera.make_current()
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	var picture := view.get_texture().get_image()
	picture.convert(Image.FORMAT_RGBA8)
	picture.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	print("ICON ", error_string(picture.save_png(TARGET)), " ", picture.get_used_rect())
	quit()
