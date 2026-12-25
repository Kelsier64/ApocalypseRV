extends SceneTree
## Renders the driver seat's inventory icon from the assembled cockpit scene.
const TARGET := "res://assets/inventory/driver_seat.png"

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
	environment.environment.ambient_light_energy = 1.1
	view.add_child(environment)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, 62, 0)
	key.light_energy = 2.0
	view.add_child(key)
	var seat: RigidBody3D = load("res://equipment/driver_seat.tscn").instantiate()
	seat.presentation_only = true
	seat.freeze = true
	view.add_child(seat)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.42
	view.add_child(camera)
	camera.look_at_from_position(Vector3(2.66, 2.75, 2.54), Vector3(0.06, 0.72, -0.58))
	camera.make_current()
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	var picture := view.get_texture().get_image()
	picture.convert(Image.FORMAT_RGBA8)
	picture.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	print("ICON ", error_string(picture.save_png(TARGET)), " ", picture.get_used_rect())
	quit()
