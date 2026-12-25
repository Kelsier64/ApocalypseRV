extends Node3D

class CoverageDial extends DispatchNetwork:
	var strength := 1.0

	func _init() -> void:
		super()
		coverage.append(Vector2.ZERO)

	func coverage_gap(_point: Vector3) -> float:
		return lerpf(rules().coverage_fade.y, -rules().coverage_fade.x, strength)

var world: Node3D
var rv: Chassis
var player: CharacterBody3D
var coverage := CoverageDial.new()
var field: WorldField
var road_frame: Transform3D
var speaker: DispatchSpeaker

func _ready() -> void:
	get_window().title = "ApocalypseRV - Dispatch Speaker"
	world = preload("res://world/test_world.tscn").instantiate()
	var generator := world.get_node("WorldGenerator")
	generator.world_seed = 42
	generator.profile = WorldProfile.new()
	field = WorldField.new(generator.world_seed, generator.profile)
	road_frame = preload("res://tests/support/open_road_probe.gd").frame(field, RoutePressureState.FOREST_START + 40.0)
	coverage.name = "DispatchNetwork"
	coverage.set_process(false)
	world.add_child(coverage)
	world.get_node("NewRv").transform = Transform3D.IDENTITY
	rv = world.get_node("NewRv/Chassis")
	player = world.get_node("Player")
	speaker = rv.get_node("DispatchSpeaker")
	rv.transform = road_frame.translated(Vector3.UP * 1.25)
	player.position = rv.position + Vector3.UP * 2.0
	add_child(world)
	await world.wait_for_play()
	rv.handbrake = true
	rv.set_engine_running(true)
	rv.set_gear(1)
	rv.get_node("DriverSeat").interact_hold(player)
	world.get_node("WorldClock").set_time(1, 12)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.section("Dispatch speaker")
	controls.note("The supervisor only speaks when something happens. Reminders break up outside coverage, alerts never do. Captions: Settings > Audio > Broadcast Captions.")
	controls.buttons([["Fog", _remind.bind(SupervisorReminders.FOG)], ["Night", _remind.bind(SupervisorReminders.NIGHT)],
		["Previous unit", _remind.bind(SupervisorReminders.predecessor(DispatchNetwork.unit))], ["Giant misread", _remind.bind("warning unit sierra four . ahead . status nominal .")]])
	controls.readout("Last line", func(): return speaker.caption if is_instance_valid(speaker) and not speaker.caption.is_empty() else "None yet")
	controls.button("Play an alert", func(): if is_instance_valid(speaker): speaker.insert(SupervisorVoice.due(6)))
	controls.slider("Signal", 0.0, 1.0, 0.01, 1.0, func(s: float): coverage.strength = s)
	controls.readout("HUD link", func(): return player.health_bar.link_text())
	controls.readout("Reception", func(): return "%s  %.0f%%" % [speaker.get_status(), speaker.strength * 100] if is_instance_valid(speaker) else "Removed")
	var fade := DispatchNetwork.rules().coverage_fade
	controls.buttons([["In coverage", _tune.bind(1.0)], ["At the edge", _tune.bind(fade.y / (fade.x + fade.y))], ["Far outside", _tune.bind(0.0)]])
	controls.buttons([["Drain battery", _battery.bind(false)], ["Refill battery", _battery.bind(true)]])
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("DISPATCH_PLAYGROUND_READY seated=", is_instance_valid(rv.get_node("DriverSeat").current_driver))
	if "--capture" in OS.get_cmdline_user_args():
		await _capture()

func _remind(line: String) -> void:
	if is_instance_valid(speaker): speaker.remind(PackedStringArray([line]))

func _tune(strength: float) -> void:
	coverage.strength = strength

func _battery(full: bool) -> void:
	if not full: rv.set_engine_running(false)
	rv.current_power = rv.max_power if full else 0.0

func _capture() -> void:
	var folder := "res://.godot/dispatch-captures/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	await get_tree().create_timer(1.0).timeout
	await _snapshot(folder + "driver.png")
	await _capture_link(folder)
	var camera := Camera3D.new()
	camera.cull_mask = get_viewport().get_camera_3d().cull_mask
	speaker.add_child(camera)
	camera.position = Vector3(-0.19, -0.09, 0.91)
	camera.look_at(speaker.to_global(Vector3(0, -0.05, 0.04)))
	camera.fov = 42.0
	camera.make_current()
	# Inspection light for the close-up only; the driver view uses normal cabin lighting.
	var light := OmniLight3D.new()
	speaker.add_child(light)
	light.position = Vector3(-0.3, 0.13, 0.8)
	light.light_color = Color("fff3dd")
	light.light_energy = 0.85
	light.omni_range = 1.8
	HUDVisibility.set_cinematic(get_viewport(), true)
	await _snapshot(folder + "panel.png")
	rv.get_node("DriverSeat/Camera3D").make_current()
	HUDVisibility.set_cinematic(get_viewport(), false)
	camera.queue_free()
	light.queue_free()
	await get_tree().process_frame
	world.queue_free()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_tree().quit(0)

## The HUD line in, just past, just back inside and well inside the edge.
func _capture_link(folder: String) -> void:
	var rules := DispatchNetwork.rules()
	for shot: Array in [["link_inside", -rules.coverage_fade.x], ["link_outside", rules.link_margin], ["link_edge", -rules.link_margin * 0.5], ["link_restored", -rules.link_margin * 2.0]]:
		coverage.strength = inverse_lerp(rules.coverage_fade.y, -rules.coverage_fade.x, shot[1])
		await get_tree().create_timer(player.health_bar.LINK_SAMPLE * 2.0).timeout
		print("LINK: ", shot[0], " ", player.health_bar.link_text())
		await _snapshot(folder + shot[0] + ".png")
	coverage.strength = 1.0

func _snapshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("CAPTURE: ", path, " ", error_string(error))
