extends SceneTree
var failures: Array[String] = []
var world: Node3D
var rv: Chassis
var player: CharacterBody3D
func _init() -> void: _run.call_deferred()
func check(value: bool, message: String) -> void:
	if not value: failures.append(message)
func aim(point: Vector3, offset: Vector3) -> void:
	var camera: Camera3D = player.get_node("Camera3D")
	player.global_position = point + offset - Vector3.UP * camera.position.y
	camera.look_at(point)
	player.get_node("Camera3D/InteractRay").target_position = Vector3(0, 0, -3)
	player.get_node("Camera3D/InteractRay").force_raycast_update()
func click(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	player.placement.handle_input(player, event)
func obstacle(point: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "BlockingCrate"
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.25, 0.8, 0.25)
	collision.shape = box
	body.add_child(collision)
	world.add_child(body)
	body.global_position = point
	return body

func _run() -> void:
	world = Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	var shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	world.add_child(shell)
	rv = shell.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	player = load("res://player/player.tscn").instantiate()
	player.position = Vector3(10, 0, 0)
	world.add_child(player)
	player.set_physics_process(false)
	var ray: RayCast3D = player.get_node("Camera3D/InteractRay")
	ray.set_physics_process(false)
	await physics_frame
	await physics_frame
	check(shell.find_children("*", "Label3D", true, false).is_empty(), "RV shell, cockpit and equipment have no model text labels")
	var slots: RVStructureSlots = rv.get_node("StructureSlots")
	var side: RVStructurePanel = rv.get_node("RightMiddle")
	var ladder_wall: RVStructurePanel = rv.get_node("LeftMiddle")
	var rear: RVStructurePanel = rv.get_node("RearDoor")
	await _exercise_free_construction(slots)
	check(rv.get_structures().filter(func(d): return d.structure_kind == "side").size() == 6, "Six independently owned side modules")
	check(side.has_method("toggle_leaf") and not rv.get_node("LeftMiddle").has_method("toggle_leaf"), "Right wall-door-wall and left wall-wall-wall")
	for slot in RVStructureSlots.layout():
		check(slots.occupant(slot.id) != null, "Default socket occupied: " + slot.id)
	check(RVStructureSlots.layout().size() == 11, "Six side, front, rear and three roof slots; floor remains in the chassis")
	var roofs := rv.get_structures().filter(func(part): return part.structure_kind == "roof")
	check(roofs.size() == 3, "Three independently owned roof panels")
	var roof_weight := 0.0
	for index in range(3):
		var roof_panel := slots.occupant("roof_" + str(index))
		check(roof_panel != null and roof_panel.mass == 50.0 and roof_panel.get_placement_bounds().size.is_equal_approx(Vector3(4, 0.2, 4)), "Four metre roof segment weighs 50 kg: " + str(index))
		if roof_panel != null: roof_weight += roof_panel.mass
	check(roof_weight == 150.0, "Segmenting the roof preserves its total 150 kg")
	# Preserve the original chassis load and moment, whose 3000 kg included
	# the deck, while adding installed shell, engine and Item as before.
	var expected_intact_mass := rv.base_mass + rv.get_engine().definition().weight
	var expected_intact_moment := rv.handling_profile.base_center_of_mass * rv.base_mass + rv.engine_bay.position * rv.get_engine().definition().weight
	for part in rv.get_structures():
		expected_intact_mass += part.mass
		expected_intact_moment += part.position * part.mass
	for device in rv.get_equipment():
		expected_intact_mass += device.mass
		expected_intact_moment += device.position * device.mass
	rv.update_load()
	check(is_equal_approx(rv.mass, expected_intact_mass), "Fixed chassis floor preserves the original 3000 kg base vehicle weight")
	check(rv.center_of_mass.is_equal_approx(expected_intact_moment / expected_intact_mass), "Installed items and panels shift the configured chassis center of mass")
	var middle_roof: RVStructurePanel = slots.occupant("roof_1")
	var roof_mass_before := rv.mass
	var roof_moment_before := rv.center_of_mass * rv.mass
	middle_roof.take_damage(999.0)
	await physics_frame
	check(slots.occupant("roof_1") == null and slots.occupant("roof_0") != null and slots.occupant("roof_2") != null, "Destroying the middle roof leaves both neighbouring segments intact")
	check(rv.get_node("CabinLightFront").can_operate() and rv.get_node("CabinLightRear").can_operate(), "An unsupported middle roof breach leaves the other roof lamps mounted")
	rv.update_load()
	check(is_equal_approx(rv.mass, roof_mass_before - 50.0), "One roof breach removes exactly one 50 kg segment")
	check(rv.center_of_mass.is_equal_approx((roof_moment_before - middle_roof.position * 50.0) / rv.mass), "One roof breach updates the centre of mass independently")
	middle_roof.set_health(middle_roof.max_health)
	await physics_frame
	# Real short E opens the aimed leaf.
	aim(side.global_position, Vector3(2.5, 0, 0))
	check(ray.get_collider() == side, "Closed side door is ray reachable")
	ray._step_buttons(side, true, false, 0.016)
	ray._step_buttons(side, false, false, 0.016)
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(side.angles[0] < -1.6, "Short E opens side door outward")
	# Structures expose door use, but never the movable Item lifecycle.
	check(not (side as Node) is Item and not (rear as Node) is Item, "Door frames are independent vehicle structures")
	for device in rv.get_structures():
		check(not device.has_method("start_placement") and not device.has_method("repair_health"), "Structure has no F/H Item entry point: " + device.mount_slot)
		check(not rv.get_equipment().has(device), "Structure is excluded from Item registry: " + device.mount_slot)
	ray._step_buttons(side, false, true, 2.1)
	check(not player.is_placing_equipment(), "Holding F on a door cannot start placement")
	ray._step_buttons(side, false, false, 0.0)
	var previous_health := side.current_health
	var field_repair := RepairOperation.new()
	field_repair.step(player, side, true, 3.0)
	check(side.current_health == previous_health and field_repair.progress == 0.0, "Holding H without tape cannot repair a vehicle structure")
	side.restore_angles([0.0])
	_exercise_field_repairs(side, ray)
	player.position = Vector3(10, 0, 0)
	await physics_frame
	# Both rear leaves remain separate E targets on the fixed frame.
	aim(rear.to_global(Vector3(-0.7, 0, 0)), Vector3(0, 0, 2.1))
	check(rear.aimed_leaf(player) == 0, "Left rear leaf selected by its actual shape")
	check(rear.interact(player) == "Door opening", "Left rear leaf begins opening")
	player.position = Vector3(10, 0, 0)
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(rear.angles[0] < -1.6 and rear.angles[1] == 0.0, "Opening left rear leaf leaves right leaf closed")
	aim(rear.to_global(Vector3(0.7, 0, 0)), Vector3(0, 0, 2.1))
	check(rear.aimed_leaf(player) == 1, "Right rear leaf selected independently")
	rear.interact(player)
	player.position = Vector3(10, 0, 0)
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(rear.angles[1] > 1.6, "Right rear leaf opens outward")
	await _exercise_opening_player_contact(side, false)
	await _exercise_opening_player_contact(side, true)
	# Check the whole swept path, not only its final pose.
	var crate := obstacle(side.to_global(Vector3(0, -0.1, 0.55)))
	await physics_frame
	var result: String = side.toggle_leaf(0)
	check(result.contains("BlockingCrate") and side.targets[0] == 0.0, "Obstacle midway through swing prevents opening")
	crate.free()
	await physics_frame
	side.toggle_leaf(0)
	for frame in ceili(8 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	crate = obstacle(side.to_global(Vector3(0, -0.1, 0.55)))
	await physics_frame
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(absf(side.angles[0]) < 1.6 and side.blocked_message.contains("BlockingCrate"), "New obstacle during animation stops the moving leaf")
	crate.free()
	# A person entering the closing path stops the leaf; the next E can reopen it.
	side.restore_angles([-deg_to_rad(100.0)])
	side.toggle_leaf(0)
	for frame in ceili(8 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	player.global_position = side.to_global(Vector3(0, -1.0, 0.55))
	await physics_frame
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(absf(side.angles[0]) > 0.2 and side.blocked_message.contains("character"), "Closing leaf stops for a character entering the sweep")
	check(side.toggle_leaf(0) == "Door opening", "A blocked closing leaf can reverse safely")
	player.position = Vector3(10, 0, 0)
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	# A closed door rejects equipment attachment to its moving leaf, but permits fixed jamb contact.
	side.restore_angles([0.0])
	var item: Item = rv.get_node("ItemBox")
	check(PlacementRules.rejection_reason(item, side, Transform3D.IDENTITY, side.to_global(Vector3(0, 0, 0.05))).contains("Moving door leaves"), "Cannot mount equipment on moving door leaf")
	check(side.allows_mount_at(side.to_global(Vector3(1.5, 0, 0.1))), "Fixed side jamb remains an attachment surface")
	# A destroyed slot keeps its state node while only its dependents drop.
	var support_panel: RVStructurePanel = slots.occupant("right_0")
	var neighbour: RVStructurePanel = slots.occupant("right_2")
	var mounted: Item = load("res://equipment/tablet_screen.tscn").instantiate()
	world.add_child(mounted)
	mounted.confirm_placement(support_panel.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.3)), rv, support_panel)
	check(PlacementRules.valid_target(mounted, support_panel), "Live wall can support general Item")
	check(not mounted.is_in_group(Groups.MONSTER_DAMAGEABLE), "Tablet is excluded from monster attack discovery")
	var tablet_health := mounted.current_health
	mounted.take_damage(100000.0)
	check(mounted.current_health == tablet_health and not mounted.is_destroyed, "Tablet ignores all damage")
	var tablet_layer := mounted.collision_layer
	check(not mounted.damage_from_giant_smash(tablet_health), "A lethal giant smash leaves the tablet blocking the hand")
	check(mounted.current_health == tablet_health and mounted.collision_layer == tablet_layer and mounted.get_connected_rv() == rv,
		"A smashed tablet retains its collision and RV management connection")
	var indirect := Item.new()
	indirect.equipment_name = "Indirect dependent"
	world.add_child(indirect)
	indirect.confirm_placement(mounted.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), rv, mounted)
	check(support_panel.dependent_names().has(indirect.equipment_name), "Structure reports indirect supported Item")
	rv.linear_velocity = Vector3(2.0, 0.0, 0.0)
	rv.angular_velocity = Vector3(0.0, 0.4, 0.0)
	var expected_velocity := ClimbMath.point_velocity(rv, mounted.global_position)
	var released_velocities: Array[Vector3] = []
	mounted.availability_changed.connect(func():
		if mounted.get_connected_rv() == null: released_velocities.append(mounted.linear_velocity))
	var neighbour_health := neighbour.current_health
	var tablet: Item = rv.get_node("TabletScreen")
	check(tablet.mount_support == support_panel, "Preinstalled tablet hangs on the right front wall")
	support_panel.take_damage(100000.0)
	await physics_frame
	await physics_frame
	check(tablet.get_connected_rv() == null and not tablet.freeze, "Destroyed wall drops the preinstalled tablet")
	check(mounted.get_connected_rv() == null and not mounted.freeze, "Destroyed wall drops its mounted tablet")
	check(indirect.get_connected_rv() == null and not indirect.freeze, "Wall removal cascades through indirect Item support")
	check(not released_velocities.is_empty() and released_velocities[0].is_equal_approx(expected_velocity), "Dropped device inherits the vehicle point velocity")
	rv.linear_velocity = Vector3.ZERO
	rv.angular_velocity = Vector3.ZERO
	check(slots.panel("right_0") == support_panel and slots.occupant("right_0") == null, "Broken wall retains a persistent empty slot")
	check(support_panel.is_destroyed and not support_panel.visible and support_panel.collision_layer == 0, "Broken structure removes visuals and collision")
	check(not support_panel.is_in_group(Groups.MONSTER_DAMAGEABLE), "Broken structure is no longer monster attackable")
	check(not PlacementRules.valid_target(mounted, support_panel), "Destroyed wall cannot support placement")
	check(neighbour.current_health == neighbour_health and neighbour.get_connected_rv() == rv, "Neighbour damage and support are independent")
	check(CombatTargeting.build_target(support_panel, "Item").is_empty(), "Stale destroyed state node never becomes a combat target")
	var remembered := RVSupport.new()
	remembered.surface = support_panel
	remembered.rv = rv
	check(not remembered.follow(player, 1.0 / 60.0), "Remembered destroyed surface cannot carry an actor")
	var ramp: RearRamp = rv.get_node("RearRamp")
	for rate in [30, 60, 120]:
		ramp.restore_state({"deployed": false})
		ramp.requested_deployed = true
		ramp.moving = true
		var ticks := ceili(ramp.travel_seconds * rate)
		for step in ticks - 1: ramp._physics_process(1.0 / rate)
		check(ramp.moving and ramp.blocks_driving(), "Ramp remains in motion before travel time at %d Hz" % rate)
		ramp._physics_process(1.0 / rate)
		check(ramp.stable() and ramp.deployed, "Ramp deploys in its configured travel time at %d Hz" % rate)
	ramp.restore_state({"deployed": false})
	var ramp_control := ramp.get_node("Control")
	var ramp_lamp: StandardMaterial3D = ramp_control.get_node("Visuals/Lamp").material_override
	ramp_control.sync_state(true, true, false)
	check(ramp_lamp.albedo_color.is_equal_approx(Color("ffc15a")) and ramp_control.get_node("Visuals/Rocker").rotation.x < 0.0, "Moving ramp retains its amber lamp and extending rocker without text")
	ramp_control.sync_state(false, false, true)
	check(ramp_lamp.albedo_color.is_equal_approx(Color("8fe3ad")) and is_zero_approx(ramp_control.get_node("Visuals/Rocker").rotation.x), "Deployed ramp retains its green lamp and neutral rocker without text")
	ramp_control.sync_state(false, false, false)
	rear.restore_angles([0.0, 0.0])
	rv.set_handbrake(false)
	rv.linear_velocity = Vector3.FORWARD * 2.0
	check(ramp.interact(player).contains("Stop the vehicle") and not rv.handbrake, "A moving RV refuses the ramp and keeps its brake off")
	rv.linear_velocity = Vector3.ZERO
	check(ramp.interact(player).contains("No stable ground") and not ramp.moving, "Ramp interaction refuses unsupported ground")
	var ground := obstacle(ramp.to_global(Vector3(0.0, -0.9, 3.6)))
	await physics_frame
	await physics_frame
	check(ramp.interact(player).begins_with("Ramp deploying") and ramp.moving, "Ramp deploys on stable ground with the rear doors closed")
	check(rv.handbrake, "Deploying the ramp sets the parking brake itself")
	ramp.restore_state({"deployed": false})
	ground.queue_free()
	rear.take_damage(100000.0)
	var deck: CollisionShape3D = rv.get_node("DeckCollision")
	check(not rv.has_node("Floor") and RVStructureSlots.slot_info("floor").is_empty() and not rv.get_structures().any(func(part): return part.structure_kind == "floor"), "Fixed floor has no damageable structure state or construction slot")
	check(deck.get_parent() == rv and not deck.disabled and deck.position.is_equal_approx(Vector3(0, .4, 0)) and deck.shape is BoxShape3D and deck.shape.size.is_equal_approx(Vector3(4, .2, 12)), "Original continuous deck collision belongs directly to the chassis")
	check(rv.get_node("Deck").visible, "Original fixed deck remains visible after side and rear breaches")
	var through_floor := PhysicsRayQueryParameters3D.create(rv.to_global(Vector3(0, 1.0, 2.6)), rv.to_global(Vector3(0, -0.4, 2.6)), 1)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(through_floor)
	check(hit.get("collider") == rv, "Deck ray hits the chassis rather than a separate structure body")
	for node_name in ["DriverSeat", "ItemBox", "CraftingStation", "Scrapper", "Bunk", "Winch"]:
		var preset: Item = rv.get_node(node_name)
		check(preset.get_connected_rv() == rv and preset.freeze and preset.mount_support == rv, "Shell breaches retain stock equipment on fixed chassis support: " + node_name)
	var roof_ladder: Item = rv.get_node("RoofLadder")
	check(roof_ladder.get_connected_rv() == rv and roof_ladder.freeze and roof_ladder.mount_support == ladder_wall, "Shell breaches retain the separately wall-mounted roof ladder")
	rv.update_load()
	var mass_before_chassis_damage := rv.mass
	var moment_before_chassis_damage := rv.center_of_mass * rv.mass
	rv.take_damage(1.0)
	await physics_frame
	rv.update_load()
	hit = world.get_world_3d().direct_space_state.intersect_ray(through_floor)
	check(hit.get("collider") == rv and not deck.disabled and rv.get_node("Deck").visible, "Chassis damage does not destroy or remove the fixed floor")
	check(is_equal_approx(rv.mass, mass_before_chassis_damage) and (rv.center_of_mass * rv.mass).is_equal_approx(moment_before_chassis_damage), "Damage keeps fixed deck weight and centre of mass unchanged")
	await _exercise_interior_mirror(slots)
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: independent fixed structures, door obstruction, tablet immunity, support drop, persistent chassis floor and cabin mirror")
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)

func _exercise_opening_player_contact(door: RVDoor, player_in_sweep_at_start: bool) -> void:
	door.restore_angles([0.0])
	var clear_position := player.global_position
	var sweep_position := door.to_global(Vector3(0, -1.0, 0.55))
	if player_in_sweep_at_start:
		player.global_position = sweep_position
		await physics_frame
	check(door.toggle_leaf(0) == "Door opening", "Opening can begin with a player farther along the sweep")
	if not player_in_sweep_at_start:
		for frame in ceili(4 * Engine.physics_ticks_per_second / 60.0): await physics_frame
		player.global_position = sweep_position
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(door.angles[0] < 0.0 and door.angles[0] > -1.6 and door.targets[0] < -1.6,
		"An opening leaf waits at player contact with its opening target still set")
	player.global_position = clear_position
	for frame in ceili(75 * Engine.physics_ticks_per_second / 60.0): await physics_frame
	check(door.angles[0] < -1.6, "An opening leaf finishes without pressing E again when the player clears it")
	door.restore_angles([0.0])
	await physics_frame

## The digital cabin mirror hangs from the front wall, faces the driver, views rearward,
## never sees the complete player model and renders only while driven or looked at.
func _exercise_field_repairs(panel: RVStructurePanel, ray: RayCast3D) -> void:
	var repair: RepairOperation = ray.repair
	var sfx := root.get_node("Sfx")
	var sounds := preload("res://tests/support/monster_sound_probe.gd")
	sfx.stop_all()
	var starting_hp := panel.max_health - RepairOperation.TAPE_HP - 10.0
	var original_materials := rv.get_all_items()
	var original_power := rv.current_power
	var original_player_health: float = player.current_player_health
	check(rv.set_engine_running(true), "Fixture can idle for field repair")
	rv.current_power = 0.0
	rv.inventory = {}
	panel.set_health(starting_hp)
	player.add_item("Duct Tape", false, RepairOperation.DUCT_TAPE)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS / 2.0)
	player.take_damage(1.0)
	check(repair.progress == 0.0 and player.inventory.items.size() == 1, "Real damage interrupts the active tape hold without using the tape")
	check(sounds.playing(sfx, RepairOperation.TAPE_SOUND) == 0 and repair._tools == null, "Interrupted tape use makes no repair sound")
	player.damage_cooldown = 0.0
	player.current_player_health = original_player_health
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS / 2.0)
	repair.step(player, null, true, 0.0)
	check(panel.current_health == starting_hp and repair.progress == 0.0, "Looking away cancels panel repair")
	rv.linear_velocity = Vector3.RIGHT * (RepairOperation.STOP_SPEED + 0.1)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS)
	check(panel.current_health == starting_hp and repair.progress == 0.0, "Tape cannot be used while the RV moves")
	rv.linear_velocity = Vector3.ZERO
	player.add_item("Duct Tape", false, RepairOperation.DUCT_TAPE)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS / 2.0)
	player._set_active_slot(1)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS / 2.0)
	check(panel.current_health == starting_hp and player.inventory.items.size() == 2, "Switching tape rolls requires a fresh hold")
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS / 2.0)
	check(panel.current_health == starting_hp + RepairOperation.TAPE_HP and player.inventory.items.size() == 1, "One tape roll adds only its repair amount while the engine idles")
	check(sounds.playing(sfx, RepairOperation.TAPE_SOUND) == 1, "Consuming tape tears a strip at the panel")
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS)
	check(player.inventory.items.size() == 1, "A continuous field-repair hold spends at most one item")
	repair.step(player, panel, false, 0.0)
	panel.set_health(0.0)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS)
	check(panel.is_destroyed and player.inventory.items.size() == 1, "Tape cannot recreate a destroyed panel")
	panel.set_health(panel.max_health)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS)
	check(player.inventory.items.size() == 1, "A full panel does not consume a roll")
	panel.set_health(panel.max_health - RepairOperation.TAPE_HP / 2.0)
	repair.step(player, panel, true, RepairOperation.TAPE_SECONDS)
	check(panel.current_health == panel.max_health and player.inventory.items.is_empty(), "Tape clamps repair to the panel's maximum HP")
	repair.step(player, panel, false, 0.0)

	var socket := rv.get_node("WheelSocket0") as WheelHitbox
	sfx.stop_all()
	var tire := rv.installed_wheels[0] as VehicleWheel3D
	var inflated_radius := tire.wheel_radius
	check(rv.puncture_wheel(0) and tire.wheel_radius < inflated_radius, "Mounted tire starts flat")
	player.add_item("Tire Patch Kit", false, RepairOperation.TIRE_PATCH_KIT)
	repair.step(player, socket, true, RepairOperation.PATCH_SECONDS / 2.0)
	rv.remove_wheel(0)
	rv._create_wheel_at(0)
	repair.step(player, socket, true, RepairOperation.PATCH_SECONDS / 2.0)
	check(rv.wheel_health[0] == 0.0 and player.inventory.items.size() == 1, "Replacing a wheel in the same socket resets patch progress")
	repair.step(player, socket, true, RepairOperation.PATCH_SECONDS / 2.0)
	tire = rv.installed_wheels[0] as VehicleWheel3D
	check(rv.wheel_health[0] == 100.0 and is_equal_approx(tire.wheel_radius, inflated_radius) and player.inventory.items.is_empty(), "Patch restores full mounted tire health and inflated radius while the engine idles")
	check(sounds.playing(sfx, RepairOperation.PATCH_SOUND) == 1 and sounds.playing(sfx, RepairOperation.REPAIR_SOUND) == 0,
		"A patched tire hisses without a wrench cue")
	repair.step(player, socket, false, 0.0)

	var loose := (load(Chassis.WHEEL_PROP_SCENE) as PackedScene).instantiate() as Item
	loose.position = Vector3(14, 0.5, 0)
	loose.condition = 0.0
	world.add_child(loose)
	player.add_item("Tire Patch Kit", false, RepairOperation.TIRE_PATCH_KIT)
	loose.linear_velocity = Vector3.RIGHT * (RepairOperation.STOP_SPEED + 0.1)
	repair.step(player, loose, true, RepairOperation.PATCH_SECONDS)
	check(loose.condition == 0.0 and player.inventory.items.size() == 1, "A rolling loose tire must stop before patching")
	loose.linear_velocity = Vector3.ZERO
	repair.step(player, loose, true, RepairOperation.PATCH_SECONDS)
	var loose_shape := loose.get_node("CollisionShape3D").shape as CylinderShape3D
	check(loose.condition == 100.0 and is_equal_approx(loose_shape.radius, Chassis.WHEEL_RADIUS) and player.inventory.items.is_empty(), "Patch inflates a loose wheel and updates its actual collision")
	repair.step(player, loose, false, 0.0)
	loose.queue_free()
	check(rv.get_all_items().is_empty() and rv.current_power == 0.0, "Field repairs work with no vehicle materials or power")

	rv.set_engine_running(false)
	rv.inventory = RepairOperation.COST.duplicate()
	rv.wheel_health[0] = 10.0
	repair.step(player, socket, true, RepairOperation.DURATION * .5)
	check(repair._tools.playing and repair._tools.global_position.is_equal_approx(socket.global_position),
		"Ordinary repair sounds at the damaged wheel")
	repair.step(player, socket, false, 0.0)
	check(not repair._tools.playing, "Releasing repair stops the tools")
	repair.step(player, socket, true, RepairOperation.DURATION * .5)
	repair.step(player, socket, true, RepairOperation.DURATION * .5)
	check(not repair._tools.playing and sounds.playing(sfx, RepairOperation.REPAIR_SOUND) == 1,
		"Completing ordinary repair replaces the work loop with one fastener cue")
	check(rv.wheel_health[0] == 70.0 and rv.get_item_count(ItemNames.METAL_PARTS) == 0, "Ordinary wheel repair still spends metal and adds 60 HP")
	repair.cancel()
	rv.wheel_health[0] = 100.0
	rv._update_wheel_condition(0)
	rv.inventory = original_materials
	rv.current_power = original_power

func _exercise_interior_mirror(slots: RVStructureSlots) -> void:
	var mirrors: Node3D = rv.get_node("Mirrors")
	var mirror: Dictionary = mirrors.mirror_for("front")
	check(not mirror.is_empty() and mirrors.mirrors.size() == 3, "Two side mirrors plus one cabin mirror")
	if mirror.is_empty(): return
	var camera: Camera3D = mirror.camera
	var viewport: SubViewport = mirror.viewport
	var face: MeshInstance3D = mirror.face
	check(camera.cull_mask & (PlayerModelVisual.FULL_BODY_LAYER | PlayerModelVisual.LOCAL_VIEW_LAYER | mirrors.MIRROR_LAYER) == 0, "Cabin mirror never renders the driver's own model or any mirror")
	check(viewport.size == mirrors.interior_resolution and viewport.size.x > viewport.size.y, "Cabin mirror uses its own wide render target")
	var seat: Node3D = rv.get_node("DriverSeat")
	var seat_camera: Camera3D = seat.seat_camera
	seat_camera.rotation = seat.REST_CAMERA_ROTATION
	var eye := seat_camera.global_position
	var normal := face.global_basis.z.normalized()
	check(normal.dot((eye - face.global_position).normalized()) > 0.95 and seat_camera.is_position_in_frustum(face.global_position), "Cabin mirror faces the seated driver and sits in the rest view")
	var lens: Transform3D = mirror.lens
	var rear_doors: Vector3 = RVStructureSlots.slot_info("rear").pose.origin
	var rear_half_depth: float = RVStructureSlots.slot_info("rear").size.z * 0.5
	check(lens.origin.z > rear_doors.z + rear_half_depth and lens.basis.z.dot(Vector3.BACK) < -0.95, "Digital cabin mirror looks rearward from outside the rear doors, past the cabin")
	var rig: Node3D = mirror.rig
	var view: Camera3D = player.get_node("Camera3D")
	var player_position := player.global_position
	view.current = true
	aim(face.global_position, normal)
	view.look_at(view.global_position + normal)
	await process_frame
	await process_frame
	check(rig.visible and viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Mounted cabin mirror stays idle while nobody drives or sees it")
	aim(face.global_position, normal)
	await process_frame
	await process_frame
	check(not rv.is_player_driving and mirror.live and viewport.render_target_update_mode == SubViewport.UPDATE_ONCE, "A mirror shows its view to a player who has not driven yet")
	aim(face.global_position, normal * (mirrors.view_range + 1.0))
	await process_frame
	await process_frame
	check(not mirror.live and viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "A mirror out of range stops rendering")
	aim(face.global_position, -normal)
	await process_frame
	await process_frame
	check(not mirror.live, "A mirror seen from behind does not render")
	player.global_position = player_position
	seat_camera.current = true
	rv.set_driving_state(true, player)
	var scheduled := false
	for i in range(Engine.physics_ticks_per_second):
		await process_frame
		scheduled = scheduled or viewport.render_target_update_mode == SubViewport.UPDATE_ONCE
	check(scheduled and camera.global_transform.is_equal_approx(rv.global_transform * lens), "Driving schedules cabin mirror renders from its RV-relative lens")
	var front: RVStructurePanel = slots.occupant("front")
	front.take_damage(1e9)
	await process_frame
	await process_frame
	check(not rig.visible and viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Destroying the front wall removes the cabin mirror and stops its renders")
	rv.set_driving_state(false)

func _exercise_free_construction(slots: RVStructureSlots) -> void:
	var materials := rv.inventory.duplicate(true)
	var charge := rv.current_power
	rv.inventory = {}
	rv.unlimited_materials = true
	var tablet: Item = rv.get_node("TabletScreen")
	tablet.interact_hold(player)
	var construction: RVStructureConstruction = slots.construction
	var sfx := root.get_node("Sfx")
	var sounds := preload("res://tests/support/monster_sound_probe.gd")
	var finished := preload("res://assets/audio/events/rv/repair_done.tres")
	sfx.stop_all()
	var panel := slots.panel("left_2")
	panel.take_damage(60.0)
	var health: float = panel.current_health
	check(construction.begin(tablet, "left_2", "repair").is_empty(), "Unlimited materials permit structure repair with empty stock")
	construction._physics_process(0.25)
	check(construction.is_building() and panel.current_health == health, "Unlimited construction retains its work duration")
	check(construction._tools.playing and construction._tools.global_position.is_equal_approx(panel.global_position),
		"Work sounds at the actual panel")
	rv.unlimited_materials = false
	construction._physics_process(2.0)
	check(not construction.is_building() and panel.current_health == health and rv.inventory.is_empty(), "Turning off free materials rechecks payment at structure completion")
	check(not construction._tools.playing and sounds.playing(sfx, finished) == 0, "A failed job stops without a completion cue")
	rv.unlimited_materials = true
	check(construction.begin(tablet, "left_2", "repair").is_empty(), "Free structure repair can restart after cancellation")
	construction._physics_process(2.0)
	check(not construction.is_building() and panel.current_health == panel.max_health and rv.inventory.is_empty(), "Free structure repair completes without changing reserves")
	check(not construction._tools.playing and sounds.playing(sfx, finished) == 1, "A committed job seats the panel once")
	panel.take_damage(999.0)
	check(construction.begin(tablet, "left_2", "rebuild").is_empty(), "Free materials allow rebuilding a destroyed structure")
	construction._physics_process(6.0)
	var rebuilt := slots.occupant("left_2")
	check(rebuilt != null and rebuilt.current_health == rebuilt.max_health and rv.inventory.is_empty(), "Free rebuild installs a real panel without a material refund")
	tablet._close_ui()
	rv.unlimited_materials = false
	rv.current_power = charge
	rv.inventory = materials
	await physics_frame
