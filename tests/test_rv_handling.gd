extends SceneTree

const Fixture := preload("res://tests/support/rv_handling_fixture.gd")
const PROFILE := preload("res://rv/handling_profile.tres")
var failures: Array[String] = []

func _initialize() -> void: run.call_deferred()

func check(value: bool, message: String) -> void:
	if not value: failures.append(message)

func run() -> void:
	var peak := PROFILE.lateral_peak_angle
	check(RVTireModel.grip_curve(0.0, peak, PROFILE.sliding_grip_fraction) < RVTireModel.grip_curve(peak, peak, PROFILE.sliding_grip_fraction), "Slip angle builds lateral force")
	check(RVTireModel.grip_curve(peak * 3.0, peak, PROFILE.sliding_grip_fraction) < RVTireModel.grip_curve(peak, peak, PROFILE.sliding_grip_fraction), "Side force falls beyond peak slip")
	var combined := RVTireModel.force(PROFILE, Vector2(PROFILE.longitudinal_peak_slip, peak), 1.0)
	check(is_equal_approx(combined.length(), 1.0) and combined.y < 1.0, "Braking and steering share the grip limit")
	var field := WorldField.new(42)
	var frame: Transform3D = preload("res://tests/support/open_road_probe.gd").frame(field, 70.0)
	var asphalt := RVTireModel.surface_grip(PROFILE, field, frame.origin)
	var dirt := RVTireModel.surface_grip(PROFILE, field, frame.origin + frame.basis.x * 35.0)
	check(asphalt > dirt, "The world road query gives asphalt more grip than dirt")
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	Fixture.ground(world)
	var vehicle := Fixture.vehicle(world, Vector3.UP * 1.4)
	vehicle.allow_test_controls = true
	for i in 120: await physics_frame
	vehicle.set_handbrake(false)
	vehicle.set_gear(3)
	vehicle.set_engine_running(true)
	vehicle.linear_velocity = -vehicle.global_basis.z * 19.0
	for i in 4: vehicle.drivetrain.spin[i] = 19.0 / vehicle.WHEEL_RADIUS
	vehicle.control_override = {"steering": 1.0, "throttle": 0.65}
	var roll := 0.0
	var slip := 0.0
	var overturned := false
	for i in 240:
		await physics_frame
		roll = maxf(roll, absf(vehicle.global_basis.x.y))
		slip = maxf(slip, vehicle.drivetrain.slip_speed)
		overturned = overturned or vehicle.rollover_state() != Chassis.Rollover.UPRIGHT
	print("ASPHALT roll=", roll, " slip=", slip, " speed=", vehicle.road_speed())
	check(roll > 0.01 and slip > 0.0 and not overturned, "Flat asphalt full steering slides with body roll before overturning")
	await release_fixture(world)
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	var slope := 1.1
	Fixture.ground(world, slope)
	var slope_vehicle := Fixture.vehicle(world, Vector3.UP * 2.2, slope)
	var min_upright := 1.0
	for i in 150:
		await physics_frame
		min_upright = minf(min_upright, slope_vehicle.global_basis.y.y)
	print("SLOPE up=", min_upright)
	check(min_upright <= PROFILE.rollover_side_up_dot, "A steep cross-slope can roll the RV onto its side")
	await release_fixture(world)
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	Fixture.ground(world)
	var curb := StaticBody3D.new()
	var curb_shape := CollisionShape3D.new()
	var barrier := BoxShape3D.new()
	barrier.size = Vector3(0.7, 0.75, 30.0)
	curb_shape.shape = barrier
	curb.add_child(curb_shape)
	curb.position = Vector3(-4.3, 0.37, 0.0)
	world.add_child(curb)
	var trip := Fixture.vehicle(world, Vector3.UP * 1.4)
	for i in 110: await physics_frame
	trip.handbrake = false
	trip.set_gear(0)
	trip.linear_velocity = Vector3(-18.0, 0.0, -7.0)
	var curb_up := 1.0
	for i in 150:
		await physics_frame
		curb_up = minf(curb_up, trip.global_basis.y.y)
	print("CURB up=", curb_up, " tires=", trip.wheel_health)
	check(curb_up <= PROFILE.rollover_side_up_dot, "A strong sideways curb impact can trip the RV")
	check(trip.wheel_health[1] < trip.wheel_health[0] or trip.wheel_health[3] < trip.wheel_health[2], "Tires on the impacted side suffer more damage")
	await release_fixture(world)
	await check_straight_line_driving()
	await check_crosswind()
	await check_tire_blowout()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("PASS: tire grip, handling, rollover, acceleration, tire audio, crosswind and tire blowouts")
	quit(1 if not failures.is_empty() else 0)

func check_straight_line_driving() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var vehicle := Fixture.vehicle(world, Vector3.UP * 1.4)
	var ground := Fixture.ground(world)
	var collision := ground.get_child(0) as CollisionShape3D
	var slab := collision.shape as BoxShape3D
	slab.size.z = vehicle.max_speed * 70.0
	ground.position.z = -slab.size.z * 0.45
	for frame in 2 * Engine.physics_ticks_per_second: await physics_frame
	vehicle.allow_test_controls = true
	vehicle.set_handbrake(false)
	vehicle.set_engine_running(true)
	var audio := vehicle.get_node("Audio")
	vehicle.control_override = {"throttle": 1.0}
	vehicle.set_gear(1)
	var squealed := false
	for frame in 4 * Engine.physics_ticks_per_second:
		await physics_frame
		squealed = squealed or audio.tire_player.playing
	check(audio.road_layers[RVTireModel.Surface.ASPHALT].playing and not squealed,
		"Full-throttle straight launch on asphalt plays rolling noise without tire squeal")
	for gear in [2, 3, 4]:
		vehicle.set_gear(gear)
		var shift_speed := vehicle.road_speed()
		var shift_rpm := vehicle.engine_rpm()
		for frame in 20 * Engine.physics_ticks_per_second: await physics_frame
		print("DRIVE gear=%d speed=%.1f -> %.1f km/h rpm=%.0f -> %.0f" % [
			gear, shift_speed * 3.6, vehicle.road_speed() * 3.6, shift_rpm, vehicle.engine_rpm(),
		])
		if gear > 2:
			check(vehicle.road_speed() > shift_speed and vehicle.engine_rpm() > shift_rpm,
				"Full throttle on level pavement builds speed and RPM after shifting into gear %d" % gear)
	# The off-road profile's wheel inertia keeps the service brakes below
	# lock-up, so an emergency stop slows the RV without tyre squeal.
	vehicle.control_override = {"brake": 1.0}
	squealed = false
	var brake_start := vehicle.road_speed()
	for frame in Engine.physics_ticks_per_second:
		await physics_frame
		squealed = squealed or audio.tire_player.playing
	check(vehicle.road_speed() < brake_start * 0.95 and not squealed, "Full service braking slows the RV without locking the wheels")
	# Locked rear wheels slide, and a sliding tyre squeals.
	var handbrake_start := vehicle.road_speed()
	vehicle.set_handbrake(true)
	squealed = false
	for frame in Engine.physics_ticks_per_second:
		await physics_frame
		squealed = squealed or audio.tire_player.playing
	check(squealed and vehicle.road_speed() < handbrake_start, "Pulling the handbrake at speed locks the rear wheels and plays tire squeal")
	await release_fixture(world)

## Crosswind pushes sideways only, grows with wind speed, and the strongest
## gust cannot blow over an intact RV parked or driving straight on flat ground.
func check_crosswind() -> void:
	var basis := Basis.IDENTITY
	var gale_gust := WorldWind.SPEEDS[WorldWind.GALE] * (1.0 + WorldWind.GUST_SPREAD)
	check(RVWindLoad.side_force(PROFILE, Vector3.ZERO, basis) == Vector3.ZERO, "Calm air puts no side force on the RV")
	check(RVWindLoad.side_force(PROFILE, basis.z * gale_gust, basis).is_zero_approx(), "Wind along the body adds no drag")
	var breeze := RVWindLoad.side_force(PROFILE, basis.x * WorldWind.SPEEDS[WorldWind.BREEZE], basis).length()
	var strong := RVWindLoad.side_force(PROFILE, basis.x * WorldWind.SPEEDS[WorldWind.STRONG], basis).length()
	var gale := RVWindLoad.side_force(PROFILE, -basis.x * gale_gust, basis)
	check(breeze > 0.0 and strong > breeze and gale.length() >= strong and gale.length() <= PROFILE.crosswind_max_force + 0.01, "Side force grows with wind speed up to its cap")
	check(gale.dot(basis.x) < 0.0, "Side force points downwind")
	for driving in [false, true]:
		var world := Node3D.new()
		root.add_child(world)
		current_scene = world
		var vehicle := Fixture.vehicle(world, Vector3.UP * 1.4)
		var ground := Fixture.ground(world)
		var slab := (ground.get_child(0) as CollisionShape3D).shape as BoxShape3D
		slab.size.z = 1200.0
		ground.position.z = -slab.size.z * 0.45
		for frame in 2 * Engine.physics_ticks_per_second: await physics_frame
		vehicle.allow_test_controls = true
		var across := vehicle.global_basis.x
		if driving:
			vehicle.set_handbrake(false)
			vehicle.set_gear(3)
			vehicle.set_engine_running(true)
			vehicle.linear_velocity = -vehicle.global_basis.z * 19.0
			for i in 4: vehicle.drivetrain.spin[i] = 19.0 / vehicle.WHEEL_RADIUS
			vehicle.control_override = {"throttle": 0.5}
		var lowest_up := 1.0
		var lean := 0.0
		var start := vehicle.global_position
		# A steady gale gust, then the same gust pulsing near the body's rocking period.
		for frame in 8 * Engine.physics_ticks_per_second:
			var pulse := frame < 3 * Engine.physics_ticks_per_second or (frame / 40) % 2 == 0
			vehicle.wind_load.velocity_override = across * gale_gust if pulse else Vector3.ZERO
			await physics_frame
			lowest_up = minf(lowest_up, vehicle.global_basis.y.y)
			lean = maxf(lean, vehicle.global_basis.y.dot(across))
		var drift := (vehicle.global_position - start).dot(across)
		print("CROSSWIND driving=%s up=%.3f lean=%.3f drift=%.2f shake=%.2f" % [driving, lowest_up, lean, drift, vehicle.wind_load.shake])
		check(vehicle.rollover_state() == Chassis.Rollover.UPRIGHT and lowest_up > PROFILE.rollover_side_up_dot, "The strongest gust does not blow over an RV %s on flat ground" % ("driving straight" if driving else "parked"))
		check(lean > 0.0, "Crosswind leans the body downwind (%s)" % ("driving" if driving else "parked"))
		if driving: check(drift > 0.5, "Crosswind pushes a driving RV downwind")
		vehicle.wind_load.velocity_override = Vector3.ZERO
		await physics_frame
		vehicle.wind_load.velocity_override = across * gale_gust
		await physics_frame
		await physics_frame
		check(vehicle.wind_load.shake > 0.0, "Changing crosswind produces steering shake")
		vehicle.freeze = true
		await physics_frame
		await physics_frame
		check(vehicle.wind_load.shake == 0.0 and vehicle.wind_load.force == Vector3.ZERO, "Frozen RV clears the last wind sample and shake")
		vehicle.wind_load.velocity_override = -across * gale_gust
		vehicle.freeze = false
		vehicle.sleeping = false
		# Sample as soon as integration resumes, before the hull itself can rock.
		for step in 4:
			await physics_frame
			if not vehicle.wind_load.force.is_zero_approx(): break
		check(not vehicle.wind_load.force.is_zero_approx() and vehicle.wind_load.shake == 0.0, "First active wind sample applies force without a stale shake impulse")
		await release_fixture(world)

class Blowout:
	var slot := -1
	var speed := 0.0
	var driver := ""
	var rv: Chassis
	var start: Transform3D
	var yaw_early := 0.0
	var yaw := 0.0
	var peak_yaw := 0.0
	var peak_slide := 0.0
	var drift_early := 0.0
	var lowest_up := 1.0

	func _init(tire: int, at: float, how := "hold") -> void:
		slot = tire
		speed = at
		driver = how

	## Positive yaw and drift are toward the burst side (the right for healthy tyres).
	func sample(early: bool) -> void:
		var side := signf(rv.WHEEL_SLOTS[maxi(slot, 0)].position.x)
		var forward := (-rv.global_basis.z).slide(Vector3.UP).normalized()
		var travel := rv.linear_velocity.slide(Vector3.UP)
		yaw = -side * (-start.basis.z).signed_angle_to(forward, Vector3.UP)
		peak_yaw = maxf(peak_yaw, absf(yaw))
		if travel.length() > 3.0: peak_slide = maxf(peak_slide, forward.angle_to(travel))
		lowest_up = minf(lowest_up, rv.global_basis.y.y)
		if early:
			yaw_early = yaw
			drift_early = side * (rv.global_position - start.origin).dot(start.basis.x)

	## A driver who needs a moment to react, then steers back to the old heading.
	func drive(seconds: float) -> void:
		var controls := {"throttle": 0.4}
		if driver != "hold" and seconds > 0.45:
			var side := signf(rv.WHEEL_SLOTS[slot].position.x)
			var back := side * yaw * 3.0 - rv.angular_velocity.y * 1.2
			controls = {"steering": clampf(back, -1.0, 1.0)}
			if driver == "brake": controls["brake"] = 1.0
		rv.control_override = controls

## Every case drives its own lane of one flat lot, so they all see the same ground.
func check_tire_blowout() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var lot := (Fixture.ground(world).get_child(0) as CollisionShape3D).shape as BoxShape3D
	lot.size = Vector3(4000.0, 1.0, 2000.0)
	var town := PROFILE.blowout_min_speed * 0.95
	var middle := (PROFILE.blowout_min_speed + PROFILE.blowout_full_speed) * 0.5
	var fast := PROFILE.blowout_full_speed + 1.0
	var healthy := Blowout.new(-1, fast)
	var held: Array[Blowout] = []
	for slot in 4: held.append(Blowout.new(slot, fast))
	# The same flat without the burst: what a fast RV did before losing control.
	var limps: Array[Blowout] = []
	for slot in 4: limps.append(Blowout.new(slot, fast, "hold"))
	var cases: Array[Blowout] = [healthy]
	cases.append_array(held)
	cases.append_array(limps)
	var slower := {}
	var eased := {}
	var braked := {}
	for slot in [1, 3]:
		slower[slot] = [Blowout.new(slot, town), Blowout.new(slot, middle)]
		eased[slot] = Blowout.new(slot, fast, "ease")
		braked[slot] = Blowout.new(slot, fast, "brake")
		cases.append_array(slower[slot])
		cases.append(eased[slot])
		cases.append(braked[slot])
	for i in cases.size():
		cases[i].rv = Fixture.vehicle(world, Vector3((i - cases.size() * 0.5) * 120.0, 1.4, 0.0))
		cases[i].rv.allow_test_controls = true
	var hz := Engine.physics_ticks_per_second
	for frame in 2 * hz: await physics_frame
	for case in cases:
		var rv := case.rv
		rv.set_handbrake(false)
		rv.set_gear(2 if case.speed < 14.0 else (3 if case.speed < 24.0 else 4))
		rv.set_engine_running(true)
		rv.linear_velocity = -rv.global_basis.z * case.speed
		for i in 4: rv.drivetrain.spin[i] = case.speed / rv.WHEEL_RADIUS
		rv.control_override = {"throttle": 0.4}
	for frame in hz: await physics_frame
	for case in cases:
		case.start = case.rv.global_transform
		if case.slot < 0: continue
		check(case.rv.puncture_wheel(case.slot), "A moving tyre bursts")
		if case in limps: case.rv.drivetrain.blowout.strength[case.slot] = 0.0
	check(is_zero_approx(slower[1][0].rv.drivetrain.blowout.strength[1]) and slower[1][1].rv.drivetrain.blowout.strength[1] > 0.0,
		"A burst below town speed leaves only the limp of a flat tyre")
	for frame in 4 * hz:
		for case in cases: case.drive(float(frame) / hz)
		await physics_frame
		for case in cases: case.sample(frame <= 2 * hz)
	for case in cases:
		print("BLOWOUT slot=%d %s v=%.0f yaw 2s=%.1f peak=%.1f end=%.1f slide=%.1f drift 2s=%.2f up=%.3f" % [case.slot, case.driver, case.speed,
			rad_to_deg(case.yaw_early), rad_to_deg(case.peak_yaw), rad_to_deg(case.yaw), rad_to_deg(case.peak_slide), case.drift_early, case.lowest_up])
		check(case.rv.rollover_state() == Chassis.Rollover.UPRIGHT and case.lowest_up > 0.9, "A burst does not flip the RV on flat ground (slot %d, %s)" % [case.slot, case.driver])
	var quiet := healthy.rv.drivetrain.blowout
	check(healthy.peak_yaw < 0.02 and absf(healthy.drift_early) < 0.1, "Healthy tyres keep a straight line")
	check(is_zero_approx(quiet.steering_pull(healthy.rv)) and quiet.grip(PROFILE, 3) == 1.0 and is_zero_approx(quiet.drag(healthy.rv, 3)), "Healthy tyres get no blowout forces")
	for slot in 4:
		check(held[slot].yaw_early > 0.0 and held[slot].drift_early > 0.0, "A burst pulls toward its own side (slot %d)" % slot)
		check(held[slot].yaw_early > limps[slot].yaw_early * 1.2, "A burst at speed is more violent than driving on a flat (slot %d)" % slot)
	for side in 2:
		check(held[side + 2].peak_slide > held[side].peak_slide * 3.0 and held[side + 2].peak_slide > limps[side + 2].peak_slide * 3.0, "A rear burst lets the tail step out")
	for slot in [1, 3]:
		check(slower[slot][0].yaw_early < slower[slot][1].yaw_early and slower[slot][1].yaw_early < held[slot].yaw_early, "Loss of control grows with speed (slot %d)" % slot)
		check(eased[slot].peak_yaw < held[slot].peak_yaw * 0.5 and absf(eased[slot].yaw) < eased[slot].peak_yaw and absf(eased[slot].rv.angular_velocity.y) < 0.1,
			"Countersteering off the throttle brings the RV back (slot %d)" % slot)
		check(braked[slot].peak_yaw > eased[slot].peak_yaw * 1.2, "Hard braking makes a burst worse than easing off (slot %d)" % slot)
	var repaired := held[3].rv
	repaired.drivetrain.blowout.strength[3] = 1.0
	repaired.wheel_health[3] = repaired.WHEEL_MAX_HEALTH
	healthy.rv.wheel_health[0] = 0.0001
	for frame in 2: await physics_frame
	check(is_zero_approx(repaired.drivetrain.blowout.strength[3]), "Repairing the tyre ends the burst")
	check(healthy.rv.wheel_health[0] == 0.0 and healthy.rv.drivetrain.blowout.strength[0] > 0.0, "A tyre worn through at speed bursts too")
	await release_fixture(world)

func release_fixture(world: Node3D) -> void:
	world.process_mode = Node.PROCESS_MODE_DISABLED
	for player: AudioStreamPlayer3D in world.find_children("*", "AudioStreamPlayer3D", true, false):
		player.stop()
	var sfx := root.get_node("Sfx")
	for voice: AudioStreamPlayer3D in sfx._voices + sfx._echoes:
		voice.stop()
	# Scene frames can advance faster than the audio mixer under --fixed-fps.
	var mix_interval := AudioServer.get_time_since_last_mix() + AudioServer.get_time_to_next_mix()
	var drain_seconds := clampf(2.0 * mix_interval, 0.02, 0.25)
	var drain_until := Time.get_ticks_usec() + ceili(drain_seconds * 1000000.0)
	while Time.get_ticks_usec() < drain_until:
		await process_frame
	world.free()
	await process_frame
