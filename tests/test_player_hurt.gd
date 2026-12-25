extends SceneTree
## Backpedalling, injury slowdowns and fall damage on the production player.
const PLAYER := preload("res://player/player.tscn")

var failures: Array[String] = []
var player: CharacterBody3D

func _init() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func frames(count: int) -> void:
	for i in ceili(count * Engine.physics_ticks_per_second / 60.0): await physics_frame

func box(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var mesh := BoxShape3D.new()
	mesh.size = size
	shape.shape = mesh
	body.add_child(shape)
	body.position = at
	current_scene.add_child(body)

func rest() -> void:
	player.complete_world_transition(Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 0)))
	player.current_player_health = player.max_player_health
	player.damage_cooldown = 0.0
	await frames(30)

## Horizontal speed reached while the given actions are held.
func walk(actions: Array) -> float:
	for action in actions: Input.action_press(action)
	await frames(10)
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	for action in actions: Input.action_release(action)
	await frames(10)
	return speed

## Health lost after being placed at a height above the floor and left to drop.
func drop(height: float) -> float:
	await rest()
	player.complete_world_transition(Transform3D(Basis.IDENTITY, Vector3(0, height, 0)))
	await frames(150)
	return player.max_player_health - player.current_player_health

func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	player = PLAYER.instantiate()
	world.add_child(player)
	var injury = player.injury_effects
	await rest()

	var forward := await walk(["move_forward"])
	var back := await walk(["move_back"])
	check(is_equal_approx(forward, player.SPEED), "Unhurt forward walking keeps full speed")
	check(is_equal_approx(back, player.SPEED * player.BACKPEDAL_SPEED_SCALE), "Backing up is slower: %.2f" % back)
	var sprint_back := await walk(["move_back", "sprint"])
	check(is_equal_approx(sprint_back, back), "No sprinting backwards")
	var strafe_back := await walk(["move_back", "move_left"])
	check(strafe_back > back and strafe_back < forward, "A backward diagonal is in between")

	# Lasting slowdown: none at the threshold, growing below it, lifted by healing.
	check(injury.wounded_scale(injury.WOUNDED_HEALTH) == 1.0, "Half health is not yet slowed")
	check(injury.wounded_scale(injury.WOUNDED_HEALTH * 0.5) < 1.0 and injury.wounded_scale(injury.WOUNDED_HEALTH * 0.5) > injury.wounded_scale(0.01), "Slowdown grows as health drops")
	var full_turn: float = player.look_sensitivity()
	check(full_turn > 0.0, "The view turns at all")
	player.current_player_health = player.max_player_health * 0.1
	var limping := await walk(["move_forward"])
	var limp_scale: float = injury.wounded_scale(0.1)
	check(is_equal_approx(limping, forward * limp_scale), "Low health slows walking: %.2f" % limping)
	check(is_equal_approx(player.look_sensitivity(), full_turn * limp_scale), "Low health slows view turning")
	player.current_player_health = player.max_player_health
	check(is_equal_approx(player.look_sensitivity(), full_turn), "Healing restores turning")

	# Short slowdown after a hit, on top of nothing else.
	player.damage_cooldown = 0.0
	player.take_damage(player.max_player_health * injury.SEVERE_INJURY)
	check(is_equal_approx(injury.stride_scale(), injury.HIT_SCALE_SEVERE), "A severe hit slows strongly")
	check(player.look_sensitivity() < full_turn * limp_scale, "A hit slows turning more than low health does")
	check(injury.motion_scale(0.0) == injury.stride_scale(), "The two slowdowns do not stack")
	injury._process(injury.HIT_SLOW_SEVERE_SECONDS + 0.01)
	check(injury.stride_scale() == 1.0, "The hit slowdown wears off")

	# Crouching and injuries together still leave the player able to move.
	player.current_player_health = 1.0
	Input.action_press("crouch")
	var worst := await walk(["move_back"])
	Input.action_release("crouch")
	check(worst > 0.5, "A badly hurt, crouching player can still back away: %.2f" % worst)

	check(await drop(player.FALL_SAFE_HEIGHT - 0.4) == 0.0, "A short fall is free")
	var middle := await drop((player.FALL_SAFE_HEIGHT + player.FALL_FATAL_HEIGHT) * 0.5)
	check(middle > 0.0 and middle < player.max_player_health and not player.is_player_dead, "A middle fall injures: %.1f" % middle)
	await rest()
	Input.action_press("jump")
	await frames(3)
	Input.action_release("jump")
	await frames(90)
	check(player.current_player_health == player.max_player_health, "Jumping on flat ground is free")
	# A teleport in mid fall carries no speed into the destination.
	player.complete_world_transition(Transform3D(Basis.IDENTITY, Vector3(0, 40, 0)))
	await frames(90)
	await rest()
	await frames(60)
	check(player.current_player_health == player.max_player_health, "Teleporting out of a fall does not hurt")
	await drop(player.FALL_FATAL_HEIGHT + 1.0)
	check(player.is_player_dead, "A fall from the fatal height kills")

	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: player hurt")
	quit(0 if failures.is_empty() else 1)
