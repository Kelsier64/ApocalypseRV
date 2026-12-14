extends SceneTree

var failures: Array[String] = []
var step_delta := 1.0 / Engine.physics_ticks_per_second
var world: Node3D
var rv: Node3D
var player: CharacterBody3D
var monster: CharacterBody3D
var monster_scene: PackedScene = preload("res://enemies/raker.tscn")

func _init() -> void:
	_run.call_deferred()

func _tick() -> void:
	# move_and_slide chooses its delta from Engine.is_in_physics_frame().
	# Keep manual actor steps in the fixed physics phase, not variable render frames.
	await physics_frame

# Legacy loop counts describe 60 Hz durations; retain their real-time budget.
func _frames(count: int) -> int:
	return ceili(count / (60.0 * step_delta))

func _run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	var vehicle: Node3D = load("res://rv/new_rv.tscn").instantiate()
	world.add_child(vehicle)
	rv = vehicle.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	rv.position.y = 1.2
	player = load("res://player/player.tscn").instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	# This suite tests carrying and roof destruction, not lethal grab outcomes.
	player.max_player_health = 10000.0
	player.current_player_health = 10000.0
	player.grab_control.immunity = 1000.0
	var roof_ladder: Node3D = rv.get_node("RoofLadder")
	player.global_position = roof_ladder.climb_point(0.0) - Vector3.UP * 0.25
	player.rotation.y = roof_ladder.global_rotation.y
	await _tick()
	Input.action_press("move_forward")
	var climbed := false
	var reached_roof := false
	var rung_heard := false
	var top_released := false
	var top_steered := false
	for i in _frames(240):
		if climbed:
			rv.position.z -= 4.8 * step_delta
			rv.rotate_y(0.18 * step_delta)
		await _tick()
		player._physics_process(step_delta)
		if preload("res://tests/support/monster_sound_probe.gd").playing(root.get_node("Sfx"), player.footsteps.RUNG) > 0:
			rung_heard = true
		climbed = climbed or player.locomotion_state == player.LocomotionState.CLIMBING
		if player.ladder_transition == player.LadderTransition.TOP:
			if not top_released:
				Input.action_release("move_forward")
				top_released = true
			elif player.ladder_top_input_ready and not top_steered:
				Input.action_press("move_back")
				top_steered = true
		if climbed and player.locomotion_state == player.LocomotionState.NORMAL:
			reached_roof = top_steered and player.is_on_floor() and absf(roof_ladder.to_local(player._climb_feet()).y - roof_ladder.climb_height) < .15
			print("Player top-out: ", player.position)
			break
	Input.action_release("move_forward")
	Input.action_release("move_back")
	_expect(climbed, "Player enters climbing at the actual interior roof ladder.")
	_expect(rung_heard, "The production climb makes metal rung contacts on the moving ladder.")
	_expect(reached_roof, "Player reaches the actual RV roof with collisions enabled.")
	_expect(not player.body_collision_shape.disabled, "Player capsule remains active after top-out.")
	for i in _frames(5):
		await _tick()
		player._physics_process(step_delta)
	var roof_anchor: Vector3 = rv.to_local(player.global_position)
	for i in _frames(60):
		rv.position.z -= 7.2 * step_delta
		rv.rotate_y(0.3 * step_delta)
		await _tick()
		player._physics_process(step_delta)
	_expect(rv.to_local(player.global_position).distance_to(roof_anchor) < 0.12, "Idle player stays on the roof through driving and steering.")
	# Exercise actual VehicleBody integration as well as scripted transforms.
	rv.freeze = false
	rv.gravity_scale = 0.0
	rv.linear_velocity = Vector3(0, 0, -6)
	rv.angular_velocity = Vector3(0, 0.12, 0)
	roof_anchor = rv.to_local(player.global_position)
	for i in _frames(60):
		await _tick()
		player._physics_process(step_delta)
	_expect(rv.to_local(player.global_position).distance_to(roof_anchor) < 0.2, "Player also follows a physics-driven VehicleBody without double platform motion.")
	rv.freeze = true
	rv.linear_velocity = Vector3.ZERO
	rv.angular_velocity = Vector3.ZERO
	rv.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.2, 0))

	# Verify both actor controllers carry a point through translation AND turning.
	monster = monster_scene.instantiate()
	world.add_child(monster)
	monster.set_physics_process(false)
	player.position = Vector3(0, 3.7, 0)
	monster.position = Vector3(2.65, 1.0, -3.0)
	monster.rotation.y = PI / 2.0
	climbed = false
	reached_roof = false
	for i in _frames(300):
		if climbed:
			rv.position.z -= 4.8 * step_delta
			rv.rotate_y(0.18 * step_delta)
			player.global_position = rv.to_global(Vector3(0, 2.5, 0))
		await _tick()
		monster._physics_process(step_delta)
		climbed = climbed or monster.locomotion_state == monster.LocomotionState.CLIMBING
		if climbed and monster.locomotion_state == monster.LocomotionState.NORMAL:
			var local: Vector3 = rv.to_local(monster.global_position)
			reached_roof = local.y > 2.1 and local.x < 2.0
			print("Monster top-out: ", monster.position)
			break
	_expect(climbed, "Monster autonomously grabs actual RV wall to pursue roof player.")
	_expect(reached_roof, "Monster autonomously reaches the actual RV roof.")
	# Floor snapping can omit slide collisions while an actor is already standing.
	# A roof actor must retain the carrier even when it has no walking input.
	monster.move_speed = 0.0
	for i in _frames(60):
		await _tick()
		monster._physics_process(step_delta)
	# Ramp the speed gently so this tests support, not an intentional jerk-induced slide.
	for i in _frames(60):
		var ramp := float(i + 1) / _frames(60)
		rv.position += -rv.basis.z * (4.0 * step_delta) * ramp
		rv.rotate_y(0.12 * step_delta * ramp)
		player.global_position = rv.to_global(Vector3(0, 2.5, 0))
		await _tick()
		monster._physics_process(step_delta)
	var monster_anchor: Vector3 = rv.to_local(monster.global_position)
	for i in _frames(180):
		rv.position += -rv.basis.z * (4.0 * step_delta)
		rv.rotate_y(0.12 * step_delta)
		player.global_position = rv.to_global(Vector3(0, 2.5, 0))
		await _tick()
		monster._physics_process(step_delta)
	_expect(rv.to_local(monster.global_position).distance_to(monster_anchor) < 0.2, "Monster retains real roof support through sustained translation and turns.")
	monster.move_speed = 2.5
	player.position = Vector3(20, 10, 0)
	monster.position = Vector3(25, 10, 0)
	for actor in [player, monster]:
		rv.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.2, 0))
		if actor == player:
			actor._exit_climb_to_normal()
			actor.climb_reenter_cooldown_remaining = 0.0
			actor.global_position = roof_ladder.climb_point(0.0) - Vector3.UP * 0.25
			actor.rotation.y = roof_ladder.global_rotation.y
			_expect(actor.begin_ladder_climb(roof_ladder), "Carrier release fixture attaches to an actual production ladder.")
		else:
			actor.position = Vector3(2.65, 2.0, 0)
			actor.rotation.y = PI / 2.0
			actor.locomotion_state = actor.LocomotionState.CLIMBING
			actor.active_climb_rv = rv
			actor.previous_climb_rv_transform = rv.global_transform
			actor.active_wall_normal = Vector3.RIGHT
		actor._sync_body_collision_to_locomotion()
		var anchor: Vector3 = rv.to_local(actor.global_position)
		for i in _frames(60):
			rv.position.z -= 7.2 * step_delta
			rv.rotate_y(0.3 * step_delta)
			await _tick()
			actor._apply_rv_delta_compensation()
		_expect(rv.to_local(actor.global_position).distance_to(anchor) < 0.08, "%s follows a turning RV without drifting." % actor.name)
		actor._abort_climb("test release")
		_expect(actor.velocity.length() > 5.0, "%s inherits vehicle velocity on release." % actor.name)
		_expect(not actor.body_collision_shape.disabled, "%s never disables its climbing capsule." % actor.name)
		actor.position = Vector3(20, 10, 0)

	# Seated players must move with the vehicle so pursuing monsters see them there.
	var seat: Node3D = rv.get_node("DriverSeat")
	player.enter_seat_mode(seat)
	rv.position += Vector3(3, 0, 4)
	player._physics_process(step_delta)
	_expect(player.global_position.is_equal_approx(seat.global_position), "Seated target follows the moving driver's seat.")
	player.exit_seat_mode(Vector3(20, 10, 0))
	# Full-body sweeps must stop at overhead obstacles while climbing.
	var obstruction := StaticBody3D.new()
	var obstruction_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 0.2, 3)
	obstruction_shape.shape = box
	obstruction.add_child(obstruction_shape)
	world.add_child(obstruction)
	obstruction.position = Vector3(20, 5, 0)
	player.position = Vector3(20, 3, 0)
	await _tick()
	var ceiling_collision = player._move_with_climb_collision(Vector3.UP * 4.0)
	_expect(ceiling_collision != null and player.position.y < 3.2, "Climbing body sweep cannot pass through an overhead obstacle.")
	obstruction.queue_free()
	player.position = Vector3(20, 10, 0)
	# Nearby equipment behind a wall cannot be damaged via chassis ancestry.
	rv.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.2, 0))
	var hidden := Item.new()
	hidden.freeze = true
	var hidden_shape := CollisionShape3D.new()
	var small := SphereShape3D.new()
	small.radius = 0.1
	hidden_shape.shape = small
	hidden.add_child(hidden_shape)
	rv.add_child(hidden)
	hidden.position = Vector3(1.3, 1.0, 0)
	monster.position = Vector3(2.5, 1.2, 0)
	monster.attack_timer = 0.0
	await _tick()
	_expect(not monster._has_attack_line_of_sight_to_target(hidden), "RV wall occludes interior equipment.")
	_expect(not monster._try_auto_attack_touching_targets(player, [], [hidden]), "Touch attack cannot bypass the occluding wall.")
	_expect(hidden.current_health == hidden.max_health, "Hidden equipment remains undamaged.")
	hidden.queue_free()
	# A roof monster must damage and eventually remove the supporting panel.
	rv.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.2, 0))
	player.enter_seat_mode(seat)
	monster.position = Vector3(0, 3.7, -3.5)
	monster.velocity = Vector3.ZERO
	monster.released_carrier_velocity = Vector3.ZERO
	monster.rv_support.clear()
	monster.attack_timer = 0.0
	var ceiling: RVStructurePanel = rv.get_node("RoofFront")
	var initial_health: float = ceiling.current_health
	for i in _frames(900):
		rv.position.z -= 2.4 * step_delta
		rv.rotate_y(0.06 * step_delta)
		await _tick()
		player._physics_process(step_delta)
		monster._physics_process(step_delta)
		if ceiling.is_destroyed:
			break
	_expect(ceiling.current_health < initial_health, "Monster damages roof above a seated driver.")
	_expect(ceiling.is_destroyed, "Repeated attacks destroy the actual supporting roof panel.")
	for i in _frames(45):
		await _tick()
		monster._physics_process(step_delta)
	_expect(rv.to_local(monster.global_position).y < 2.0, "Monster falls when its supporting roof is destroyed.")
	world.queue_free()
	await _tick()
	await _check_rv_departure()
	if failures.is_empty():
		print("PASS: moving RV climbing integration")
		quit(0)
	else:
		for failure in failures:
			push_error("FAIL: " + failure)
		quit(1)

func _check_rv_departure() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	_add_box(Vector3(150, 1, 150), Vector3.DOWN * 0.5)
	var shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	rv = shell.get_node("Chassis")
	rv.freeze = true
	rv.position.y = 1.2
	world.add_child(shell)
	rv.set_physics_process(false)
	var profile: RVHandlingProfile = rv.handling_profile
	var speed := profile.departure_safe_slide_speed * 1.75
	player = _spawn_departure_player(Vector3.ZERO)
	var seat: Node3D = rv.get_node("DriverSeat")
	await _tick()
	seat.interact_hold(player)
	_expect(seat.current_driver == player, "Departure fixture uses the production driver seat.")
	rv.linear_velocity = Vector3.BACK * speed
	var interact := InputEventAction.new()
	interact.action = &"interact"
	interact.pressed = true
	seat._unhandled_input(interact)
	await _departure_frames(_frames(30))
	_expect(player.seated_in == null and player.rv_support.rv == rv and player.current_player_health == player.max_player_health,
		"A single press leaves the driver on the moving RV without departure damage.")
	player.queue_free()
	await _tick()

	# Mount the same seat beside the deck edge so its existing exit search finds
	# the road. Neither the input nor the release path needs a new interaction.
	var deck: CollisionShape3D = rv.get_node("DeckCollision")
	seat.position.x = -deck.shape.size.x * 0.5 - 1.5 - 0.65
	rv.position.y = 0.2
	for departure_speed in [profile.departure_safe_slide_speed * 0.5, speed]:
		var road_position := Vector3(seat.global_position.x, -0.2, seat.global_position.z)
		player = _spawn_departure_player(road_position)
		await _departure_frames(_frames(12))
		_expect(player.is_on_floor(), "The exit fixture enters the seat after standing on the road.")
		seat.interact_hold(player)
		rv.linear_velocity = Vector3.BACK * departure_speed
		seat._unhandled_input(interact)
		_expect(player.seated_in == null and player.velocity.is_equal_approx(rv.linear_velocity),
			"Leaving the seat directly onto the road inherits the moving RV velocity.")
		var initial_health: float = player.current_player_health
		await _departure_frames(_frames(25))
		var health_after_landing: float = player.current_player_health
		_expect((health_after_landing < initial_health) == (departure_speed > profile.departure_safe_slide_speed),
			"Road contact at %.1f m/s applies damage only above the slide threshold." % departure_speed)
		await _departure_frames(_frames(65))
		_expect(is_equal_approx(player.current_player_health, health_after_landing) and player.released_carrier_velocity.is_zero_approx(),
			"Horizontal inertia settles and road contact only charges once.")
		player.queue_free()
		await _tick()

	rv.position.y = 1.2
	var roof: Node3D = rv.get_node("RoofFront")
	player = _spawn_departure_player(roof.global_position + Vector3.UP * 0.35 + Vector3.RIGHT * 1.6)
	await _departure_frames(_frames(25))
	_expect(player.rv_support.rv == rv, "Roof departure begins on actual RV support.")
	var wall_z: float = player.global_position.z + 4.4
	_add_box(Vector3(3.0, 5.0, 0.3), Vector3(3.6, 2.5, wall_z))
	Input.action_press("move_right")
	for i in _frames(42):
		rv.position.z += speed * step_delta
		await _departure_frames(1)
		if player.global_position.x > 2.65 and player.rv_support.rv == null: break
	Input.action_release("move_right")
	_expect(player.rv_support.rv == null and player.released_carrier_velocity.z > profile.departure_safe_wall_speed,
		"Walking off the moving roof inherits vehicle momentum.")
	var health_before_wall: float = player.current_player_health
	for i in _frames(36):
		await _departure_frames(1)
		if player.current_player_health < health_before_wall: break
	_expect(player.current_player_health < health_before_wall and not player.is_on_floor() and player.global_position.z < wall_z,
		"Off-vehicle momentum hits the wall before landing, without passing through it.")
	var health_after_wall: float = player.current_player_health
	await _departure_frames(_frames(80))
	_expect(is_equal_approx(player.current_player_health, health_after_wall), "The wall and subsequent landing charge at most once.")
	world.queue_free()
	await _tick()

func _add_box(size: Vector3, at: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collision := CollisionShape3D.new()
	collision.shape = box
	var body := StaticBody3D.new()
	body.position = at
	body.add_child(collision)
	world.add_child(body)

func _spawn_departure_player(at: Vector3) -> CharacterBody3D:
	var actor: CharacterBody3D = load("res://player/player.tscn").instantiate()
	actor.position = at
	world.add_child(actor)
	actor.set_physics_process(false)
	return actor

func _departure_frames(count: int) -> void:
	for i in count:
		await _tick()
		player.set_physics_process(false)
		player._physics_process(step_delta)

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
