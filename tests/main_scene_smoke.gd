extends SceneTree
## The title must start a unit, and its world, terrain, navigation and player must all become usable.
var settings: Node
var previous_storage_path: String
var previous_dirty: bool
var previous_save_delay: float
var previous_save_error: Error

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	settings = root.get_node("GameSettings")
	previous_storage_path = settings.storage_path
	previous_dirty = settings._dirty
	previous_save_delay = settings._save_delay
	previous_save_error = settings.last_save_error
	var isolated_path := "res://.godot/test-logs/main-smoke/preferences.cfg"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(isolated_path.get_base_dir()))
	settings.storage_path = isolated_path
	var title: TitleScreen = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	title.world_seed = 42
	root.add_child(title)
	current_scene = title
	title.pick(0)
	var offered := Time.get_ticks_msec() + 10000
	while not (title.choosing and title.shell) and Time.get_ticks_msec() < offered: await process_frame
	if not title.choosing or title.items()[title.selected] != "normal":
		push_error("FAIL: the title did not offer the difficulties with normal selected")
		_finish(title, 1)
		return
	var awake: Array[Node] = []
	title.started.connect(func(entered: Node) -> void: awake.append(entered))
	title.pick(title.selected)
	while current_scene == title: await process_frame
	var world: Node3D = current_scene
	var player: CharacterBody3D = world.get_node("Player")
	var menu: CanvasLayer = player.get_node("SettingsMenu")
	if await world.wait_for_play(0):
		push_error("FAIL: world reported ready before navigation synchronization")
		_finish(world, 1)
		return
	_escape()
	await process_frame
	if player.settings_open or menu.visible or player.can_open_settings():
		push_error("FAIL: production settings opened before play readiness")
		_finish(world, 1)
		return
	var clock_before: Dictionary = world.get_node("WorldClock").capture()
	if not await world.wait_for_play(60000):
		push_error("FAIL: world.ready_for_play timed out")
		_finish(world, 1)
		return
	if world.get_node("WorldGenerator").active_chunks.size() < world.get_node("WorldGenerator").restore_keys.size():
		push_error("FAIL: the unit was about to wake in an unfinished opening")
		_finish(world, 1)
		return
	var deadline := Time.get_ticks_msec() + 20000
	while awake.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	if awake != [world] or not world.get_node("WorldClock").can_process() or world.get_node("WorldClock").capture() != clock_before:
		push_error("FAIL: the unit did not wake in the world the title loaded")
		_finish(world, 1)
		return
	while player.recovery.visible: await process_frame
	if not await _opening_visibility_ready(world):
		_finish(world, 1)
		return
	_escape()
	await process_frame
	if not player.settings_open or not menu.visible or paused or root.gui_get_focus_owner() == null:
		push_error("FAIL: production Escape did not open focused settings without pausing")
		_finish(world, 1)
		return
	_escape()
	await process_frame
	if player.settings_open or menu.visible:
		push_error("FAIL: production Escape did not close settings")
		_finish(world, 1)
		return
	var before := player.global_position
	Input.action_press("move_forward")
	for i in range(30): await physics_frame
	Input.action_release("move_forward")
	var travelled := Vector2(player.global_position.x - before.x, player.global_position.z - before.z).length()
	if not player.global_transform.is_finite() or travelled < 0.1:
		push_error("FAIL: ready player cannot move")
		_finish(world, 1)
		return
	print("PASS: WORLD_READY_FOR_PLAY from the title, frozen opening visibility, production Escape settings routing and player movement")
	_finish(world, 0)

func _opening_visibility_ready(world: Node3D) -> bool:
	var clock: WorldClock = world.get_node("WorldClock")
	var generator := world.get_node("WorldGenerator")
	var clock_before := clock.capture()
	var weather_before := clock.weather.capture()
	var deadline := Time.get_ticks_msec() + 20000
	for frame in range(720):
		if clock.running or clock.weather_running or clock.capture() != clock_before or clock.weather.capture() != weather_before:
			push_error("FAIL: opening visibility recovery advanced frozen time or weather")
			return false
		var camera := world.get_viewport().get_camera_3d()
		var clearance: float = generator.completed_scenery_clearance(camera.global_position)
		var mist := clock.atmosphere.mist(clock.effective_visual_weather(), clock.haze_dust, clock.dust_surge)
		if clock.relay_haze.air != null:
			clock.atmosphere.relay_mist(mist, clock.relay_air, clock.relay_haze.air.sand, clock.relay_wall)
		var expected := minf(mist.depth_end, clampf(clearance - clock.atmosphere.stream_margin, 1.0, clock.atmosphere.landscape_end))
		if expected > 1.0 and clock.environment.fog_depth_end >= expected - 0.5:
			return true
		if Time.get_ticks_msec() >= deadline: break
		await process_frame
	push_error("FAIL: ready opening retained near streaming fog instead of recovering completed scenery visibility")
	return false

func _escape() -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = pressed
		Input.parse_input_event(event)

func _finish(world: Node, result: int) -> void:
	world.free()
	# The menu's exit flush still targets the fixture. Restore pending state only
	# after all production nodes have exited, so the smoke never saves user data.
	settings.storage_path = previous_storage_path
	settings._dirty = previous_dirty
	settings._save_delay = previous_save_delay
	settings.last_save_error = previous_save_error
	quit(result)
