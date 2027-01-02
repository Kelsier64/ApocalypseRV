extends SceneTree

var failures := 0

class Witness extends CharacterBody3D:
	var camera := Camera3D.new()
	var is_player_dead := false
	var closed := false
	var lost_san := 0.0
	func drain_san(amount: float) -> void: lost_san += amount
	func _ready() -> void:
		add_to_group(Groups.PLAYER)
		add_child(camera)
		camera.position.y = 1.55
	func eyes_closed() -> bool: return closed
	func turn_to_copper() -> void: is_player_dead = true

func _init() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func box(parent: Node, center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.position = center
	body.add_child(shape)
	parent.add_child(body)
	return body

func run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	box(stage, Vector3.DOWN * 0.1, Vector3(20, 0.2, 30))
	var player: CharacterBody3D = load("res://player/player.tscn").instantiate()
	player.position = Vector3(0, 0, 8)
	stage.add_child(player)
	player.set_physics_process(false)
	var statue: BronzeStatue = load(BronzeStatue.SCENE_PATH).instantiate()
	stage.add_child(statue)
	statue.set_physics_process(false)
	await physics_frame
	await physics_frame
	var dt := 0.1
	var loss := PlayerSanity.RATES.bronze_gaze_per_second * dt
	var initial_san: float = player.survival.san
	player.camera.rotation.y = PI
	statue._physics_process(dt)
	check(statue.position.is_zero_approx(), "No surprise before first sight")
	player.camera.rotation.y = 0
	statue._physics_process(dt)
	check(is_equal_approx(statue.position.z, statue.move_speed * dt), "Constant watched speed")
	check(loss > 0 and is_equal_approx(initial_san - player.survival.san, loss), "Gaze drains immediately")
	var start := statue.position.z
	player.camera.rotation.y = PI
	statue._physics_process(dt)
	check(is_equal_approx(statue.position.z - start, statue.rush_speed * dt), "Unseen speed")
	check(is_equal_approx(initial_san - player.survival.san, loss), "Looking away stops gaze drain")
	player.camera.rotation.y = 0
	start = statue.position.z
	statue._physics_process(dt)
	check(statue.stops == 1 and is_equal_approx(statue.position.z - start, statue.move_speed * dt), "Slow glide on first visible tick")
	await create_timer(0.08).timeout
	check(not is_zero_approx(statue.ladle.rotation.x) and statue.get_node("Stop").playing, "Ladle and piano")
	statue._physics_process(dt)
	check(statue.stops == 1 and is_equal_approx(statue.position.z - start, 2 * statue.move_speed * dt), "Continuous glide with one cue")
	var witness := Witness.new()
	witness.position = Vector3(0.6, 0, 6)
	stage.add_child(witness)
	var before: float = player.survival.san
	statue._physics_process(dt)
	check(is_equal_approx(before - player.survival.san, loss) and is_equal_approx(witness.lost_san, loss), "Both viewers pay independently")
	before = player.survival.san
	player.camera.rotation.y = PI
	var previous := statue.position
	statue._physics_process(dt)
	check(statue.target_player == witness and is_equal_approx(statue.position.distance_to(previous), statue.move_speed * dt), "Nearest target and teammate gaze")
	check(player.survival.san == before and is_equal_approx(witness.lost_san, 2 * loss), "Only the teammate watching loses SAN")
	witness.closed = true
	statue._physics_process(dt)
	check(statue.rushed, "Last eyes closed")
	check(is_equal_approx(witness.lost_san, 2 * loss), "Closed eyes stop gaze drain")
	player.camera.rotation.y = 0
	witness.free()
	statue._physics_process(dt)
	check(statue.stops == 2 and statue.target_player == player, "New viewer arrests the rush")
	var ledge := box(stage, Vector3(0, 0.55, 4), Vector3(8, 1.1, 0.1))
	await physics_frame
	check(statue.watched(player), "Exposed upper body over a low wall")
	ledge.free()
	var wall := box(stage, Vector3(0, 1.5, 4), Vector3(8, 3, 0.1))
	await physics_frame
	check(not statue.watched(player), "Closed door blocks gaze")
	before = player.survival.san
	statue._physics_process(1.5)
	check(player.survival.san == before, "Closed door blocks gaze drain")
	check(statue.position.z < wall.position.z and not player.is_player_dead, "Sweep cannot cross closed door")
	wall.free()
	await physics_frame
	var boundary := statue.position
	statue._physics_process(dt)
	check(statue.stops == 3 and is_equal_approx(statue.position.distance_to(boundary), statue.move_speed * dt), "Immediate slow glide after reopening")
	var replica: BronzeStatue = load(BronzeStatue.SCENE_PATH).instantiate()
	replica.become_replica()
	stage.add_child(replica)
	replica.apply_net_state({"stops": 0, "rush": true})
	replica._process(dt)
	var visual: Node3D = replica.get_node("Model")
	var held := visual.global_position
	replica.position.z += 0.4
	check(visual.global_position == held, "Guest cannot see fast interpolation while waiting for host")
	replica.apply_net_state(statue.net_state())
	check(visual.global_position.is_equal_approx(boundary) and replica.stops == statue.stops, "Guest sees the end of the rush")
	replica._process(dt)
	replica.position = statue.position
	check(visual.global_position.is_equal_approx(statue.position), "Guest follows slow glide without delay")
	replica.free()
	var packet := StreamPeerBuffer.new()
	var pose := CoopBodies.Pose.new()
	pose.eyes_closed = true
	pose.mode = 1
	CoopBodies._put_pose(packet, pose)
	packet.seek(0)
	var decoded := CoopBodies._take_pose(packet)
	check(decoded.eyes_closed and decoded.mode == pose.mode and packet.get_available_bytes() == 0, "Blink travels with climbing pose")
	var approach := statue.global_basis
	while statue.position.distance_to(player.position) > 1.4 and not player.is_player_dead:
		start = statue.position.z
		statue._physics_process(dt)
		if statue.position.z <= start: break
	check(statue.position.distance_to(player.position) <= 1.4 and statue.global_basis.is_equal_approx(approach), "No extra turn at close range")
	var san: PlayerSanEffects = player.san_effects
	san._blink_duration = 0.24
	san._blink_remaining = san._blink_duration
	san._advance_blink(san._blink_duration * 0.4, 1.0, false)
	check(player.eyes_closed(), "Real blackout")
	statue._physics_process(1.1)
	check(player.is_player_dead, "Lethal during blink")
	await process_frame
	await process_frame
	var cast := WorldEntities.get_container(player).get_node_or_null("CopperCast") as Skeleton3D
	check(cast != null and cast.get_child_count() > 0 and player.ragdoll_control.body_released, "Only a frozen copper body remains")
	player.turn_to_copper()
	statue._physics_process(dt)
	check(statue.target_player == null and not statue.rushed, "No living players resets pursuit")
	player._leave_dead_body()
	check(WorldEntities.get_container(player).get_child_count() == 1, "No ordinary corpse or duplicate")
	var record: CopperCast = cast.get_meta(&"copper_cast")
	var first := cast.get_bone_pose(0)
	var location := cast.global_transform
	cast.free()
	var restored := record.restore(WorldEntities.get_container(player), player.get_node("Visuals").skeleton)
	check(restored.get_bone_pose(0).is_equal_approx(first) and restored.global_transform.is_equal_approx(location), "Revisit preserves the cast")
	stage.queue_free()
	await process_frame
	if failures == 0: print("PASS: bronze statue")
	quit(int(failures > 0))
