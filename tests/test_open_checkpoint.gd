extends SceneTree
## F6/F9 in the real open main world. A checkpoint snapshot moves the player to
## a walk-in site at negative X and Z, one generated loot Item is taken, then the
## world is saved to disk and loaded back. The site must not restock, and the
## player and RV must arrive where they were saved. Then a forest tree is
## knocked down and must stay down across streaming away and back; a snapshot
## restores the player and two vehicles on tree spots, one outside the initial
## load range, and those trees must not grow back through them.
const SHUTDOWN_GUARD = preload("res://tests/support/godot_472_shutdown.gd")
const WAIT = preload("res://tests/support/test_wait.gd")
const OPEN_SITES = preload("res://tests/support/open_sites.gd")
const SAVE_PATH := "user://open_checkpoint_test.save"
const PORT := preload("res://tests/support/relay_port.gd")
var failures: Array[String] = []
var world: Node3D

func _init() -> void:
	SHUTDOWN_GUARD.retain_item_base()
	run.call_deferred()

func check(ok: bool, note: String) -> bool:
	if not ok:
		failures.append(note)
		push_error("FAIL: " + note)
	return ok

func run() -> void:
	world = load("res://world/main_world.tscn").instantiate()
	var generator: Node = world.get_node("WorldGenerator")
	generator.profile = generator.profile.duplicate()
	generator.profile.stream_radius = 1
	generator.world_seed = 42
	root.add_child(world)
	current_scene = world
	if not check(await world.wait_for_play() and await WAIT.generator_idle(self, generator), "The open main world becomes playable"):
		await finish(); return
	var checkpoint: Node = root.get_node("Checkpoint")
	check(checkpoint.PATH.get_file().get_basename().ends_with("_v%d" % checkpoint.VERSION), "The checkpoint file name follows its version (%s)" % checkpoint.PATH)
	var field: WorldField = generator.field
	var site := OPEN_SITES.find(field, func(candidate: Dictionary) -> bool:
		if candidate.kind != "walk_in" or candidate.building.origin.x > -100.0 or candidate.building.origin.z > -100.0: return false
		var definition := POIConfig.definition_for_site(candidate)
		return definition != null and not definition.barrel_decoy, 20)
	if not check(not site.is_empty(), "Seed 42 has a walk-in site at negative X and Z"):
		await finish(); return
	if not await _opening(checkpoint): await finish(); return
	generator = world.get_node("WorldGenerator")
	var data: Dictionary = checkpoint.capture_world(world)
	if not check(not data.is_empty(), "Capture the running world (%s)" % checkpoint.last_error):
		await finish(); return
	var stand := OPEN_SITES.approach(field, site, 10.0)
	var parking := OPEN_SITES.approach(field, site, 30.0)
	data.player.transform = stand.translated(Vector3.UP * 1.2)
	data.vehicles[0].transform = parking.translated(Vector3.UP * 1.8)
	var keys: Array[Vector2i] = generator.layout.window(generator.layout.at(stand.origin, generator.profile), generator.profile)
	for key in generator.layout.covering(site.bounds, generator.profile):
		if key not in keys: keys.append(key)
	data.chunk_keys.assign(keys)
	# generated_keys stays as captured: these tiles are a first visit.
	if not check(await checkpoint.load_snapshot(world, data), "Move to the site through a staged snapshot (%s)" % checkpoint.last_error):
		await finish(); return
	if not await settle(checkpoint): await finish(); return
	generator = world.get_node("WorldGenerator")
	# Fresh loot and the arriving player drop onto their supports first.
	for frame in 2 * Engine.physics_ticks_per_second: await physics_frame
	var loot := site_loot(site)
	check(generator.outdoor_sites.has(site.id) and generator.outdoor_sites[site.id].loaded, "Loading the site tile activates it once")
	if not check(not loot.is_empty(), "The walk-in site %s spawns generated loot" % site.id):
		await finish(); return
	# Take one Item, the way a looted shelf ends up.
	var taken_id: String = loot.keys()[0]
	var taken: Item = loot[taken_id]
	taken.begin_world_transfer()
	taken.free()
	await process_frame
	var remaining := site_loot(site).keys()
	remaining.sort()
	var player := world.get_node("Player") as CharacterBody3D
	var saved_position := player.global_position
	# Streaming may still be finishing tiles around the player's settled pose.
	check(await WAIT.generator_idle(self, world.get_node("WorldGenerator")), "Streaming finishes before F6")
	if not check(checkpoint.save_world(world, SAVE_PATH), "F6 saves at negative coordinates (%s)" % checkpoint.last_error):
		await finish(); return
	var on_disk: Dictionary = checkpoint.read_checkpoint(SAVE_PATH)
	check(not on_disk.is_empty() and on_disk.outdoor_sites.has(site.id), "The saved file records the visited site")
	if not check(await checkpoint.load_world(world, SAVE_PATH), "F9 loads the saved file (%s)" % checkpoint.last_error):
		await finish(); return
	if not await settle(checkpoint): await finish(); return
	generator = world.get_node("WorldGenerator")
	player = world.get_node("Player") as CharacterBody3D
	var restored := site_loot(site).keys()
	restored.sort()
	check(taken_id not in restored, "The taken Item does not come back")
	check(restored == remaining, "The site keeps exactly the loot left behind and does not restock (%d left)" % remaining.size())
	check(player.global_position.distance_to(saved_position) < 0.5 and player.global_position.x < 0.0 and player.global_position.z < 0.0,
		"The player arrives at the saved negative coordinates")
	var rv: Chassis = get_nodes_in_group(Groups.CHASSIS).filter(func(node: Node) -> bool: return world.is_ancestor_of(node))[0]
	check(Vector2(rv.global_position.x, rv.global_position.z).distance_to(Vector2(parking.origin.x, parking.origin.z)) < 3.0, "The RV stays parked at the site")
	check(generator.outdoor_sites[site.id].loaded and generator.layout.at(player.global_position, generator.profile) in generator.active_chunks.map(func(entry: Dictionary) -> Vector2i: return entry.key),
		"The loaded world streams the site tile around the player")
	await _forest(checkpoint)
	await finish()

func _opening(checkpoint: Node) -> bool:
	var player := world.get_node("Player")
	var field: WorldField = world.get_node("WorldGenerator").field
	var home: SitePlan = field.opening.plan
	var rv := world.get_node("NewRv/Chassis") as Chassis
	var clock := world.get_node("WorldClock") as WorldClock
	var run := world.get_node("StartRun") as StartRun
	check(player.recovery.waking_in_printed_body and player.inventory.items.is_empty(), "Wake empty on the print bed")
	check(player.global_position.distance_to(rv.get_node("CraftingStation").global_position) < RelayGrounds.DRIVE, "Wake aboard the RV")
	check(Vector2(rv.global_position.x, rv.global_position.z).distance_to(home.parking) < 1.0 and rv.global_basis.z.dot(home.building.basis.z) > 0.99, "Park facing the station")
	check(run.phase == "preparing" and not clock.running and not clock.weather_running, "Preparation freezes the world")
	check(get_nodes_in_group(Groups.MONSTERS).all(func(actor): return not world.is_ancestor_of(actor)), "No outdoor enemy before ignition")
	var cab := rv.get_node("DispatchSpeaker") as DispatchSpeaker
	check(rv.current_fuel == 0 and not rv.has_working_engine() and not rv.set_engine_running(true), "A dry, broken van")
	var boxed := func(path: String) -> Array: return rv.stored_items.filter(func(item): return item.scene_path == path)
	var lamps: Array = boxed.call("res://props/flashlight.tscn")
	check(rv.stored_items.size() == 9 and boxed.call(GroundAnchor.SCENE).size() == 1 and lamps.size() == 1 and lamps[0].state.flashlight.charge == Flashlight.FULL_CHARGE / 2, "The driver's box")
	check(rv.winch != null and rv.winch.can_operate(), "The van leaves with a winch on its bumper")
	check(boxed.call(FieldTerminal.SCENE).size() == 1 and not rv.get_equipment().any(func(item): return item is FieldTerminal), "The terminal waits in the box, not on a wall")
	check(player.health_bar.feed.order.text == OpeningRun.TERMINAL, "The first order is to take the terminal")
	check(await WAIT.until(self, func(): return cab.speaking() and cab.speaker.stream == OpeningBriefing.CLIP), "The original tape plays")
	var before := clock.capture()
	var weather := clock.weather.capture()
	for frame in Engine.physics_ticks_per_second: await physics_frame
	check(clock.capture() == before and clock.weather.capture() == weather, "Preparation suspends both clocks")
	check(OPEN_SITES.walkable(home, field, player, rv), "The approach has a person-sized route through the obstacles")
	# Seek past the welcome and leave the cab for the last sentence.
	player.global_position = rv.to_global(Vector3(4, 0, 0))
	cab.speaker.seek(OpeningBriefing.ORDER_START)
	check(rv.has_usable_power() and rv.interior_powered.cabin, "Live cab through the last line")
	if not check(await WAIT.until(self, func(): return not cab.powered, 45000), "Recording ends outdoors in a blackout"): return false
	check(rv.energy.battery.condition == 0 and rv.current_power == 0 and not rv.interior_powered.cabin, "The old cell is ruined")
	check(not rv.get_node("TabletScreen/Details/Display").visible, "Management display goes dark")
	var network := world.get_node("DispatchNetwork") as DispatchNetwork
	var cargo := WorldEntities.get_container(world).get_children().filter(func(item):
		return item is Item and item.item_name == network.dispatch.opening_item() and item.global_position.distance_to(
			Vector3(home.door_court.x, home.building.origin.y, home.door_court.y)) < RelayGrounds.COURT)
	if not check(cargo.size() == 1, "Exactly the wanted item by the body"): return false
	cargo[0].pickup(player)
	if not check(player.get_active_item_name() == network.need(home.id).item, "Carry the driver's delivery"): return false
	var doors := get_nodes_in_group("poi_entrances").filter(func(node): return node.get_meta("poi_id", "") == home.id)
	if not check(doors.size() == 1, "The station entrance streams in at the parked RV"): return false
	var floors := await _walk_in(home.id)
	if not check(floors != null, "The opening station is open"): return false
	check(await WAIT.until(self, func(): return player.health_bar.feed.order.text == OpeningRun.PARTS, 5000), "Leaving without the terminal moves on to the parts")
	check(get_nodes_in_group(Groups.MONSTERS).all(func(actor): return not world.is_ancestor_of(actor)), "No enemy waits in the opening station")
	var room := floors.station.room
	var wanted := 2 + OpeningSupplies.cans(rv, RelayOpening.drive_length(field))
	if not check(await WAIT.until(self, func(): return _parts().size() == wanted, 10000), "All supplies on the first floor (%d of %d)" % [_parts().size(), wanted]): return false
	var parts := _parts()
	check(parts.values().all(func(item): return StationFloors.enclosing(item) == floors), "They lie in the station's rooms")
	var kit: Item = parts.values().filter(func(item): return item.scene_file_path.ends_with("engine_repair_kit.tscn"))[0]
	var kit_id := kit.persistent_id
	for name in [ItemNames.BATTERY, ItemNames.GAS_CAN, kit.item_name]:
		var part: Item = parts.values().filter(func(item): return item.item_name == name)[0]
		var id := part.persistent_id
		var state := part.capture_item_state()
		part.pickup(player)
		player.inventory.active_slot = 1
		player.refresh_inventory()
		await PORT.send(self, room, player)
		await physics_frame
		var returned := _parts()
		if not check(returned.has(id) and returned[id].capture_item_state() == state
				and room.shipments.is_empty() and not network.completed(home.id), "The hatch returns the same " + name): return false
		parts = returned
	player.inventory.active_slot = 0
	player.refresh_inventory()
	await PORT.send(self, room, player)
	check(network.completed(home.id) and run.phase == "preparing", "Delivery counts before starting")
	parts[kit_id].pickup(player)
	parts.erase(kit_id)
	await _walk_out(home)
	await _walk_in(home.id)
	var again := _parts()
	check(again.size() == parts.size() and again.has_all(parts.keys()), "Re-entry preserves supplies")
	for item: Item in again.values():
		if item.item_name == ItemNames.BATTERY or item.item_name == ItemNames.GAS_CAN and not _has_can(player):
			item.pickup(player)
			parts.erase(item.persistent_id)
	await _walk_out(home)
	for phase in ["preparing", "started"]:
		# The return marker can be across a tile boundary from the print bed.
		await physics_frame
		await physics_frame
		if not check(await WAIT.generator_idle(self, world.get_node("WorldGenerator")), "Settle at the door"): return false
		if not check(checkpoint.save_world(world, SAVE_PATH), "Save %s (%s)" % [phase, checkpoint.last_error]): return false
		if not check(await checkpoint.load_world(world, SAVE_PATH), "Load %s (%s)" % [phase, checkpoint.last_error]): return false
		if not await settle(checkpoint): return false
		run = world.get_node("StartRun")
		clock = world.get_node("WorldClock")
		rv = world.get_node("NewRv/Chassis")
		check(run.phase == phase and clock.running == (phase == "started") and clock.weather_running == clock.running, "Restore " + phase)
		var changes := []
		run.phase_changed.connect(func(value): changes.append(value))
		if phase == "preparing":
			player = world.get_node("Player")
			network = world.get_node("DispatchNetwork")
			cab = rv.get_node("DispatchSpeaker")
			check(not cab.powered and not cab.speaking(), "F9 does not replay the briefing")
			if not check(await WAIT.until(self, func(): return network.completed(home.id), 10000), "F9 keeps the first delivery"): return false
			if not check(await _walk_in(home.id) != null, "F9 opens the station again"): return false
			var restored := _parts()
			check(restored.size() == parts.size() and restored.has_all(parts.keys()), "F9 preserves remaining fuel")
			check(restored.values().all(func(item): return StationFloors.enclosing(item) != null), "F9 leaves it in the station's rooms")
			await _walk_out(home)
			if not await _repair(rv, player): return false
			if not check(rv.remove_battery_to_player(player), "Disconnect the charged cell before ignition"): return false
			await physics_frame
			await physics_frame
		check(rv.set_engine_running(true), "Start the restored RV")
		if phase == "preparing":
			var code := network.code(field.opening.second_id)
			check(player.health_bar.feed.order.text == "Station %s requires power. Locate the station." % code, "Second station on the HUD")
			for i in 5: await physics_frame
			check(not cab.powered and run.order_pending, "Unpowered start holds the voice order")
			player.inventory.active_slot = player.inventory.items.find_custom(DispatchNetwork.powers)
			player.refresh_inventory()
			if not check(rv.exchange_battery(player), "Reconnect the working cell"): return false
			var spoken := WordBank.caption(WordBank.tokenize("survey station %s . battery required ." % SupervisorVoice.code(code)))
			check(await WAIT.until(self, func(): return cab.caption == spoken, 15000), "Cab orders the same station")
			var seat := rv.get_node("DriverSeat")
			seat.interact_hold(player)
			rv.set_handbrake(false)
			rv.gear = -1
			var start := rv.global_position
			Input.action_press("move_back")
			check(await WAIT.until(self, func(): return rv.global_position.distance_to(start) > 5.0, 10000, true), "Reverse out along the road")
			Input.action_release("move_back")
			rv.set_handbrake(true)
			await WAIT.until(self, func(): return rv.linear_velocity.length() < 0.3, 5000, true)
			seat.exit_seat(true)
			var others := RelayDirectory.stations(field, network.rv_point(), DispatchNetwork.rules().list_radius).filter(
				func(station): return station.id not in [field.opening.id, field.opening.second_id])
			if not check(not others.is_empty(), "A third station near the opening"): return false
			var need := network.demand(others[0].id)
			if need.needs_power(): network.dispatch.quota.offer(need, DispatchNetwork.rules().power_items[0], others[0].point, network.now())
			else:
				for i in need.count: network.dispatch.quota.offer(need, need.item, others[0].point, network.now())
			check(await WAIT.until(self, func(): return player.health_bar.feed.order.is_empty(), 5000)
				and not network.online(field.opening.second_id), "Another station clears the order and leaves the second one dead")
			var display: Node3D = rv.get_node("TabletScreen/Details/Display")
			if not check(rv.remove_battery_to_player(player), "Disconnect the cell after the order"): return false
			check(await WAIT.until(self, func(): return not display.visible, 5000), "The management display still follows the power")
			player.inventory.active_slot = player.inventory.items.find_custom(DispatchNetwork.powers)
			player.refresh_inventory()
			if not check(rv.exchange_battery(player), "Reconnect the cell after the order"): return false
		rv.set_engine_running(false)
		check(rv.set_engine_running(true), "Restart the RV")
		rv.set_engine_running(false)
		check(changes == (["started"] if phase == "preparing" else []), "Only the first ignition emits a transition")
		check(run.phase == "started" and clock.running and clock.weather_running, "Stopping never returns to preparation")
	return true

## Into the hall of a station, once its rooms work.
func _walk_in(id: String) -> StationFloors:
	var open := func() -> Array: return get_nodes_in_group(&"station_floors").filter(func(floors: StationFloors) -> bool:
		return world.is_ancestor_of(floors) and floors.instance_id == id and floors.station != null)
	if not await WAIT.until(self, func() -> bool: return not open.call().is_empty(), 20000): return null
	var floors: StationFloors = open.call()[0]
	var hall := floors.rooms.filter(func(room: PoiRoom) -> bool: return str(room.room_id).begins_with("common_hall"))[0] as PoiRoom
	world.get_node("Player").global_position = hall.to_global(Vector3(0, 0.1, 0))
	for frame in 5: await physics_frame
	return floors if StationFloors.enclosing(world.get_node("Player")) == floors else null

func _walk_out(site: SitePlan) -> void:
	world.get_node("Player").global_position = Vector3(site.door_court.x, site.building.origin.y + 0.8, site.door_court.y)
	for frame in 5: await physics_frame

func _parts() -> Dictionary:
	var items := {}
	for item in WorldEntities.get_container(world).get_children():
		if item is Item and not item.is_queued_for_deletion() and ":opening:" in item.persistent_id:
			items[item.persistent_id] = item
	return items

func _has_can(player: Node) -> bool:
	return player.inventory.items.any(func(item): return item.name == ItemNames.GAS_CAN)

func _repair(rv: Chassis, player: Node) -> bool:
	var events := []
	rv.battery_exchanged.connect(func(_socket, _old, _cell): events.append("battery"))
	rv.engine_repair_committed.connect(func(_engine, _kit): events.append("engine"))
	rv.refuel_committed.connect(func(_port, _can, _empty, _amount): events.append("fuel"))
	for path in ["battery", "engine_repair_kit", "gas_can"]:
		player.inventory.active_slot = player.inventory.items.find_custom(func(item): return item.scene_path == "res://props/%s.tscn" % path)
		if not check(player.inventory.active_slot >= 0, "Collected " + path): return false
		player.refresh_inventory()
		match path:
			"battery":
				rv.get_battery_socket().interact(player)
				check(rv.has_usable_power() and not DispatchNetwork.powers(player.inventory.active_item()), "Exchange leaves a useless battery")
			"engine_repair_kit":
				var hatch := rv.engine_bay.get_node("Hatch")
				hatch.interact(player)
				await WAIT.until(self, func(): return hatch.opened, 5000, true)
				RepairOperation.new().step(player, rv.engine_bay, true, 4.0)
				hatch.interact(player)
				await WAIT.until(self, hatch.stable, 5000, true)
			"gas_can": rv.get_node("FuelPort").interact(player)
	var antenna := rv.get_node("SurveyAntenna") as SurveyAntenna
	var home_id: String = world.get_node("WorldGenerator").field.opening.id
	check(await WAIT.until(self, func(): return antenna.survey.fixes.has(home_id), 15000), "Battery brings back the opening station's position")
	check(await WAIT.until(self, func(): return rv.get_equipment().any(func(item):
		return item is SurveyTablet and item.live and item.record.frame.get("fixes", []).size() == 1), 5000), "Restored dashboard shows the station")
	return check(events == ["battery", "engine", "fuel"] and rv.has_working_engine() and rv.current_fuel == rv.fuel_per_gas_can, "Real service actions commit in order")

func _forest(checkpoint: Node) -> void:
	var generator: Node = world.get_node("WorldGenerator")
	var field: WorldField = generator.field
	var player := world.get_node("Player") as CharacterBody3D
	var trunks: ForestTrunks = null
	var key := Vector2i.ZERO
	for entry: Dictionary in generator.active_chunks:
		var body := entry.node.get_node_or_null("ForestTrunks") as ForestTrunks
		if body != null and body.get_child_count() > 3 and entry.key != generator.layout.at(player.global_position, generator.profile):
			trunks = body
			key = entry.key
			break
	if not check(trunks != null, "A loaded tile next to the player has a forest"): return
	var standing := trunks.get_child_count()
	var shape := trunks.get_child(0) as CollisionShape3D
	var tree_id: String = shape.get_meta("tree_id")
	check(trunks.vehicle_tree_impact(0, Vector3.FORWARD), "A vehicle impact knocks a forest tree down")
	for frame in 3: await physics_frame
	check(generator.destroyed_trees.has(tree_id), "The knocked tree is recorded in the session ledger")
	var shrub_id := TreeImpact.shrub_id(key, 0)
	var sign_id := TreeImpact.roadside_id(Vector3(12.5, 0.0, -40.25))
	generator.destroyed_trees[shrub_id] = true
	generator.destroyed_trees[sign_id] = true
	# Stream away until the tile retires, then come back.
	var home := player.global_position
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.global_position = home + Vector3(generator.profile.chunk_length * 4.0, 0.0, 0.0)
	var loaded := func() -> Array: return generator.active_chunks.map(func(entry: Dictionary) -> Vector2i: return entry.key)
	check(await WAIT.until(self, func() -> bool: return key not in loaded.call(), 60000), "Driving away retires the tile")
	check(await WAIT.generator_idle(self, generator), "Streaming settles away from the forest")
	player.global_position = home
	check(await WAIT.until(self, func() -> bool: return key in loaded.call(), 60000) and await WAIT.generator_idle(self, generator), "Driving back rebuilds the tile")
	player.process_mode = Node.PROCESS_MODE_INHERIT
	var rebuilt: Node = generator.active_chunks.filter(func(entry: Dictionary) -> bool: return entry.key == key)[0].node
	var ids: Array = rebuilt.get_node("ForestTrunks").get_children().map(func(node: Node) -> String: return node.get_meta("tree_id", ""))
	check(tree_id not in ids and ids.size() == standing - 1, "A knocked tree stays down after driving away and back")
	# F6 keeps shrubs and signs but not forest trees.
	var data: Dictionary = checkpoint.capture_world(world)
	if not check(not data.is_empty(), "Capture the forest world (%s)" % checkpoint.last_error): return
	check(not data.destroyed_trees.has(tree_id) and data.destroyed_trees.has(shrub_id) and data.destroyed_trees.has(sign_id),
		"F6 saves shrub and sign destruction but no forest trees")
	# Restore the player on one tree spot, the RV over another and a second
	# vehicle over a third tree far outside the loaded window.
	var spots := _tree_spots(field, generator, key, data.chunk_keys)
	if not check(spots.size() == 3, "Seed 42 has trees for the restore fixture"): return
	data.player.transform = Transform3D(Basis.IDENTITY, spots[0].tree.point + Vector3(0.2, 0.3, 0.0))
	data.vehicles[0].transform = Transform3D(Basis.IDENTITY, spots[1].tree.point + Vector3(0.0, 1.8, 1.0))
	var second: Dictionary = _renamed(data.vehicles[0].duplicate(true))
	second.mounted_items = []
	second.items = []
	second.transform = Transform3D(Basis.IDENTITY, spots[2].tree.point + Vector3(0.0, 1.8, -1.0))
	data.vehicles.append(second)
	if not check(await checkpoint.load_snapshot(world, data), "Restore onto tree spots (%s)" % checkpoint.last_error): return
	if not await settle(checkpoint): return
	generator = world.get_node("WorldGenerator")
	for i in spots.size():
		check(generator.destroyed_trees.has(spots[i].id), "F9 clears the tree under restored body %d" % i)
	check(generator.destroyed_trees.has(shrub_id) and generator.destroyed_trees.has(sign_id), "F9 keeps shrubs and signs destroyed")
	check(not generator.destroyed_trees.has(tree_id) or ForestStands.trunk_overlaps(field.trees(key)[int(tree_id.get_slice(":", 3))], Transform3D(Basis.IDENTITY, spots[0].tree.point), ForestStands.PLAYER_EXTENTS),
		"F9 regrows a knocked tree that no restored body overlaps")
	for entry: Dictionary in generator.active_chunks:
		var body := entry.node.get_node_or_null("ForestTrunks") as ForestTrunks
		if body == null: continue
		for node in body.get_children():
			check(node.get_meta("tree_id", "") not in [spots[0].id, spots[1].id], "No cleared trunk is rebuilt under the player or the RV")

## A copy of saved state whose every item and vehicle ID is new.
static func _renamed(value: Variant) -> Variant:
	if value is Dictionary:
		for field: Variant in value:
			if field == "id" and value[field] is String and not value[field].is_empty(): value[field] += "_parked"
			else: value[field] = _renamed(value[field])
	elif value is Array:
		for i in value.size(): value[i] = _renamed(value[i])
	return value

## Three trees for the restore fixture: two inside the saved window and one
## at least three tiles outside it.
func _tree_spots(field: WorldField, generator: Node, avoid: Vector2i, window: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for cell: Vector2i in window:
		if cell == avoid or result.size() == 2: continue
		var trees := field.trees(cell)
		if trees.is_empty(): continue
		var index := trees.size() / 2
		if not result.is_empty() and trees[index].point.distance_to(result[0].tree.point) < 25.0: continue
		result.append({"id": TreeImpact.forest_id(cell, index), "tree": trees[index]})
	var far: Vector2i = window[0] + Vector2i(6, 0)
	for step in 12:
		var cell := far + Vector2i(step, 0)
		var trees := field.trees(cell)
		if trees.is_empty(): continue
		result.append({"id": TreeImpact.forest_id(cell, 0), "tree": trees[0]})
		break
	return result

## Loose Items inside the site bounds, keyed by scene and position to the
## centimetre. Sites own loot spatially, the same rule WalkInSites saves by.
func site_loot(site: Dictionary) -> Dictionary:
	var result := {}
	for actor in WorldEntities.get_container(world).get_children():
		if not actor is Item or actor.is_queued_for_deletion() or not site.bounds.has_point(actor.global_position): continue
		var at: Vector3 = (actor.global_position * 100.0).round()
		result["%s@%s" % [actor.scene_file_path, at]] = actor
	return result

func settle(checkpoint: Node) -> bool:
	world = current_scene
	return check(await world.wait_for_play() and await WAIT.generator_idle(self, world.get_node("WorldGenerator"))
		and await WAIT.retired_candidates(self, checkpoint), "The loaded world settles")

func finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	if is_instance_valid(world):
		world.queue_free()
		await process_frame
	if failures.is_empty(): print("PASS: open-world F6/F9 at negative coordinates keeps a looted site looted")
	quit(0 if failures.is_empty() else 1)
