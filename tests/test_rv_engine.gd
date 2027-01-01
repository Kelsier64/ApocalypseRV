extends SceneTree
const InstrumentCluster := preload("res://rv/instrument_cluster.gd")
var failures: Array[String] = []
func _init() -> void: _run.call_deferred()
func check(ok: bool, note: String) -> void:
	if not ok: failures.append(note)
func add_engine(player: Node, model: String, hp: float) -> EngineState:
	var engine := EngineState.new({"model": model, "health": hp})
	var item := engine.item()
	check(player.add_item(item.name, true, item.scene_path, item.state), "Engine enters inventory")
	return engine
func level(rv: Node, id: String) -> int:
	for row in VehicleStatus.read(rv):
		if row.id == id: return row.level
	return -1

func check_engine_rpm(rv: Chassis) -> void:
	var fuel_before := rv.current_fuel
	var power_before := rv.current_power
	var previous_gear := rv.gear
	var previous_handbrake := rv.handbrake
	check(rv.engine_rpm() == 0.0, "Stopped engine reads zero RPM")
	check(rv.set_engine_running(true) and rv.engine_rpm() == Chassis.ENGINE_IDLE_RPM, "Running engine idles with the pedal released")
	rv.allow_test_controls = true
	rv.set_gear(0)
	rv.set_handbrake(false)
	rv.control_override = {"throttle": 1.0}
	rv._physics_process(rv.throttle_apply_seconds)
	check(is_equal_approx(rv.engine_rpm(), Chassis.ENGINE_MAX_RPM) and rv.engine_force == 0.0, "Neutral revs without driving the wheels")
	rv.control_override.clear()
	rv._physics_process(rv.throttle_release_seconds)
	rv.set_handbrake(true)
	rv.set_gear(1)
	rv.control_override = {"throttle": 1.0}
	rv._physics_process(rv.throttle_apply_seconds)
	check(is_equal_approx(rv.engine_rpm(), Chassis.ENGINE_MAX_RPM) and rv.engine_force == 0.0, "Parking brake allows free revs in gear without driving the wheels")
	rv.control_override.clear()
	rv._physics_process(rv.throttle_release_seconds)
	rv.set_handbrake(false)
	rv.linear_velocity = -rv.global_basis.z * 5.0
	for i in [2, 3]: rv.drivetrain.spin[i] = 5.0 / rv.WHEEL_RADIUS
	var first_gear_rpm := rv.engine_rpm()
	rv.set_gear(2)
	check(first_gear_rpm > rv.engine_rpm() and rv.engine_rpm() > Chassis.ENGINE_IDLE_RPM, "Upshifting at the same road speed lowers RPM")
	rv.linear_velocity = Vector3.ZERO
	rv.drivetrain.spin.fill(0.0)
	check(rv.engine_rpm() == Chassis.ENGINE_IDLE_RPM, "Running engine idles at rest in gear")
	rv.set_gear(-1)
	rv.linear_velocity = rv.global_basis.z * 5.0
	for i in [2, 3]: rv.drivetrain.spin[i] = -5.0 / rv.WHEEL_RADIUS
	check(is_equal_approx(rv.engine_rpm(), first_gear_rpm), "Reverse raises RPM as the RV backs up")
	rv.current_fuel = 0.0
	check(rv.engine_rpm() == 0.0, "Empty tank reads zero RPM")
	rv.current_fuel = fuel_before
	var engine := rv.get_engine()
	var health_before := engine.health
	engine.health = 0.0
	check(rv.engine_rpm() == 0.0, "Broken engine reads zero RPM")
	engine.health = health_before
	rv.set_engine_running(false)
	check(rv.engine_rpm() == 0.0, "Moving RV reads zero RPM after engine shutdown")
	rv.linear_velocity = Vector3.ZERO
	rv.drivetrain.spin.fill(0.0)
	rv.set_gear(previous_gear)
	rv.set_handbrake(previous_handbrake)
	rv.allow_test_controls = false
	rv.current_fuel = fuel_before
	rv.current_power = power_before

## Index of the one gear position that outshines the others, or -1 when none does.
func lit_gear(cluster: InstrumentCluster) -> int:
	var energies: Array[float] = []
	for material in cluster.gear_lamps:
		energies.append(material.emission_energy_multiplier)
	var brightest: float = energies.max()
	if brightest <= 0.0 or energies.count(brightest) != 1:
		return -1
	return energies.find(brightest)

## Long enough for the damped needles to reach their targets.
func settle_instruments(cluster: InstrumentCluster, rv: Chassis) -> void:
	cluster.update_instruments(rv, 10.0)

func check_unpowered_instruments(cluster: InstrumentCluster, reason: String) -> void:
	check(lit_gear(cluster) == -1, reason + " extinguishes the gear quadrant")
	check(is_equal_approx(cluster.battery_needle.rotation.z, InstrumentCluster.level_rotation(0.0)), reason + " drops the charge gauge to empty")
	check(cluster.charge_material.emission_energy_multiplier == 0.0, reason + " extinguishes the charging indicator")
	for id in VehicleStatus.IDS:
		check(cluster.warning_lamps[id].emission_energy_multiplier == 0.0, reason + " extinguishes the " + id + " lamp")

func check_instrument_cluster(rv: Chassis, world: Node3D) -> void:
	var cluster := rv.get_node("DriverSeat/CockpitVisual/InstrumentCluster") as InstrumentCluster
	var power_before := rv.current_power
	var fuel_before := rv.current_fuel
	var gear_before := rv.gear
	var charging_before := rv.energy.charging
	var generation_before := rv.energy.generated_rate
	var socket := rv.get_battery_socket()
	var battery := socket.installed_battery
	var low_charge := 0.12
	rv.current_power = rv.max_power * low_charge
	rv.current_fuel = 0.0
	rv.energy.charging = true
	rv.energy.generated_rate = 0.0
	settle_instruments(cluster, rv)
	check(is_equal_approx(cluster.battery_needle.rotation.z, InstrumentCluster.level_rotation(low_charge)), "Charge gauge needle follows the battery level")
	check(is_equal_approx(cluster.fuel_needle.rotation.z, InstrumentCluster.level_rotation(0.0)), "Empty fuel puts the needle at E")
	check(cluster.charge_material.emission_energy_multiplier == 0.0, "Charging flag alone does not light the charging indicator")
	check(is_equal_approx(cluster.rpm_needle.rotation.z, InstrumentCluster.dial_rotation(rv.engine_rpm() / InstrumentCluster.RPM_FULL_SCALE)), "Tachometer needle follows engine RPM")
	for row in VehicleStatus.read(rv):
		var lamp: StandardMaterial3D = cluster.warning_lamps[row.id]
		check((lamp.emission_energy_multiplier > 0.0) == (row.level > 0), "Cluster warning follows vehicle status for " + row.id)
		if row.level > 0:
			check(lamp.emission.is_equal_approx(InstrumentCluster.lamp_color(row.level)), "Cluster warning color follows severity for " + row.id)
	rv.energy.charging = false
	rv.energy.generated_rate = 1.0
	rv.current_power = rv.max_power
	rv.current_fuel = rv.max_fuel
	for selected_gear in [-1, 0, 1, 4]:
		rv.set_gear(selected_gear)
		settle_instruments(cluster, rv)
		var glyph := "R" if selected_gear < 0 else ("N" if selected_gear == 0 else str(selected_gear))
		check(lit_gear(cluster) == InstrumentCluster.GEAR_GLYPHS.find(glyph), "Gear quadrant lights the position for %d" % selected_gear)
	check(is_equal_approx(cluster.battery_needle.rotation.z, InstrumentCluster.level_rotation(1.0)), "Full charge puts the charge needle at F")
	check(is_equal_approx(cluster.fuel_needle.rotation.z, InstrumentCluster.level_rotation(1.0)), "Full fuel puts the needle at F")
	check(cluster.charge_material.emission_energy_multiplier > 0.0, "Positive generation lights the charging indicator")
	var second_shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	second_shell.position.x = -20.0
	world.add_child(second_shell)
	var second_rv: Chassis = second_shell.get_node("Chassis")
	var second_cluster := second_rv.get_node("DriverSeat/CockpitVisual/InstrumentCluster") as InstrumentCluster
	second_rv.set_gear(0)
	second_rv.current_power = 0.0
	settle_instruments(second_cluster, second_rv)
	check(lit_gear(second_cluster) == -1 and lit_gear(cluster) == InstrumentCluster.GEAR_GLYPHS.find("4"), "Two RVs keep independent gear quadrant materials")
	check(not is_equal_approx(second_cluster.battery_needle.rotation.z, cluster.battery_needle.rotation.z), "Two RVs keep independent charge gauges")
	second_shell.free()
	rv.current_power = 0.0
	settle_instruments(cluster, rv)
	check_unpowered_instruments(cluster, "Empty battery")
	rv.current_power = rv.max_power
	socket.installed_battery = null
	settle_instruments(cluster, rv)
	check_unpowered_instruments(cluster, "Missing battery")
	socket.installed_battery = battery
	rv.current_power = power_before
	rv.current_fuel = fuel_before
	rv.set_gear(gear_before)
	rv.energy.charging = charging_before
	rv.energy.generated_rate = generation_before
	settle_instruments(cluster, rv)

func check_snapshot_tire_health(rv: Chassis) -> void:
	var snapshot := VehicleSnapshot.capture(rv)
	var maximum := Chassis.WHEEL_MAX_HEALTH
	for condition in [0.0, maximum, -1.0, maximum + 1.0]:
		snapshot.wheels[0].health = condition
		check(VehicleSnapshot.validate(snapshot) == (condition >= 0.0 and condition <= maximum), "Snapshot tire health bounds at %s" % condition)

func check_direction_shifts(rv: Chassis) -> void:
	var previous_gear := rv.gear
	for direction in [-1, 1]:
		rv.linear_velocity = Vector3.ZERO
		check(rv.set_gear(direction), "A stopped RV can select either drive direction")
		rv.linear_velocity = -rv.global_basis.z * (2.0 * direction)
		check(not rv.set_gear(-direction) and rv.gear == direction, "Direct shift against motion is rejected")
		check(rv.set_gear(0) and not rv.set_gear(-direction) and rv.gear == 0, "Neutral is available but cannot bypass the direction interlock")
		check(rv.set_gear(direction), "RV can reselect a gear that matches its travel direction")
	rv.linear_velocity = Vector3.ZERO
	rv.set_gear(previous_gear)

func check_shift_keys(rv: Chassis) -> void:
	var previous_gear := rv.gear
	var sfx := root.get_node("Sfx")
	# Isolate key feedback from the direct interlock and assembly checks above.
	for cue in sfx.get_node("SpatialOneShots").get_children(): cue.stop()
	sfx._last_played.erase(Chassis.GEAR_GRIND_SOUND.get_instance_id())
	rv.linear_velocity = Vector3.ZERO
	rv.set_gear(4)
	for expected in [3, 2, 1]:
		tap_drive_key(KEY_T)
		check(rv.gear == expected, "Shifting down while stopped reaches gear %d" % expected)
	rv.linear_velocity = -rv.global_basis.z * 2.0
	tap_drive_key(KEY_T)
	check(rv.gear == 1 and not gear_grinding(), "T stops at first, without grinding while moving")
	rv.linear_velocity = Vector3.ZERO
	for expected in [2, 3, 4, 4]:
		tap_drive_key(KEY_R)
		check(rv.gear == expected, "Shifting up while stopped reaches gear %d" % expected)
	tap_drive_key(KEY_X)
	check(rv.gear == 0, "X directly selects neutral")
	tap_drive_key(KEY_T)
	check(rv.gear == 0, "T leaves neutral selected")
	tap_drive_key(KEY_R)
	check(rv.gear == 1, "R selects first from neutral")
	rv.set_gear(-1)
	tap_drive_key(KEY_T)
	check(rv.gear == -1 and not gear_grinding(), "T leaves reverse selected without a grind")
	for cue in sfx.get_node("SpatialOneShots").get_children(): cue.stop()
	rv.linear_velocity = rv.global_basis.z * 2.0
	tap_drive_key(KEY_R)
	check(rv.gear == -1 and gear_grinding(), "R grinds and stays in reverse while rolling backwards")
	rv.linear_velocity = Vector3.ZERO
	tap_drive_key(KEY_R)
	check(rv.gear == 1, "R selects first from reverse at rest")
	tap_drive_key(KEY_X)
	drive_key(KEY_S, true)
	rv._physics_process(1.0 / Engine.physics_ticks_per_second)
	check(rv.gear == -1 and rv.handbrake and not rv.energy.engine_running and rv.engine_force == 0.0,
		"S selects reverse from neutral with the engine off and the handbrake set")
	drive_key(KEY_S, false)
	rv.set_gear(previous_gear)

func gear_grinding() -> bool:
	for cue in root.get_node("Sfx/SpatialOneShots").get_children():
		if cue.playing and cue.stream in Chassis.GEAR_GRIND_SOUND.samples: return true
	return false

func tap_drive_key(key: Key) -> void:
	drive_key(key, true)
	drive_key(key, false)

func drive_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func check_fuel_exhaustion(rv: Chassis) -> void:
	var fuel_before := rv.current_fuel
	var debit := 0.01
	for balance in [debit, debit - 0.0000005]:
		rv.current_fuel = balance
		check(rv.consume_fuel(debit), "Final fuel debit succeeds at balance %.7f" % balance)
		var snapshot := VehicleSnapshot.capture(rv)
		check(rv.current_fuel == 0.0 and VehicleSnapshot.validate(snapshot), "Exhausting fuel leaves a valid zero-fuel snapshot")
	rv.current_fuel = fuel_before

func check_session_energy(rv: Chassis) -> void:
	var fuel_before := rv.current_fuel
	var power_before := rv.current_power
	var service_before: bool = rv.interior_requested.service
	rv.interior_requested.service = true
	var engine := rv.get_engine()
	var socket := rv.get_battery_socket()
	var cell := socket.installed_battery
	var tablet: Item = rv.get_node("TabletScreen")
	rv.current_fuel = 0.0
	rv.current_power = 0.0
	rv.unlimited_fuel = true
	check(rv.set_engine_running(true) and level(rv, "fuel") == 0, "Unlimited fuel starts an empty tank and clears fuel warning")
	rv.step_energy_system(1.0, 0.0, 0.0, 1.0)
	check(rv.energy.engine_running and rv.current_fuel == 0.0 and rv.current_power > 0.0 and rv.energy.generated_rate > 0.0, "Unlimited fuel covers idle, drive and charging below reserve without filling fuel")
	check(not rv.energy.charging_status().contains("Fuel reserve"), "Charging status honors unlimited fuel below reserve")
	var listed_load := 0.0
	for rate: float in rv.energy.load_sources.values(): listed_load += rate
	check(rv.energy.load_sources.has("standby") and is_equal_approx(listed_load, rv.energy.load_rate), "Load by source adds up to the total load")
	rv.set_engine_running(false)
	rv.engine_bay.installed_engine = null
	check(not rv.set_engine_running(true) and level(rv, "engine") == 3, "Unlimited fuel still requires an installed engine")
	rv.engine_bay.installed_engine = engine
	var health_before := engine.health
	engine.health = 0.0
	check(not rv.set_engine_running(true) and level(rv, "engine") == 3, "Unlimited fuel still rejects a broken engine")
	engine.health = health_before
	rv.set_engine_running(true)
	rv.unlimited_fuel = false
	rv.step_energy_system(0.0, 0.0, 0.0, 1.0)
	check(not rv.energy.engine_running and not rv.set_engine_running(true) and level(rv, "fuel") == 3, "Disabling unlimited fuel restores empty-tank shutdown and startup rejection")
	rv.current_fuel = 25.0
	rv.energy.charging_enabled = false
	rv.set_engine_running(true)
	rv.step_energy_system(1.0, 0.0, 0.0, 1.0)
	check(rv.current_fuel < 25.0, "Disabling unlimited fuel restores finite fuel burn")
	rv.set_engine_running(false)
	rv.unlimited_power = true
	rv.current_power = 0.0
	check(rv.has_usable_power(20.0) and rv.energy.consume_power(20.0) and rv.consume_power(30.0) and rv.current_power == 0.0, "Unlimited power covers both direct and chassis draws without filling charge")
	check(tablet.consume_rv_power(tablet.power_cost_per_open) and rv.current_power == 0.0, "Unlimited power covers the terminal opening fee at zero charge")
	rv.step_energy_system(0.0, 0.0, 0.0, 1.0)
	check(rv.lamps_powered and rv.interior_powered.cabin and rv.interior_powered.service and rv.current_power == 0.0 and level(rv, "battery") == 0, "Unlimited power covers standby and exterior, cabin and service lighting at zero charge")
	tablet.enabled = false
	check(not tablet.consume_rv_power(1.0), "Unlimited power cannot run disabled equipment")
	tablet.enabled = true
	var tablet_health := tablet.current_health
	tablet.current_health = 0.0
	check(not tablet.consume_rv_power(1.0), "Unlimited power cannot run broken equipment")
	tablet.current_health = tablet_health
	var front: Item = rv.get_node("CabinLightFront")
	var rear: Item = rv.get_node("CabinLightRear")
	front.enabled = false
	rear.enabled = false
	rv.step_energy_system(0.0, 0.0, 0.0, 1.0)
	check(not rv.interior_powered.cabin, "Unlimited power does not enable disabled cabin fixtures")
	front.enabled = true
	rear.enabled = true
	socket.installed_battery = null
	check(not rv.has_usable_power() and not rv.energy.consume_power(1.0) and level(rv, "battery") == 3, "Unlimited power still requires an installed battery")
	socket.installed_battery = cell
	socket.enabled = false
	check(not rv.has_usable_power() and not rv.consume_power(1.0) and level(rv, "battery") == 3, "Unlimited power still requires an enabled battery socket")
	socket.enabled = true
	var socket_health := socket.current_health
	socket.current_health = 0.0
	check(not rv.has_usable_power() and not rv.consume_power(1.0) and level(rv, "battery") == 3, "Unlimited power still rejects a broken battery socket")
	socket.current_health = socket_health
	cell.condition = 0.0
	check(not rv.has_usable_power() and not rv.consume_power(1.0) and level(rv, "battery") == 3, "Unlimited power still rejects a broken battery")
	cell.condition = 100.0
	rv.unlimited_fuel = true
	for amount in [-1.0, NAN, INF]:
		check(not rv.consume_fuel(amount) and not rv.consume_power(amount) and not rv.energy.consume_power(amount) and not rv.has_usable_power(amount), "Unlimited policies reject invalid resource costs: " + str(amount))
	check(rv.current_power == 0.0 and is_finite(rv.current_fuel), "Rejected costs preserve finite stored resources")
	rv.unlimited_fuel = false
	rv.unlimited_power = false
	check(not rv.has_usable_power() and not tablet.consume_rv_power(1.0), "Disabling unlimited power restores empty-battery rejection")
	rv.step_energy_system(0.0, 0.0, 0.0, 1.0)
	check(not rv.lamps_powered and not rv.interior_powered.cabin and not rv.interior_powered.service and level(rv, "battery") == 3, "Disabling unlimited power extinguishes empty-battery lighting")
	rv.current_power = 12.0
	check(rv.consume_power(3.0) and rv.current_power == 9.0, "Disabling unlimited power restores finite battery consumption")
	rv.current_fuel = fuel_before
	rv.current_power = power_before
	rv.interior_requested.service = service_before
	rv.energy.charging_enabled = true

func check_bay_visual(bay: Node3D, model: String) -> void:
	bay._process(0.0)
	var visible_models := bay.get_node("EngineVisual").get_children().filter(
		func(node: Node3D) -> bool: return node.is_visible_in_tree())
	if model.is_empty():
		check(visible_models.is_empty() and bay.get_node("Tray").is_visible_in_tree(), "Empty socket exposes the tray")
		return
	var loose: Item = load("res://props/engine_" + model + ".tscn").instantiate()
	check(visible_models.size() == 1 and visible_models[0].scene_file_path == loose.get_node("Powerplant").scene_file_path,
		"Installed and loose " + model + " engines share their model")
	if visible_models.size() == 1:
		var chassis: Node3D = bay.get_parent()
		var deck: MeshInstance3D = chassis.get_node("Deck")
		var deck_bottom := (deck.transform * deck.get_aabb()).position.y
		var crossmember: CollisionShape3D = chassis.get_node("Crossmember0Collision")
		var beam_front := crossmember.position.z - (crossmember.shape as BoxShape3D).size.z * 0.5
		for part: MeshInstance3D in visible_models[0].find_children("*", "MeshInstance3D", true, false):
			var local := chassis.global_transform.affine_inverse() * part.global_transform
			var bounds := local * part.get_aabb()
			check(bounds.end.y < deck_bottom and bounds.end.z < beam_front,
				"Installed %s clears the deck and forward crossmember: %s" % [model, part.name])
	loose.free()

func _run() -> void:
	var world := Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	for model in ["standard", "upgraded"]:
		var loose: Item = load("res://props/engine_" + model + ".tscn").instantiate()
		var identity := loose.persistent_id
		loose.condition = 25.0
		world.add_child(loose)
		var maximum: float = loose.engine.definition().max_health
		check(loose.persistent_id == identity and loose.engine.id == identity, "Fresh engine preserves its Item identity through initialization")
		check(is_equal_approx(loose.engine.health, maximum * 0.25) and is_equal_approx(loose.current_health, loose.engine.health), "Pre-ready condition becomes the single durable engine health")
		loose.take_damage(10.0)
		check(is_equal_approx(loose.engine.health, maximum * 0.25 - 10.0), "Generic Item damage updates engine health")
		loose.repair_health(7.0)
		check(is_equal_approx(loose.engine.health, maximum * 0.25 - 3.0), "Generic Item repair updates engine health")
		loose.engine.health = 21.0
		var record := loose.capture_item_state()
		check(record.id == record.engine.id and is_equal_approx(record.condition, 2100.0 / maximum), "Capture derives condition and identity from EngineState")
		check(ItemState.valid(loose.scene_file_path, record), "Engine Item snapshot satisfies scene and identity validation")
		record.condition = 100.0
		var restored: Item = load(loose.scene_file_path).instantiate()
		restored.restore_item_state(record)
		world.add_child(restored)
		check(restored.engine.health == 21.0 and restored.current_health == 21.0 and restored.persistent_id == identity, "Restore keeps durable engine health authoritative over derived condition")
		loose.free()
		restored.free()
	var shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	world.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	check(not rv.unlimited_fuel and not rv.unlimited_power and not rv.unlimited_materials, "Fresh production chassis keeps finite default resource policy")
	rv.freeze = true
	rv.set_physics_process(false)
	var player: CharacterBody3D = load("res://player/player.tscn").instantiate()
	world.add_child(player)
	player.position = Vector3(20, 2, 0)
	player.set_physics_process(false)
	await physics_frame
	await physics_frame
	for slot in rv.installed_wheels.size():
		var wheel: VehicleWheel3D = rv.installed_wheels[slot]
		if wheel.position.x <= 0.0 or wheel.position.z >= 0.0: continue
		var health := rv.wheel_health[slot]
		rv.puncture_wheel(slot)
		check(wheel.name == &"Wheel_FR" and rv.tire_warning().begins_with("Front right tire flat"), "Puncturing the physical front-right wheel warns about that wheel")
		rv.wheel_health[slot] = health
		rv._update_wheel_condition(slot)
		break
	check_fuel_exhaustion(rv)
	check_snapshot_tire_health(rv)
	check_direction_shifts(rv)
	check_engine_rpm(rv)
	check_instrument_cluster(rv, world)
	check(not rv.has_node("Generator"), "Charging needs no portable generator")
	for name in ["CraftingStation", "Scrapper", "TabletScreen", "ItemBox", "FuelPort", "DriverSeat", "Bunk", "Winch"]:
		check(rv.get_node(name).can_operate(), "Default installed service: " + name)
	var boxed := rv.stored_items.map(func(entry: Dictionary) -> String: return entry.scene_path.trim_prefix("res://props/").trim_suffix(".tscn"))
	check(boxed.slice(0, -1) == DriverBox.ITEMS and boxed.back() in DriverBox.EXTRAS, "A preset RV holds the opening's item box")
	check(rv.stored_items[1].state.flashlight.charge == Flashlight.FULL_CHARGE / 2, "The boxed flashlight is half charged")
	check(rv.get_node("TabletScreen").mount_support == rv.get_node("RightFront"), "Preinstalled tablet hangs on the right front wall")
	var bay := rv.engine_bay
	var starter_engine := rv.get_engine()
	check(starter_engine.model_id == "standard", "Production RV starts with the standard engine")
	check(starter_engine.health == starter_engine.definition().max_health, "Starter engine comes at full health")
	check(not bay.hatch_open, "Service hatch starts closed")
	check_bay_visual(bay, "standard")
	var incoming := add_engine(player, "upgraded", 257)
	var old_id := rv.get_engine().id
	check(rv.exchange_engine(player).contains("service hatch") and rv.get_engine().id == old_id, "Closed hatch rejects exchange")
	bay.get_node("Hatch").set_open(true)
	rv.set_engine_running(true)
	check(rv.exchange_engine(player).contains("Stop the engine"), "Running exchange rejected")
	rv.set_engine_running(false)
	rv.linear_velocity = Vector3.RIGHT
	check(rv.exchange_engine(player).contains("Stop the vehicle"), "Moving exchange rejected")
	rv.linear_velocity = Vector3.ZERO
	rv.handbrake = false
	for i in range(5): player.add_item(ItemNames.WHEEL, false, "res://props/wheel.tscn")
	check(rv.exchange_engine(player).contains("Installed") and rv.get_engine().id == incoming.id and rv.get_engine().health == 257, "Full inventory exchange is atomic")
	check(rv.handbrake, "Engine service sets the parking brake itself")
	check_bay_visual(bay, "upgraded")
	check(player.inventory.active_item().state.engine.id == old_id, "Old engine remains in same slot")
	check(not player.inventory.select_slot(1), "Large engine prevents slot switching")
	check(rv.remove_engine(player).contains("inventory"), "Removal respects large item and capacity rules")
	player.inventory.items.clear()
	player.refresh_inventory()
	check(rv.remove_engine(player).contains("Engine removed") and rv.get_engine() == null, "Engine becomes one carried item")
	check_bay_visual(bay, "")
	rv.take_damage(999)
	check(not rv.set_engine_running(true) and level(rv, "engine") == 3, "Empty bay cannot start")
	check(rv.store_player_item(player, 0), "Engine can enter shared warehouse")
	var stored_engine := rv.stored_items.find_custom(func(entry: Dictionary) -> bool: return entry.state.get("engine", {}).get("id") == incoming.id)
	check(rv.take_stored_item(player, stored_engine), "Same engine can be taken back from warehouse")
	check(rv.exchange_engine(player).contains("Installed") and rv.get_engine().health == 257, "Warehouse roundtrip keeps engine condition")
	rv.take_damage(999)
	check(rv.get_engine().health == 0 and not rv.energy.engine_running, "Engine destruction stops only drivetrain")
	var seat: Item = rv.get_node("DriverSeat")
	seat.interact_hold(player)
	check(seat.current_driver == player, "Broken engine still permits driving controls and seat access")
	check_shift_keys(rv)
	var inertia: Array[Vector3] = []
	var acceleration := Vector3.BACK * 2.0
	for rate in [60, 120]:
		seat._reset_camera_motion()
		seat._last_driver_velocity = Vector3.ZERO
		for tick in range(1, rate + 1):
			rv.linear_velocity = rv.global_basis * acceleration * (float(tick) / rate)
			seat._physics_process(1.0 / rate)
		inertia.append(seat._inertia_offset)
	var original_target := (-acceleration / 60.0 * rv.handling_profile.camera_inertia_scale).limit_length(0.08)
	check(inertia[0].is_equal_approx(original_target * (1.0 - exp(-11.0))), "Camera retains the original 60 Hz inertia curve")
	check(inertia[0].is_equal_approx(inertia[1]), "Equal acceleration produces equal driver camera inertia at 60 and 120 Hz")
	rv.linear_velocity = Vector3.ZERO
	seat._last_driver_velocity = Vector3.ZERO
	seat._reset_camera_motion()
	player.survival.san = 0.0
	var effects: PlayerSanEffects = player.san_effects
	effects._rng.seed = 7
	player._advance_san_effects(0.0)
	effects._misdirection_duration = 2.0
	effects._misdirection_remaining = 1.5
	effects._misdirection_strength = 1.0
	effects._sway_period = 1.0
	effects._sway_phase = -PI / 2.0
	effects._side = 1.0
	Input.action_press("move_left")
	Input.action_press("move_back")
	rv._physics_process(1.0 / 60.0)
	check(rv.steering < 0.0 and rv.brake_input > 0.0, "The seated driver's hallucination reverses steering and preserves the brake command")
	Input.action_release("move_left")
	Input.action_release("move_back")
	rv.steering = 0.0
	rv._physics_process(1.0 / 60.0)
	check(rv.steering > 0.0, "A strong steering sway can pull the RV sideways while the driver leaves steering idle")
	var previous_gear := rv.gear
	var previous_handbrake := rv.handbrake
	rv.gear = 1
	rv.handbrake = false
	effects._misdirection_remaining = 0.0
	effects._misdirection_wait = 1.0
	effects._delay_wait = 0.0
	player._advance_san_effects(.01)
	effects._delay_wait = 1.0
	Input.action_press("move_forward")
	rv._physics_process(1.0 / 60.0)
	check(is_zero_approx(rv.throttle_input), "A seated driver's throttle increase waits during a delay episode")
	player._advance_san_effects(effects._delay_seconds + .01)
	rv._physics_process(1.0 / 60.0)
	check(rv.throttle_input > 0.0, "A held throttle reaches the RV after the delay")
	Input.action_press("move_back")
	rv._physics_process(.2)
	check(is_zero_approx(rv.throttle_input) and rv.brake_input > 0.0, "Service braking cuts delayed throttle while W remains held")
	Input.action_release("move_back")
	rv._physics_process(1.0 / 60.0)
	check(is_zero_approx(rv.throttle_input), "Releasing the brake does not resurrect delayed throttle")
	Input.action_release("move_forward")
	rv.gear = previous_gear
	rv.handbrake = previous_handbrake
	player.recover_san(20.0)
	rv.steering = 0.0
	rv.brake_input = 0.0
	player.survival.reset()
	seat.exit_seat()
	player.set_physics_process(false)
	check(rv.get_node("ItemBox").can_operate() and rv.current_power > 0, "Broken engine preserves warehouse and battery")
	var kit := {"id": "test-kit", "condition": 100.0}
	player.add_item("Engine Repair Kit", false, "res://props/engine_repair_kit.tscn", kit)
	var repair := RepairOperation.new()
	rv.handbrake = false
	repair.step(player, bay, true, 1.5)
	check(rv.handbrake, "Starting an engine repair sets the parking brake itself")
	repair.step(player, null, false, 0.1)
	check(rv.get_engine().health == 0 and player.inventory.items.size() == 1, "Interrupted kit repair consumes nothing")
	repair.step(player, bay, true, 3.0)
	check(rv.get_engine().health == 150 and player.inventory.items.is_empty(), "Kit revives broken engine once")
	rv.get_engine().health = rv.get_engine().definition().max_health
	player.add_item("Engine Repair Kit", false, "res://props/engine_repair_kit.tscn")
	repair.step(player, bay, true, 3.0)
	check(player.inventory.items.size() == 1, "Full engine never consumes a repair kit")
	rv.get_engine().health = 150
	bay.hatch_open = false
	repair.step(player, bay, true, 3.0)
	check(rv.get_engine().health == 150 and player.inventory.items.size() == 1, "Closed hatch cancels repair without consumption")
	bay.hatch_open = true
	player.inventory.items.clear()
	player.refresh_inventory()
	check(rv.set_engine_running(true), "Repaired engine restarts")
	rv.handbrake = false
	rv.energy.charging_enabled = false
	rv.current_fuel = 100
	rv.step_energy_system(1.0, 0, 0, 1.0)
	var upgraded_burn := 100.0 - rv.current_fuel
	var upgraded := EngineState.definition_for("upgraded")
	var standard := EngineState.definition_for("standard")
	rv.get_engine().model_id = "standard"
	rv.current_fuel = 100
	rv.step_energy_system(1.0, 0, 0, 1.0)
	check(is_equal_approx(upgraded_burn / (100.0 - rv.current_fuel), upgraded.fuel_multiplier / standard.fuel_multiplier), "Upgraded engine fuel cost multiplier")
	rv.allow_test_controls = true
	rv.control_override = {"throttle": 1.0}
	rv.throttle_input = 0.0
	rv._physics_process(0.016)
	var standard_force := rv.engine_force
	rv.get_engine().model_id = "upgraded"
	# Compare the same pedal phase; consecutive ramp frames have different input.
	rv.throttle_input = 0.0
	rv._physics_process(0.016)
	check(is_equal_approx(rv.engine_force / standard_force, upgraded.force_multiplier / standard.force_multiplier), "Upgraded engine drive force multiplier")
	var engine := rv.get_engine()
	var previous_health := engine.health
	rv.throttle_input = 1.0
	rv.linear_velocity = -rv.global_basis.z * 4.0
	for i in [2, 3]: rv.drivetrain.spin[i] = 4.0 / rv.WHEEL_RADIUS
	var drive_force := {}
	for percent in [100, 60, 59, 30, 10]:
		engine.health = engine.definition().max_health * percent / 100.0
		rv._physics_process(0.016)
		drive_force[percent] = absf(rv.engine_force)
	check(drive_force[100] > 0.0 and is_equal_approx(drive_force[60], drive_force[100]), "60% engine health retains normal drive at speed")
	check(drive_force[10] > 0.0 and drive_force[10] < drive_force[30] and drive_force[30] < drive_force[59] and drive_force[59] < drive_force[60], "Drive at speed progressively falls below 60% health")
	engine.health = engine.definition().max_health * 0.6
	rv._physics_process(0.016)
	check(is_equal_approx(absf(rv.engine_force), drive_force[100]), "Restored health recovers normal drive immediately")
	engine.health = previous_health
	rv.linear_velocity = Vector3.ZERO
	rv.drivetrain.spin.fill(0.0)
	rv.control_override.clear()
	rv.set_engine_running(false)
	rv.handbrake = true
	rv.energy.charging_enabled = true
	rv.headlights_requested = true
	rv.current_power = 100
	rv.step_energy_system(0, 0, 0, 1)
	check(level(rv, "headlight") == 1 and rv.current_power < 99.8, "Headlights and brake lamps consume battery")
	rv.current_power = 0
	rv.step_energy_system(0, 0, 0, 1)
	check(not rv.lamps_powered and level(rv, "battery") == 3, "No power extinguishes exterior lamps")
	rv.current_power = 100
	rv.set_engine_running(true)
	rv.energy.charging = false
	rv.step_energy_system(0, 0, 0, 0.1)
	check(level(rv, "battery") == 0, "Charge threshold pause does not show fault")
	rv.current_fuel = 4
	rv.step_energy_system(0, 0, 0, 0.1)
	check(level(rv, "battery") == 0, "Fuel reserve pause does not show charging fault")
	rv.set_engine_running(false)
	rv.current_fuel = 14
	check(level(rv, "fuel") == 2, "Low fuel warning")
	rv.current_fuel = 0
	check(level(rv, "fuel") == 3, "Empty fuel warning")
	rv.current_fuel = 50
	check(level(rv, "door") == 3, "Open service hatch warns like a door")
	bay.get_node("Hatch").set_open(false)
	check(level(rv, "door") == 0, "Closed body clears door warning")
	bay.get_node("Hatch").set_open(true)
	check(level(rv, "brake") == 3, "Parking brake uses red P")
	rv.wheel_health[0] = 20
	check(level(rv, "tire") == 2, "Worn tire warning")
	rv.wheel_health[0] = 0
	check(level(rv, "tire") == 3, "Failed tire warning")
	rv.wheel_health[0] = 100
	rv.rear_ramp.deployed = true
	check(level(rv, "ramp") == 2, "Deployed ramp has warning")
	rv.rear_ramp.deployed = false
	rv.current_power = 100
	rv.set_gear(-1)
	rv.step_energy_system(0, 0, 0, 0.1)
	var lights := rv.get_node("VehicleLights")
	lights._process(0.0)
	check(lights.lamps["reverse1.0"].light.visible, "Reverse gear powers real reverse spotlight")
	rv.current_power = 0
	rv.step_energy_system(0, 0, 0, 0.1)
	lights._process(0.0)
	for lamp in lights.lamps.values(): check(not lamp.light.visible, "All exterior lamps extinguish without power")
	rv.current_power = 100
	check_session_energy(rv)
	var saved := VehicleSnapshot.capture(rv)
	var stored_kit := {"name": "Engine Repair Kit", "is_large": false, "scene_path": "res://props/engine_repair_kit.tscn", "state": {"id": InstanceIds.create(), "condition": 100.0}}
	saved.items.append(stored_kit.duplicate(true))
	saved.items.back().name = "引擎維修包" # Legacy checkpoint fixture.
	check(VehicleSnapshot.validate(saved), "Current vehicle snapshot valid")
	check(VehicleSnapshot.apply(rv, saved) and rv.get_engine().id == incoming.id and rv.get_engine().health == 150, "Engine save restores identity and condition")
	check(rv.stored_items.back() == stored_kit, "Legacy warehouse name becomes English without changing item state")
	var bad := saved.duplicate(true)
	bad.engine_item.health = INF
	check(not VehicleSnapshot.validate(bad), "Nonfinite engine durability rejected")
	var duplicate := saved.duplicate(true)
	duplicate.items.append(rv.get_engine().item())
	check(not VehicleSnapshot.validate(duplicate), "Installed and stored engines cannot share an ID")
	rv.engine_bay.installed_engine = null
	var empty := VehicleSnapshot.capture(rv)
	check(VehicleSnapshot.apply(rv, empty) and rv.get_engine() == null, "Empty slot stays empty after loading")
	# Actual production station creates a large physical engine with preserved identity.
	rv.current_power = 100
	rv.inventory = {"Metal Parts": 50, "Electronic Scrap": 20}
	var station: CraftingStation
	for device in rv.get_equipment():
		if device is CraftingStation: station = device
	check(station.request_craft("engine_upgraded"), "Engine recipe queues")
	station.step_work(30.0)
	check(station.jobs.is_empty(), "Large engine output has actual collider clearance: " + station.last_error)
	var product: Item
	for node in WorldEntities.get_container(world).get_children():
		if node is Item and node.scene_file_path == "res://props/engine_upgraded.tscn": product = node
	check(product != null and EngineState.valid(product.capture_item_state().engine, false), "Crafted engine has valid durable state")
	var working_engine := EngineState.new()
	rv.engine_bay.installed_engine = working_engine
	rv.current_fuel = rv.max_fuel
	check(rv.set_engine_running(true), "Engine can run before the scripted failure")
	var charge := rv.current_power
	rv.engine_bay.fail_permanently()
	check(working_engine.health == 0.0 and not rv.energy.engine_running, "Permanent failure shuts down the running engine")
	check(rv.current_power == charge and level(rv, "engine") == 3, "Failure keeps battery charge and raises the engine warning")
	check(not rv.set_engine_running(true) and not rv.step_energy_system(1.0, 0.0, 0.0, 0.1), "Failed engine cannot restart or power the wheels")
	rv.engine_bay.hatch_open = true
	rv.engine_bay.repair_health(working_engine.definition().max_health)
	check(working_engine.health == 0.0, "Permanent failure rejects repairs")
	player.inventory.items.clear()
	var replacement := add_engine(player, working_engine.model_id, working_engine.definition().max_health)
	player.inventory.select_slot(0)
	check(rv.exchange_engine(player) == rv.engine_start_reason() and rv.get_engine() == working_engine, "Permanent failure rejects an engine replacement")
	check(player.inventory.active_item().state.engine.id == replacement.id, "Refused exchange leaves the replacement in the player's hands")
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: default assembly, engine ownership, repair, upgrades, lights and crafting")
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)
