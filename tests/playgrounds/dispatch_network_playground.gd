extends Node3D
## Look over the supervisor's network devices where the player meets them.
## The models have no game logic yet; this scene only lights them and draws sample screens.

const SCREEN := preload("res://assets/models/dispatch_network/dispatch_screen.glb")
const GLASS := preload("res://assets/models/dispatch_network/crt_glass.gdshader")
## A strike swaps the whole tube between inverse and normal on an even beat, then holds the list as long.
## The lamp blinks on the same beat throughout, so the cycle is an even number of beats.
const STRIKE_BEAT := 0.4
const STRIKE_SWAPS := 6
const STRIKE_HOLD := STRIKE_SWAPS
## Wall plate on the post between the left middle and left rear panels, in chassis space.
const SCREEN_MOUNT := Vector3(-1.8, 2.03, 2.0)
const SCREEN_BACK := 0.156 # Wall plate to the model's origin.
const STATIONS := [["K7", "NE", "104.2"], ["M3", "E", "98.6"], ["D9", "SW", "101.4"]]
const PHOSPHOR_BACK := Color("07110d")

var rv: Chassis
var player: CharacterBody3D
var device: Node3D
var page := Control.new()
var glass := ShaderMaterial.new()
var capturing := false
var strike := false
var powered := true
var clock := 0.0
var drawn := ""
var lens: StandardMaterial3D
var lens_energy: float
var sun: DirectionalLight3D
var environment: Environment
var daylight: Vector2


func _ready() -> void:
	get_window().title = "ApocalypseRV - Dispatch Network"
	PlaygroundStage.flat_lot(self)
	environment = (get_child(0) as WorldEnvironment).environment
	sun = get_child(1) as DirectionalLight3D
	daylight = Vector2(environment.ambient_light_energy, sun.light_energy)
	rv = PlaygroundStage.parked_rv(self)
	set_process(false)
	_mount_screen()
	set_process(true)
	for i in 60: await get_tree().physics_frame
	player = PlaygroundStage.player(self, rv.to_global(Vector3(-0.2, 0.55, 2.0)), PI * 0.5)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.section("Dispatch screen")
	controls.note("Model review only. The screen shows sample data and cannot be used or moved yet.")
	controls.toggle("Strike", false, _strike)
	controls.toggle("Powered", true, _power)
	controls.toggle("Night", false, _night)
	controls.button("Press repeat button", _press)
	print("DISPATCH_NETWORK_READY")
	if "--capture" in OS.get_cmdline_user_args(): await _capture()


func _mount_screen() -> void:
	device = SCREEN.instantiate()
	device.rotation.y = PI * 0.5
	device.position = SCREEN_MOUNT + Vector3.RIGHT * SCREEN_BACK
	rv.add_child(device)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	viewport.add_child(page)
	glass.shader = GLASS
	glass.set_shader_parameter("page", viewport.get_texture())
	(device.get_node("Screen") as MeshInstance3D).set_surface_override_material(0, glass)
	var lamp := device.get_node("PilotLens") as MeshInstance3D
	lens = lamp.get_active_material(0).duplicate()
	lens_energy = lens.emission_energy_multiplier
	lamp.set_surface_override_material(0, lens)
	_advance(0.0)


func _process(delta: float) -> void:
	if not capturing: _advance(delta)


func _strike(on: bool) -> void:
	strike = on
	clock = 0.0
	_advance(0.0)


func _advance(delta: float) -> void:
	clock += delta
	var beat := int(clock / STRIKE_BEAT) % (STRIKE_SWAPS + STRIKE_HOLD)
	var alarm := strike and beat < STRIKE_SWAPS
	var inverse := beat % 2 == 0
	var wanted := "alarm_%s" % inverse if alarm else "list_%s" % strike
	if wanted != drawn:
		drawn = wanted
		if alarm: _draw_alarm(inverse)
		else: _draw_page()
	glass.set_shader_parameter("power", 1.0 if powered else 0.0)
	lens.emission_energy_multiplier = lens_energy if powered and (inverse or not strike) else 0.0


func _clear_page(back: Color) -> void:
	for child in page.get_children(): child.free()
	_bar(Rect2(0, 0, 640, 480), back)


func _draw_alarm(inverse: bool) -> void:
	var ink := PHOSPHOR_BACK if inverse else RVTerminalTheme.NET
	_clear_page(RVTerminalTheme.NET if inverse else PHOSPHOR_BACK)
	_text("STRIKE", Vector2(28, 70), 158, ink)
	_text("LEVEL 1", Vector2(28, 262), 110, ink)


## Where to go, never what to bring: a station may ask for more than a line can hold.
func _draw_page() -> void:
	var bright := RVTerminalTheme.NET
	var dim := PHOSPHOR_BACK.lerp(bright, 0.62)
	_clear_page(PHOSPHOR_BACK)
	_bar(Rect2(0, 0, 640, 96), bright)
	_text("STRIKE" if strike else "QUOTA", Vector2(28, 4), 64, PHOSPHOR_BACK)
	_text("LEVEL 1" if strike else "2D 14:20", Vector2(28, 4), 64, PHOSPHOR_BACK, true)
	for i in STATIONS.size():
		var top := 100 + i * 124
		if i > 0: _bar(Rect2(28, top, 584, 4), dim)
		_text(STATIONS[i][0], Vector2(28, top - 5), 96, bright)
		_text(STATIONS[i][1], Vector2(204, top + 7), 80, bright)
		_text(STATIONS[i][2], Vector2(28, top + 7), 80, dim, true)


func _bar(rect: Rect2, color: Color) -> void:
	var bar := ColorRect.new()
	bar.color = color
	bar.position = rect.position
	bar.size = rect.size
	page.add_child(bar)


func _text(text: String, at: Vector2, size: int, color: Color, right := false) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", RVTerminalTheme.FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.position = at
	if right:
		label.size.x = 640 - at.x * 2
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	page.add_child(label)


func _power(on: bool) -> void:
	powered = on
	_advance(0.0)


func _night(on: bool) -> void:
	environment.ambient_light_energy = daylight.x * (0.08 if on else 1.0)
	environment.background_energy_multiplier = 0.05 if on else 1.0
	sun.light_energy = daylight.y * (0.02 if on else 1.0)


func _press() -> void:
	var key := device.get_node("RepeatButton") as Node3D
	var travel := create_tween()
	travel.tween_property(key, "position:z", -0.005, 0.06).as_relative()
	travel.tween_property(key, "position:z", 0.005, 0.12).as_relative()


func _capture() -> void:
	capturing = true
	var folder := "res://.godot/dispatch-network-captures/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	HUDVisibility.set_cinematic(get_viewport(), true)
	player.visible = false
	var camera := Camera3D.new()
	camera.cull_mask = player.camera.cull_mask
	camera.fov = player.camera.fov
	camera.near = 0.025
	rv.add_child(camera)
	camera.make_current()
	var eye := 0.5 + (player.camera as Camera3D).position.y
	# name, eye position, target, powered, night, strike
	for shot: Array in [
		["reading", Vector3(-0.75, eye, 1.95), SCREEN_MOUNT, true, false, false],
		["strike", Vector3(-0.75, eye, 1.95), SCREEN_MOUNT, true, false, true],
		["reading_far", Vector3(-0.2, eye, 1.95), SCREEN_MOUNT, true, false, false],
		["aisle", Vector3(0.35, eye, 0.7), SCREEN_MOUNT + Vector3(0, -0.25, 0), true, false, false],
		["from_driver", Vector3(-0.1, eye, -2.6), SCREEN_MOUNT, true, false, false],
		["side", Vector3(-1.05, eye - 0.1, 1.35), SCREEN_MOUNT, true, false, false],
		["off", Vector3(-0.95, eye, 2.35), SCREEN_MOUNT, false, false, false],
		["night", Vector3(0.1, eye, 1.4), SCREEN_MOUNT + Vector3(0, -0.15, 0), true, true, false],
	]:
		camera.position = shot[1]
		camera.look_at(rv.to_global(shot[2]), rv.global_basis.y)
		_power(shot[3])
		_night(shot[4])
		_strike(shot[5])
		_advance(STRIKE_BEAT * (STRIKE_SWAPS + 0.5))
		for i in 3: await RenderingServer.frame_post_draw
		var path: String = folder + shot[0] + ".png"
		print("CAPTURE: ", path, " ", error_string(get_viewport().get_texture().get_image().save_png(path)))
	# One frame per beat, through the alarm and into the held list.
	camera.position = Vector3(-0.75, eye, 1.95)
	camera.look_at(rv.to_global(SCREEN_MOUNT), rv.global_basis.y)
	_power(true)
	_night(false)
	_strike(true)
	_advance(STRIKE_BEAT * 0.5)
	for frame in STRIKE_SWAPS + 2:
		for i in 2: await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(folder + "strike_%02d.png" % frame)
		_advance(STRIKE_BEAT)
	get_tree().quit(0)
