extends RefCounted
## Real megashelters visited as relay stations: a repair followed by a delivery, and a delivery to an online one.
const PROFILE := preload("res://core/dispatch/dispatch_profile.tres")
const Port := preload("res://tests/support/relay_port.gd")
const Wait := preload("res://tests/support/test_wait.gd")
const WRONG := "Canned Food"
const WRONG_SCENE := "res://props/food/canned_food.tscn"
const SEED := 913


static func run(tree: SceneTree, arena: Node3D, player: CharacterBody3D, check: Callable) -> void:
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.dispatch = RelayDispatch.new(SEED, Vector2.ZERO, PROFILE, RelayDirectory.known_recipes(), "")
	var dead := {}
	var live := {}
	for i in 200:
		var station := {"id": "region:%d,0:slot:relay" % i, "point": Vector2(PROFILE.band_edges[-1] + 1.0, 0), "frequency": SignalSurvey.MIN_FREQ}
		var need := network.dispatch.demand(station)
		if need.stale and dead.is_empty(): dead = station
		if not need.needs_power() and need.count > 1 and live.is_empty(): live = station
	network._stations.assign([dead, live])
	arena.add_child(network)
	network.dispatch.quota.update(0.0, Vector2(PROFILE.leave_radius + 1.0, 0))
	check.call(DispatchNetwork.station_of(live.id + ":stairs:bunker") == live.id and DispatchNetwork.station_of("region:1,2:slot:0").is_empty(),
		"Nested interiors belong to their relay and other sites to none")
	await _wire(tree, arena, player, dead.id, false, check)
	await _repair(tree, arena, player, network, dead.id, check)
	await _wire(tree, arena, player, dead.id, true, check)
	await _deliver(tree, arena, player, network, live.id, check)
	network.free()


## The parted wire outside a dead station is harmless until the repair.
static func _wire(tree: SceneTree, arena: Node3D, player: CharacterBody3D, id: String, powered: bool, check: Callable) -> void:
	var feet: Vector3 = player.feet_position()
	var path := PackedVector3Array([feet + Vector3(-2, 0.05, 0), feet + Vector3(2, 0.05, 0)])
	var wire := LiveWire.SCENE.instantiate() as LiveWire
	wire.setup({"id": id, "path": path, "drop": PackedVector3Array([path[0] + Vector3.UP * 8.0, path[0]])}, true)
	var health: float = player.current_player_health
	player.damage_cooldown = 0.0
	var mate := _mate(arena, player.global_position + Vector3(1, 0, 0))
	arena.add_child(wire)
	check.call(wire.touches(player) and wire.path.size() == 3, "The wire at the player's feet touches them, its far end up the pole does not count")
	for i in 5: await tree.physics_frame
	check.call(wire.live == powered, "The wire outside a station carries power only while the station does")
	check.call((player.current_player_health < health) == powered, "Only a live wire hurts who touches it")
	check.call((mate.current_player_health < mate.max_player_health) == powered, "And everyone who touches it at once")
	mate.free()
	player.current_player_health = health
	player.global_position += Vector3(0, 0, 1.5)
	check.call(not wire.touches(player), "A step beside the wire is safe")
	player.global_position -= Vector3(0, 0, 1.5)
	wire.free()

static func _mate(parent: Node, at: Vector3) -> CharacterBody3D:
	var mate := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	mate.controls = RemoteControls.new()
	parent.add_child(mate)
	mate.set_physics_process(false)
	mate.global_position = at
	return mate


## The station stands again, and the player is in its hall with empty hands.
static func _enter(tree: SceneTree, arena: Node3D, player: CharacterBody3D, id: String, check: Callable) -> ModularMegashelter:
	player.inventory.items.clear()
	player.inventory.active_slot = 0
	player.refresh_inventory()
	var site := {"id": id, "seed": SEED, "definition_id": "modular_megashelter", "placement": "off_road",
		"building": Transform3D(Basis.IDENTITY, Vector3(250, 0, 0)), "exterior_plan": MegashelterPlan.generate(SEED)}
	var building := POISpawner.new().spawn_site(site, arena) as ModularMegashelter
	var ok := await Wait.until(tree, func() -> bool: return building.floors != null and building.floors.station != null, 10000, true)
	check.call(ok, "A relay station opens with its dispatch room")
	if not ok: return null
	var hall := building.floors.rooms.filter(func(room: PoiRoom) -> bool: return str(room.room_id).begins_with("common_hall"))[0] as PoiRoom
	player.global_position = hall.to_global(Vector3(0, 0.1, 0))
	for i in 3: await tree.physics_frame
	check.call(StationFloors.enclosing(player) == building.floors, "The player stands in the station")
	return building


static func _step_out(tree: SceneTree, building: ModularMegashelter, player: CharacterBody3D) -> void:
	player.global_position = building.to_global(Vector3(0, 0.1, building.exterior_plan.depth * 0.5 + 40.0))
	for i in 3: await tree.physics_frame


static func _pull_down(tree: SceneTree, building: ModularMegashelter) -> void:
	building.free()
	for i in 3: await tree.physics_frame


## What low SAN does per minute with the player standing at a point.
static func _san_rate(player: CharacterBody3D, at: Vector3) -> float:
	var pose := player.global_position
	var san: float = player.survival.san
	player.global_position = at
	player.survival.san = 1.0
	player.sanity.assess(player)
	var rate: float = player.sanity.rate(1.0)
	player.survival.san = san
	player.global_position = pose
	return rate


static func _hold(player: CharacterBody3D, item: String, scene: String) -> void:
	player.inventory.items.clear()
	player.inventory.active_slot = 0
	player.inventory.add_item(item, false, scene)
	player.refresh_inventory()


static func _lit(floors: StationFloors) -> int:
	var dispatch := floors.station.room.room
	return floors.rooms.filter(func(module: PoiRoom) -> bool: return module != dispatch and module.find_children("*", "Light3D", true, false).any(
		func(light: Light3D) -> bool: return light.visible and light.light_energy > 0.0)).size()


static func _airy(station: RelayStation) -> Array:
	return station.ducts.values().map(func(duct: StationDuct) -> bool: return duct.running)


static func _repair(tree: SceneTree, arena: Node3D, player: CharacterBody3D, network: DispatchNetwork, id: String, check: Callable) -> void:
	var quota := network.dispatch.quota
	var deadline := quota.deadline
	var building := await _enter(tree, arena, player, id, check)
	if building == null: return
	var station := building.floors.station
	var room := station.room
	var field := WorldField.new(SEED)
	var relay: Dictionary = preload("res://tests/support/open_sites.gd").by_definition(field, "modular_megashelter", 0, 30)
	var grounds := field.grounds(relay.plan)
	var apron := RelayApron.build(grounds, RelayApron.prepare(grounds, true), true)
	arena.add_child(apron)
	building.attach_apron(apron)
	network.register_building(building, id)
	quota.restored.connect(network._restored)
	var lamp: Light3D = apron.get_node("DoorLamp")
	check.call(not lamp.visible, "An abandoned station's door is dark")
	check.call(is_equal_approx(quota.deadline - deadline, PROFILE.stale_extension_hours * DispatchProfile.HOUR), "Walking into a wrongly listed station extends the quota once")
	check.call(room.abandoned and not room.charged and _lit(building.floors) == 0, "An abandoned station has no working lamp and an empty socket")
	check.call(station.ducts.size() == building.floors.rooms.size() - 1 and not _airy(station).any(func(on: bool) -> bool: return on), "Every other room has a horn, and no air moves without power")
	var inside: Vector3 = room.global_transform * Vector3(0, 1, 0)
	check.call(not room.shelters(inside), "An abandoned dispatch room protects nobody")
	var dark := _san_rate(player, inside)
	check.call(dark < 0.0, "An abandoned station wears SAN down")
	_hold(player, "Bandage", RecipeCatalog.find("bandage").scene_path)
	station.room.socket_control.interact(player)
	check.call(not room.charged and player.get_active_item_name() == "Bandage", "The socket leaves other items in the hand")
	_hold(player, PROFILE.power_items[0], "res://props/battery.tscn")
	var cell := BatteryState.new()
	for broken in [true, false]:
		cell.condition = 0.0 if broken else 100.0
		cell.charge = cell.capacity if broken else 0.0
		player.inventory.items[0] = cell.item()
		station.room.socket_control.interact(player)
		check.call(not room.charged and not player.inventory.items.is_empty(), "A ruined or empty battery stays in hand")
	cell.charge = DispatchNetwork.MIN_CHARGE
	player.inventory.items[0] = cell.item()
	player.refresh_inventory()
	station.room.port_control.interact(player)
	check.call(not player.get_active_item_name().is_empty() and not room.opening, "A dead port stays shut")
	deadline = quota.deadline
	station.room.socket_control.interact(player)
	check.call(room.charged and player.get_active_item_name().is_empty() and network.online(id), "One battery is locked in and brings the station up")
	check.call(not network.completed(id) and is_equal_approx(quota.deadline - deadline, PROFILE.repair_extension_hours * DispatchProfile.HOUR), "It extends the quota without counting as the delivery")
	network._found[id] = [{"id": "region:0,0:slot:0", "point": Vector2.ZERO, "name": "BUNKER"}] as Array
	var normal := building.floors.rooms.size() - 1 - building.floors.dark_rooms().size()
	var limit := Engine.get_physics_frames() + 40 * Engine.physics_ticks_per_second
	while Engine.get_physics_frames() < limit and _lit(building.floors) < normal: await tree.physics_frame
	check.call(room.awake == 1.0 and _lit(building.floors) == normal, "The machine wakes, then every working lamp in the building returns")
	check.call(_airy(station).count(true) == normal, "The air returns with the lamps and stays off where they failed")
	while Engine.get_physics_frames() < limit and not room.speaking: await tree.physics_frame
	var ident := SupervisorVoice.IDENT.data
	var said := room._voice.stream as AudioStreamWAV
	check.call(room.speaking and said.data.slice(0, ident.size()) == ident and SupervisorVoice.IDENT.mix_rate == said.mix_rate, "The building opens its announcement with the station ident")
	check.call(network.records.size() == 1 and network._found.is_empty(), "The announcement puts the station's old survey record on the map")
	var horns: AudioStreamPlayer3D = building._tower.horns
	check.call(horns.playing and horns.stream == said and station.ducts.values().all(func(duct: StationDuct) -> bool: return duct.voice.playing and duct.voice.stream == said), "Every horn in the building and on its roof says it together")
	check.call(network.online(id) and room.shelters(inside), "The repaired station is online and its dispatch room is safe")
	check.call(_san_rate(player, inside) > 0.0, "Its dispatch room restores SAN")
	var lit := _san_rate(player, player.global_position)
	check.call(lit <= 0.0 and lit > dark, "The rest of a powered station hardly wears SAN down")
	check.call(lamp.visible, "Repairing a station lights its door")
	quota.restored.disconnect(network._restored)
	apron.free()
	await _teammate(tree, arena, building, player, check)
	# A teammate already outside is enough for the roof to speak. Owe it again for the player.
	horns.stop()
	var mate := _mate(arena, Vector3(0, 1, 0))
	limit = Engine.get_physics_frames() + 10 * Engine.physics_ticks_per_second
	while Engine.get_physics_frames() < limit and not horns.playing: await tree.physics_frame
	check.call(horns.playing and network._owed.is_empty(), "The roof names the station to a teammate outdoors")
	mate.free()
	network.owe_sign_on(id)
	horns.stop()
	await _step_out(tree, building, player)
	limit = Engine.get_physics_frames() + 10 * Engine.physics_ticks_per_second
	while Engine.get_physics_frames() < limit and not horns.playing: await tree.physics_frame
	check.call(horns.playing and horns.stream != said and network._owed.is_empty(), "The roof names the station once the player steps out")
	await _pull_down(tree, building)
	building = await _enter(tree, arena, player, id, check)
	if building == null: return
	check.call(not building.floors.station.room.abandoned and building.floors.station.room.charged, "A repaired station stays up on the next visit")
	check.call(_airy(building.floors.station).count(true) == normal, "And its air is already running")
	check.call(not network.need(id).power, "A repaired station asks for a supply of its own")
	await _send_all(tree, player, network, id, building.floors.station.room, check)
	check.call(quota.phase == DispatchQuota.Phase.WAITING, "Its delivery resets the quota")
	await _step_out(tree, building, player)
	await _pull_down(tree, building)


## The machine takes in everyone in the building, and one of them is enough to keep it visited.
static func _teammate(tree: SceneTree, arena: Node3D, building: ModularMegashelter, player: CharacterBody3D, check: Callable) -> void:
	var station := building.floors.station
	var mate := _mate(arena, station.room.global_transform * Vector3(0, 1, 0))
	mate.current_player_health = mate.max_player_health * 0.2
	for i in 3: await tree.process_frame
	check.call(station._present and is_equal_approx(station.room.beats, lerpf(RelayStation.FAILING, RelayStation.CALM, 0.2)), "The beating line follows the nearest living player")
	var pose := player.global_position
	await _step_out(tree, building, player)
	check.call(building.floors._present, "The station is still visited while a teammate is in it")
	player.global_position = pose
	mate.free()
	for i in 3: await tree.physics_frame


static func _scene(item: String) -> String:
	for recipe in RecipeCatalog.all():
		if recipe.display_name == item: return recipe.scene_path
	return ""


static func _send_all(tree: SceneTree, player: CharacterBody3D, network: DispatchNetwork, id: String, room: DispatchRoom, check: Callable) -> void:
	var need := network.need(id)
	for sent in need.count:
		check.call(not network.completed(id), "The station waits for the full amount")
		_hold(player, need.item, _scene(need.item))
		await Port.send(tree, room, player)
		check.call(player.get_active_item_name().is_empty() and not room.shipments.is_empty(), "The port sends one demanded item at a time")
	check.call(network.completed(id) and network.need(id).is_empty(), "The last item completes the delivery while it still travels")


static func _deliver(tree: SceneTree, arena: Node3D, player: CharacterBody3D, network: DispatchNetwork, id: String, check: Callable) -> void:
	var building := await _enter(tree, arena, player, id, check)
	if building == null: return
	var station := building.floors.station
	var room := station.room
	check.call(not room.abandoned and room.charged and _lit(building.floors) > 0, "An online station is lit and already has its battery")
	for recipe in PROFILE.demand_recipes:
		check.call(TubeRun.takes({"scene_path": RecipeCatalog.find(recipe).scene_path}), "The port takes every supply a station can ask for: " + recipe)
	for big in ["props/wheel", "props/engine_standard", "props/oil_barrel", "props/printed_player", "props/corpse", "props/scavenge_loot/bald_tire", "equipment/crafting_station", "equipment/scrapper", "equipment/bed", "equipment/driver_seat"]:
		var scene: Item = load("res://%s.tscn" % big).instantiate()
		check.call(not TubeRun.takes({"scene_path": scene.scene_file_path, "is_large": scene.is_large}), "The port is too small for " + big)
		scene.free()
	await _work_hatch(tree, player, network, id, station, check)
	for dies in [false, true]:
		await _abandon_goods(tree, arena, player, network, id, building, dies, check)
	await _send_several(tree, player, network, id, station, check)
	var need := {"item": WRONG}
	_hold(player, need.item, WRONG_SCENE)
	check.call(room.port_control.interaction_hint(player) in ["Sending", "Locked"], "A supplied station's port says it is shut")
	await Wait.until(tree, room.hatch_ready, 20000, true)
	room.port_control.interact(player)
	check.call(not room.opening and not room.shipments.is_empty() and player.get_active_item_name() == need.item, "The hatch stays shut once the last item is on its way")
	await _answered(tree, station, check)
	room.port_control.interact(player)
	check.call(not room.opening and player.get_active_item_name() == need.item, "A station takes only one delivery")
	for item: String in SupervisorVoice.SPOKEN:
		check.call(SupervisorVoice.BANK.missing(WordBank.tokenize(SupervisorVoice.SPOKEN[item])).is_empty(), "The supervisor can say " + item)
	for recipe in PROFILE.demand_recipes:
		check.call(RecipeCatalog.find(recipe).display_name in SupervisorVoice.SPOKEN, "The supervisor has words for " + recipe)
	await _step_out(tree, building, player)
	await _pull_down(tree, building)


static func _aimed(room: DispatchRoom, at: Vector3) -> Object:
	var eye := room.port.to_global(Vector3(0.1, 1.7, 1.7))
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + eye.direction_to(at) * 3.0, 3)
	return room.get_world_3d().direct_space_state.intersect_ray(ray).get("collider")


## One item, step by step: nothing leaves the port until the hatch shuts.
static func _work_hatch(tree: SceneTree, player: CharacterBody3D, network: DispatchNetwork, id: String, station: RelayStation, check: Callable) -> void:
	var room := station.room
	var mouth := room.port.to_global(DispatchRoom.MOUTH)
	var before: int = network.need(id).count
	_hold(player, "Flashlight", "res://props/flashlight.tscn")
	player.inventory.items[0].state = {"id": "port-light", "condition": 40.0, "enabled": true, "flashlight": {"charge": 12.5, "on": true}}
	player.refresh_inventory()
	check.call(_aimed(room, mouth) in [room.port_control, room.leaf_control], "A shut hatch covers the port")
	room.mouth_control.interact(player)
	check.call(room.goods == null, "Nothing goes through a shut hatch")
	room.port_control.interact(player)
	room.port_control.interact(player)
	check.call(room.opening and not room.hatch_open() and player.get_active_item_name() == "Flashlight", "Opening the hatch takes nothing, and a second quick press does not shut it")
	check.call(await Wait.until(tree, room.hatch_open, 5000, true), "The hatch swings open")
	await tree.physics_frame
	await tree.physics_frame
	check.call(_aimed(room, mouth) == room.mouth_control and _aimed(room, room.leaf_control.to_global(Vector3(0.45, 0, 0.03))) == room.leaf_control, "The opening and the open hatch are separate things to aim at")
	check.call(player.collision_mask & DispatchRoom.REACH == 0, "The open hatch does not push the player")
	var hint := room.mouth_control.interaction_hint(player)
	room.mouth_control.interact(player)
	room.mouth_control.interact(player)
	check.call(room.goods != null and player.inventory.items.is_empty(), "The held item goes in, and a second quick press leaves it there")
	check.call(network.need(id).count == before and room.shipments.is_empty() and not room.speaking, "An item in the open port is not sent, and nobody comments on it")
	check.call(await Wait.until(tree, room.settled, 5000, true), "The item comes to rest")
	room.mouth_control.interact(player)
	var back: Dictionary = player.inventory.active_item()
	check.call(room.goods == null and back.get("name") == "Flashlight" and back.state.id == "port-light" and is_equal_approx(back.state.flashlight.charge, 12.5) and is_equal_approx(back.state.condition, 40.0), "It comes back out as it went in")
	_hold(player, network.need(id).item, _scene(network.need(id).item))
	check.call(room.mouth_control.interaction_hint(player) == hint, "The prompt does not tell a wrong item from the right one")
	_hold(player, ItemNames.WHEEL, "res://props/wheel.tscn")
	room.mouth_control.interact(player)
	check.call(room.goods == null and player.get_active_item_name() == ItemNames.WHEEL, "A wheel stays in the hand")
	room.leaf_control.interact(player)
	check.call(not room.opening and room.shipments.is_empty() and player.get_active_item_name() == ItemNames.WHEEL, "Shutting an empty port sends nothing")
	await _drop_in(tree, player, network, id, room, check)
	# The power fails with an item in the open port.
	await Port.open(tree, room, player)
	_hold(player, WRONG, WRONG_SCENE)
	await Port.put(tree, room, player)
	room.abandon(true)
	room.port_control.interact(player)
	check.call(room.opening and room.goods != null and room.shipments.is_empty(), "Without power the hatch does not shut on an item")
	room.mouth_control.interact(player)
	check.call(room.goods == null and player.get_active_item_name() == WRONG, "It can still be taken out")
	room.port_control.interact(player)
	check.call(not room.opening, "And the empty hatch shuts")
	await Wait.until(tree, room.hatch_ready, 5000, true)
	room.port_control.interact(player)
	check.call(not room.opening, "It stays shut without power")
	room.abandon(false)


## The drop key puts the held item in from anywhere on the open port, also where the hatch covers the opening.
static func _drop_in(tree: SceneTree, player: CharacterBody3D, network: DispatchNetwork, id: String, room: DispatchRoom, check: Callable) -> void:
	var need := network.need(id)
	var pose := player.global_transform
	var view: Transform3D = player.camera.transform
	var on_floor := func() -> Array: return WorldEntities.get_container(player).get_children().filter(func(node: Node) -> bool: return node is Item and node.item_name == need.item)
	var lying: int = on_floor.call().size()
	var aim := func(at: Vector3) -> Object:
		player.global_position = room.port.to_global(Vector3(0.1, 0.1, 1.7))
		player.camera.look_at(at)
		player.interaction.force_raycast_update()
		return player.interaction.get_collider()
	await Wait.until(tree, room.hatch_ready, 5000, true)
	await tree.physics_frame
	await tree.physics_frame
	_hold(player, need.item, _scene(need.item))
	player.inventory.add_item(WRONG, false, WRONG_SCENE)
	check.call(aim.call(room.port.to_global(DispatchRoom.MOUTH)) in [room.port_control, room.leaf_control], "The player faces the shut port")
	check.call(not room.port_control.takes_held(player), "A shut port does not take the drop key")
	await Port.open(tree, room, player)
	var spots := {room.mouth_control: room.port.to_global(DispatchRoom.MOUTH), room.leaf_control: room.leaf_control.to_global(Vector3(0.45, 0, 0.03)),
		room.port_control: room.port.to_global(Vector3(0.1, 1.6, 0.72))}
	for control: RelayControl in spots:
		check.call(aim.call(spots[control]) == control, "The player aims at each part of the open port")
		player.drop_item()
		check.call(room.goods != null and player.inventory.active_item().is_empty() and player.inventory.item_count() == 1 and on_floor.call().size() == lying,
			"The drop key puts the item in and leaves the hand empty")
		player.drop_item()
		check.call(player.inventory.item_count() == 1, "A second press drops nothing else")
		check.call(network.need(id).count == need.count and room.shipments.is_empty(), "The drop key alone sends nothing")
		await Wait.until(tree, room.settled, 5000, true)
		room.mouth_control.interact(player)
		check.call(room.goods == null and player.get_active_item_name() == need.item, "And it comes back out into the same slot")
	_hold(player, ItemNames.WHEEL, "res://props/wheel.tscn")
	check.call(not room.mouth_control.takes_held(player), "The drop key does not force a wheel in")
	room.port_control.interact(player)
	await Wait.until(tree, room.hatch_ready, 5000, true)
	player.global_transform = pose
	player.camera.transform = view


## Leaving, or dying and waking in the RV, with an item in the open port.
static func _abandon_goods(tree: SceneTree, arena: Node3D, player: CharacterBody3D, network: DispatchNetwork, id: String, building: ModularMegashelter, dies: bool, check: Callable) -> void:
	var room := building.floors.station.room
	var back := player.global_position
	var before: int = network.need(id).count
	var item: String = network.need(id).item
	var left := func() -> int: return WorldEntities.get_container(arena).get_children().filter(func(node: Node) -> bool: return node is Item and node.item_name == item and room.contains(node.global_position)).size()
	var lying: int = left.call()
	_hold(player, item, _scene(item))
	await Port.open(tree, room, player)
	await Port.put(tree, room, player)
	check.call(player.inventory.items.is_empty() and room.goods != null, "An item lies in the open port as the player goes")
	player.is_player_dead = dies
	if not dies: await _step_out(tree, building, player)
	for i in 3: await tree.physics_frame
	player.is_player_dead = false
	check.call(network.need(id).count == before, "Goods in an open port are not delivered")
	check.call(left.call() == lying + 1 and room.goods == null, "They lie once on the floor by the shut port afterwards")
	player.global_position = back
	room.port_control.interact(player)
	check.call(not room.opening, "The empty hatch shuts again")
	await Wait.until(tree, room.hatch_ready, 5000, true)


## A wrong and several right items under way together.
static func _send_several(tree: SceneTree, player: CharacterBody3D, network: DispatchNetwork, id: String, station: RelayStation, check: Callable) -> void:
	var room := station.room
	var need := network.need(id)
	room.hold_tongue()
	_hold(player, WRONG, WRONG_SCENE)
	await Port.send(tree, room, player)
	room.port_control.interact(player)
	check.call(not room.opening and room.shipments.size() == 1, "The hatch stays shut until the suction has taken the item")
	check.call(player.inventory.items.is_empty() and network.need(id).count == need.count and not room.speaking, "A wrong item is gone and not counted, and nobody says so yet")
	_hold(player, need.item, _scene(need.item))
	await Port.send(tree, room, player)
	check.call(room.shipments.size() == 2 and room.shipments[0].time > 0.0 and network.need(id).count == need.count - 1, "The next item follows while the first one still travels")
	check.call(not room.speaking, "The supervisor waits for the last item")
	await Wait.until(tree, func() -> bool: return room.shipments[-1].time > 0.0, 5000, true)
	check.call(room.shipments[0].goods != room.shipments[1].goods and room.shipments[0].goods.position.distance_to(room.shipments[1].goods.position) > TubeRun.BORE, "Each has its own place in the tube")
	await _answered(tree, station, check)
	var said := room._lines.map(func(line: Dictionary) -> String: return String(line.text).replace("\n", " ").to_lower())
	check.call(said.any(func(line: String) -> bool: return "refused" in line) and said.any(func(line: String) -> bool: return "demand" in line), "The supervisor refuses the wrong item and reads the demand again: %s" % [said])
	room.hold_tongue()
	await _send_all(tree, player, network, id, room, check)


static func _answered(tree: SceneTree, station: RelayStation, check: Callable) -> void:
	var early := [false] # A lambda keeps its own copy of a plain value.
	var answered := await Wait.until(tree, func() -> bool:
		early[0] = early[0] or station.room.speaking and not station.room.shipments.is_empty()
		return station.room.speaking, 30000, true)
	check.call(answered and not early[0] and station._taken + station._refused == 0, "The supervisor answers once, after the tube is empty")
