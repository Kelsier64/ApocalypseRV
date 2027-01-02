extends SceneTree
## Exercise real geometry and navigation without generating hundreds of terrain tiles.
const Routes := preload("res://tests/support/station_routes.gd")
const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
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
	van.position.x = 500.0 # Clear of the stations, which stand at the origin.
	arena.add_child(van)
	var rv := van.get_node("Chassis") as Chassis
	var start := Node.new() # A world without it stages something else, and has no repair to make.
	start.name = "StartRun"
	arena.add_child(start)
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	arena.add_child(network)
	var amounts := {}
	for seed_value in [-63, -51, -32, -15, -1, 1, 2, 6, 7, 12, 17, 23, 33, 42, 51, 58]:
		var field := WorldField.new(seed_value)
		var home: SitePlan = field.opening.plan
		network._field = field
		network.dispatch = RelayDirectory.dispatch(field, WorldField.DISPATCH)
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
		var station := POIConfig.instantiate_site({"definition_id": "modular_megashelter", "seed": field.opening.seed, "exterior_plan": field.grounds(home).plan}) as ModularMegashelter
		station.set_meta("poi_id", home.id)
		var routes := Routes.new()
		arena.add_child(station)
		routes.lay_yard(station)
		for frame in 3: await physics_frame
		if station.floors.station != null:
			var count: int = await _check_rooms(station.floors, field, routes, label)
			amounts[count] = true
			var length := RelayOpening.drive_length(field)
			var burn := (rv.fuel_idle_burn_per_second + rv.fuel_drive_burn_per_second) * rv.get_engine().definition().fuel_multiplier
			var fuel := count * rv.fuel_per_gas_can
			var endurance := maxf(0, fuel - rv.energy.fuel_reserve) / (burn + rv.energy.fuel_consumption_per_second)
			endurance += minf(rv.energy.fuel_reserve, fuel) / burn
			check(endurance * OpeningSupplies.CRUISE >= length * OpeningSupplies.MARGIN, label + "fuel covers even continuous charging")
			print("SUPPLIES seed=%d route=%.1f cans=%d" % [seed_value, length, count])
		else: check(false, label + "the station opens")
		station.free()
		for frame in 4: await physics_frame
	check(amounts.size() > 1, "The route changes the fuel load")
	start.free()
	_steps_together(arena)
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
func _steps_together(arena: Node3D) -> void:
	var opening := OpeningRun.new()
	arena.add_child(opening)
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

## The supplies as the tile lays them out, on foot from the front yard.
func _check_rooms(floors: StationFloors, field: WorldField, routes: Routes, label: String) -> int:
	routes.bake()
	check(await routes.ready(self), label + "the navigation is ready")
	var space := root.get_world_3d().direct_space_state
	var cells := 0
	var kits := 0
	var fuel := 0
	for record in floors.loot(field):
		if ":opening:" not in record.id: continue
		var item := ChunkGenerator._lay_out(record, floors.entities)
		item.freeze = true
		check(item.persistent_id == record.id, label + "supply keeps its own name")
		var at := item.global_position
		var index := floors.places.rooms.find_custom(func(data: Dictionary) -> bool: return data.level == 0 and data.rect.has_point(Vector2i(floori(at.x), floori(at.z))))
		check(index >= 0, label + "supply stands in a room on the ground floor")
		if index < 0: continue
		var room := floors.rooms[index]
		var bounds := item.get_placement_bounds()
		var taken := PhysicsShapeQueryParameters3D.new()
		taken.shape = BoxShape3D.new()
		taken.shape.size = bounds.size - Vector3.ONE * 0.04
		taken.transform = item.global_transform * Transform3D(Basis.IDENTITY, bounds.get_center() + Vector3.UP * 0.03)
		taken.exclude = [item.get_rid()]
		var hits := space.intersect_shape(taken, 4).map(func(hit: Dictionary) -> String: return str(floors.get_path_to(hit.collider)))
		check(hits.is_empty(), label + "%s stands clear: %s" % [item.item_name, hits])
		var approach := Vector3(at.x, room.global_position.y + 0.1, at.z)
		var reach := 1.0
		var props := room.get_node("Furnishings").get_children()
		match item.item_name:
			ItemNames.BATTERY:
				cells += 1
				var dispatch := floors.station.room
				check(room == dispatch.room and item.battery.charge == item.battery.capacity and item.condition > 0,
					label + "full working cell by the machine")
				for device in [dispatch.port, dispatch.device, dispatch.door]:
					check(at.distance_to(device.global_position) > 1.5, label + "clear of port, terminal and door")
			ItemNames.GAS_CAN:
				fuel += 1
				reach = 2.0 # The cans stand in rows before the machine.
				check(room.function_id == "services" and props.any(func(prop: Node3D) -> bool:
					return prop.scene_file_path == Furniture.GENERATOR.resource_path and prop.global_position.distance_to(at) < 5.0),
					label + "fuel by the generator")
			_:
				kits += 1
				check(item.item_name == RecipeCatalog.find("engine_repair_kit").display_name and room.function_id in ["storage", "services"]
					and at.y > 0.8 and props.any(func(prop: Node3D) -> bool:
						return prop.scene_file_path == Furniture.SHELF.resource_path and prop.to_local(at).slide(Vector3.UP).length() < 1.2),
					label + "kit on an open shelf")
				approach += item.global_basis.z * 0.9
		check(routes.short_of(approach) < reach, label + "walk from the yard to %s ends %.1f m away" % [item.item_name, routes.short_of(approach)])
		check(not room.get_meta("megashelter_dark", false), label + "no flashlight required")
		item.free()
	check(cells == 1 and kits == 1 and fuel > 0, label + "all three supplies")
	return fuel
