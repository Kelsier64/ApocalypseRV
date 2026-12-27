extends SceneTree

const PLAYER := preload("res://player/player.tscn")
const SCRAP := "res://props/scrap.tscn"
const FLASHLIGHT := "res://props/flashlight.tscn"
const PISTOL := "res://props/pistol.tscn"
const BARREL := "res://props/oil_barrel.tscn"
const WAIT := preload("res://tests/support/test_wait.gd")
var world := Node3D.new()
var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)


func _new_player(at := Vector3(0.0, 0.05, 0.0)) -> CharacterBody3D:
	var player := PLAYER.instantiate() as CharacterBody3D
	player.position = at
	world.add_child(player)
	return player


func _run() -> void:
	root.add_child(world)
	current_scene = world
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	await _ordinary()
	await _destroying_deaths()
	await _seated_drop()
	await _title_start()
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: title and direct defaults, backpack drops, and loss by drowning, scrapper and Overprint")
	quit(0 if failures.is_empty() else 1)


func _ordinary() -> void:
	var player := _new_player()
	var container := WorldEntities.get_container(player)
	player.add_item("Scrap", false, SCRAP, {"id": "kept", "condition": 64.0})
	var inventory: Array = player.inventory.items.duplicate(true)
	player.kill()
	await process_frame
	check(not player.drop_backpack_on_death and player.inventory.items == inventory and container.get_child_count() == 0,
		"A direct launch keeps inventory by default")
	player.free()

	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	wall_shape.shape = BoxShape3D.new()
	wall_shape.shape.size = Vector3(0.12, 3.0, 8.0)
	wall.add_child(wall_shape)
	wall.position = Vector3(0.48, 1.5, 0.0)
	world.add_child(wall)
	player = _new_player()
	player.drop_backpack_on_death = true
	player.add_item("Pistol", false, PISTOL, {"id": "pistol", "pistol": {"loaded_rounds": 3}})
	player.add_item("Flashlight", false, FLASHLIGHT, {"id": "torch", "flashlight": {"charge": 46.0, "on": false}})
	player.add_item("Chemical Lightstick", false, DisposableLight.LIGHTSTICK, {"id": "lightstick", "enabled": true, "condition": 65.0})
	player.add_item("Scrap", false, SCRAP, {"id": "scrap-a", "condition": 64.0})
	player.add_item("Scrap", false, SCRAP, {"id": "scrap-b", "condition": 48.0})
	player.add_item("Oil Barrel", true, BARREL, {"id": "barrel", "condition": 72.0})
	await physics_frame
	inventory = player.inventory.items.duplicate(true)
	check(inventory.size() == PlayerInventory.MAX_SLOTS and player.held_item_node is OilBarrel, "The backpack is full, including the held barrel")
	player.kill()
	player.kill()
	check(player.inventory.items.is_empty() and not is_instance_valid(player.held_item_node), "Death clears the backpack and held presentation immediately")
	await process_frame
	var props := {}
	for item: Item in container.get_children():
		props[item.persistent_id] = item
		check(item.global_position.distance_to(player.global_position) < 2.5 and item.global_position.y > 0.0, "Props start nearby above the floor")
		check(item.global_position.x < wall.position.x, "No prop starts on the far side of the wall")
	check(container.get_child_count() == inventory.size() and props.size() == inventory.size(), "Every item drops once")
	for entry: Dictionary in inventory:
		var item := props.get(entry.state.id) as Item
		check(item != null and item.scene_file_path == entry.scene_path, "The real prop preserves identity for " + entry.state.id)
		if item == null: continue
		var state := item.capture_item_state()
		var condition_delta: float = absf(state.condition - entry.state.condition)
		var burn := DisposableLight.burn_seconds(item.scene_file_path)
		var tolerance := 0.01 if burn == 0.0 else 200.0 / (burn * Engine.physics_ticks_per_second)
		check(condition_delta <= tolerance and state.get("enabled", true) == entry.state.get("enabled", true),
			"The prop preserves condition and enabled state for " + entry.state.id)
		if item is DisposableLight: check(item.emitter.visible, "The lit lightstick still emits light")
		for key in ["flashlight", "pistol"]:
			if entry.state.has(key): check(state[key] == entry.state[key], "The prop preserves " + key + " state")
	player.free()
	player = _new_player()
	player.drop_backpack_on_death = true
	player.kill()
	await process_frame
	check(container.get_child_count() == inventory.size(), "A death with an empty backpack spawns no props")
	player.free()
	container.free()
	wall.free()


func _destroying_deaths() -> void:
	var rv := preload("res://rv/new_rv.tscn").instantiate()
	world.add_child(rv)
	var chassis: Chassis = rv.get_node("Chassis")
	chassis.freeze = true
	chassis.current_power = chassis.max_power
	var scrapper := chassis.get_node("Scrapper")
	var overprint := Overprint.new()
	for dropping in [false, true]:
		for reason in ["drowning", "scrapper", "Overprint"]:
			var player := _new_player(Vector3(12, 0.05, 0))
			player.drop_backpack_on_death = dropping
			player.add_item("Scrap", false, SCRAP, {"id": reason, "condition": 64.0})
			var container := WorldEntities.get_container(player)
			match reason:
				"drowning":
					player.drowning.active = true
					player.drowning.elapsed = player.drowning.SETTINGS.drown_seconds
					await physics_frame
					player.drowning.advance(0.0)
				"scrapper": check(player.crush_in_scrapper(scrapper), "The powered scrapper accepts the lethal feed")
				"Overprint":
					overprint._player = player
					overprint._kill()
			check(player.is_player_dead and player.inventory.items.is_empty() == dropping, "%s obeys the mode" % reason)
			await process_frame
			check(container.get_child_count() == 0, "%s never spawns dropped items" % reason)
			player.free()
	overprint.free()
	rv.free()


func _seated_drop() -> void:
	var rv := preload("res://rv/new_rv.tscn").instantiate()
	world.add_child(rv)
	var chassis: Chassis = rv.get_node("Chassis")
	chassis.freeze = true
	var seat: Node3D = chassis.get_node("DriverSeat")
	var player := _new_player(seat.global_position)
	player.drop_backpack_on_death = true
	player.add_item("Flashlight", false, FLASHLIGHT, {"id": "seat-torch", "flashlight": {"charge": 46.0, "on": true}})
	await physics_frame
	seat.interact_hold(player)
	check(player.seated_in == seat, "The driver is seated before death")
	chassis.linear_velocity = Vector3(4.0, 0.0, 0.5)
	chassis.angular_velocity = Vector3.UP * 0.25
	player.kill()
	await process_frame
	var container := WorldEntities.get_container(player)
	var props := container.get_children().filter(func(item: Node) -> bool: return item is Flashlight and item.persistent_id == "seat-torch")
	check(props.size() == 1, "Seated death drops the flashlight")
	if props.size() == 1:
		var torch: Flashlight = props[0]
		check(Chassis.CABIN.has_point(chassis.to_local(torch.global_position)), "The dropped flashlight stays inside the cabin")
		check(torch.linear_velocity.distance_to(ClimbMath.point_velocity(chassis, torch.global_position)) < 0.5, "The flashlight inherits the RV's motion")
		check(not torch.switched_on and absf(torch.charge - 46.0) < 0.1, "Dropping the held flashlight turns it off and preserves charge")
	player.free()
	rv.free()


func _title_start() -> void:
	var title: TitleScreen = preload("res://title/title_screen.tscn").instantiate()
	world.add_child(title)
	title.world_seed = 2
	title.start()
	var entered := await WAIT.until(self, func() -> bool: return current_scene != world, 15000)
	check(entered and current_scene.get_node("Player").drop_backpack_on_death, "The title enables drops before handing control to the world")
	title.free()
	if entered: current_scene.queue_free()
	current_scene = world
	var direct := _new_player()
	check(not direct.drop_backpack_on_death, "A subsequent direct player does not inherit the title run's rules")
	world.queue_free()
	await process_frame
