extends SceneTree
## RV impact damage from yielding scenery, a stationary Raker, and level ground.
const RV := preload("res://rv/new_rv.tscn")
const TREE := preload("res://world/roadside_kit/tree.tscn")
const RAKER := preload("res://enemies/raker.tscn")

class YieldingContactStep extends PhysicsDirectBodyState3DExtension:
	## Fixes the solver report so the same contacts can be replayed in either order.
	var colliders: Array[Node]
	var velocity := Vector3.ZERO
	var pose := Transform3D.IDENTITY

	func _get_contact_count() -> int:
		return colliders.size()

	func _get_contact_collider_object(index: int) -> Object:
		return colliders[index]

	func _get_contact_collider_shape(_index: int) -> int:
		return 0

	func _get_contact_local_shape(_index: int) -> int:
		return -1

	func _get_contact_local_normal(_index: int) -> Vector3:
		return Vector3.BACK

	func _get_contact_local_position(_index: int) -> Vector3:
		return pose * TreeImpact.BUMPER_POSITION

	func _get_contact_local_velocity_at_position(_index: int) -> Vector3:
		return velocity

	func _get_transform() -> Transform3D:
		return pose

	func _get_center_of_mass() -> Vector3:
		return Vector3.ZERO

	func _get_linear_velocity() -> Vector3:
		return velocity

	func _set_linear_velocity(value: Vector3) -> void:
		velocity = value

	func _get_angular_velocity() -> Vector3:
		return Vector3.ZERO

	func _get_step() -> float:
		return 1.0 / Engine.physics_ticks_per_second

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
	test_leaning_tree()
	world.free()
	await test_yielding_contact_order()
	await test_monster()
	world.free()
	await test_landing()
	world.free()
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: RV yielding speed and damage, Raker contact arguments, and suspension landing damage")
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
	var expected_damage := VehicleImpact.damage(expected_loss, "tree")
	check(is_equal_approx(event.damage, expected_damage), "A tree hit alone still charges damage from its full speed loss")
	check(is_equal_approx(health_before - rv.get_engine().health, expected_damage), "The tree's speed loss is charged to engine durability")

func test_leaning_tree() -> void:
	var source := MeshInstance3D.new()
	source.mesh = ForestMeshes.tree(BiomeCatalog.mesh_kind(0, TreeSpecies.Health.HALF_BURIED, 0))
	var bury := 3.5
	source.set_meta("bury", bury)
	source.transform = Transform3D(Basis(Vector3.FORWARD, 0.35).scaled_local(Vector3(3, 16, 3)), Vector3(50, -bury, 20))
	world.add_child(source)
	var path: PackedVector3Array = source.mesh.get_meta("trunk_leader")
	var break_y := source.global_position.y + bury + TreeFall.BREAK_HEIGHT
	var fall := TreeFall.spawn(source, Vector3.FORWARD * TreeImpact.MIN_SPEED)
	check(fall.wood_bodies.size() > 1, "A half-buried trunk yields several logs")
	check(absf(fall.stump.global_position.y - break_y) < 0.001, "The break clears the buried root")
	var previous := fall.stump.global_position
	for body in fall.wood_bodies:
		var shape := body.find_children("*", "CollisionShape3D", false, false)[0] as CollisionShape3D
		var length := (shape.shape as CylinderShape3D).height
		# Read the cut planes from the wood in the original mesh's coordinates.
		# A log spanning the fork has one end on each of the two trunk axes.
		var low := INF
		var high := -INF
		for child in body.get_children():
			if not child is MeshInstance3D or not child.mesh is ArrayMesh: continue
			var to_source: Transform3D = source.global_transform.affine_inverse() * child.global_transform
			for point: Vector3 in child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var height := (to_source * point).y
				low = minf(low, height)
				high = maxf(high, height)
		check(low < high, "Each log contains cut timber")
		if low >= high: continue
		var start := source.to_global(_trunk_at(path, low))
		var end := source.to_global(_trunk_at(path, high))
		check(start.distance_to(previous) < 0.001, "Log sections meet at the exposed trunk cuts")
		check(shape.global_basis.y.angle_to(end - start) < 0.001, "Log collision follows the lean and bend")
		var half := shape.global_basis.y * length * 0.5
		check((shape.global_position - half).distance_to(start) < 0.001 and (shape.global_position + half).distance_to(end) < 0.001,
			"The cylinder spans the two cut centres")
		previous = end

func _trunk_at(path: PackedVector3Array, height: float) -> Vector3:
	if height <= path[0].y: return Vector3.UP * height
	return path[0].lerp(path[1], inverse_lerp(path[0].y, path[1].y, height))

func test_yielding_contact_order() -> void:
	var tree_first := await run_yielding_step(false)
	var fence_first := await run_yielding_step(true)
	if tree_first.is_empty() or fence_first.is_empty(): return
	check(is_equal_approx(tree_first.tree, fence_first.tree), "Tree damage is independent of contact order")
	check(is_equal_approx(tree_first.fence, fence_first.fence), "Fence post damage is independent of contact order")
	check(is_equal_approx(tree_first.total, fence_first.total), "Total engine damage is independent of contact order")

func run_yielding_step(fence_first: bool) -> Dictionary:
	var rv := spawn_rv()
	await advance(1.0)
	var tree := TREE.instantiate() as Node3D
	world.add_child(tree)
	var trunk := tree.find_children("*", "StaticBody3D", true, false)[0]
	var fence := BreakableProps.new()
	var post := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = ScatterMeshes.solid(&"fence_0").size
	post.shape = box
	fence.add_child(post)
	world.add_child(fence)

	var tree_retained := TreeImpact.retained_for(tree)
	var fence_retained := TreeImpact.retained_for(fence)
	var incoming_speed := rv.max_speed
	var health_before := rv.get_engine().health
	var state := YieldingContactStep.new()
	state.pose = rv.global_transform
	state.colliders.assign([fence, trunk] if fence_first else [trunk, fence])
	rv._impact.set_incoming_linear_velocity(Vector3.FORWARD * incoming_speed)
	rv._impact.resolve_contacts(rv, state)
	var retained_speed := state.velocity.dot(Vector3.FORWARD)
	state.free()
	var total_damage := health_before - rv.get_engine().health
	var events := rv.impacts
	# Both contacts and their deferred debris belong to this isolated step.
	world.free()

	check(is_equal_approx(retained_speed, incoming_speed * tree_retained * fence_retained), "Both yielding contacts apply their speed retention")
	check(events.size() == 2, "A tree and fence post each report one impact in the same step")
	if events.size() != 2: return {}
	var tree_event := events[1 if fence_first else 0]
	var fence_event := events[0 if fence_first else 1]
	var measured_loss := incoming_speed - retained_speed
	var tree_weight := 1.0 - tree_retained
	var fence_weight := 1.0 - fence_retained
	var expected_tree_loss := measured_loss * tree_weight / (tree_weight + fence_weight)
	var expected_fence_loss := measured_loss - expected_tree_loss
	check(is_equal_approx(tree_event.loss, expected_tree_loss), "The tree receives its proportional share of the step's measured loss")
	check(is_equal_approx(fence_event.loss, expected_fence_loss), "The fence post receives its proportional share of the step's measured loss")
	check(is_equal_approx(tree_event.damage, VehicleImpact.damage(expected_tree_loss, "tree")), "Tree damage uses its allocated loss")
	check(is_equal_approx(fence_event.damage, VehicleImpact.damage(expected_fence_loss, "tree")), "Fence post damage uses its allocated loss")
	check(is_equal_approx(total_damage, float(tree_event.damage) + float(fence_event.damage)), "Engine durability pays both impact charges")
	return {"tree": tree_event.damage, "fence": fence_event.damage, "total": total_damage}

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
