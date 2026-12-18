extends Node3D
## Production world. F2 views, 1-4 exterior variants, F3 real walking replay.
var main: Node3D
var player: CharacterBody3D
var site: Dictionary
var walk_route := PackedVector3Array()
var camera: Camera3D
var label: Label
var stage := 0
var variant := 0
var walking := false
var route_index := 1
var walk_time := 0.0
var samples: Array[float] = []
var interact_ticks := 0
var clean_view := false

func _ready() -> void:
	get_window().title = "ApocalypseRV - Outdoor Art Validation"
	main = load("res://world/test_world.tscn").instantiate()
	var generator = main.get_node("WorldGenerator")
	generator.world_seed = 42
	generator.profile = WorldProfile.new()
	generator.profile.chunks_ahead = 1
	generator.profile.chunks_behind = 1
	var preview := WorldField.new(42, generator.profile)
	var anchor: Dictionary = preview.stop(3)
	var band := floori(float(anchor.s) / generator.profile.chunk_length)
	generator.restore_keys.assign(ChunkLayout.highway(range(band - 1, band + 2)))
	add_child(main)
	main.get_node("WorldClock").weather_running = false
	site = generator.field.stop(3).duplicate()
	variant = POIConfig.GENERATION_IDS.find(str(site.definition_id))
	_prepare_walk_route(generator.field)
	player = main.get_node("Player")
	for enemy in get_tree().get_nodes_in_group(Groups.MONSTERS): enemy.queue_free()
	var rv: Chassis = main.get_node("NewRv/Chassis")
	rv.global_transform = site.road
	rv.global_position = site.road * Vector3(float(site.side) * (generator.field.road_width(float(site.s)) * 0.5 + 3.0), 1, 8)
	rv.linear_velocity = Vector3.ZERO
	player.global_position = walk_route[0] + Vector3.UP * 0.1
	camera = Camera3D.new()
	camera.far = 500
	add_child(camera)
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	label = Label.new()
	label.position = Vector2(25, 370)
	label.add_theme_font_size_override("font_size", 20)
	layer.add_child(label)
	_view()
	_validate_forest_alignment.call_deferred()

func _prepare_walk_route(field: WorldField) -> void:
	# Replay waypoints are local to this playground, never physical world trails.
	walk_route.clear()
	var shoulder: Vector3 = site.road * Vector3(float(site.side) * (field.road_width(float(site.s)) * 0.5 + 3.0), 0, 0)
	shoulder.y = field.height_at(shoulder.x, shoulder.z)
	walk_route.append(shoulder)
	walk_route.append(site.building * Vector3(0, 0.05, 14))
	walk_route.append(site.building * Vector3(0, 0.05, 6.3))

func _validate_forest_alignment() -> void:
	if DisplayServer.get_name() == "headless": return
	var largest_error := 0.0
	var checked := 0
	for entry in main.get_node("WorldGenerator").active_chunks:
		var chunk: ChunkGenerator = entry.node
		var rendered: Array[Vector3] = []
		for node in chunk.get_children():
			if not node is MultiMeshInstance3D or not str(node.name).begins_with("ForestTree"): continue
			for i in range(node.multimesh.instance_count):
				rendered.append((node.transform * node.multimesh.get_instance_transform(i)).origin)
		for tree in ForestScenery.trees(chunk.field, chunk.band):
			var nearest_error := INF
			for point in rendered: nearest_error = minf(nearest_error, point.distance_to(tree.point))
			largest_error = maxf(largest_error, nearest_error)
			checked += 1
	print("VISIBLE FOREST ALIGN trees=", checked, " max_error_m=", largest_error)
	if largest_error >= 0.001: push_error("Forest visuals shifted from collision positions")

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	if event.keycode == KEY_F2:
		walking = false
		Input.action_release("move_forward")
		stage = (stage + 1) % 5
		_view()
	elif event.keycode >= KEY_1 and event.keycode <= KEY_4:
		variant = event.keycode - KEY_1
		for building in get_tree().get_nodes_in_group("poi_entrances"):
			if building.get_meta("poi_id", "") == site.id: building.free()
		site.definition_id = POIConfig.GENERATION_IDS[variant]
		site.title = POIConfig.instance_titles()[variant]
		var generator := main.get_node("WorldGenerator")
		var owner_band := floori(float(site.s) / generator.profile.chunk_length)
		for entry in generator.active_chunks:
			if entry.key.y == owner_band:
				generator.poi_spawner.spawn_site(site, entry.node)
				break
		_view()
	elif event.keycode == KEY_F3:
		player.inventory.items.clear()
		var item := EngineState.new().item()
		player.add_item(item.name, true, item.scene_path, item.state)
		player.global_position = walk_route[0] + Vector3.UP * 0.1
		player.velocity = Vector3.ZERO
		player.in_ui_mode = false
		player.camera.current = true
		walking = true
		route_index = 1
		walk_time = 0
		samples.clear()
	elif event.keycode == KEY_F4:
		var manager := main.get_node("PoiInstances") as PoiInstanceManager
		if manager.busy: return
		if not manager.active_id.is_empty():
			await manager.leave()
		else:
			# Replay the actual interact action for physical-key automation hosts.
			interact_ticks = 6
			Input.action_press("interact")
	elif event.keycode == KEY_F5:
		get_window().size = Vector2i(1280, 800) if get_window().size.x != 1280 else Vector2i(960, 720)
	elif event.keycode == KEY_F6:
		stage = 5 + posmod(stage - 4, 3) if stage >= 5 else 5
		_view()
	elif event.keycode == KEY_F7:
		var rv: Chassis = main.get_node("NewRv/Chassis")
		rv.current_power = 80.0 if rv.current_power < 1 else 0.0
	elif event.keycode == KEY_F9:
		var panel: RVStructurePanel = main.get_node("NewRv/Chassis/RightFront")
		panel.set_health(panel.max_health if panel.current_health < panel.max_health * 0.3 else panel.max_health * 0.2)
	elif event.keycode == KEY_F10:
		player.in_ui_mode = false
		main.get_node("NewRv/Chassis/TabletScreen").interact_hold(player)
	elif event.keycode == KEY_F11:
		clean_view = not clean_view
	elif event.keycode == KEY_R:
		get_tree().reload_current_scene()

func _view() -> void:
	player.in_ui_mode = true
	camera.current = true
	var positions := [site.road.origin + Vector3(0, 2.3, 18), site.frame.origin + Vector3(0, 1.8, 8), walk_route[1] + Vector3.UP * 1.8, site.building * Vector3(11, 3, 21), walk_route[-1] + Vector3.UP * 1.8]
	var rv: Chassis = main.get_node("NewRv/Chassis")
	positions.append_array([rv.to_global(Vector3(9, 3, -11)), rv.to_global(Vector3(0.8, 1.95, -1.8)), rv.to_global(Vector3(0.8, 1.8, 5.0))])
	camera.global_position = positions[stage]
	var target: Vector3 = site.building.origin + Vector3.UP * 5
	if stage == 2: target = walk_route[-1] + Vector3.UP * 1.8
	if stage == 4: target = site.frame.origin + Vector3.UP * 2
	if stage == 5: target = rv.to_global(Vector3(0, 1.1, 0))
	if stage == 6: target = rv.to_global(Vector3(-0.45, 1.3, -5))
	if stage == 7: target = rv.to_global(Vector3(-0.7, 1.0, 0))
	camera.look_at(target)
	label.text = "%s | %s\nF2 view | 1-4 building | F3 walk | F4 enter/return | F5 resize | Esc settings\nF6 RV/cabin/equipment | F7 battery | F9 panel damage | R reset" % [POIConfig.instance_titles()[variant], ["HIGHWAY", "ROADSIDE", "APPROACH", "ENTRANCE", "RETURN VIEW", "RV", "CABIN", "EQUIPMENT"][stage]]

func _physics_process(delta: float) -> void:
	if interact_ticks > 0:
		interact_ticks -= 1
		if interact_ticks == 0: Input.action_release("interact")
	if not walking: return
	walk_time += delta
	var target: Vector3 = walk_route[route_index]
	if Vector2(player.global_position.x - target.x, player.global_position.z - target.z).length() < 0.35:
		route_index += 1
		if route_index >= walk_route.size():
			walking = false
			Input.action_release("move_forward")
			print("HORROR WALK complete seconds=", walk_time, " frames=", samples.size())
			if not samples.is_empty():
				samples.sort()
				print("HORROR FRAME median_ms=", samples[samples.size() / 2], " p95_ms=", samples[int(samples.size() * 0.95)])
			label.text = "Walk complete: %.1f seconds | F2 views | Esc settings" % walk_time
			return
		target = walk_route[route_index]
	player.look_at(Vector3(target.x, player.global_position.y, target.z))
	player.camera.rotation = Vector3.ZERO
	Input.action_press("move_forward")
	label.text = "CARRY ENGINE | %.1f s | waypoint %d/%d\nF2 stop | Esc settings" % [walk_time, route_index, walk_route.size() - 1]

func _process(delta: float) -> void:
	# Keep validation instructions out of the real terminal's controls.
	var tablet: Node = main.get_node("NewRv/Chassis/TabletScreen")
	label.visible = not tablet.ui_instance.visible and not clean_view
	if walking: samples.append(delta * 1000.0)

func _exit_tree() -> void:
	Input.action_release("move_forward")
	Input.action_release("interact")
