extends SceneTree
const Sounds := preload("res://tests/support/monster_sound_probe.gd")
var failures: Array[String] = []
func _init() -> void: _run.call_deferred()
func check(okay: bool, message: String) -> void:
	if not okay: failures.append(message)
func _run() -> void:
	var world := Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	var shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	world.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	var player: CharacterBody3D = load("res://player/player.tscn").instantiate()
	player.position = Vector3(15, 2, 0)
	world.add_child(player)
	player.set_physics_process(false)
	# Use the installed production devices. The old extra workstation floated
	# above the floor, leaving too little roof clearance for a correctly raised can.
	var recycler: Item = rv.get_node("Scrapper")
	var station: CraftingStation = rv.get_node("CraftingStation")
	await physics_frame
	# Fix the loot roll, not the production result: exercise pickup/drop and the real recycler.
	var loot: Item = load("res://props/oil_barrel.tscn").instantiate()
	world.add_child(loot)
	loot.scrap_yields = {ItemNames.METAL_PARTS: Vector2(4, 4), ItemNames.UNREFINED_FUEL: Vector2(10, 10)}
	loot.interact(player)
	await process_frame
	check(player.inventory.items.size() == 1, "Loot enters inventory")
	player.drop_item()
	var dropped: Item
	for child in WorldEntities.get_container(world).get_children():
		if child is Item and child.item_name == "Oil Barrel": dropped = child
	check(dropped != null and player.inventory.items.is_empty(), "Dropped loot retains one world owner")
	var barrel_bounds: AABB = recycler.FEED.geometry_bounds(dropped)
	dropped.global_position = recycler.to_global(Vector3(.12, recycler.FEED.GRIP_HEIGHT - barrel_bounds.position.y - .10, 0))
	var arrival := dropped.global_transform
	recycler.recycle_prop(dropped)
	rv.current_fuel = 0.0
	# Observe actual upper surface displacement through the production pivots.
	# A paired shredder must feed both sides inward, and stop when unpowered.
	rv.current_power = 0.0
	var stopped1: Basis = recycler.roller1.basis
	var stopped2: Basis = recycler.roller2.basis
	var remaining: float = recycler.props_being_crushed[0].timer
	recycler.step_work(.02)
	check(recycler.roller1.basis.is_equal_approx(stopped1) and recycler.roller2.basis.is_equal_approx(stopped2) and is_equal_approx(recycler.props_being_crushed[0].timer, remaining), "Unpowered cutter stacks retain pose and input progress")
	var contact: RefCounted = recycler.props_being_crushed[0].feed.contact_feed
	check(dropped.global_transform.is_equal_approx(arrival) and contact.body_pose.is_equal_approx(Transform3D.IDENTITY), "Large input starts at its actual arrival pose without lifting to the rim")
	rv.current_power = 10.0
	var surface1: Vector3 = recycler.roller1.to_local(recycler.to_global(recycler.roller1.position + Vector3.UP * .19))
	var upper1: Vector3 = recycler.to_local(recycler.roller1.to_global(surface1))
	var surface2: Vector3 = recycler.roller2.to_local(recycler.to_global(recycler.roller2.position + Vector3.UP * .19))
	var upper2: Vector3 = recycler.to_local(recycler.roller2.to_global(surface2))
	rv.step_energy_system(0.0, 0.0, 0.0, .02)
	check((contact.body_pose * contact.pivot).y < contact.pivot.y, "Large input starts moving downward on the first powered step")
	var moved1: Vector3 = recycler.to_local(recycler.roller1.to_global(surface1))
	var moved2: Vector3 = recycler.to_local(recycler.roller2.to_global(surface2))
	check(moved1.x < upper1.x and moved2.x > upper2.x and moved1.y < upper1.y and moved2.y < upper2.y, "Both powered roller surfaces move inward and down toward the cutting nip")
	rv.step_energy_system(0.0, 0.0, 0.0, 1.48)
	check(rv.get_item_count(ItemNames.UNREFINED_FUEL) == 10 and rv.get_item_count(ItemNames.METAL_PARTS) == 4, "Loot becomes usable materials")
	await _exercise_loose_intake(world, recycler)
	await _exercise_recycler_pile(world, rv, recycler)
	_exercise_new_materials(world, rv, recycler)
	_exercise_salvage_yields(world, rv, recycler)
	var sfx := root.get_node("Sfx")
	sfx.stop_all()
	check(station.request_craft("gasoline"), "Recycled materials fund fuel recipe")
	check(Sounds.playing(sfx, preload("res://assets/audio/events/actions/queued.tres")) == 1, "Accepted print engages the latch")
	rv.step_energy_system(0.0, 0.0, 0.0, 2.0)
	var gasoline: Item
	for child in WorldEntities.get_container(world).get_children():
		if child is Item and child.item_name == ItemNames.GAS_CAN: gasoline = child
	check(gasoline != null and station.jobs.is_empty(), "Production creates physical fuel once")
	check(Sounds.playing(sfx, preload("res://assets/audio/events/actions/done.tres")) == 1, "One delivery sound per finished print")
	if gasoline == null:
		push_error("FAIL: Production creates physical fuel once: " + station.last_error)
		quit(1)
		return
	var fuel_before := rv.current_fuel
	var transferable_fuel := minf(rv.fuel_per_gas_can, rv.max_fuel - fuel_before)
	gasoline.interact(player)
	check(Sounds.playing(sfx, preload("res://assets/audio/events/actions/pickup.tres")) == 1, "A successful pickup plays its cue")
	rv.get_node("FuelPort").interact(player)
	check(Sounds.playing(sfx, preload("res://assets/audio/events/actions/fuel.tres")) == 1, "A completed transfer plays at the inlet")
	check(is_equal_approx(rv.current_fuel - fuel_before, transferable_fuel) and player.get_active_item_name() == ItemNames.GAS_CAN_EMPTY, "Refueling transfers fuel and returns empty can")
	rv.get_node("FuelPort").take_damage(60.0)
	RepairOperation.new().step(player, rv.get_node("FuelPort"), true, 2.0)
	check(rv.get_node("FuelPort").current_health == rv.get_node("FuelPort").max_health and rv.get_item_count(ItemNames.METAL_PARTS) == 0, "Remaining scrap repairs installed equipment")
	await _exercise_portable_recipes(rv, station)
	await _exercise_free_resources(rv, station, player)
	rv.current_power = 0.0
	check(rv.set_engine_running(true), "Empty battery can recover through manual ignition")
	var fuel_before_charging := rv.current_fuel
	rv.step_energy_system(0.0, 0.0, 0.0, 5.0)
	check(rv.current_power > 0.0 and rv.current_fuel < fuel_before_charging, "Recycled fuel charges depleted battery")
	await preload("res://tests/support/terminal_checks.gd").run(world, rv, player, check)
	rv.get_node("DriverSeat").interact_hold(player)
	rv.handbrake = false
	rv.allow_test_controls = true
	rv.control_override = {"throttle": 0.3}
	rv._physics_process(1.0 / 60.0)
	check(rv.engine_force < 0.0 and player.seated_in != null, "Repaired and refueled vehicle permits departure")
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: loot, recycle, craft, refuel, repair, recharge and departure cycle")
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)

func _exercise_loose_intake(world: Node3D, recycler: Item) -> void:
	var scrap := preload("res://props/scrap.tscn").instantiate() as Item
	WorldEntities.get_container(world).add_child(scrap)
	var bounds: AABB = recycler.FEED.geometry_bounds(scrap)
	var hopper: Area3D = recycler.get_node("HopperArea")
	var edge: float = recycler.FEED.HALF_OPENING - bounds.end.x + .035
	var lip: float = recycler.FEED.GRIP_HEIGHT
	var start := Vector3(edge, lip + .20 - bounds.position.y, .08)
	scrap.global_transform = recycler.global_transform * Transform3D(Basis.IDENTITY, start)
	scrap.reset_physics_interpolation()
	var overlapped := await preload("res://tests/support/test_wait.gd").until(self, func(): return hopper.overlaps_body(scrap), 1500, true)
	check(overlapped and scrap.processing_owner == null, "A loose item keeps falling after entering the upper hopper sensor")
	var caught := await preload("res://tests/support/test_wait.gd").until(self, func():
		recycler.step_work(0.0)
		return scrap.processing_owner == recycler, 1500, true)
	check(caught, "The rollers claim off-center scrap once it reaches the intake")
	if caught:
		var arrival := recycler.to_local(scrap.global_position)
		check(arrival.y < start.y and arrival.y + bounds.position.y <= lip, "Gravity brings scrap to the roller height before capture")
		var local_pose: Transform3D = recycler.global_transform.affine_inverse() * scrap.global_transform
		var arrival_center := local_pose * bounds.get_center()
		recycler.step_work(1.0 / Engine.physics_ticks_per_second)
		var first_center: Vector3 = recycler.to_local(scrap.to_global(bounds.get_center()))
		var movement := first_center - arrival_center
		check(movement.y < 0.0 and absf(movement.x) < .035 and absf(movement.z) < .01, "The first feed step draws scrap down from its off-center position: " + str(movement))
		recycler._on_service_stopped()
	scrap.queue_free()
	await process_frame

func _exercise_recycler_pile(world: Node3D, rv: Chassis, recycler: Item) -> void:
	var inventory := rv.inventory.duplicate(true)
	var charge := rv.current_power
	var count: int = recycler.queue_capacity + 2
	var tick := 1.0 / Engine.physics_ticks_per_second
	var interval := maxi(1, roundi(.14 / tick))
	var inputs: Array[Item] = []
	var saw_dynamic_queue := false
	var peak_queue := 0
	rv.unlimited_power = true
	for frame in ceili((count * recycler.crush_time + 2.0) / tick):
		if frame % interval == 0 and inputs.size() < count:
			var index := inputs.size()
			var item := preload("res://props/scrap.tscn").instantiate() as Item
			WorldEntities.get_container(world).add_child(item)
			item.scrap_yields = {ItemNames.METAL_PARTS: Vector2.ONE}
			var offset := Vector3(-.18 if index % 2 == 0 else .18, 1.26, -.17 if index % 4 < 2 else .17)
			item.global_position = recycler.to_global(offset)
			inputs.append(item)
		await physics_frame
		recycler.step_work(tick)
		peak_queue = maxi(peak_queue, recycler.props_being_crushed.size())
		for i in range(1, recycler.props_being_crushed.size()):
			var pending: Item = recycler.props_being_crushed[i].prop
			if not pending.freeze and pending.collision_layer != 0 and pending.linear_velocity.length() > .05:
				saw_dynamic_queue = true
		if inputs.size() == count and inputs.all(func(item): return not is_instance_valid(item)): break
	check(saw_dynamic_queue, "Queued scrap keeps falling and colliding while the rollers work")
	check(peak_queue == recycler.queue_capacity, "A burst fills the recycler to its queue limit")
	check(recycler.props_being_crushed.is_empty() and inputs.all(func(item): return not is_instance_valid(item)), "The rollers clear a pile larger than the queue")
	check(rv.get_item_count(ItemNames.METAL_PARTS) == inventory.get(ItemNames.METAL_PARTS, 0) + count, "Each piece in the pile pays out once")
	recycler._on_service_stopped()
	for item in inputs:
		if is_instance_valid(item): item.queue_free()
	rv.unlimited_power = false
	rv.current_power = charge
	rv.inventory = inventory

func _exercise_new_materials(world: Node3D, rv: Chassis, recycler: Item) -> void:
	var before := rv.inventory.duplicate(true)
	var scrap := preload("res://props/scavenge_loot/dented_paint_bucket.tscn").instantiate() as Item
	world.add_child(scrap)
	var yields := scrap.scrap_yields.duplicate()
	check(recycler._finish_recycle(scrap), "Named paint bucket recycles into materials")
	var total := 0
	for material in yields:
		var amount := rv.get_item_count(material) - int(before.get(material, 0))
		check(amount >= yields[material].x and amount <= yields[material].y, "Recycled amount follows the paint bucket's declared yield: " + material)
		total += amount
	var storage := MaterialStorage.new()
	storage.capacity = total - 1
	var new_materials := {}
	for material in yields: new_materials[material] = rv.get_item_count(material)
	check(not storage.deposit(new_materials) and storage.items.is_empty(), "Combined new materials respect the shared limit atomically")
	storage.capacity = total
	check(storage.deposit(new_materials) and storage.used() == total, "Both new materials share storage capacity")
	rv.inventory = before

func _exercise_salvage_yields(world: Node3D, rv: Chassis, recycler: Item) -> void:
	for path in [OilBarrel.PROPANE_TANK_SCENE, ScavengeLoot.CIRCUIT_BOARD_RACK]:
		var original := rv.inventory.duplicate(true)
		var item := (load(path) as PackedScene).instantiate() as Item
		world.add_child(item)
		var yields := item.definition.scrap_yields
		check(recycler._finish_recycle(item), "Salvage is accepted by the production recycler: " + path)
		for material in ItemNames.MATERIALS:
			var interval: Vector2 = yields.get(material, Vector2.ZERO)
			var amount := rv.get_item_count(material) - int(original.get(material, 0))
			check(amount >= interval.x and amount <= interval.y, "%s produces its declared %s range" % [path, material])
		rv.inventory = original

func _exercise_portable_recipes(rv: Chassis, station: CraftingStation) -> void:
	var materials := rv.inventory.duplicate(true)
	var charge := rv.current_power
	for id in ["flashlight", "electronic_compass", "pistol", "pistol_ammo", "field_terminal", "shortwave_radio", "road_flare", "duct_tape", "tire_patch_kit"]:
		var recipe := RecipeCatalog.find(id)
		check(recipe != null, "Portable recipe is registered: " + id)
		if recipe == null: continue
		rv.inventory = recipe.costs.duplicate(true)
		rv.current_power = 10.0
		check(station.request_craft(id), "Portable recipe queues with exact materials: " + id)
		for key in recipe.costs:
			check(rv.get_item_count(key) == 0, "Queue reserves portable recipe materials: " + id)
		station.step_work(recipe.duration)
		var output: Item
		for actor in WorldEntities.get_container(rv).get_children():
			if actor is Item and actor.scene_file_path == recipe.scene_path: output = actor
		check(output != null and station.jobs.is_empty(), "Portable recipe delivers its physical item: " + id)
		check(is_equal_approx(rv.current_power, 10.0 - recipe.power_cost), "Portable recipe charges its full power cost: " + id)
		if output != null:
			var state := output.capture_item_state()
			if id == "flashlight":
				check(state.flashlight.charge == Flashlight.FULL_CHARGE and not state.flashlight.on, "Crafted flashlight is charged and switched off")
			elif id == "pistol":
				check(state.pistol.loaded_rounds == PistolRules.MAGAZINE_CAPACITY, "Crafted pistol has a full magazine")
			elif id == "pistol_ammo":
				check(state.ammo.rounds == PistolRules.BOX_CAPACITY, "Crafted ammunition box contains 24 rounds")
			elif id in ["electronic_compass", "field_terminal"]:
				check(ItemState.valid(recipe.scene_path, state), "Crafted device uses the persistent portable Item contract: " + id)
			elif id == "shortwave_radio":
				check(output is ShortwaveRadio and not output.is_large and not output.enabled and ItemState.valid(recipe.scene_path, state), "The crafted one-hand radio uses the portable Item contract and starts switched off")
			elif id == "road_flare":
				check(output is DisposableLight and not output.is_large and not state.enabled and ItemState.valid(recipe.scene_path, state), "Crafted flare is an unlit, registered one-hand item")
			elif id in ["duct_tape", "tire_patch_kit"]:
				check(not output.is_large and ItemState.valid(recipe.scene_path, state), "Crafted repair supply is a registered one-hand item: " + id)
			output.queue_free()
		await process_frame
		await physics_frame
	rv.inventory = materials
	rv.current_power = charge

func _exercise_free_resources(rv: Chassis, station: CraftingStation, player: Node3D) -> void:
	var materials := rv.inventory.duplicate(true)
	var charge := rv.current_power
	rv.inventory = {}
	rv.unlimited_materials = true
	var inlet: Item = rv.get_node("FuelPort")
	inlet.take_damage(60.0)
	RepairOperation.new().step(player, inlet, true, 2.0)
	check(inlet.current_health == inlet.max_health and rv.inventory.is_empty(), "Unlimited materials repair real equipment without stock")
	rv.unlimited_power = true
	rv.current_power = 0.0
	check(station.craft_rejection_reason("gasoline").is_empty(), "Depleted installed battery and empty stock allow unlimited crafting")
	check(station.request_craft("gasoline"), "Unlimited resources queue the production recipe")
	rv.step_energy_system(0.0, 0.0, 0.0, 2.0)
	var output: Item
	for actor in WorldEntities.get_container(rv).get_children():
		if actor is Item and actor.item_name == ItemNames.GAS_CAN: output = actor
	check(station.jobs.is_empty() and output != null and rv.inventory.is_empty() and rv.current_power == 0.0, "Unlimited crafting still completes real work and output without filling or consuming reserves")
	if output != null: output.queue_free()
	await process_frame
	var socket := rv.get_battery_socket()
	var installed := socket.installed_battery
	socket.installed_battery = null
	check(not station.craft_rejection_reason("gasoline").is_empty() and not station.request_craft("gasoline"), "Unlimited crafting still requires an installed battery")
	socket.installed_battery = installed
	rv.unlimited_materials = false
	rv.unlimited_power = false
	rv.current_power = charge
	rv.inventory = materials
