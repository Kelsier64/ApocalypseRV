extends RefCounted
## Real megashelters visited as relay stations: a repair followed by a delivery, and a delivery to an online one.
const PROFILE := preload("res://core/dispatch/dispatch_profile.tres")
const SEED := 913


static func run(tree: SceneTree, arena: Node3D, manager: PoiInstanceManager, player: CharacterBody3D, check: Callable) -> void:
	manager.interior_factory = Callable()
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
	await _repair(tree, arena, manager, player, network, dead.id, check)
	await _deliver(tree, arena, manager, player, network, live.id, check)
	network.free()


static func _enter(arena: Node3D, manager: PoiInstanceManager, player: CharacterBody3D, id: String, check: Callable) -> Node3D:
	player.inventory.items.clear()
	player.inventory.active_slot = 0
	player.refresh_inventory()
	var site := {"id": id, "seed": SEED, "definition_id": "modular_megashelter", "placement": "off_road",
		"building": Transform3D(Basis.IDENTITY, Vector3(250, 0, 0)), "exterior_plan": MegashelterPlan.generate(SEED)}
	var building := POISpawner.new().spawn_site(site, arena, false)
	await manager.enter(player, building, id, SEED)
	var ok: bool = manager.interior != null and manager.interior.station != null
	check.call(ok, "A relay station opens with its dispatch room: " + manager.last_error)
	return building if ok else null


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


static func _lit(interior: PoiInterior) -> int:
	var dispatch := interior.station.room.room
	return interior.rooms.filter(func(module: PoiRoom) -> bool: return module != dispatch and module.find_children("*", "Light3D", true, false).any(
		func(light: Light3D) -> bool: return light.visible and light.light_energy > 0.0)).size()


static func _airy(station: RelayStation) -> Array:
	return station.ducts.values().map(func(duct: StationDuct) -> bool: return duct.running)


static func _repair(tree: SceneTree, arena: Node3D, manager: PoiInstanceManager, player: CharacterBody3D, network: DispatchNetwork, id: String, check: Callable) -> void:
	var quota := network.dispatch.quota
	var deadline := quota.deadline
	var building := await _enter(arena, manager, player, id, check)
	if building == null: return
	var station: RelayStation = manager.interior.station
	var room := station.room
	var field := WorldField.new(SEED)
	var relay: Dictionary = preload("res://tests/support/open_sites.gd").by_definition(field, "modular_megashelter", 0, 30)
	var grounds := field.grounds(relay.plan)
	var apron := RelayApron.build(grounds, RelayApron.prepare(grounds, true), true)
	arena.add_child(apron)
	building.attach_apron(apron)
	if building._tower == null: # The fixture spawns without visuals.
		building._tower = AntennaTower.new()
		building.get_node("Visuals").add_child(building._tower)
	network.register_building(building, id)
	quota.restored.connect(network._restored)
	var lamp: Light3D = apron.get_node("DoorLamp")
	check.call(not lamp.visible, "An abandoned station's door is dark")
	check.call(is_equal_approx(quota.deadline - deadline, PROFILE.stale_extension_hours * DispatchProfile.HOUR), "Walking into a wrongly listed station extends the quota once")
	check.call(room.abandoned and not room.charged and _lit(manager.interior) == 0, "An abandoned station has no working lamp and an empty socket")
	check.call(station.ducts.size() == manager.interior.rooms.size() - 1 and not _airy(station).any(func(on: bool) -> bool: return on), "Every other room has a horn, and no air moves without power")
	var inside: Vector3 = room.global_transform * Vector3(0, 1, 0)
	check.call(not room.shelters(inside), "An abandoned dispatch room protects nobody")
	var dark := _san_rate(player, inside)
	check.call(dark < 0.0, "An abandoned station wears SAN down")
	_hold(player, "Bandage", RecipeCatalog.find("bandage").scene_path)
	station.room.socket_control.interact(player)
	check.call(not room.charged and player.get_active_item_name() == "Bandage", "The socket leaves other items in the hand")
	_hold(player, PROFILE.power_items[0], "res://props/battery.tscn")
	station.room.port_control.interact(player)
	check.call(not player.get_active_item_name().is_empty() and room.delivery < 0.0, "A dead port takes nothing")
	deadline = quota.deadline
	station.room.socket_control.interact(player)
	check.call(room.charged and player.get_active_item_name().is_empty() and network.online(id), "One battery is locked in and brings the station up")
	check.call(not network.completed(id) and is_equal_approx(quota.deadline - deadline, PROFILE.repair_extension_hours * DispatchProfile.HOUR), "It extends the quota without counting as the delivery")
	network._found[id] = [{"id": "region:0,0:slot:0", "point": Vector2.ZERO, "name": "BUNKER"}] as Array
	var normal := manager.interior.rooms.size() - 1 - MegashelterInteriorLighting.dark_room_ids(manager.interior.layout, manager.interior.profile).size()
	var limit := Engine.get_physics_frames() + 40 * Engine.physics_ticks_per_second
	while Engine.get_physics_frames() < limit and _lit(manager.interior) < normal: await tree.physics_frame
	check.call(room.awake == 1.0 and _lit(manager.interior) == normal, "The machine wakes, then every working lamp in the building returns")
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
	var hall := manager.interior.navigation_anchor(manager.interior.rooms.find_custom(func(module: PoiRoom) -> bool: return module != room.room))
	var lit := _san_rate(player, hall)
	check.call(lit <= 0.0 and lit > dark, "The rest of a powered station hardly wears SAN down")
	check.call(lamp.visible, "Repairing a station lights its door")
	quota.restored.disconnect(network._restored)
	apron.free()
	horns.stop()
	await manager.leave()
	limit = Engine.get_physics_frames() + 10 * Engine.physics_ticks_per_second
	while Engine.get_physics_frames() < limit and not horns.playing: await tree.physics_frame
	check.call(horns.playing and horns.stream != said and network._owed.is_empty(), "The roof names the station once the player steps out")
	building.queue_free()
	building = await _enter(arena, manager, player, id, check)
	if building == null: return
	check.call(not manager.interior.station.room.abandoned and manager.interior.station.room.charged, "A repaired station stays up on the next visit")
	check.call(_airy(manager.interior.station).count(true) == normal, "And its air is already running")
	check.call(not network.need(id).power, "A repaired station asks for a supply of its own")
	await _send_all(tree, player, network, id, manager.interior.station.room, check)
	check.call(quota.phase == DispatchQuota.Phase.WAITING, "Its delivery resets the quota")
	await manager.leave()
	building.queue_free()


static func _scene(item: String) -> String:
	for recipe in RecipeCatalog.all():
		if recipe.display_name == item: return recipe.scene_path
	return ""


static func _send_all(tree: SceneTree, player: CharacterBody3D, network: DispatchNetwork, id: String, room: DispatchRoom, check: Callable) -> void:
	var need := network.need(id)
	for sent in need.count:
		check.call(not network.completed(id), "The station waits for the full amount")
		_hold(player, need.item, _scene(need.item))
		room.port_control.interact(player)
		check.call(player.get_active_item_name().is_empty() and room.delivery >= 0.0, "The port takes one demanded item at a time")
		var limit := Engine.get_physics_frames() + 20 * Engine.physics_ticks_per_second
		while Engine.get_physics_frames() < limit and room.delivery >= 0.0: await tree.physics_frame
	check.call(network.completed(id) and network.need(id).is_empty(), "The last item completes the delivery")


static func _deliver(tree: SceneTree, arena: Node3D, manager: PoiInstanceManager, player: CharacterBody3D, network: DispatchNetwork, id: String, check: Callable) -> void:
	var building := await _enter(arena, manager, player, id, check)
	if building == null: return
	var station: RelayStation = manager.interior.station
	var room := station.room
	var need := network.need(id)
	check.call(not room.abandoned and room.charged and _lit(manager.interior) > 0, "An online station is lit and already has its battery")
	var wrong := "Canned Food"
	_hold(player, wrong, "res://props/battery.tscn")
	room.port_control.interact(player)
	check.call(player.get_active_item_name() == wrong and room.delivery < 0.0 and room.speaking, "The supervisor refuses anything it did not ask for")
	await _send_all(tree, player, network, id, room, check)
	_hold(player, need.item, _scene(need.item))
	room.port_control.interact(player)
	check.call(player.get_active_item_name() == need.item, "A station takes only one delivery")
	for item: String in SupervisorVoice.SPOKEN:
		check.call(SupervisorVoice.BANK.missing(WordBank.tokenize(SupervisorVoice.SPOKEN[item])).is_empty(), "The supervisor can say " + item)
	for recipe in PROFILE.demand_recipes:
		check.call(RecipeCatalog.find(recipe).display_name in SupervisorVoice.SPOKEN, "The supervisor has words for " + recipe)
	await manager.leave()
	building.queue_free()
