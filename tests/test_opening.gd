extends SceneTree
## Exercise real geometry and navigation without generating hundreds of terrain tiles.
const Placement := preload("res://world/instances/interior_content_placement.gd")
const Furniture := preload("res://world/instances/megashelter_room_furniture.gd")
var failed := false

class Garage extends Node3D:
	var fresh_start := true

func _init() -> void:
	preload("res://tests/support/godot_472_shutdown.gd").retain_item_base()
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if ok: return
	failed = true
	push_error("FAIL: " + message)

func run() -> void:
	var arena := Node3D.new()
	root.add_child(arena)
	current_scene = arena
	arena.set_meta("entity_domain", true)
	var van := preload("res://rv/new_rv.tscn").instantiate()
	van.get_node("Chassis").freeze = true
	van.get_node("Chassis").starter_kits = false
	arena.add_child(van)
	var opening := OpeningRun.new()
	opening.name = "Opening"
	arena.add_child(opening)
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	arena.add_child(network)
	var amounts := {}
	for seed_value in [-63, -51, -32, -15, -1, 1, 2, 6, 7, 12, 17, 23, 33, 42, 51, 58]:
		var field := WorldField.new(seed_value)
		var home: SitePlan = field.opening.plan
		opening.field = field
		network._field = field
		network.dispatch = RelayDirectory.dispatch(field, WorldField.DISPATCH)
		var view := SubViewport.new()
		view.own_world_3d = true
		arena.add_child(view)
		var inside := PoiInterior.new()
		inside.network = network
		inside.instance_id = home.id
		inside.profile_id = &"megashelter"
		inside.exterior_area = field.grounds(home).plan.floor_area
		view.add_child(inside)
		var label := "Seed %d " % seed_value
		var walk := Node3D.new()
		walk.set_meta("entity_domain", true)
		arena.add_child(walk)
		OpeningWalk.place(walk, field, true)
		var actors := WorldEntities.get_container(walk).get_children()
		check(actors.size() == 2 and actors[0] is CorpseProp and actors[0].kind == "player"
			and actors[1].item_name == network.dispatch.opening_item()
			and actors[0].position.distance_to(actors[1].position) < 1.0, label + "driver with one requested item")
		if seed_value == 42: _pull_opening_dud(walk)
		walk.queue_free()
		if await inside.build(field.opening.seed):
			var count := _check_rooms(inside, label)
			amounts[count] = true
			var length := RelayOpening.drive_length(field)
			var rv := opening.rv
			var burn := (rv.fuel_idle_burn_per_second + rv.fuel_drive_burn_per_second) * rv.get_engine().definition().fuel_multiplier
			var fuel := count * rv.fuel_per_gas_can
			var endurance := maxf(0, fuel - rv.energy.fuel_reserve) / (burn + rv.energy.fuel_consumption_per_second)
			endurance += minf(rv.energy.fuel_reserve, fuel) / burn
			check(endurance * OpeningSupplies.CRUISE >= length * OpeningSupplies.MARGIN, label + "fuel covers even continuous charging")
			print("SUPPLIES seed=%d route=%.1f cans=%d" % [seed_value, length, count])
		else: check(false, label + "ground floor builds")
		view.queue_free()
		await process_frame
	check(amounts.size() > 1, "The route changes the fuel load")
	_steps_together(arena, opening)
	arena.queue_free()
	await process_frame
	await _garage()
	if not failed: print("PASS: reachable repair supplies on seeded opening floors")
	quit(int(failed))

func _mate(parent: Node, at: Vector3, local := false) -> CharacterBody3D:
	var person := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	if not local: person.controls = RemoteControls.new()
	person.position = at
	parent.add_child(person)
	person.set_physics_process(false)
	return person

## Any player finishes a step; the orders stay on this screen.
func _steps_together(arena: Node3D, opening: OpeningRun) -> void:
	var run := StartRun.new()
	arena.add_child(run)
	opening.run = run
	var at := opening.rv.global_position
	var mate := _mate(arena, at + Vector3(3, 0, 0))
	var player := _mate(arena, at + Vector3(4, 0, 0), true)
	check(opening._feed() == player.health_bar.feed, "Orders go to the local player")
	check(not opening._terminal_settled(), "Everyone is still at the vehicle")
	mate.inventory.items.append({"scene_path": FieldTerminal.SCENE})
	check(opening._terminal_settled(), "A teammate takes the terminal")
	mate.inventory.items.clear()
	mate.global_position.x += OpeningRun.TERMINAL_RANGE
	check(opening._terminal_settled(), "A teammate leaves without it")

## Four players start side by side, and the gate waits for the living.
func _garage() -> void:
	var garage := Garage.new()
	root.add_child(garage)
	current_scene = garage
	var shell := preload("res://rv/new_rv.tscn").instantiate()
	shell.name = "NewRv"
	shell.get_node("Chassis").freeze = true
	garage.add_child(shell)
	var run := StartRun.new()
	run.name = "StartRun"
	garage.add_child(run)
	var crew: Array[CharacterBody3D] = []
	for i in 4: crew.append(_mate(garage, Vector3(0, 50 + 3 * i, 0), i == 0))
	var shelter: Node3D = preload("res://world/starting_shelter/starting_shelter.tscn").instantiate()
	garage.add_child(shelter)
	run.bind_shelter(shelter, {})
	check(crew[0].global_transform.is_equal_approx(shelter.get_node("PlayerSpawn").global_transform), "The first player starts on the marker")
	for i in 3: await physics_frame
	for person in crew:
		check(PlayerSleep.volume_clear(person, person.standing_collision_shape, person.global_transform * person.standing_collision_transform), "Room to stand at %s" % person.global_position)
	var out := run.gate.global_transform
	var rv: Chassis = shell.get_node("Chassis")
	rv.global_position = out * Vector3(0, 1.8, 30)
	for i in 3: crew[i].global_position = out * Vector3(i, 1, 12)
	check(not run.departure_clear(), "The gate waits for the last player")
	crew[3].kill()
	check(run.departure_clear(), "It does not wait for a body")
	crew[0].global_position = out * Vector3(0, 1, 2)
	check(not run.departure_clear(), "It waits for each of the living")
	garage.queue_free()
	await process_frame

func _pull_opening_dud(walk: Node3D) -> void:
	var dud := walk.get_node("Dud/PlantedDud") as PlantedStrikeDud
	var player := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	player.position = dud.position + Vector3(0, 0, 2)
	walk.add_child(player)
	player.interaction._step_buttons(dud, true, false, PlantedStrikeDud.PULL_TIME + 0.01)
	var held := player.held_item_node as OilBarrel
	check(held != null and held.scene_file_path == OilBarrel.STRIKE_DUD_SCENE and dud.is_queued_for_deletion(),
		"The guaranteed opening dud can be pulled straight into the player's hands")

func _check_rooms(inside: PoiInterior, label: String) -> int:
	var placement := Placement.new(inside, RandomNumberGenerator.new())
	var cells := 0
	var kits := 0
	var fuel := 0
	for item in inside.entities.get_children():
		if not item is Item or ":opening:" not in item.persistent_id: continue
		var at: Vector3 = item.global_position
		var index := inside.rooms.find_custom(func(room): return room.occupancy().has_point(room.to_local(at)))
		check(index >= 0, label + "supply stands inside a room")
		if index < 0: continue
		var room := inside.rooms[index]
		var local := room.to_local(at)
		var approach := at
		approach.y = room.global_position.y
		var props := room.get_node("Furnishings").get_children()
		match item.item_name:
			ItemNames.BATTERY:
				cells += 1
				var dispatch := inside.station.room
				check(room == dispatch.room and item.battery.charge == item.battery.capacity and item.condition > 0,
					label + "full working cell by the machine")
				for device in [dispatch.port, dispatch.device, dispatch.door]:
					check(at.distance_to(device.global_position) > 1.5, label + "clear of port, terminal and door")
			ItemNames.GAS_CAN:
				fuel += 1
				check(str(room.room_id).begins_with("services") and props.any(func(prop):
					return prop.scene_file_path == Furniture.GENERATOR.resource_path and prop.global_position.distance_to(at) < 5.0),
					label + "fuel by the generator")
			_:
				kits += 1
				check(item.item_name == RecipeCatalog.find("engine_repair_kit").display_name and str(room.room_id).begins_with("storage")
					and local.y > 0.8 and props.any(func(prop):
						return prop.scene_file_path == Furniture.SHELF.resource_path and prop.to_local(at).slide(Vector3.UP).length() < 0.6),
					label + "kit on an open shelf")
				approach += item.global_basis.z * 0.9
		check(placement.can_approach(approach, 0.85), label + "walk from entrance to " + item.item_name)
		check(not room.get_meta("megashelter_dark", false), label + "no flashlight required")
	check(cells == 1 and kits == 1 and fuel > 0, label + "all three supplies")
	return fuel
