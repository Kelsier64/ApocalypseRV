extends SceneTree

const WAIT := preload("res://tests/support/test_wait.gd")
const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
var failed := false
var buttons := {}
var inside: PoiInterior
var player: CharacterBody3D
var noises: Array[Vector3] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Encounter behavior")
	var stage := PLAYGROUND.instantiate()
	root.add_child(stage)
	if await WAIT.until(self, func(): return stage.inspection_light != null, 30000):
		inside = stage.inside
		player = stage.player
		var panel := VBoxContainer.new()
		stage.add_child(panel)
		stage.get_node("PlaygroundControls").build(panel)
		for button: Button in panel.find_children("*", "Button", true, false):
			buttons[button.text] = button
		await _exercise_power()
	else:
		_check(false, "Build the seed 42 playground")
	_check_sparse_floor()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.free()
	await process_frame
	if not failed: print("PASS: generator controls, floor lighting, encounters and saved power")
	quit(int(failed))

func _check_sparse_floor() -> void:
	# Frontier growth can stop after a single elbow passage below the stairs.
	var room := PoiInterior.PROFILE.room("passage_02").scene.instantiate() as PoiRoom
	root.add_child(room)
	var placement := preload("res://world/instances/bunker_facility_placement.gd")
	placement.furnish(room, 42, "r002")
	var rooms: Array[PoiRoom] = [room]
	_check(placement.place_generator(rooms, 42, 1) != null, "A lone elbow passage accommodates a generator clear of its doors")
	room.free()

func _exercise_power() -> void:
	_check(inside.generators.size() == 2, "Seed 42 has a generator on both floors")
	var generator := inside.generators[0]
	inside.noise.heard.connect(func(at: Vector3, radius: float):
		if radius == inside.noise.rules.generator_loudness: noises.append(at))
	var powered: Array[Vector3] = []
	inside.floor_powered.connect(func(at: Vector3): powered.append(at))
	_press("Visit generator B1")
	await physics_frame
	player.interaction.force_raycast_update()
	_check(player.interaction.get_collider() == generator, "Jump places the generator under the interaction ray")
	var original_inventory: Array = player.inventory.items.duplicate(true)
	generator.interact(player)
	_check(not generator.running and player.inventory.items == original_inventory, "The held flashlight cannot start a generator")
	_check(not generator.starter.playing and not generator.motor.playing, "An unpowered generator is silent")
	var can := preload("res://props/gas_can_empty.tscn").instantiate() as Item
	inside.entities.add_child(can)
	can.pickup(player)
	player._set_active_slot(player.inventory.items.size() - 1)
	generator.interact(player)
	_check(not generator.running and player.get_active_item_name() == ItemNames.GAS_CAN_EMPTY, "An empty can stays in hand")
	var initial_dark := inside.dark_room_indices(0)
	var other_floor := _lights(inside, 1)
	var raker := preload("res://enemies/raker.tscn").instantiate() as Raker
	raker.set_meta("bunker_actor_id", "power-test:raker")
	inside.entities.add_child(raker)
	var home := inside.rooms.find(generator.get_parent().get_parent())
	raker.global_position = inside.navigation_anchor(home)
	raker.configure_bunker_behavior(inside, home, -1, true)
	var apparition := _apparition(0)
	var other := _apparition(1)
	var other_pose := other.global_transform
	_press("Hold battery")
	generator.interact(player)
	_check(not generator.running and player.get_active_item_name() == ItemNames.BATTERY, "A battery stays in hand")
	_press("Hold gasoline can")
	_check(player.get_active_item_name() == ItemNames.GAS_CAN, "Gasoline button selects a real inventory can")
	var count: int = player.inventory.items.size()
	player.interaction._invoke(generator, "interact")
	_check(generator.running and inside.content.powered_floors == [0] and player.inventory.items.size() == count - 1,
		"One full gasoline can starts floor B1")
	_check(noises == [generator.global_position] and not raker.bunker_behavior.dormant, "The generator noise wakes the nearby Raker")
	_check(generator.starter.playing, "Supplying power starts the generator at its physical source")
	_check_motor(generator)
	_check(powered == [generator.global_position], "Starting the generator tells a sleeping Overprint where it stands")
	_check(noises.size() == 1, "Returning to a running generator adds no AI noise")
	_check(_lights(inside, 1) == other_floor and other.global_transform == other_pose, "Other-floor lamps and apparition keep their state")
	var remaining := inside.dark_room_indices(0)
	_check(not remaining.is_empty() and remaining.size() < initial_dark.size(), "Restored B1 has working lamps and broken-lamp dark rooms")
	_check(not apparition.is_queued_for_deletion() and remaining.any(func(i): return inside.room_contains(i, apparition.global_position)),
		"B1 apparition retreats to a room whose lamps are broken")
	var signature := _lights(inside, 0)
	_check(signature.values().has("broken") and signature.values().has("flicker"), "Broken and flickering lamps coexist")
	_press("Hold gasoline can")
	generator.interact(player)
	_check(noises.size() == 1 and player.get_active_item_name() == ItemNames.GAS_CAN, "A running generator refuses another payment")
	var saved := inside.snapshot()
	_check(CheckpointSchema.poi_error({"bunker": saved}).is_empty(), "Powered content passes the checkpoint schema")
	for invalid: Variant in [[0, 0], [-1], [2], ["1"], true]:
		var bad := saved.duplicate(true)
		bad.content.powered_floors = invalid
		_check(not CheckpointSchema.poi_error({"bunker": bad}).is_empty(), "Reject invalid powered floors %s" % str(invalid))
	_press("Visit generator B2")
	# Force the no-refuge case through the same restoration path.
	var settings := inside.facility.settings
	inside.facility.settings = settings.duplicate()
	inside.facility.settings.broken_lamp_chance = 0
	inside.generators[1].interact(player)
	inside.facility.settings = settings
	_check(inside.content.powered_floors == [0, 1] and player.inventory.items.all(func(item): return item.name != ItemNames.GAS_CAN),
		"A full gasoline can is consumed on the second floor")
	_check(inside.dark_room_indices(1).is_empty(), "All B2 lamps work with zero broken chance")
	_check(other.is_queued_for_deletion(), "The apparition disappears when B2 has no refuge")

	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var revisit := PoiInterior.new()
	viewport.add_child(revisit)
	var built := await revisit.build(123, saved)
	_check(built and revisit.content.powered_floors == [0] and revisit.generators[0].running and not revisit.generators[1].running
		and _lights(revisit, 0) == signature and _lights(revisit, 1) == other_floor
		and revisit.generators[0].global_transform.is_equal_approx(generator.global_transform),
		"Revisit reconstructs the same generator and lighting from the saved layout")
	var restored := revisit.generators[0]
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.global_position = restored.motor.global_position + Vector3.UP
	camera.make_current()
	var sfx := root.get_node("Sfx")
	sfx.set_listener_viewport(viewport)
	restored._process(0)
	_check(restored.motor.playing and not restored.starter.playing, "A revisit resumes the motor without a second start")
	sfx.set_listener_viewport(root)
	restored._process(0)
	_check(not restored.motor.playing, "The motor in a different listening world stops")
	viewport.free()

func _check_motor(generator: BunkerGenerator) -> void:
	# Simulate the end of the starter without waiting on the audio driver.
	generator.starter.stop()
	generator._process(0)
	var motor := generator.motor
	_check(motor.playing and motor.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD
		and motor.bus == generator.starter.bus, "The starter hands over to a spatial loop")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = motor.global_position + Vector3.RIGHT * (motor.max_distance + 1.0)
	camera.make_current()
	generator._process(0)
	_check(not motor.playing, "Walking out of range frees the motor voice")
	player.camera.make_current()
	camera.free()
	generator._process(0)
	_check(motor.playing and not generator.starter.playing, "Returning restarts only the motor")

func _apparition(level: int) -> BlackApparition:
	var actor := preload("res://enemies/black_apparition/black_apparition.tscn").instantiate() as BlackApparition
	inside.entities.add_child(actor)
	actor.set_meta("bunker_actor_id", "power-test:%d" % level)
	actor.global_position = inside.generators[level].global_position
	actor.prepare_bunker_spawn()
	actor.bind_bunker_player(player, inside)
	actor._frenzy()
	return actor

func _lights(interior: PoiInterior, level: int) -> Dictionary:
	var result := {}
	for room in interior.rooms:
		if interior.floor_at(room.global_position) != level: continue
		for light: Light3D in room.get_node("Visuals").find_children("*", "Light3D", true, false):
			var tube := BunkerLighting._nearest_tube(light, room.find_children("LampTube*", "MeshInstance3D", true, false))
			var state := "flicker" if light.has_meta("bunker_fault") else "on" if light.visible else "broken"
			if state == "broken":
				_check(tube == null or tube.material_override == BunkerLighting.OFF_MATERIAL, "Dark tube cannot emit")
			result[interior.get_path_to(light)] = state
	return result

func _press(label: String) -> void:
	_check(buttons.has(label), "Playground has " + label)
	if buttons.has(label): buttons[label].pressed.emit()

func _check(ok: bool, detail: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + detail)
