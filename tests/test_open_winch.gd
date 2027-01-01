extends SceneTree
## A generated river bank with the target tree in the next tile. Move the
## pedestrian between marks, then use the actual three-metre interaction ray.
const Preview := preload("res://tests/playgrounds/grid_streaming_playground.tscn")
const Wait := preload("res://tests/support/test_wait.gd")
const Fixture := preload("res://tests/support/rv_handling_fixture.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures:
		failures.append(message)
		push_error("FAIL: " + message)

func run() -> void:
	_anchors()
	await _grounded()
	await _ground_anchor()
	await _gully()
	var stage := Preview.instantiate()
	stage.destination = stage.BOOKMARKS.Winch
	root.add_child(stage)
	current_scene = stage
	var ready := await Wait.until(self, func(): return stage.driving and stage.window_ready(), 110000, true)
	check(ready, "Winch bookmark loads")
	if ready: await _rescue(stage)
	stage.queue_free()
	for i in 10: await process_frame
	if failures.is_empty(): print("PASS: Winch recovery from mud, a gully and a grounded frame, anchors, the ground anchor, reverse escape, free placement, multiple mounts and rear pull")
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

## Stand on the ground beside a winch, clear of the vehicle's path.
func _stand(player: CharacterBody3D, winch: RecoveryWinch, offset: Vector3) -> void:
	var at := winch.global_position + offset
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 3.0, 1, [player.get_rid(), winch.rv.get_rid()])
	var ground := player.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not ground.is_empty(), "Ground beside the winch")
	if ground.is_empty(): return
	player.global_position = ground.position + Vector3.UP * 0.05
	player.velocity = Vector3.ZERO
	player.camera.look_at(winch.global_position)

func _approach(player: CharacterBody3D, winch: RecoveryWinch, offset: Vector3) -> void:
	# A teleport reads as a very fast kinematic move, so do not let it touch the RV.
	var layer := player.collision_layer
	player.collision_layer = 0
	await physics_frame
	_stand(player, winch, offset)
	for i in 3: await physics_frame
	player.collision_layer = layer
	await _reel(player, winch, offset, 0.2)
	player.interaction.force_raycast_update()
	check(player.interaction.get_collider() == winch, "Can target the winch from beside the bumper")

## Walk along with the moving bumper, as the operator would.
func _reel(player: CharacterBody3D, winch: RecoveryWinch, offset: Vector3, seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		_stand(player, winch, offset)
		await physics_frame

## Which solid things take the hook. The player has to be able to tell by looking.
func _anchors() -> void:
	for path in ["roadside_kit/pole", "roadside_kit/streetlight", "starting_shelter/reused_wreck", "roadside_pois/wreck_0"]:
		var scene := (load("res://world/%s.tscn" % path) as PackedScene).instantiate()
		root.add_child(scene)
		var holds := 0
		for body: StaticBody3D in scene.find_children("*", "StaticBody3D", true, false):
			for index in body.get_shape_owners().size():
				if RecoveryWinch.target_shape(body, index) != null: holds += 1
		check(holds > 0, path + " can hold the hook")
		scene.free()
	var loose := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	loose.add_child(shape)
	root.add_child(loose)
	check(RecoveryWinch.target_shape(loose, 0) == null, "An untagged solid does not take the hook")
	loose.free()
	for layer in ScatterCatalog.layers():
		check(not layer.anchor or layer.solid, "Scatter anchors have a collider")

func _post(stage: Node3D, at: Vector3) -> CollisionShape3D:
	var post := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	post.add_child(shape)
	post.add_to_group(RecoveryWinch.ANCHORS)
	stage.add_child(post)
	post.global_position = at
	return shape

## Run the motor with the operator carried along above the bumper, out of the way.
## Returns the highest tension.
func _hold(winch: RecoveryWinch, player: CharacterBody3D, seconds: float, stop := true) -> float:
	var peak := 0.0
	var layer := player.collision_layer
	player.collision_layer = 0
	player.global_position = winch.global_position + Vector3.UP * 4.0
	winch.toggle_motor(player)
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		player.global_position = winch.global_position + Vector3.UP * 4.0
		player.velocity = Vector3.ZERO
		await physics_frame
		peak = maxf(peak, winch.tension)
	if stop and is_instance_valid(winch._operator): winch.toggle_motor(player)
	player.collision_layer = layer
	await physics_frame
	return peak

func _prompt(player: CharacterBody3D) -> String:
	await physics_frame
	await physics_frame
	return player.interaction.repair_label.text

## A ridge between the tyres carries the frame, so the wheels hang free.
func _grounded() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	(Fixture.ground(stage).get_child(0) as CollisionShape3D).shape.size.x = 2.2
	var rv := PlaygroundStage.parked_rv(stage, Vector3.UP * 0.6)
	var player := Fixture.player(stage, Vector3(0, 1.2, 12))
	await _seconds(2.0)
	var winch := rv.winch
	var post := _post(stage, winch.global_position - rv.global_basis.z.slide(Vector3.UP).normalized() * 8.0)
	await _seconds(0.1)
	winch.take(player)
	winch.attach(post, post.global_position)
	check(winch.linked(), "Hook an anchor ahead of a grounded RV")
	var start := rv.global_position
	var peak := await _hold(winch, player, 5.0)
	print("WINCH grounded_m=", start.distance_to(rv.global_position), " tension=", peak, " line=", winch.length)
	check(start.distance_to(rv.global_position) > 0.5 and peak > 0.0 and peak <= RecoveryWinch.MAX_FORCE, "The winch drags a grounded frame")
	var gap := winch.global_position.distance_to(winch._point()) - winch.length
	check(gap <= RecoveryWinch.MAX_FORCE / RecoveryWinch.STIFFNESS + 0.05, "A stalled drum stores no extra pull")
	await _seconds(0.1)
	check(rv.physics_material_override == null and rv.handbrake, "The frame grips again when the motor stops")
	stage.queue_free()
	await process_frame

func _holds_anchor(player: Node) -> bool:
	return player.inventory.active_item().get("scene_path") == GroundAnchor.SCENE

func _planted() -> Array[Node]:
	return get_nodes_in_group(Groups.ITEMS).filter(func(item): return item is GroundAnchor and not item.is_queued_for_deletion())

## Nothing stands in reach of a grounded RV, so the player makes an anchor.
func _ground_anchor() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var ground := Fixture.ground(stage)
	(ground.get_child(0) as CollisionShape3D).shape.size.x = 2.2
	var rv := PlaygroundStage.parked_rv(stage, Vector3.UP * 0.6)
	var player := Fixture.player(stage, Vector3(0, 1.2, 12))
	await _seconds(2.0)
	var winch := rv.winch
	var spot := winch.global_position - rv.global_basis.z.slide(Vector3.UP).normalized() * RecoveryWinch.REACH * 0.8
	spot = Vector3(0, 0, spot.z)
	check(player.add_item("Ground Anchor", false, GroundAnchor.SCENE) and _holds_anchor(player), "Carry an anchor")
	await _aim(player, spot, Vector3(0, 1.7, 1.2))
	await _key("interact", true)
	await _seconds(0.5)
	check(_holds_anchor(player) and _planted().is_empty() and not player.hammering, "Hard ground refuses the anchor")
	await _key("interact", false)
	ground.set_meta(FootstepSurface.META, "grass")
	await _key("interact", true)
	await _seconds(GroundAnchor.BLOW_SECONDS * 2.0)
	check(not _holds_anchor(player) and _planted().size() == 1 and player.hammering, "Holding E hammers the anchor in")
	check(_planted().size() == 1 and not _planted()[0].holds() and not _planted()[0].can_pickup(player), "A half-driven anchor holds nothing")
	await _key("interact", false)
	await _seconds(0.1)
	check(_holds_anchor(player) and _planted().is_empty() and not player.hammering, "Letting go early takes the anchor back")
	await _key("interact", true)
	await _seconds(GroundAnchor.BLOWS * GroundAnchor.BLOW_SECONDS + 0.2)
	await _key("interact", false)
	check(_planted().size() == 1 and _planted()[0].holds() and not player.hammering, "The last blow seats the anchor")
	if _planted().size() != 1: return
	var anchor := _planted()[0] as GroundAnchor
	winch.take(player)
	player.interaction._winch = winch
	await _aim(player, anchor.to_global(GroundAnchor.EYE), Vector3.BACK * 1.2)
	check(player.interaction.get_collider() == anchor, "Can target the driven anchor")
	await _tap("interact")
	check(winch.linked() and winch.anchor.get_parent() == anchor, "E hooks the anchor: " + winch._notice)
	check(not anchor.can_pickup(player), "A hooked anchor stays in the ground")
	var start := rv.global_position
	var seat := anchor.global_transform
	await _hold(winch, player, 5.0)
	print("WINCH ground_anchor_m=", start.distance_to(rv.global_position), " line=", winch.length)
	check(start.distance_to(rv.global_position) > 0.5 and anchor.global_transform == seat, "The anchor holds while the RV moves")
	await _hold(winch, player, 0.3, false)
	check(winch.reeling() and winch._readout().begins_with("Reeling"), "The motor starts again from where it stopped")
	player.global_position = Vector3(0, 0.05, winch.global_position.z - RecoveryWinch.LEASH - 1.0)
	await _seconds(0.1)
	check(not winch.reeling() and winch.linked() and rv.handbrake, "The motor stops when its operator walks off")
	rv.axis_lock_linear_z = true
	await _hold(winch, player, 2.0, false)
	check(winch.reeling() and winch._readout().begins_with("Stalled"), "A vehicle that will not budge reads as stalled: " + winch._readout())
	rv.axis_lock_linear_z = false
	winch.toggle_motor(player)
	winch.release()
	await _aim(player, anchor.to_global(GroundAnchor.EYE), Vector3.BACK * 1.2)
	await _key("place_equipment", true)
	await _seconds(2.2)
	await _key("place_equipment", false)
	check(_holds_anchor(player) and _planted().is_empty(), "Hold F takes the anchor back for another pull")
	# Set down with F it only stands there. E hammers it in even with the hook in hand.
	await _aim(player, spot, Vector3(0, 1.7, 1.2))
	await _tap("place_equipment")
	await _seconds(0.2)
	check(player.placement.commit(player), "F sets the anchor down: " + player.placement.rejection_reason)
	check(_planted().size() == 1 and not _planted()[0].holds(), "An anchor that only stands there holds nothing")
	if _planted().size() != 1: return
	anchor = _planted()[0]
	var stand := anchor.global_transform
	winch.take(player)
	await _aim(player, anchor.to_global(GroundAnchor.EYE), Vector3.BACK * 1.2)
	check(player.interaction.get_collider() == anchor, "Can target the standing anchor")
	await _key("interact", true)
	await _seconds(GroundAnchor.BLOW_SECONDS * 2.0)
	check(player.hammering and not anchor.can_pickup(player), "Holding E hammers the standing anchor")
	await _key("interact", false)
	await _seconds(0.1)
	check(anchor.global_transform.is_equal_approx(stand) and anchor.is_fixed and not anchor.holds() and not player.hammering, "Letting go early leaves it standing")
	ground.remove_meta(FootstepSurface.META)
	await _tap("interact")
	check(not player.hammering and not anchor.holds(), "Hard ground refuses a standing anchor")
	ground.set_meta(FootstepSurface.META, "grass")
	await _aim(player, anchor.to_global(GroundAnchor.EYE), Vector3.BACK * 1.2)
	await _key("interact", true)
	await _seconds(GroundAnchor.BLOWS * GroundAnchor.BLOW_SECONDS + 0.2)
	await _key("interact", false)
	check(anchor.holds() and anchor.global_position.y < stand.origin.y - GroundAnchor.DEPTH * 0.8 and not winch.linked(), "The standing anchor is driven in where it stood")
	await _aim(player, anchor.to_global(GroundAnchor.EYE), Vector3.BACK * 1.2)
	await _tap("interact")
	check(winch.linked() and winch.anchor.get_parent() == anchor, "The hook goes straight on: " + winch._notice)
	# Unloading the world under a running motor must stay quiet.
	await _hold(winch, player, 0.3, false)
	check(winch.reeling(), "The motor runs while the world unloads")
	stage.queue_free()
	for i in 10: await process_frame

## A generated gully stops the RV in both directions. Nothing marks it as stuck.
func _gully() -> void:
	var stage := Preview.instantiate()
	stage.destination = stage.BOOKMARKS.Gully
	root.add_child(stage)
	current_scene = stage
	var ready := await Wait.until(self, func(): return stage.driving and stage.window_ready(), 110000, true)
	check(ready, "Gully bookmark loads")
	if ready:
		var rv: Chassis = stage.rv
		var player: Node3D = stage.driver
		rv.allow_test_controls = true
		rv.set_engine_running(true)
		rv.set_gear(1)
		rv.set_handbrake(false)
		rv.control_override = {"throttle": 1.0}
		await _seconds(5.0)
		var trapped := rv.global_position
		var held := false
		for second in 25:
			await _seconds(1.0)
			held = trapped.distance_to(rv.global_position) < 0.1
			trapped = rv.global_position
			if held: break
		print("WINCH stopped at ", trapped, " held=", held)
		check(held, "The gully stops the RV")
		rv.control_override = {}
		rv.set_handbrake(true)
		await _seconds(2.0)
		var winch := rv.winch
		var at := winch.global_position - rv.global_basis.z.slide(Vector3.UP).normalized() * 11.0
		at.y = stage.stream.field.height_at(at.x, at.z)
		player.add_item("Ground Anchor", false, GroundAnchor.SCENE)
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.DOWN * 3.0, 1)
		var soil := rv.get_world_3d().direct_space_state.intersect_ray(ray)
		var result := GroundAnchor.begin(player, soil.collider, soil.position, soil.normal)
		check(result.has("anchor"), "Streamed ground takes an anchor: %s" % result.get("message", ""))
		if not result.has("anchor"): return
		var anchor: GroundAnchor = result.anchor
		while not anchor.drive(1.0 / Engine.physics_ticks_per_second): await physics_frame
		await _tap("interact")
		check(player.seated_in == null, "Leave the seat in the gully")
		winch.take(player)
		winch.attach(anchor.get_node("Collision"), Vector3.ZERO)
		check(winch.linked(), "A line to a ground anchor clears the gully lip: " + winch._notice)
		await _hold(winch, player, 14.0)
		print("WINCH gully_m=", trapped.distance_to(rv.global_position), " roll=", rv.global_basis.y)
		check(trapped.distance_to(rv.global_position) > 4.0 and rv.rollover_state() == Chassis.Rollover.UPRIGHT, "The winch pulls the RV up the far bank")
	stage.queue_free()
	for i in 10: await process_frame

## The nearest standing tree this winch could hook.
func _find_tree(winch: RecoveryWinch) -> CollisionShape3D:
	var query := PhysicsShapeQueryParameters3D.new()
	# Search out from the hook. A sphere centred on it would fill the
	# result buffer with the RV's own compound colliders.
	var box := BoxShape3D.new()
	box.size = Vector3(6.0, RecoveryWinch.REACH, RecoveryWinch.REACH)
	query.shape = box
	query.transform = winch.global_transform.translated_local(Vector3.FORWARD * RecoveryWinch.REACH * 0.5)
	query.collision_mask = 1
	for hit in winch.get_world_3d().direct_space_state.intersect_shape(query, 64):
		if not hit.collider is ForestTrunks: continue
		var shape := RecoveryWinch.target_shape(hit.collider, hit.shape)
		if shape != null and winch._clear(shape, RecoveryWinch.hook_point(shape, Vector3.ZERO)): return shape
	return null

func _rescue(stage: Node3D) -> void:
	var rv: Chassis = stage.rv
	var winch := rv.winch
	var player: CharacterBody3D = stage.driver
	var seat := rv.get_node("DriverSeat")
	var start := rv.global_position
	var target := _find_tree(winch)
	check(target != null, "Accessible anchor ahead")
	if target == null: return
	var trunk := target.get_parent() as ForestTrunks
	var tree := RecoveryWinch.hook_point(target, Vector3.ZERO)
	var field: WorldField = stage.stream.field
	check(field.tiles.at(start, field.profile) != field.tiles.at(tree, field.profile), "Anchor belongs to a neighbouring tile")
	rv.set_gear(1)
	rv.set_handbrake(false)
	Input.action_press("move_forward")
	await _seconds(1.0)
	for i in 20:
		if rv.linear_velocity.length() < 0.3: break
		await _seconds(0.5)
	Input.action_release("move_forward")
	var stuck := rv.global_position
	var sink := maxf(rv.drivetrain.sink[2], rv.drivetrain.sink[3])
	print("WINCH dig_m=", start.distance_to(stuck), " sink=", sink, " room_m=", winch.global_position.distance_to(tree))
	check(rv.linear_velocity.length() < 0.3 and sink > 0.5, "Sustained wheelspin digs the RV in on the bank")
	rv.set_handbrake(true)
	await _seconds(0.5)
	await _tap("interact")
	check(player.seated_in == null, "Exit driver's seat")
	check(player.interaction._recovery_message.is_empty(), "Exit E does not also use the cab speaker")
	var aisle := player.global_position
	var rv_aisle := rv.to_local(aisle)
	await _aim(player, winch.global_position, Vector3.FORWARD * 1.8)
	check(player.interaction.get_collider() == winch, "Can target bumper winch")
	rv.set_handbrake(false)
	await _tap("interact")
	check(winch.carrier == player, "Take hook on foot")
	check(rv.handbrake, "Taking the hook sets the parking brake itself")
	check(await _prompt(player) == "[E] Put hook back", "The winch says what E does: " + player.interaction.repair_label.text)
	await _aim(player, tree, Vector3.BACK * 1.7)
	check(player.interaction.get_collider() == trunk, "Can target tree")
	check((await _prompt(player)).begins_with("[E] Hook on"), "A good anchor is announced before E: " + player.interaction.repair_label.text)
	await _tap("interact")
	check(winch.anchor == target, "Latch correct trunk in compound")
	if not winch.linked(): return
	var original := winch.length
	player.global_position = aisle
	player.velocity = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	await _seconds(0.2)
	seat.interact_hold(player)
	check(player.seated_in == seat, "Sit down with the line hooked")
	await _key("interact", true)
	check(player.seated_in == null and winch.linked(), "E in the seat only stands up")
	await _seconds(0.5)
	await _key("interact", false)
	check(winch.length == original and rv.handbrake, "The seat does not run the motor")
	# Leave first gear in: the pull must not fight the driveline.
	rv.set_engine_running(false)
	rv.set_gear(1)
	var power := rv.current_power
	var beside := -rv.global_basis.x * 1.5 - rv.global_basis.z * 0.6
	await _approach(player, winch, beside)
	check((await _prompt(player)).begins_with("[E] Reel in"), "The winch offers both keys: " + player.interaction.repair_label.text)
	await _tap("interact")
	await _reel(player, winch, beside, 2.0)
	check(winch.reeling() and not rv.handbrake, "One press of E runs the motor and frees the brake")
	player.camera.look_at(winch.global_position - beside * 9.0 + Vector3.UP * 20.0)
	await _seconds(0.3)
	check(winch.reeling(), "Looking away leaves the motor running")
	check(winch.tension > 0 and winch.tension <= RecoveryWinch.MAX_FORCE and rv.current_power < power, "Bounded electric pull with engine off")
	await _reel(player, winch, beside, 0.1)
	await _tap("interact")
	await _seconds(0.1)
	var paused := winch.length
	var held := rv.global_position
	await _seconds(0.5)
	check(paused < original and winch.length == paused and winch.linked() and winch.tension == 0, "A second press stops the motor without disconnecting")
	check(rv.handbrake and held.distance_to(rv.global_position) < 0.1, "Stopping the motor sets the brake")
	rv.set_engine_running(true)
	await _approach(player, winch, beside)
	await _tap("interact")
	await _reel(player, winch, beside, 6.2)
	print("WINCH pull_m=", stuck.distance_to(rv.global_position), " battery_used=", power-rv.current_power, " left_m=", winch.length)
	check(stuck.distance_to(rv.global_position) > 1.5 and maxf(rv.drivetrain.sink[2], rv.drivetrain.sink[3]) < sink * 0.5, "Winch alone lifts the RV out of its ruts in gear")
	check(winch.length <= RecoveryWinch.STOP and not winch.reeling() and rv.handbrake and winch.linked(), "The motor stops by itself at the end and keeps the hook")
	await _approach(player, winch, beside)
	await _key("place_equipment", true)
	await _reel(player, winch, beside, 2.2)
	await _key("place_equipment", false)
	check(not winch.busy() and winch.is_fixed, "Hold F at the winch retracts the hook and leaves the winch mounted")
	player.global_position = rv.to_global(rv_aisle)
	player.velocity = Vector3.ZERO
	await _seconds(0.2)
	seat.interact_hold(player)
	rv.set_handbrake(false)
	Input.action_press("move_forward", 0.6)
	var restart := rv.global_position
	await _seconds(3.0)
	Input.action_release("move_forward")
	print("WINCH drive_on_m=", restart.distance_to(rv.global_position))
	# The tree it was hauled up to leaves it little room.
	check(not winch.linked() and restart.distance_to(rv.global_position) > 0.3, "Retract and drive on")
	# Back away from the tree for a fresh line.
	rv.set_handbrake(true)
	await _seconds(1.0)
	rv.set_gear(-1)
	rv.set_handbrake(false)
	Input.action_press("move_back")
	await _seconds(5.0)
	Input.action_release("move_back")
	rv.set_handbrake(true)
	await _seconds(2.0)
	await _seconds(1.0)
	await _tap("interact")
	await _faults(stage, target)

func _shape_index(shape: CollisionShape3D) -> int:
	var body := shape.get_parent() as CollisionObject3D
	for id in body.get_shape_owners():
		if body.shape_owner_get_owner(id) == shape: return body.shape_owner_get_shape_index(id, 0)
	return -1

## Trouble stops the motor but keeps the hook, until the anchor itself is gone.
func _faults(stage: Node3D, target: CollisionShape3D) -> void:
	var rv: Chassis = stage.rv
	var winch := rv.winch
	var tree := RecoveryWinch.hook_point(target, Vector3.ZERO)
	var trunk := target.get_parent() as ForestTrunks
	var player: CharacterBody3D = stage.driver
	rv.set_engine_running(false)
	winch.take(player)
	await _seconds(0.3)
	check(winch.carrier == player, "A cable blocked by the RV stays in hand")
	winch.attach(target, tree)
	check(winch.linked(), "Reattach on foot: " + winch._notice)
	player.global_position = winch.global_position - rv.global_basis.x * 2.5
	winch.toggle_motor(player)
	await _seconds(0.3)
	check(winch.reeling(), "Motor runs on a clear line")
	var obstruction := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	obstruction.add_child(shape)
	stage.add_child(obstruction)
	obstruction.global_position = winch.global_position.lerp(tree, 0.5)
	await _seconds(RecoveryWinch.GRAZE * 0.5)
	check(winch.reeling(), "A brief graze does not stop the motor")
	await _seconds(RecoveryWinch.GRAZE)
	check(winch.linked() and not winch.reeling() and rv.handbrake and winch._notice.ends_with("Cable blocked"), "Obstruction stops the motor, keeps the hook and says why: " + winch._notice)
	winch.toggle_motor(player)
	check(not is_instance_valid(winch._operator) and winch.aim_fault(trunk, _shape_index(target), tree) == "Cable blocked", "A blocked line cannot be started or hooked")
	obstruction.queue_free()
	await _seconds(0.1)
	player.global_position = winch.global_position - rv.global_basis.x * 2.5
	winch.toggle_motor(player)
	await _seconds(0.2)
	check(winch.reeling(), "The same hook reels again once the line is clear: " + winch._notice)
	var charge := rv.current_power
	rv.current_power = 0.0
	await _seconds(0.1)
	check(winch.linked() and not winch.reeling() and rv.handbrake, "Power loss stops the motor and keeps the hook")
	rv.current_power = charge
	trunk.vehicle_tree_impact(_shape_index(target), Vector3.FORWARD)
	await _seconds(0.2)
	check(not winch.linked() and not winch._clear(target, tree), "Fallen tree cannot retain or accept hook")
	rv.get_node("DriverSeat").interact_hold(player)
	rv.set_engine_running(true)
	rv.set_gear(-1)
	rv.set_handbrake(false)
	var start := rv.global_position
	Input.action_press("move_back")
	await _seconds(6.0)
	Input.action_release("move_back")
	print("WINCH reverse_m=", rv.global_position.z - start.z, " at=", rv.global_position, " driving=", rv.is_player_driving)
	check(rv.global_position.z > start.z + 3, "Without a tree the RV can reverse out")
	await _relocate(stage)

func _relocate(stage: Node3D) -> void:
	var rv: Chassis = stage.rv
	var player: CharacterBody3D = stage.driver
	rv.set_handbrake(true)
	rv.set_engine_running(false)
	await _seconds(2.0)
	await _tap("interact")
	var front := rv.winch
	var identity := front.persistent_id
	var pose := front.transform
	await _aim(player, front.global_position, -rv.global_basis.z * 1.8)
	# Keep the interaction ray centered as the player settles on the bank.
	await _key("place_equipment", true)
	for i in ceili(2.2 * Engine.physics_ticks_per_second):
		if is_instance_valid(front): player.camera.look_at(front.global_position)
		await physics_frame
	await _key("place_equipment", false)
	check(rv.winch == null and player.inventory.is_holding_large_item(), "Hold F detaches the two-handed winch")
	if rv.winch != null or not player.inventory.is_holding_large_item(): return
	var bumper := rv.get_node("RearBumperCollision") as CollisionShape3D
	await _aim(player, bumper.global_position + rv.global_basis.x, rv.global_basis.z * 1.9)
	await _tap("place_equipment")
	await _seconds(0.2)
	var preview: EquipmentPlacement = player.placement
	var rear_point := bumper.global_position + rv.global_basis.x
	player.camera.look_at(rear_point)
	await physics_frame
	preview.update_ghost(player)
	check(is_instance_valid(preview.placing_equipment) and rv.winch == null, "Held and preview copies do not register")
	check(preview.can_place_equipment, "Free placement on rear bumper: " + preview.rejection_reason)
	if not preview.can_place_equipment: return
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	preview.handle_input(player, click)
	check(not player.is_placing_equipment(), "Left click confirms free placement")
	await _seconds(0.2)
	var rear := rv.winch
	if rear == null:
		check(false, "Placing the item registers a winch")
		return
	check(rear.persistent_id == identity and rear.can_operate(), "Move keeps identity and reconnects to the RV")
	check(-rear.global_basis.z.dot(rv.global_basis.z) > 0.95, "Hook faces out of the rear wall")
	var spare: RecoveryWinch = load(RecipeCatalog.find("recovery_winch").scene_path).instantiate()
	stage.add_child(spare)
	check(not spare.can_operate() and spare.can_pickup(player), "Loose loot can be picked up but cannot operate")
	spare.confirm_placement(rv.global_transform * pose, rv, rv)
	await _seconds(0.1)
	check(rv.winch == rear and spare.can_operate(), "Installing another winch does not take over the controls")
	var shape := _post(stage, rear.to_global(Vector3.FORWARD * 6.0))
	var post := shape.get_parent()
	var hook := shape.global_position
	await _seconds(0.15)
	check(rear._clear(shape, hook), "Outward facing rear mount can use the rear anchor")
	check(rear.aim_fault(post, 0, rear.to_global(Vector3.FORWARD * (RecoveryWinch.REACH + 1.0))).begins_with("Too far") and rear.aim_fault(post, 0, rear.to_global(Vector3.FORWARD)) == "Too close", "The prompt tells too far from too close")
	check(rear.aim_fault(post, 0, rear.to_global(Vector3(6, 0, 0))) == "Bad angle" and rear.aim_fault(rv, 0, hook) == "Won't hold", "The prompt names a bad angle and a body that cannot hold")
	var mounted_basis := rear.basis
	rear.rotate_object_local(Vector3.UP, PI)
	check(not rear._clear(shape, hook), "An in-range anchor behind the drum cannot be used")
	rear.basis = mounted_basis
	check(not rear._trace(rv.global_position).is_empty(), "The vehicle itself blocks the cable")
	# Select the other device first, then explicitly take the rear hook.
	spare.take(player)
	spare.release()
	check(rv.winch == spare, "Player can select the second device")
	rear.take(player)
	check(not rear.can_pickup(player), "Cannot detach while carrying the hook")
	rear.attach(shape, hook)
	spare.take(player)
	check(rear.linked() and not rear.can_pickup(player) and not spare.busy() and rv.winch == rear, "Only one deployed cable per vehicle")
	rv.set_gear(0)
	var start := rv.global_position
	var back := rv.global_basis.z
	var beside := rv.global_basis.x * 1.5 + rv.global_basis.z * 0.6
	await _approach(player, rear, beside)
	await _tap("interact")
	await _reel(player, rear, beside, 2.5)
	await _tap("interact")
	print("WINCH rear_pull_m=", back.dot(rv.global_position - start))
	check(back.dot(rv.global_position - start) > 0.3 and rear.linked() and not spare.busy(), "Pulls backward using the selected rear cable")
	await _seconds(0.1)
	check(rv.handbrake, "Rear pull sets the brake when released")
	rear._support_removed()
	await _seconds(0.15)
	check(not rear.is_fixed and not rear.busy() and not rear.can_operate() and rv.winch == spare, "Lost support drops item, clears cable and transfers control")
	post.queue_free()
