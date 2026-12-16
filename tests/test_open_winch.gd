extends SceneTree
## A generated river bank with the target tree in the next tile. Move the
## pedestrian between marks, then use the actual three-metre interaction ray.
const Preview := preload("res://tests/playgrounds/grid_streaming_playground.tscn")
const Wait := preload("res://tests/support/test_wait.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures:
		failures.append(message)
		push_error("FAIL: " + message)

func run() -> void:
	var stage := Preview.instantiate()
	stage.destination = stage.BOOKMARKS.Winch
	root.add_child(stage)
	current_scene = stage
	var ready := await Wait.until(self, func(): return stage.driving and stage.window_ready(), 110000, true)
	check(ready, "Winch bookmark loads")
	if ready: await _rescue(stage)
	stage.queue_free()
	for i in 10: await process_frame
	if failures.is_empty(): print("PASS: Open winch recovery, steering, anchor loss and reverse escape")
	quit(int(not failures.is_empty()))

func _seconds(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second): await physics_frame

func _key(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
	await process_frame
	await physics_frame

func _tap(action: StringName) -> void:
	await _key(action, true)
	await _key(action, false)

func _aim(player: CharacterBody3D, point: Vector3, offset: Vector3) -> void:
	player.global_position = point + offset - Vector3.UP
	player.velocity = Vector3.ZERO
	await _seconds(0.2)
	player.camera.look_at(point)
	player.interaction.force_raycast_update()

func _rescue(stage: Node3D) -> void:
	var rv: Chassis = stage.rv
	var winch := rv.winch
	var player: CharacterBody3D = stage.driver
	var seat := rv.get_node("DriverSeat")
	var start := rv.global_position
	var target := winch._find_anchor()
	check(target != null, "Accessible anchor ahead")
	if target == null: return
	var trunk := target.get_parent() as ForestTrunks
	var tree := winch._point(target)
	var field: OpenWorldField = stage.stream.field
	check(field.tiles.at(start, field.profile) != field.tiles.at(tree, field.profile), "Anchor belongs to a neighbouring tile")
	rv.set_gear(1)
	rv.set_handbrake(false)
	Input.action_press("move_forward")
	await _seconds(RecoveryWinch.DIG_TIME + 1.0)
	var stuck := rv.global_position
	await _seconds(1.0)
	Input.action_release("move_forward")
	print("WINCH dig_m=", start.distance_to(stuck), " creep_m=", stuck.distance_to(rv.global_position), " tree=", tree)
	check(winch.bogged and stuck.distance_to(rv.global_position) < 0.05, "Sustained wheelspin bogs the RV")
	rv.set_handbrake(true)
	await _seconds(0.5)
	await _tap("interact")
	check(player.seated_in == null, "Exit driver's seat")
	check(player.interaction._recovery_message.is_empty(), "Exit E does not also use the cab speaker")
	var aisle := player.global_position
	await _aim(player, winch.global_position, Vector3.FORWARD * 1.8)
	check(player.interaction.get_collider() == winch, "Can target bumper winch")
	await _tap("interact")
	check(winch.carrier == player, "Take hook on foot")
	await _aim(player, tree, Vector3.BACK * 1.7)
	check(player.interaction.get_collider() == trunk, "Can target tree")
	await _tap("interact")
	check(winch.anchor == target, "Latch correct trunk in compound")
	if not winch.linked(): return
	var original := winch.length
	player.global_position = aisle
	player.velocity = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	await _seconds(0.2)
	seat.interact_hold(player)
	await _key("interact", true)
	await _seconds(0.5)
	await _key("interact", false)
	check(rv.is_player_driving and winch.length == original, "Handbrake interlock and long E stays seated")
	await _tap("interact")
	check(player.seated_in == null and winch.linked(), "Tap E leaves seat while line remains hooked")
	seat.interact_hold(player)
	rv.set_engine_running(false)
	rv.set_gear(0)
	rv.set_handbrake(false)
	var power := rv.current_power
	await _key("interact", true)
	await _seconds(2.0)
	check(winch.tension > 0 and winch.tension <= RecoveryWinch.MAX_FORCE and rv.current_power < power, "Bounded electric pull with engine off")
	await _key("interact", false)
	var paused := winch.length
	await _seconds(0.5)
	check(paused < original and winch.length == paused and winch.linked() and winch.tension == 0, "Letting go stops motor without disconnecting")
	await _key("interact", true)
	await _seconds(6.2)
	print("WINCH pull_m=", stuck.distance_to(rv.global_position), " battery_used=", power-rv.current_power, " left_m=", winch.length)
	check(not winch.bogged and stuck.distance_to(rv.global_position) > RecoveryWinch.BREAKOUT, "Winch alone frees the RV")
	rv.set_engine_running(true)
	rv.set_gear(1)
	Input.action_press("move_forward", 0.5)
	Input.action_press("move_left")
	await _seconds(0.45)
	check(rv.throttle_input > 0 and rv.steering > 0 and winch.linked() and rv.is_player_driving, "Can assist with steering and throttle")
	Input.action_release("move_left")
	await _key("interact", false)
	await _tap("place_equipment")
	var restart := rv.global_position
	await _seconds(1.1)
	Input.action_release("move_forward")
	check(not winch.linked() and restart.distance_to(rv.global_position) > 0.4, "Unhook and drive on")
	rv.set_handbrake(true)
	await _seconds(1.0)
	await _tap("interact")
	await _faults(stage, target)

func _faults(stage: Node3D, target: CollisionShape3D) -> void:
	var rv: Chassis = stage.rv
	var winch := rv.winch
	var tree := winch._point(target)
	var trunk := target.get_parent() as ForestTrunks
	var player: CharacterBody3D = stage.driver
	rv.set_engine_running(false)
	winch.take(player)
	winch.attach(target)
	check(winch.linked(), "Reattach on foot")
	var obstruction := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	obstruction.add_child(shape)
	stage.add_child(obstruction)
	obstruction.global_position = winch.global_position.lerp(tree, 0.5)
	await _seconds(0.15)
	check(not winch.linked() and not winch._clear(target), "Obstruction drops cable and prevents reattachment")
	obstruction.queue_free()
	await _seconds(0.1)
	winch.take(player)
	winch.attach(target)
	check(winch.linked(), "Reconnect after obstruction clears")
	var charge := rv.current_power
	rv.current_power = 0.0
	await _seconds(0.1)
	check(not winch.linked(), "Power loss releases line")
	rv.current_power = charge
	winch.take(player)
	winch.attach(target)
	check(winch.linked(), "Reconnect after charging")
	var index := -1
	for id in trunk.get_shape_owners():
		if trunk.shape_owner_get_owner(id) == target: index = trunk.shape_owner_get_shape_index(id, 0)
	trunk.vehicle_tree_impact(index, Vector3.FORWARD)
	await _seconds(0.2)
	check(not winch.linked() and not winch._clear(target), "Fallen tree cannot retain or accept hook")
	check(winch._find_anchor() == null, "No alternate rescue tree in this approach")
	rv.get_node("DriverSeat").interact_hold(player)
	rv.set_engine_running(true)
	rv.set_gear(-1)
	rv.set_handbrake(false)
	var start := rv.global_position
	Input.action_press("move_forward")
	await _seconds(6.0)
	Input.action_release("move_forward")
	print("WINCH reverse_m=", rv.global_position.z - start.z)
	check(not winch.bogged and rv.global_position.z > start.z + 3, "Without a tree the RV can reverse out")
