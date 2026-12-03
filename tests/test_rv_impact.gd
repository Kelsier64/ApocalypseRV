extends SceneTree
## Production contacts with a roadside tree, a stationary Raker, and level ground.
const RV := preload("res://rv/new_rv.tscn")
const TREE := preload("res://world/roadside_kit/tree.tscn")
const RAKER := preload("res://enemies/raker.tscn")

class ContactRaker extends Raker:
	var received: Array[Array] = []

	func receive_vehicle_body_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
		received.append([rv, normal, point])
		return super.receive_vehicle_body_contact(rv, normal, point)

class ObservedChassis extends Chassis:
	var target: ContactRaker
	var expected_contacts: Array[Array] = []
	var impacts: Array[Dictionary] = []
	var incoming_speed := 0.0
	var retained_speed := 0.0
	var tires_before: Array[float] = []
	var point_velocity_sample: Array[Vector3] = []

	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		if point_velocity_sample.is_empty() and state.angular_velocity.length() > 0.5:
			var point := state.transform.origin + Vector3(2.5, 0.6, -1.0)
			point_velocity_sample = [ClimbMath.point_velocity(self, point), state.get_velocity_at_local_position(point - state.transform.origin)]
		var previous_events := impacts.size()
		var incoming := vehicle_impact_point_velocity(global_transform * center_of_mass).slide(Vector3.UP)
		if is_instance_valid(target):
			for index in state.get_contact_count():
				if state.get_contact_collider_object(index) == target:
					expected_contacts.append([self, -state.get_contact_local_normal(index), state.get_contact_local_position(index)])
		super._integrate_forces(state)
		if impacts.size() > previous_events and impacts.back().kind == "tree":
			incoming_speed = incoming.length()
			retained_speed = state.linear_velocity.dot(incoming.normalized())

	func _physics_process(delta: float) -> void:
		tires_before.assign(wheel_health)
		super._physics_process(delta)

	func record_impact(kind: String, loss: float, damage: float) -> void:
		var tires_after: Array[float] = []
		tires_after.assign(wheel_health)
		impacts.append({"kind": kind, "loss": loss, "damage": damage, "before": tires_before.duplicate(), "after": tires_after})

var failures: Array[String] = []
var world: Node3D

func _init() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition: failures.append(message)

func spawn_rv() -> ObservedChassis:
	world = Node3D.new()
	root.add_child(world)
	var shell := RV.instantiate() as Node3D
	shell.position.y = 1.8
	var body := shell.get_node("Chassis") as Chassis
	body.set_script(ObservedChassis)
	var rv := body as ObservedChassis
	rv.gravity_scale = 0.0
	rv.can_sleep = false
	rv.handbrake = false
	world.add_child(shell)
	rv.vehicle_impact.connect(rv.record_impact)
	return rv

func advance(seconds: float) -> void:
	for tick in ceili(seconds * Engine.physics_ticks_per_second):
		await physics_frame

func wait_for_impact(rv: ObservedChassis) -> bool:
	for tick in 2 * Engine.physics_ticks_per_second:
		await physics_frame
		if not rv.impacts.is_empty(): return true
	return false

func run() -> void:
	await test_offset_point_velocity()
	world.free()
	await test_tree()
	world.free()
	await test_monster()
	world.free()
	await test_landing()
	world.free()
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: RV tree speed and damage, Raker contact arguments, and suspension landing damage")
	quit(0 if failures.is_empty() else 1)

func test_offset_point_velocity() -> void:
	var rv := spawn_rv()
	rv.set_physics_process(false)
	rv.rotation.y = 0.6
	rv.center_of_mass = Vector3(0.8, -0.5, 1.0)
	rv.linear_velocity = Vector3(4, 0, 2)
	rv.angular_velocity = Vector3(0, 1.5, 0)
	await advance(0.1)
	check(rv.point_velocity_sample.size() == 2, "A rotating, off-centre RV publishes a direct point velocity sample")
	if rv.point_velocity_sample.size() == 2:
		check(rv.point_velocity_sample[0].is_equal_approx(rv.point_velocity_sample[1]), "Shared point velocity agrees with the physics body at an off-centre point")
	world.set_meta("entity_domain", true)
	rv.linear_velocity = Vector3(4, 0, 2)
	rv.angular_velocity = Vector3(0, 1.5, 0)
	var center := rv.to_global(rv.center_of_mass)
	var socket := rv.get_node("BatterySocket") as BatterySocket
	check(socket.installed_battery != null, "The production socket has a battery to drop")
	socket.drop_battery()
	var battery := WorldEntities.get_container(rv).get_child(0) as Item
	if battery != null:
		var drop_velocity := rv.linear_velocity + rv.angular_velocity.cross(battery.global_position - center)
		check(battery.linear_velocity.is_equal_approx(drop_velocity), "A dropped battery inherits velocity about the loaded RV's center of mass")
	var player := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	world.add_child(player)
	var exit_at := rv.to_global(Vector3(4, 1, -1))
	check(player.enter_seat_mode(rv.get_node("DriverSeat")), "A production driver can enter the seat")
	player.exit_seat_mode(exit_at)
	var exit_velocity := rv.linear_velocity + rv.angular_velocity.cross(exit_at - center)
	check(player.velocity.is_equal_approx(exit_velocity), "Seat exit inherits velocity about the loaded RV's center of mass")

func test_tree() -> void:
	var rv := spawn_rv()
	var tree := TREE.instantiate() as Node3D
	tree.position.z = 2.0 * TreeImpact.BUMPER_POSITION.z
	world.add_child(tree)
	await advance(1.0)
	var health_before := rv.get_engine().health
	var retained := TreeImpact.retained_for(tree)
	rv.linear_velocity = Vector3.FORWARD * lerpf(TreeImpact.MIN_SPEED, rv.max_speed, 0.25)
	check(await wait_for_impact(rv), "The RV reports a tree impact")
	await physics_frame
	var debris := world.get_node_or_null("TreeDebris")
	check(not tree.visible and debris != null and debris.get_child(0) is TreeFall, "The struck tree topples")
	check(rv.impacts.size() == 1 and rv.impacts[0].kind == "tree", "One tree charges one tree impact")
	if rv.impacts.is_empty(): return
	var event := rv.impacts[0]
	var expected_loss := rv.incoming_speed * (1.0 - retained)
	check(rv.incoming_speed >= TreeImpact.MIN_SPEED and is_equal_approx(rv.retained_speed, rv.incoming_speed * retained), "The RV retains the trunk's share of its measured incoming speed")
	check(is_equal_approx(event.loss, expected_loss), "The tree event reports the measured speed loss")
	check(is_equal_approx(health_before - rv.get_engine().health, VehicleImpact.damage(expected_loss, "tree")), "The tree's speed loss is charged to engine durability")

func test_monster() -> void:
	var rv := spawn_rv()
	var body := RAKER.instantiate() as Raker
	var max_health := body.max_health
	var monster_name := body.monster_name
	body.set_script(ContactRaker)
	var raker := body as ContactRaker
	raker.max_health = max_health
	raker.monster_name = monster_name
	raker.position.z = 2.0 * TreeImpact.BUMPER_POSITION.z
	world.add_child(raker)
	raker.set_physics_process(false)
	rv.target = raker
	await advance(1.0)
	var speed := lerpf(raker.vehicle_damage_min_speed, raker.vehicle_knockdown_min_approach_speed, 0.5)
	rv.linear_velocity = Vector3.FORWARD * speed
	check(await wait_for_impact(rv), "A rigid Raker contact settles a monster impact")
	await advance(0.2)
	check(not rv.expected_contacts.is_empty(), "The physics solver reported Raker contacts")
	check(raker.received == rv.expected_contacts, "Every Raker call receives this RV, the reversed solver normal, and the solver contact point in order")
	check(raker.current_health < raker.max_health, "The forwarded Raker contact applies production monster damage")
	check(rv.impacts.size() == 1 and rv.impacts[0].kind == "monster", "Multiple contact points charge only one monster impact")

func test_landing() -> void:
	var rv := spawn_rv()
	await advance(1.0)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	world.add_child(ground)
	var health_before := rv.get_engine().health
	rv.gravity_scale = 1.0
	rv.linear_velocity = Vector3.DOWN * rv.max_speed * 0.10
	check(await wait_for_impact(rv), "The suspension reports a ground impact on landing")
	await advance(0.3)
	var paid := 0.0
	var loss := 0.0
	for event in rv.impacts:
		check(event.kind == "ground", "Landing reports ground impact only")
		paid += event.damage
		loss = maxf(loss, event.loss)
		var damaged := 0
		for slot in event.before.size():
			var before: float = event.before[slot]
			var after: float = event.after[slot]
			if is_equal_approx(before, after): continue
			damaged += 1
			var punctures: bool = event.damage >= minf(before, rv.handling_profile.tire_impact_puncture_damage)
			var expected := 0.0 if punctures else before - float(event.damage)
			check(is_equal_approx(after, expected), "The struck tire pays the suspension event's damage (%.4f to %.4f, expected %.4f)" % [before, after, expected])
		check(damaged == 1, "Each suspension payment is routed to one tire")
	check(paid > 0.0 and is_equal_approx(paid, VehicleImpact.damage(loss, "ground")), "One landing pays the cumulative speed-loss budget once")
	check(is_equal_approx(rv.get_engine().health, health_before), "A tire-only landing leaves engine durability intact (%.4f to %.4f)" % [health_before, rv.get_engine().health])
