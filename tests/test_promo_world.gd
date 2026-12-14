extends "res://tests/support/promo_takes.gd"

const RAIL := preload("res://tests/playgrounds/promo/promo_rail.gd")
const TIMELINE := preload("res://tests/playgrounds/promo/promo_timeline.gd")
const BROADCAST := preload("res://tests/playgrounds/promo/promo_broadcast.gd")
const TAKES := ["B5", "O3", "O6", "O7", "D2", "R3", "W2", "W4", "D6"]
const ENERGY_BAR := "res://props/food/energy_bar.tscn"
const BANDAGE := "res://props/medical/bandage.tscn"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_check_rail_math()
	_check_timelines()
	change_scene_to_file(SCENE)
	var world := await _wait_for_take("R2")
	if world != null:
		var generator := world.get_node("WorldGenerator")
		var first_unloaded_band := int(generator.restore_keys.max().y) + 1
		var horizon_start := -first_unloaded_band * float(generator.profile.chunk_length)
		_check(is_instance_valid(generator.horizon) and is_equal_approx(generator.horizon.mesh.get_aabb().end.z, horizon_start),
			"On a cold launch the distant terrain starts past the whole preloaded window")
		var initial: Dictionary = world.rv.inventory.duplicate(true)
		var initial_position: Vector3 = world.actor.global_position
		var clock: WorldClock = world.director.clock
		var initial_hour := clock.hour_of_day()
		var initial_weather := clock.weather.sample()
		var initial_wind := clock.wind.override_tier
		_check(world.actor.is_on_floor() and world.rv.handbrake, "R2 begins standing inside the parked workshop RV")
		_check(world.get_node("StartRun").phase == "sealed" and not world.get_node("StartRun").tutorial_enabled(), "R2 bypasses tutorial")
		_check(is_equal_approx(initial_hour, world.shot.hour), "R2 has its configured start time")
		_check(world.trigger_take(), "R2 opens the production tablet at Crafting")
		var tablet: Node = world.rv.get_node("TabletScreen")
		await process_frame
		await process_frame
		_check(tablet.ui_instance.current_page == "crafting" and tablet.ui_instance.selected_recipe == world.shot.recipes[0], "The Crafting page opens on the intended recipe")
		world.director.set_clean(true)
		_check(HUDVisibility.hud_hidden and tablet.ui_instance.visible, "Clean view preserves the deliberately opened tablet")
		var outputs := {}
		world.station.output_committed.connect(func(_rv_id, item_id, recipe_id): outputs[recipe_id] = item_id)
		tablet.ui_instance._craft()
		_check(world.station.jobs.size() == 1 and world.rv.inventory != initial, "The real tablet reserves materials and queues a print")
		tablet._close_ui()
		var recipe := RecipeCatalog.find(world.shot.recipes[0])
		world.station.step_work(recipe.duration)
		var container := WorldEntities.get_container(world)
		_check(world.station.jobs.is_empty() and _output(container, outputs.get(recipe.recipe_id, "")) != null, "Production station printed a real item")
		for next_id in world.shot.recipes.slice(1):
			var previous_item := _output(container, outputs.get(recipe.recipe_id, ""))
			if previous_item != null:
				previous_item.queue_free()
				await physics_frame
				await physics_frame
			recipe = RecipeCatalog.find(next_id)
			_check(world.station.request_craft(next_id), "Workshop can queue " + next_id)
			world.station.step_work(recipe.duration)
			_check(_output(container, outputs.get(next_id, "")) != null, "Workshop can print " + next_id + " (" + world.station.last_error + ")")
		await _check_director(world)
		world.director.use_free_camera()
		var outdoor_camera: Camera3D = world.director.view
		var road_mark: Vector3 = world.road_pose * Vector3(0, 2.5, -8)
		outdoor_camera.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), road_mark)
		var spawned := _spawn_from_panel(world, ENERGY_BAR)
		if spawned != null:
			var ground: float = world.field.height_at(road_mark.x, road_mark.z)
			_check(absf(spawned.global_position.y - ground) < 0.3 and absf(spawned.global_position.x - road_mark.x) < 0.3,
				"The active free camera places the item on the road below it")
		world.reload_take("R2")
		world = await _wait_for_take("R2", world)
		if world != null:
			_check(world.rv.inventory == initial and world.station.jobs.is_empty(), "Restart restores spent materials and clears the queue")
			_check(_output(WorldEntities.get_container(world), outputs.get(recipe.recipe_id, "")) == null, "Restart removes the printed item")
			_check(not is_instance_valid(spawned), "Restart removes manually spawned items")
			clock = world.director.clock
			_check(world.actor.global_position.distance_to(initial_position) < 0.08 and is_equal_approx(clock.hour_of_day(), initial_hour), "Restart restores placement and lighting")
			_check(clock.weather.sample().is_equal_approx(initial_weather) and clock.wind.override_tier == initial_wind, "Restart restores weather and wind")
			var open_panel := InputEventKey.new()
			open_panel.keycode = KEY_F2
			open_panel.pressed = true
			root.push_input(open_panel)
			var panel: Control = world.director._panel
			_check(panel.visible and paused, "F2 opens the shot list and pauses the game")
			var shots: ItemList = panel._shots
			for index in shots.item_count:
				if shots.get_item_metadata(index).id != "B2": continue
				shots.select(index)
				shots.item_selected.emit(index)
				break
			panel._load_selected()
			_check(not panel.visible and not paused, "Loading the selected shot closes the panel and resumes staging")
			world = await _wait_for_take("B2", world)
			if world != null: await _check_bunker(world)
			if current_scene != null and failures.is_empty():
				var ids: Array = current_scene.SHOTS if "--all-takes" in OS.get_cmdline_user_args() else TAKES
				await _check_takes(ids)
	await _finish("promo stages, production actions, rails and resets")

func _check_rail_math() -> void:
	var rail = RAIL.new()
	# Uneven spacing: progress must follow distance, not keyframe count.
	for x in [0.0, 2.0, 20.0]: rail.add(Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), 60.0)
	_check(absf(rail.sample(0.5).transform.origin.x - 10.0) < 0.3, "Rail progress follows arc length")
	var forward := true
	for step in 100: forward = forward and rail.sample((step + 1) / 100.0).transform.origin.x >= rail.sample(step / 100.0).transform.origin.x - 0.0001
	_check(forward, "Rail never doubles back between unevenly spaced keys")
	_check(rail.sample(0.0).transform.origin.is_equal_approx(Vector3.ZERO) and rail.sample(1.0).transform.origin.distance_to(Vector3(20, 0, 0)) < 0.01, "Rail starts and ends on its keys")
	var cruise: float = rail.sample(0.47).transform.origin.distance_to(rail.sample(0.45).transform.origin)
	var at_key: float = rail.sample(0.11).transform.origin.distance_to(rail.sample(0.09).transform.origin)
	_check(cruise > 0.0 and at_key > 0.0, "Rail keeps moving through an inner keyframe")
	var middle: float = rail.sample(0.51).transform.origin.distance_to(rail.sample(0.49).transform.origin)
	_check(absf(middle / cruise - 1.0) < 0.05, "Rail cruises at constant speed between the eased ends")
	var path := "res://.godot/promo-test/rail.json"
	_check(rail.save_file(path) == OK, "Rail saves")
	var loaded = RAIL.new()
	_check(loaded.load_file(path) and loaded.size() == 3 and loaded.authored() and loaded.sample(0.5).transform.origin.is_equal_approx(rail.sample(0.5).transform.origin), "Saved rail loads back identically")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _check_timelines() -> void:
	for sample in [[], [{"at": 1.0, "do": "drive", "speed": 50}, {"at": 0.5, "do": "end"}],
		[{"at": 0.0, "do": "fly"}], [{"at": 0.0, "do": "line"}], [{"do": "end"}],
		[{"at": 0.0, "do": "look", "target": "road", "seconds": 1.0}]]:
		_check(not TIMELINE.check(sample).is_empty(), "Timeline check rejects %s" % JSON.stringify(sample))
	var world_script: Script = load(SCENE.get_basename() + ".gd")
	for id in world_script.SHOTS:
		var shot: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(world_script.SHOT_PATH % id))
		for entry in [shot] + shot.get("variants", []):
			if entry.has("timeline"): _check(TIMELINE.check(entry.timeline).is_empty(), "%s timeline: %s" % [id, TIMELINE.check(entry.timeline)])
			for cue in entry.get("timeline", []):
				if cue.do == "line": _check(BROADCAST.narration().has(str(int(cue.id))), "%s plays an existing narration line" % id)
	var bank: WordBank = load("res://assets/audio/dispatch_voice/word_bank.tres")
	var lines := BROADCAST.narration()
	_check(not lines.is_empty(), "Trailer narration loads")
	for id in lines:
		_check(bank.missing(BROADCAST.tokens(BROADCAST.text(lines[id]))).is_empty(), "Narration line %s uses only word-bank words: %s" % [id, bank.missing(BROADCAST.tokens(BROADCAST.text(lines[id])))])

func _check_director(world: Node) -> void:
	var director: Node = world.director
	var panel: Control = director._panel
	var clock: WorldClock = director.clock
	var starting_sun := clock.sun.global_basis
	var weather_state := clock.weather.capture()
	director.open_panel()
	_check(paused, "The director panel pauses the take")
	_check(not panel._fill_row.visible, "Shots without an adjustable fill light hide the control")
	_check(clock.weather.capture() == weather_state, "Opening the panel does not change the weather segment")
	panel._time.value = panel._time.max_value
	_check(is_equal_approx(clock.hour_of_day(), 23.0 + 59.0 / 60.0) and panel._time_readout.text == "23:59" and not clock.sun.global_basis.is_equal_approx(starting_sun),
		"Time slider lights the paused world at the displayed time")
	var fog_index := -1
	for index in range(1, panel._weather.item_count):
		if panel._weather.get_item_metadata(index) == "heavy_fog": fog_index = index
	_check(fog_index > 0, "The weather menu offers dense fog")
	if fog_index > 0:
		var clear_depth := clock.environment.fog_depth_end
		panel._weather.select(fog_index)
		panel._weather.item_selected.emit(fog_index)
		_check(clock.weather.sample() == director.WEATHER_PRESETS.heavy_fog and clock.environment.fog_depth_end < clear_depth,
			"The weather menu applies dense fog while the take is paused")
	panel._wind.select(WorldWind.GALE + 1)
	panel._wind.item_selected.emit(panel._wind.selected)
	_check(clock.wind.target_tier() == WorldWind.GALE, "The wind menu applies the selected tier")
	panel._time.value = 65
	_check(clock.label.text.ends_with("01:05"), "The world clock and slider agree at an exact minute boundary")
	director.close_panel_and(func(): pass)
	_check(not paused, "Closing the panel resumes the take")
	director.open_panel()
	_check(panel._time_readout.text == "01:05" and panel._weather.selected == fog_index and panel._wind.selected == WorldWind.GALE + 1,
		"Reopening the panel shows the current environment")
	director.close_panel_and(func(): pass)
	_check(director.use_free_camera() and world.actor.is_gameplay_input_blocked(), "Free camera takes the keyboard from the player")
	_check(director.follow_preset("chase", world.rv) and not world.actor.is_gameplay_input_blocked(), "Follow camera leaves the player in control")
	var original: Basis = world.rv.global_basis
	world.rv.global_basis = original.rotated(original.z, deg_to_rad(60))
	for frame in 30: director.view._process(1.0 / 30.0)
	_check(absf(director.view.global_basis.x.y) < 0.05, "Follow camera ignores the roll of its target")
	world.rv.global_basis = original
	director.clear_rail()
	_check(director.use_free_camera(), "R2 returns to free camera")
	director.add_keyframe()
	director.view.global_position.x += 0.4
	director.add_keyframe()
	_check(director.rail.source == RAIL.Source.EDITED and director.play_rail(), "Rail plays from recorded keys")
	director.view._process(float(director.rail.duration) + 0.01)
	_check(director.view.global_position.is_equal_approx(director.rail.keys.back().position), "Rail reaches the last keyframe")
	director.use_player_camera()
	_check(not world.actor.is_gameplay_input_blocked() and director.view == null, "Player view restores control")

func _spawn_from_panel(world: Node, path: String) -> Item:
	var director: Node = world.director
	var panel: Control = director._panel
	var container := WorldEntities.get_container(world.actor)
	var children := container.get_child_count()
	var staged: int = world.staged.size()
	director.open_panel()
	for index in range(1, panel._items.item_count):
		if panel._items.get_item_metadata(index) != path: continue
		panel._items.select(index)
		panel._items.item_selected.emit(index)
		break
	_check(not panel._spawn_button.disabled, "Picker offers " + path)
	panel._spawn_button.pressed.emit()
	_check(not paused and not panel.visible, "Spawning resumes the take: " + panel._spawn_status.text)
	director.close_panel_and(func(): pass)
	_check(world.staged.size() == staged, "Manual spawn stays out of the scripted staging list")
	_check(container.get_child_count() == children + 1, "The current world receives one item")
	if container.get_child_count() <= children: return null
	var item := container.get_child(-1) as Item
	_check(item != null and item.scene_file_path == path and not item.freeze and item.is_in_group(Groups.ITEMS),
		"The picker spawns a loose gameplay Item from the selected scene")
	return item

func _output(container: Node, id: String) -> Item:
	if id.is_empty(): return null
	for child in container.get_children():
		if child is Item and child.persistent_id == id: return child
	return null

func _check_bunker(world: Node) -> void:
	var manager: PoiInstanceManager = world.get_node("PoiInstances")
	_check(manager.state == PoiInstanceManager.State.INDOOR and world.actor.is_on_floor(), "B2 settles on the production bunker floor")
	_check(world.trigger_take(), "B2 triggers once the bunker is ready")
	if not is_instance_valid(world.apparition): return
	_check(not world.trigger_take(), "B2 cannot spawn a second apparition")
	world.actor._toggle_flashlight()
	var original: Camera3D = world.actor.camera
	_check(world.director.use_free_camera() and world.director.view.get_viewport() == manager.viewport, "Free camera renders in the bunker viewport")
	var camera: Camera3D = world.director.view
	var mark := original.global_position - original.global_basis.z.slide(Vector3.UP).normalized() * 1.2
	camera.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), mark)
	var item := _spawn_from_panel(world, BANDAGE)
	_check(item != null and item.get_parent() == manager.interior.entities and WorldEntities.same_world(item, world.actor),
		"The bunker item belongs to the interior World3D")
	_check(Perception.player_camera(world.apparition, world.actor) == original, "Apparition keeps the player's view for perception while filming")
	var initial: Vector3 = world.apparition.global_position
	for frame in 90:
		await physics_frame
		if world.apparition.phase == BlackApparition.Phase.FRENZIED and world.apparition.global_position.distance_to(initial) > 0.1: break
	_check(world.apparition.phase == BlackApparition.Phase.FRENZIED and world.apparition.global_position.distance_to(initial) > 0.1,
		"Flashlight triggers a real chase during detached filming (phase %d at %.2f m, light %s)" % [world.apparition.phase, initial.distance_to(world.actor.global_position), world.actor._active_flashlight_state()])
	world.director.use_player_camera()
	_check(manager.viewport.get_camera_3d() == original, "Switching back restores the player camera")
	world.actor.invulnerable = true
	world.actor.kill()
	_check(not world.actor.is_player_dead, "Invulnerability protects against lethal contact")
	await manager.leave()
	_check(manager.state == PoiInstanceManager.State.OUTDOOR and world.actor.get_viewport() == root, "Leaving the bunker restores the outdoor viewport")
	_check(world.director.use_free_camera() and world.director.view.get_viewport() == root, "The free camera can return to the outdoor viewport")
	world.reload_take("B2")
	var restarted := await _wait_for_take("B2", world)
	if restarted != null:
		_check(not restarted.actor.invulnerable and restarted.apparition == null, "B2 restarts without the previous encounter or invulnerability")
		_check(restarted.trigger_take() and restarted.apparition.global_position.is_equal_approx(initial), "B2 triggers again at the same mark")
