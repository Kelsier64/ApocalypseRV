extends SceneTree
## Windowed Forward+ benchmark. Pass --gpu-profile --script scripts/benchmark_night_rendering.gd.
## Use a local override.cfg with [debug] settings/profiler/max_timestamp_query_elements=1024.
## The default run compares parked driver and standing carry views. Add -- --main-count
## to compare fog volumes and local-light shadows in the paused production world.

const DEVICE_TYPES := [Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_TYPE_SHADOW]
const INFO_TYPES := [Viewport.RENDER_INFO_OBJECTS_IN_FRAME, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME]
const INVALID_GPU_MS := 1_000_000.0
var adaptation: NightVisionEffect
var drive_mirrors: Node
var player: Node
var carry: Node
var rv: Chassis

func _init() -> void:
	run.call_deferred()

func run() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_rendering_device() == null:
		push_error("Forward+ window and GPU timestamps required")
		quit(1)
		return
	seed(42)
	root.get_node("GameSettings").values = root.get_node("GameSettings").DEFAULTS.duplicate()
	root.get_node("GameSettings").set_setting(&"window_mode", 0, false)
	root.get_node("GameSettings").set_setting(&"vsync", false, false)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1024, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if "--main-count" in OS.get_cmdline_user_args():
		await count_main()
	else:
		await drive()
	quit()

func boot(path: String) -> Node3D:
	var level := (load(path) as PackedScene).instantiate() as Node3D
	level.set_meta("checkpoint_staging", true)
	level.get_node("WorldGenerator").world_seed = 42
	root.add_child(level)
	current_scene = level
	if not await level.wait_for_play(95000):
		push_error("Render benchmark: world not ready")
		quit(1)
		return null
	level.get_node("WorldGenerator").set_process(false)
	var clock := level.get_node("WorldClock") as WorldClock
	clock.weather_running = false
	clock.weather.set_weather(Vector3(0.35, 0, 0), true)
	clock.set_time(1, 22)
	clock.set_process(false)
	adaptation = level.get_node("DarkAdaptation")
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	player = level.get_node("Player")
	rv = level.get_node("NewRv/Chassis")
	drive_mirrors = rv.get_node("Mirrors")
	rv.headlights_requested = true
	print("RENDER adapter=%s method=%s size=%s msaa=%s ssao=%s fog=%s seed=42 22:00" % [
		RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method(),
		root.size, root.msaa_3d, clock.environment.ssao_enabled, clock.environment.volumetric_fog_enabled])
	return level

func drive() -> void:
	var level := await boot("res://world/test_world.tscn")
	if level == null: return
	rv.freeze = true
	rv.get_node("DriverSeat").interact_hold(player)
	if not rv.is_player_driving:
		push_error("Render benchmark: seat entry failed")
		quit(1)
		return
	player.inventory.items.clear()
	player.inventory.active_slot = 0
	player._equip_active_slot()
	for cycle in 3:
		for scenario in [0, 1, 2, 3] if cycle != 1 else [3, 2, 1, 0]:
			adaptation.enabled = scenario > 0
			drive_mirrors.render_enabled = scenario > 1
			player.inventory.items.clear()
			if scenario == 3: player.inventory.add_item("Flashlight", false, "res://props/flashlight.tscn")
			player._equip_active_slot()
			await sample("seat_%d" % scenario, cycle)
	var eye := rv.get_node("DriverSeat").seat_camera as Camera3D
	var view := eye.global_transform
	rv.get_node("DriverSeat").release_for_execution(player)
	player.set_physics_process(false)
	player.camera.global_transform = view
	adaptation.enabled = true
	drive_mirrors.render_enabled = false
	for cycle in 3:
		for held in [false, true]:
			player.inventory.items.clear()
			if held: player.inventory.add_item("Flashlight", false, "res://props/flashlight.tscn")
			player._equip_active_slot()
			await sample("foot_%d" % int(held), cycle)

func count_main() -> void:
	var level := await boot("res://world/main_world.tscn")
	if level == null: return
	var field: WorldField = level.get_node("WorldGenerator").field
	# Stand on the opening road, 12 m short of a streetlight when one is loaded.
	var lamps_on_road := level.find_children("StreetlightV3*", "Node3D", true, false)
	var target := Vector3(0, 0, -45.0)
	if not lamps_on_road.is_empty(): target = lamps_on_road[0].global_position
	var query := field.road_query(target.x, target.z)
	var ahead := Vector3(query.direction.x, 0.0, query.direction.y)
	var stand := target - ahead * 12.0
	stand.y = field.height_at(stand.x, stand.z)
	var pose := Transform3D(Basis.looking_at(ahead), stand)
	var camera := Camera3D.new()
	camera.far = player.camera.far
	camera.cull_mask = player.camera.cull_mask
	camera.fov = player.camera.fov
	level.add_child(camera)
	camera.global_transform = pose.translated(Vector3.UP * 1.75)
	camera.make_current()
	for frame in 30: await RenderingServer.frame_post_draw
	adaptation.process_mode = Node.PROCESS_MODE_ALWAYS
	paused = true
	var fog := level.find_children("*", "FogVolume", true, false).filter(func(volume): return volume.is_visible_in_tree())
	var lamps := level.find_children("*", "Light3D", true, false)
	var shadow_locals := lamps.filter(func(light): return light.shadow_enabled and not light is DirectionalLight3D)
	print("WORLD_COUNTS at=%s fog=%d lights=%d local_shadow_flags=%d" % [
		stand.round(), fog.size(), lamps.size(), shadow_locals.size()])
	for cycle in 3:
		for enabled in [true, false]:
			for volume in fog: volume.visible = enabled
			for light in shadow_locals: light.shadow_enabled = enabled
			await sample("main_%d" % int(enabled), cycle)

func median(data: Array) -> float:
	data.sort()
	return data[data.size() / 2]

func sample(label: String, cycle: int) -> void:
	var subviews: Array[SubViewport] = []
	for child in current_scene.find_children("*", "SubViewport", true, false):
		subviews.append(child)
		RenderingServer.viewport_set_measure_render_time(child.get_viewport_rid(), true)
	for frame in 30: await RenderingServer.frame_post_draw
	var wall: Array = []
	var root_gpu: Array = []
	var baseline_reference: Array = []
	var visible: Array = [[], [], []]
	var shadow: Array = [[], [], []]
	var global_draws: Array = []
	var whole_gpu: Array = []
	var device := RenderingServer.get_rendering_device()
	var timestamp_limit: int = ProjectSettings.get_setting("debug/settings/profiler/max_timestamp_query_elements")
	var previous := Time.get_ticks_usec()
	for frame in 120:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		wall.append((now - previous) / 1000.0)
		var timestamps := device.get_captured_timestamps_count()
		if timestamps > 1 and timestamps < timestamp_limit:
			whole_gpu.append((device.get_captured_timestamp_gpu_time(timestamps - 1) - device.get_captured_timestamp_gpu_time(0)) / 1000000.0)
		previous = now
		var root_ms := RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		# Godot 4.7.2 can wrap the root timestamp with all mirrors active.
		if root_ms < INVALID_GPU_MS: root_gpu.append(root_ms)
		for view in adaptation._views:
			if view.target.get_ref() == root and view.reference.render_target_update_mode != SubViewport.UPDATE_DISABLED:
				baseline_reference.append(RenderingServer.viewport_get_measured_render_time_gpu(view.reference.get_viewport_rid()))
		for i in INFO_TYPES.size():
			visible[i].append(root.get_render_info(DEVICE_TYPES[0], INFO_TYPES[i]))
			shadow[i].append(root.get_render_info(DEVICE_TYPES[1], INFO_TYPES[i]))
		global_draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var active: Array = []
	for viewport in subviews:
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid())
		if viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED or viewport.get_parent() == drive_mirrors:
			active.append(["%s/%s" % [viewport.get_parent().name, viewport.name], viewport.size, snappedf(gpu, .01), viewport.render_target_update_mode])
	print("RENDER %s run=%d wall=%.3f whole_gpu=%.3f root_gpu=%.3f root_reference_gpu=%.3f visible=%s shadow=%s draw_all=%d held=%s views=%s" % [
		label, cycle, median(wall), median(whole_gpu) if not whole_gpu.is_empty() else -1.0,
		median(root_gpu) if not root_gpu.is_empty() else -1.0,
		median(baseline_reference) if not baseline_reference.is_empty() else 0.0,
		visible.map(median), shadow.map(median), median(global_draws), is_instance_valid(player.held_item_node), active])
