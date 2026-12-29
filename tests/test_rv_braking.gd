extends SceneTree
## Real wheel braking on level and sloped ground.
const SERVICE_RV := preload("res://rv/new_rv.tscn")
const STARTER_RV := preload("res://rv/starter_rv.tscn")

var failures: Array[String] = []
func _init() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)
func duration_ticks(original_count: int) -> int:
	return ceili(original_count * Engine.physics_ticks_per_second / 60.0)

func spawn_rv(scene: PackedScene, height: float, slope: float = 0.0, heading: float = 0.0) -> Chassis:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 0.2, 400)
	shape.shape = box
	shape.position.y = -0.1
	ground.add_child(shape)
	ground.rotation.x = slope
	world.add_child(ground)
	var shell := scene.instantiate() as Node3D
	shell.transform = ground.transform * Transform3D(Basis(Vector3.UP, heading), Vector3(0, height, 0))
	world.add_child(shell)
	return shell.get_node("Chassis")

func run() -> void:
	var distances: Array[float] = []
	for scenario in [{"speed": 5.0, "pedal": 1.0, "min": 1.5, "max": 5.0}, {"speed": 10.0, "pedal": 1.0, "min": 6.0, "max": 13.0}, {"speed": 20.0, "pedal": 1.0, "min": 22.0, "max": 42.0}, {"speed": -6.0, "pedal": 1.0, "min": 2.0, "max": 6.0}, {"speed": 10.0, "pedal": 0.5, "min": 10.0, "max": 25.0}]:
		var rv := spawn_rv(SERVICE_RV, 1.8)
		rv.allow_test_controls = true
		for i in duration_ticks(120): await physics_frame
		rv.handbrake = false
		rv.control_override = {"brake": 0.0}
		for i in duration_ticks(30): await physics_frame
		rv.linear_velocity = -rv.global_basis.z * float(scenario.speed)
		await physics_frame
		var start := rv.global_position
		var initial_speed := absf(rv.linear_velocity.dot(rv.global_basis.z))
		rv.control_override = {"brake": scenario.pedal}
		var ticks := 0
		while ticks < duration_ticks(600):
			await physics_frame
			ticks += 1
			if ticks == 2: check(rv.brake_input > 0.0 and rv.brake_input < scenario.pedal, "Pedal builds pressure over multiple physics ticks")
			if absf(rv.linear_velocity.dot(rv.global_basis.z)) < 0.1: break
		var distance := Vector2(rv.global_position.x - start.x, rv.global_position.z - start.z).length()
		distances.append(distance)
		print("BRAKE speed=%.2f pedal=%.1f time=%.3f distance=%.3f" % [initial_speed, scenario.pedal, float(ticks) / Engine.physics_ticks_per_second, distance])
		check(ticks < duration_ticks(600) and distance >= scenario.min and distance <= scenario.max, "Service brake stops progressively at speed %.0f" % scenario.speed)
		check(not rv.energy.engine_running, "Service braking works with the engine off")
		rv.control_override = {"brake": 0.0}
		for i in duration_ticks(15): await physics_frame
		check(rv.brake_input == 0.0 and rv.brake == 0.0, "Releasing the pedal fully releases service braking")
		rv.handbrake = true
		for i in range(2): await physics_frame
		var impulse_scale := 60.0 / Engine.physics_ticks_per_second
		check(is_equal_approx(rv.brake, rv.parking_braking_force * impulse_scale) and rv.brake > rv.max_braking_force * impulse_scale, "Parking brake retains independent holding force per second")
		var parked := rv.global_position
		for i in duration_ticks(60): await physics_frame
		check(Vector2(rv.global_position.x - parked.x, rv.global_position.z - parked.z).length() < 0.1, "Parking brake holds the stopped RV")
		current_scene.free()
		await process_frame
	check(distances[2] > distances[1] * 2.5, "Faster approach requires materially more stopping distance")
	check(distances[4] > distances[1] * 1.3, "Partial pedal braking is weaker than full pedal")
	await check_parking_hold(0.0, 0.0)
	await check_parking_hold(8.0, 0.0)
	await check_parking_hold(18.0, 90.0)
	await check_direction_pedals()
	await check_direction_on_slope()
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: progressive wheel braking and parking hold on level ground and slopes")
	quit(0 if failures.is_empty() else 1)

func pedal_key(key: Key, pressed: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func forward_speed(rv: Chassis) -> float:
	return -rv.linear_velocity.dot(rv.global_basis.z.normalized())

func drive_until(seconds: float, predicate := Callable()) -> bool:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		if predicate.is_valid() and predicate.call(): return true
		await physics_frame
	return predicate.is_valid() and predicate.call()

func seat_driver(rv: Chassis) -> CharacterBody3D:
	var player := PlaygroundStage.player(current_scene, Vector3(20, 2, 0))
	await drive_until(2.0)
	rv.get_node("DriverSeat").interact_hold(player)
	check(player.seated_in != null, "Direction tests use the production driver seat")
	return player

func check_direction_pedals() -> void:
	var rv := spawn_rv(SERVICE_RV, 1.8)
	await seat_driver(rv)
	rv.set_gear(1)
	rv.set_engine_running(true)
	rv.set_handbrake(false)
	for direction in [1, -1]:
		var brake_key := KEY_S if direction > 0 else KEY_W
		rv.linear_velocity = -rv.global_basis.z * (3.0 * direction)
		pedal_key(brake_key, true)
		check(await drive_until(4.0, func() -> bool: return absf(forward_speed(rv)) < 0.15),
			"The opposite key brakes the RV to a stop in gear %d" % direction)
		pedal_key(brake_key, true, true)
		await drive_until(1.2)
		check(rv.gear == direction and rv.brake_input > 0.0 and rv.engine_force == 0.0,
			"Holding the brake and key repeat leave gear %d selected" % direction)
		pedal_key(brake_key, false)
		await physics_frame
		var start := rv.global_position
		var travel: Vector3 = rv.global_basis.z * direction
		pedal_key(brake_key, true)
		check(await drive_until(4.0, func() -> bool: return (rv.global_position - start).dot(travel) > 0.5) and rv.gear == -direction,
			"A second press selects gear %d and drives the RV that way" % -direction)
		pedal_key(brake_key, false)
		await physics_frame
	# The RV can roll backwards in first on a slope. S must still be its brake.
	rv.linear_velocity = rv.global_basis.z * 2.0
	pedal_key(KEY_S, true)
	check(await drive_until(4.0, func() -> bool: return absf(forward_speed(rv)) < 0.15)
		and rv.gear == 1 and rv.brake_input > 0.0, "S brakes backward travel in first without shifting")
	pedal_key(KEY_W, true)
	await drive_until(0.25)
	check(rv.gear == 1 and rv.brake_input > 0.0 and rv.engine_force == 0.0, "Brake wins with both keys held")
	pedal_key(KEY_W, false)
	pedal_key(KEY_S, false)
	current_scene.free()
	await process_frame

func check_direction_on_slope() -> void:
	var rv := spawn_rv(SERVICE_RV, 1.8, deg_to_rad(-10.0))
	var player := await seat_driver(rv)
	rv.set_gear(1)
	rv.set_handbrake(false)
	var limit := Chassis.DIRECTION_SHIFT_MAX_SPEED
	check(await drive_until(2.0, func() -> bool: return forward_speed(rv) > limit), "The RV rolls downhill past the shift limit")
	pedal_key(KEY_S, true)
	check(await drive_until(4.0, func() -> bool: return absf(forward_speed(rv)) < 0.15) and rv.gear == 1,
		"The first rolling press on the slope only brakes")
	pedal_key(KEY_S, false)
	check(await drive_until(Chassis.DIRECTION_SHIFT_GRACE_SECONDS, func() -> bool: return forward_speed(rv) > limit),
		"The slope rolls beyond the limit within the grace window")
	pedal_key(KEY_S, true)
	await physics_frame
	check(rv.gear == 1, "The queued slope shift waits for the RV to slow")
	player.set_settings_open(true)
	await physics_frame
	await physics_frame
	player.set_settings_open(false)
	pedal_key(KEY_S, false)
	await drive_until(Chassis.DIRECTION_SHIFT_GRACE_SECONDS + 0.2)
	pedal_key(KEY_S, true)
	check(await drive_until(5.0, func() -> bool: return absf(forward_speed(rv)) < 0.15) and rv.gear == 1,
		"A press after the grace window only brakes")
	pedal_key(KEY_S, false)
	check(await drive_until(Chassis.DIRECTION_SHIFT_GRACE_SECONDS, func() -> bool: return forward_speed(rv) > limit),
		"The slope again rolls beyond the limit within the grace window")
	pedal_key(KEY_S, true)
	check(await drive_until(4.0, func() -> bool: return rv.gear == -1),
		"A recent stop lets the second slope press brake again and then select reverse")
	pedal_key(KEY_S, false)
	current_scene.free()
	await process_frame

func check_parking_hold(slope_degrees: float, heading_degrees: float) -> void:
	var slope := deg_to_rad(slope_degrees)
	var normal := Vector3.UP.rotated(Vector3.RIGHT, slope)
	var rv := spawn_rv(STARTER_RV, 1.35, slope, deg_to_rad(heading_degrees))
	for i in duration_ticks(180): await physics_frame
	var parked := rv.global_position
	var drift := 0.0
	for i in duration_ticks(1800):
		await physics_frame
		drift = maxf(drift, (rv.global_position - parked).slide(normal).length())
	print("PARKING slope=%.0f heading=%.0f drift=%.3f" % [slope_degrees, heading_degrees, drift])
	check(drift < 0.05, "Parking brake prevents persistent drift on %.0f degree ground" % slope_degrees)
	# Use the longitudinal grade for release. Free-rolling tires still resist sideslip.
	if slope_degrees > 0.0 and heading_degrees == 0.0:
		rv.set_handbrake(false)
		for i in duration_ticks(120): await physics_frame
		check((rv.global_position - parked).slide(normal).length() > 0.5, "Releasing the parking brake lets the RV roll downhill")
		rv.set_handbrake(true)
		await physics_frame
		check(rv.linear_velocity.slide(normal).length() > 0.5, "Applying the parking brake while rolling preserves momentum on the first step")
		for i in duration_ticks(180): await physics_frame
		parked = rv.global_position
		for i in duration_ticks(120): await physics_frame
		check((rv.global_position - parked).slide(normal).length() < 0.1, "Parking brake brings the rolling RV to a stable stop")
	current_scene.free()
	await process_frame
