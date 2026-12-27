extends RefCounted
## Runs inside the resource-cycle process, before the final driving interaction.

static func run(world: Node3D, rv: Chassis, player: CharacterBody3D, check: Callable) -> void:
	var tree := world.get_tree()
	var saved := {
		"fuel": rv.current_fuel, "power": rv.current_power,
		"fuel_cheat": rv.unlimited_fuel, "power_cheat": rv.unlimited_power,
		"materials_cheat": rv.unlimited_materials, "engine": rv.energy.engine_running,
		"charging": rv.energy.charging, "items": rv.storage.items.duplicate(true),
	}
	rv.set_engine_running(false)
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	clock.running = false
	clock.weather_running = false
	clock.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(clock)
	# A disabled checkpoint candidate deliberately shares the root viewport.
	# Command lookup must follow the RV hierarchy rather than global groups.
	var staged := Node3D.new()
	staged.set_meta("entity_domain", true)
	staged.process_mode = Node.PROCESS_MODE_DISABLED
	tree.root.add_child(staged)
	var staged_clock := WorldClock.new()
	staged_clock.name = "WorldClock"
	staged.add_child(staged_clock)
	staged_clock.set_time(12, 4.0)
	staged_clock.weather.set_weather(Vector3(0, 1, 1), true)
	var staged_time := staged_clock.capture()
	var staged_weather := staged_clock.weather.capture()
	var commands := RVTerminalCommands.new()
	var context := {"rv": rv, "world": staged, "clock": staged_clock, "player": player}
	var clock_before := clock.capture()
	var weather_before := clock.weather.capture()
	var children_before := world.get_child_count()
	for line in ["help", "help time", "help weather", "help wind", "cheat", "status", "time", "weather", "wind"]:
		check.call(commands.execute(line, context).ok, "Terminal read succeeds: " + line)
	var help := "\n".join(commands.execute("help", context).lines)
	check.call(not help.contains("cheat") and help.contains("time") and help.contains("weather") and help.contains("wind"), "Only reads appear in help")
	check.call(commands.execute("help cheat", context).lines[0] == "Unknown command: cheat", "Help treats cheat as unknown")
	for prefix in ["che", "cheat", "help che", "time ", "weather ", "wind "]:
		check.call(commands.completion_candidates(prefix, context).is_empty(), "Completion hides writes: " + prefix)
	var options := commands.completion_candidates("cheat ", context)
	for name: String in CheatCommand.RV + CheatCommand.WORLD + ["off"]:
		check.call(options.has("cheat " + name), "Argument completion offers " + name)
	check.call(commands.completion_candidates("cheat power fly o", context) == PackedStringArray(["cheat power fly off", "cheat power fly on"]), "Multiple toggles complete")
	for line in ["cheat skip", "cheat seed 2", "cheat god skip"]:
		check.call(commands.execute(line, context).lines[0].contains("not available here"), "Title-only cheat: " + line)
	for line in ["cheat true", "cheat false", "cheat status", "cheat fuel true", "cheat fly status", "cheat fly false", "time set 00:00", "weather set clear", "wind set gale"]:
		check.call(not commands.execute(line, context).ok, "Obsolete command rejected: " + line)
	check.call(not commands.execute("cheat power fly", {"rv": rv}).ok, "Flight requires an operator")
	check.call(commands.execute("cheat fly", context).ok and player.is_cheat_flying(), "Flight flips on")
	for line in ["cheat fly TRUE", "cheat fly 1", "cheat fly off extra", "cheat god fly invalid", "cheat fly fly"]:
		check.call(not commands.execute(line, context).ok and player.is_cheat_flying() and not player.god_mode, "Malformed flight command is atomic: " + line)
	check.call(commands.execute("cheat fly off", context).ok and not player.is_cheat_flying(), "Flight disables in clear space")
	check.call(commands.completion_candidates("cheat weather heavy_", context) == PackedStringArray(["cheat weather heavy_fog", "cheat weather heavy_rain"]), "Weather completion includes heavy fog and rain")
	check.call(clock.capture() == clock_before and clock.weather.capture() == weather_before and world.get_child_count() == children_before and _resources_unchanged(rv, saved), "Help, completion and status preserve resources, time, weather RNG and hierarchy")
	check.call(_flags(rv) == [saved.fuel_cheat, saved.power_cheat, saved.materials_cheat], "Read-only commands do not change cheats")
	check.call(commands.execute("cheat fuel materials power on", context).ok and _flags(rv) == [true, true, true], "One command enables all resources on the connected RV")
	check.call(commands.execute("cheat power off", context).ok and _flags(rv) == [true, false, true], "Individual cheat changes only its resource")
	for line in ["cheat TRUE", "cheat 1", "cheat on", "cheat fuel False", "cheat power 0", "cheat materials yes", "cheat status true", "cheat true false", "cheat unknown true", "cheat fuel invalid", "cheat fuel true extra"]:
		check.call(not commands.execute(line, context).ok and _flags(rv) == [true, false, true], "Malformed cheat is atomic: " + line)
	for line in ["cheat true; cheat time 00:00", "cheat weather clear | exit", "cheat time $(date)", "cheat time 12:00\ntime"]:
		check.call(not commands.execute(line, context).ok and commands.completion_candidates(line, context).is_empty(), "Shell syntax is rejected without evaluation: " + line.replace("\n", " "))
	check.call(_resources_unchanged(rv, saved), "Cheat commands preserve finite resource values")
	check.call(commands.execute("cheat off", context).ok and _flags(rv) == [false, false, false], "Cheat off disables all flags")
	for resource in ["fuel", "power", "materials"]:
		check.call(commands.execute("cheat " + resource + " on", context).ok and rv.get("unlimited_" + resource), "Each resource can be enabled: " + resource)
	check.call("\n".join(commands.execute("status", context).lines).count("UNLIMITED") == 3, "Shell status marks each unlimited resource")
	clock.set_time(3, 8.0)
	clock.deviation_fog = 0.5
	weather_before = clock.weather.capture()
	check.call(commands.execute("cheat time 23:59", context).ok and clock.day_number() == 3 and is_equal_approx(clock.elapsed_seconds, 3 * WorldClock.DAY_SECONDS - 60.0), "Time defaults to current day and applies immediately")
	check.call(commands.execute("time", context).lines[0] == "Day 3 23:59", "Time prints day and a padded 24-hour stamp")
	check.call(commands.execute("cheat time 00:00 1", context).ok and clock.elapsed_seconds == 0.0, "Time accepts the first minute")
	check.call(commands.execute("cheat time 01:05 1", context).ok and commands.execute("time", context).lines[0] == "Day 1 01:05", "Time retains exact minute boundaries without fractional-hour rounding")
	check.call(commands.execute("cheat time 23:59 1000000", context).ok and clock.day_number() == 1000000, "Time accepts the last supported day")
	var time_before := clock.elapsed_seconds
	for line in ["cheat time 24:00", "cheat time 23:60", "cheat time 1:00", "cheat time 01:0", "cheat time -1:00", "cheat time 01:00 0", "cheat time 01:00 -1", "cheat time 01:00 1000001", "cheat time 01:00 1.5", "cheat time 01:00 +1", "cheat time 01:00 99999999999999999999999", "cheat time", "time 01:00", "cheat time 01:00 1 extra"]:
		check.call(not commands.execute(line, context).ok and clock.elapsed_seconds == time_before, "Malformed time is atomic: " + line)
	check.call(clock.weather.capture() == weather_before and clock.deviation_fog == 0.5 and not clock.running and not clock.weather_running and _resources_unchanged(rv, saved), "Time jumps do not catch up resources/weather or change staging/deviation policy")
	for preset: String in RVTerminalCommands.WEATHER_PRESETS:
		var result := commands.execute("cheat weather " + preset, context)
		var expected: Vector3 = RVTerminalCommands.WEATHER_PRESETS[preset]
		check.call(result.ok and clock.weather.sample().is_equal_approx(expected) and clock.weather.target == expected, "Weather preset immediately sets sample and target: " + preset)
		check.call(result.lines[0].begins_with("Sample: ") and result.lines[1].begins_with("Target: ") and result.lines[2].begins_with("Wind: "), "Weather reports sample, target and wind in English: " + preset)
	weather_before = clock.weather.capture()
	for line in ["weather storm", "cheat weather", "cheat weather snow", "cheat weather CLEAR", "cheat weather clear extra"]:
		check.call(not commands.execute(line, context).ok and clock.weather.capture() == weather_before, "Malformed weather is atomic: " + line)
	check.call(clock.deviation_fog == 0.5 and not clock.running and not clock.weather_running, "Weather changes preserve staging and deviation fog")
	check.call(commands.completion_candidates("cheat wind g", context) == PackedStringArray(["cheat wind gale"]) and commands.completion_candidates("cheat wind ", context).size() == WorldWind.NAMES.size() + 1, "Wind completion lists every tier and natural")
	for tier in range(WorldWind.NAMES.size()):
		var result := commands.execute("cheat wind " + WorldWind.NAMES[tier], context)
		check.call(result.ok and result.lines[0].begins_with("Wind: ") and clock.wind.target_tier() == tier and is_equal_approx(clock.wind.strength(), tier), "Wind override applies immediately: " + WorldWind.NAMES[tier])
	check.call(clock.weather.capture() == weather_before, "Wind overrides leave the weather capture and RNG untouched")
	for line in ["wind storm", "cheat wind", "cheat wind GALE", "cheat wind hurricane", "cheat wind gale extra"]:
		check.call(not commands.execute(line, context).ok and clock.wind.override_tier == WorldWind.GALE, "Malformed wind is atomic: " + line)
	check.call(commands.execute("cheat wind natural", context).ok and clock.wind.override_tier == -1 and clock.wind.target_tier() == clock.wind.natural_tier_for(clock.weather.rng.state, clock.weather.target), "Wind natural returns to the weather segment's tier")
	check.call(staged_clock.wind.override_tier == -1, "Wind commands leave the staged world's wind unchanged")
	clock.set_time(2, 12.0)
	var natural_time := clock.elapsed_seconds
	var remaining := clock.weather.remaining
	clock.running = true
	clock.weather_running = true
	clock.advance(1.0)
	check.call(clock.elapsed_seconds > natural_time and clock.weather.remaining < remaining, "Time and cheat weathertings preserve subsequent natural progression")
	var rng_before := clock.weather.rng.state
	clock.weather.advance(clock.weather.remaining + WorldWeather.TRANSITION)
	check.call(clock.weather.rng.state != rng_before and WorldWeather.valid_state(clock.weather.capture()), "Preset weather still selects its next natural conditions")
	clock.running = false
	clock.weather_running = false
	world.remove_child(clock)
	check.call(not commands.execute("cheat time 12:00", context).ok and not commands.execute("cheat weather clear", context).ok, "Missing owning clock rejects mutation instead of selecting the staged clock")
	world.add_child(clock)
	check.call(staged_clock.capture() == staged_time and staged_clock.weather.capture() == staged_weather, "Commands leave the staged world's clock and weather unchanged")
	await _flight_motion(world, player, rv, check)
	var terminal: Item = rv.get_node("TabletScreen")
	var ui: Node = terminal.ui_instance
	terminal.interact_hold(player)
	check.call(ui.visible and terminal.current_user == player and ui._owns_session(), "Production terminal opens a valid player session")
	for material in ItemNames.MATERIALS:
		check.call(ui._texts["material:" + material].text.begins_with(material), "Crafting tablet lists " + material)
	if ui.visible and ui._owns_session():
		var chord := InputEventKey.new()
		chord.keycode = KEY_D
		chord.physical_keycode = KEY_D
		chord.ctrl_pressed = true
		chord.pressed = true
		Input.parse_input_event(chord)
		await tree.physics_frame
		await tree.process_frame
		chord = chord.duplicate()
		chord.pressed = false
		Input.parse_input_event(chord)
		check.call(ui.mode == ui.Mode.SHELL, "Real Ctrl+D input opens the shell")
		ui.submit_command("rvctl")
		check.call(ui.mode == ui.Mode.TUI, "rvctl returns to vehicle controls")
		ui._refresh()
		check.call(ui._texts["overview:status"].text.count("UNLIMITED") == 3 and ItemNames.MATERIALS.all(func(material: String): return ui._texts["material:" + material].text.contains("UNLIMITED")), "TUI displays all unlimited flags including materials")
		check.call(ui._texts["overview:status"].text.contains("%.1f / %.1f" % [rv.current_fuel, rv.max_fuel]) and ui._texts["overview:status"].text.contains("%.1f / %.1f" % [rv.current_power, rv.max_power]), "Unlimited UI retains finite fuel and power amounts")
		terminal._close_ui()
		terminal.interact_hold(player)
		check.call(ui.visible and _flags(rv) == [true, true, true], "Closing and reopening the tablet retains session cheats")
		ui.enter_shell()
		ui.submit_command("cheat fly on")
		var flight_position: Vector3 = player.global_position
		Input.action_press("move_forward")
		player._physics_process(.25)
		check.call(player.is_cheat_flying() and ui._owns_session() and player.global_position.is_equal_approx(flight_position), "Owned shell enables flight without moving its UI operator")
		terminal._close_ui()
		player._physics_process(.25)
		check.call(player.global_position.is_equal_approx(flight_position), "Closing terminal latches held flight controls until release")
		Input.action_release("move_forward")
		player._physics_process(0.0)
		check.call(player.set_cheat_flying(false), "Flight can be disabled after closing the terminal")
		terminal.interact_hold(player)
		ui.enter_shell()
		ui.submit_command("cheat off")
		check.call(_flags(rv) == [false, false, false], "Owned shell dispatches cheat mutations")
		# Leave the UI visible to exercise its ownership guard directly.
		terminal.current_user = null
		var history_size: int = ui.command_history.size()
		time_before = clock.elapsed_seconds
		weather_before = clock.weather.capture()
		for line in ["cheat fuel materials power on", "cheat fly on", "cheat time 00:00 1", "cheat weather clear"]: ui.submit_command(line)
		check.call(not player.is_cheat_flying() and _flags(rv) == [false, false, false] and clock.elapsed_seconds == time_before and clock.weather.capture() == weather_before and ui.command_history.size() == history_size, "Shell rejects commands after session ownership is lost")
		terminal.current_user = player
	terminal._close_ui()
	rv.unlimited_power = false
	rv.current_power = 0.0
	var player_pose := player.global_transform
	var camera: Camera3D = player.camera
	var camera_pose := camera.transform
	player.global_position += rv.to_global(rv.to_local(terminal.global_position) + Vector3(-1.2, 0.45, 0.3)) - camera.global_position
	camera.look_at(terminal.global_position, rv.global_basis.y)
	var ray: RayCast3D = camera.get_node("InteractRay")
	ray.force_raycast_update()
	check.call(ray.get_collider() == terminal, "The interaction ray reaches the installed tablet from the RV aisle")
	var use_key := InputEventKey.new()
	use_key.physical_keycode = KEY_E
	use_key.pressed = true
	Input.parse_input_event(use_key)
	for tick in 65:
		await tree.physics_frame
	use_key = use_key.duplicate()
	use_key.pressed = false
	Input.parse_input_event(use_key)
	player.global_transform = player_pose
	camera.transform = camera_pose
	await tree.process_frame
	check.call(ui.visible and ui._owns_session() and ui._power_warning.is_visible_in_tree(), "Holding E opens the installed tablet with a warning when the battery is empty")
	if ui.visible:
		check.call(ui.controls["craft:add"].disabled and ui._texts["craft:reason"].text == "Insufficient battery charge", "Crafting reports its power requirement")
		check.call(ui.controls["structure:repair"].disabled and ui._texts["structure:reason:repair"].text == "Construction requires vehicle power", "Construction reports its power requirement")
		ui.controls.engine.pressed.emit()
		check.call(rv.energy.engine_running, "The terminal can start the engine with an empty battery")
		ui.enter_shell()
		ui.submit_command("status")
		check.call(ui._power_warning.is_visible_in_tree() and ui.terminal_lines.has("BATTERY 0.0 / %.1f" % rv.max_power), "The unpowered shell shows the warning and runs status")
		rv.step_energy_system(0.0, 0.0, 0.0, 1.0)
		ui._process(0.2)
		check.call(rv.has_usable_power() and not ui._power_warning.visible, "Charging clears the warning without reopening the shell")
		var battery := rv.energy.battery
		rv.energy.battery = null
		await tree.physics_frame
		await tree.process_frame
		ui._process(0.2)
		check.call(ui.visible and ui._owns_session() and ui._power_warning.is_visible_in_tree(), "Removing the battery brings back the warning without closing the terminal")
		ui.submit_command("rvctl")
		check.call(ui.is_management_active(), "The shell can return to vehicle controls without an installed battery")
		rv.energy.battery = battery
		terminal._close_ui()
	rv.current_fuel = saved.fuel
	rv.current_power = saved.power
	rv.unlimited_fuel = saved.fuel_cheat
	rv.unlimited_power = saved.power_cheat
	rv.unlimited_materials = saved.materials_cheat
	rv.storage.items = saved.items
	rv.set_engine_running(saved.engine)
	rv.energy.charging = saved.charging
	clock.queue_free()
	staged.queue_free()
	await tree.process_frame

static func _flight_motion(world: Node3D, player: CharacterBody3D, rv: Chassis, check: Callable) -> void:
	var saved_transform: Transform3D = player.global_transform
	var saved_camera: Vector3 = player.camera.rotation
	var saved_stamina: float = player.current_stamina
	var origin := Vector3(100, 20, 0)
	player.complete_world_transition(Transform3D(Basis.IDENTITY, origin))
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 6, .2)
	collision.shape = box
	wall.add_child(collision)
	world.add_child(wall)
	wall.global_position = origin + Vector3(0, 1, -1.5)
	await world.get_tree().physics_frame
	check.call(player.set_cheat_flying(true), "Flight starts in normal locomotion")
	player.camera.rotation.x = -.3
	var forward: Vector3 = -player.camera.global_basis.z.normalized()
	Input.action_press("move_forward")
	player._physics_process(.25)
	Input.action_release("move_forward")
	check.call(player.global_position.is_equal_approx(origin + forward * 3.0) and player.body_collision_shape.disabled, "Flight follows camera pitch through a solid wall at 12 metres per second")
	var before: Vector3 = player.global_position
	Input.action_press("jump")
	Input.action_press("sprint")
	player._physics_process(.25)
	Input.action_release("jump")
	Input.action_release("sprint")
	check.call(player.global_position.is_equal_approx(before + Vector3.UP * 6.0), "Sprint flight ascends at 24 metres per second")
	before = player.global_position
	Input.action_press("crouch")
	player._physics_process(.25)
	Input.action_release("crouch")
	check.call(player.global_position.is_equal_approx(before + Vector3.DOWN * 3.0), "Flight uses crouch for vertical descent")
	before = player.global_position
	player._physics_process(.25)
	check.call(player.global_position.is_equal_approx(before) and is_equal_approx(player.current_stamina, saved_stamina), "Idle flight has no gravity or stamina cost")
	player.set_settings_open(true)
	Input.action_press("move_forward")
	player._physics_process(.25)
	check.call(player.global_position.is_equal_approx(before), "Settings block flight movement")
	Input.action_release("move_forward")
	player.set_settings_open(false)
	player._physics_process(0.0)
	player.global_position = wall.global_position
	var commands := RVTerminalCommands.new()
	var context := {"rv": rv, "player": player}
	commands.execute("cheat god on", context)
	check.call(not commands.execute("cheat power god fly off", context).ok and rv.unlimited_power and player.god_mode, "Blocked flight rejects every named change")
	var result := commands.execute("cheat off", context)
	check.call(result.ok and "\n".join(result.lines).contains("Flight stays on") and player.is_cheat_flying() and not player.god_mode and _flags(rv) == [false, false, false], "Global off reports blocked flight and clears the rest")
	commands.execute("cheat fuel power materials", context)
	check.call(not player.set_cheat_flying(false) and player.is_cheat_flying(), "Flight cannot restore collisions inside a solid wall")
	player.global_position = origin
	check.call(player.set_cheat_flying(false) and not player.body_collision_shape.disabled and player.velocity == Vector3.ZERO, "Clear flight exit restores the capsule without momentum")
	check.call(player.set_cheat_flying(true), "Flight can restart after a safe exit")
	var saved_body: Dictionary = player.body_state.capture()
	player.body_state.sever(&"left_leg")
	player._apply_body_collision()
	wall.global_position = origin + Vector3(0, 1, -.6)
	await world.get_tree().physics_frame
	check.call(not player.set_cheat_flying(false) and player.is_cheat_flying(), "Crawling flight exit checks horizontal body clearance beside a wall")
	player.global_position = origin + Vector3(5, 0, 0)
	check.call(player.set_cheat_flying(false), "Crawling flight can end in clear space")
	player.body_state.restore(saved_body)
	player._apply_body_collision()
	check.call(player.set_cheat_flying(true), "Flight restarts before world transfer")
	player.complete_world_transition(saved_transform)
	player.camera.rotation = saved_camera
	check.call(not player.is_cheat_flying() and not player.body_collision_shape.disabled, "World transfer clears session flight and restores collision")
	wall.queue_free()
	await world.get_tree().physics_frame

static func _flags(rv: Chassis) -> Array:
	return [rv.unlimited_fuel, rv.unlimited_power, rv.unlimited_materials]

static func _resources_unchanged(rv: Chassis, saved: Dictionary) -> bool:
	return rv.current_fuel == saved.fuel and rv.current_power == saved.power and rv.storage.items == saved.items
