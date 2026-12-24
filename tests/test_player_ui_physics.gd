extends SceneTree

const PLAYER := preload("res://player/player.tscn")
const RV := preload("res://rv/new_rv.tscn")

var failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var vehicle := RV.instantiate()
	var rv := vehicle.get_node("Chassis") as Chassis
	rv.freeze = true
	world.add_child(vehicle)
	rv.set_physics_process(false)

	var player := PLAYER.instantiate() as CharacterBody3D
	var deck := rv.get_node("DeckCollision") as CollisionShape3D
	var capsule := player.get_node("CollisionShape3D") as CollisionShape3D
	var player_shape := capsule.shape as CapsuleShape3D
	var deck_shape := deck.shape as BoxShape3D
	var tablet := rv.get_node("TabletScreen")
	var floor_height := deck.position.y + deck_shape.size.y * 0.5
	player.position = rv.to_global(Vector3(0.0, floor_height + player_shape.height - capsule.position.y,
		tablet.position.z))
	world.add_child(player)
	player.set_physics_process(false)

	_expect(player.enter_ui_mode(), "Player can enter UI mode before landing.")
	var ticks := Engine.physics_ticks_per_second
	var delta := 1.0 / ticks
	for frame in ticks:
		await physics_frame
		player._physics_process(delta)
		if player.is_on_floor() and player.rv_support.rv == rv:
			break
	_expect(player.is_on_floor() and player.rv_support.rv == rv, "Gravity and collision land the player on the RV deck in UI mode.")
	player.exit_ui_mode()

	var speed := rv.handling_profile.departure_safe_slide_speed * 0.5
	for frame in ceili(ticks * 0.25):
		rv.position.z -= speed * delta
		await physics_frame
		player._physics_process(delta)

	tablet.interact_hold(player)
	_expect(player.in_ui_mode and tablet.current_user == player, "Production tablet opens while the RV is moving.")
	var anchor := rv.to_local(player.global_position)
	var max_drift := 0.0
	var stayed_supported := true
	var stamina: float = player.current_stamina
	Input.action_press("move_forward")
	Input.action_press("sprint")
	Input.action_press("jump")
	for frame in ticks:
		rv.position.z -= speed * delta
		await physics_frame
		player._physics_process(delta)
		max_drift = maxf(max_drift, rv.to_local(player.global_position).distance_to(anchor))
		stayed_supported = stayed_supported and player.is_on_floor() and player.rv_support.rv == rv
	Input.action_release("move_forward")
	Input.action_release("sprint")
	Input.action_release("jump")
	_expect(player.in_ui_mode and stayed_supported, "Player stays on the RV deck throughout the tablet session.")
	_expect(max_drift < player_shape.radius * 0.25, "Player follows the RV with drift below a quarter capsule radius (actual %.3f m)." % max_drift)
	_expect(is_equal_approx(player.current_stamina, stamina), "Held jump and sprint do not spend stamina with the tablet open.")

	tablet._close_ui()

	# The PR's survey terminal opens on foot through the same passive UI mode.
	_expect(player.add_item("Survey Tablet", false, SurveyTablet.SCENE), "Player can hold a survey tablet.")
	var survey := player.held_item_node as SurveyTablet
	_expect(survey != null and survey.open_panel(player), "Held survey tablet opens while the RV is moving.")
	anchor = rv.to_local(player.global_position)
	max_drift = 0.0
	stayed_supported = true
	for frame in ticks:
		rv.position.z -= speed * delta
		await physics_frame
		player._physics_process(delta)
		max_drift = maxf(max_drift, rv.to_local(player.global_position).distance_to(anchor))
		stayed_supported = stayed_supported and player.is_on_floor() and player.rv_support.rv == rv
	_expect(player.in_ui_mode and player.get_node_or_null("SurveyPanel") != null and stayed_supported,
		"Player stays on the RV deck with the survey terminal open.")
	_expect(max_drift < player_shape.radius * 0.25, "Player follows the RV with the survey terminal open (drift %.3f m)." % max_drift)
	var panel := player.get_node_or_null("SurveyPanel")
	if panel: panel.close()

	world.queue_free()
	await process_frame
	await _check_exhausted_sprint()
	if failures.is_empty():
		print("PASS: passive player physics with the tablet open")
		quit(0)
	else:
		for failure in failures:
			push_error("FAIL: " + failure)
		quit(1)

## Holding sprint through exhaustion must not restart the run on recovery.
func _check_exhausted_sprint() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(shape)
	root.add_child(floor_body)
	var player := PLAYER.instantiate() as CharacterBody3D
	player.position.y = 0.05
	root.add_child(player)
	var ticks := Engine.physics_ticks_per_second
	for frame in ticks: await physics_frame
	Input.action_press("move_forward")
	Input.action_press("sprint")
	for frame in ceili(ticks * (player.MAX_STAMINA / player.SPRINT_STAMINA_PER_SECOND + 1.0)):
		await physics_frame
		if player.stamina_exhausted: break
	_expect(player.stamina_exhausted, "Sprinting runs the player out of stamina.")
	await physics_frame
	var restarted := false
	for frame in ceili(ticks * (player.STAMINA_RECOVERY_DELAY + player.STAMINA_EXHAUSTION_RECOVERY / player.STAMINA_RECOVERY_PER_SECOND + 1.0)):
		await physics_frame
		restarted = restarted or player.sprinting
	_expect(not player.stamina_exhausted and not restarted, "A sprint key held through exhaustion does not restart the run after recovery.")
	Input.action_release("sprint")
	for frame in 2: await physics_frame
	Input.action_press("sprint")
	for frame in 2: await physics_frame
	_expect(player.sprinting, "Pressing sprint again after recovery runs.")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	player.queue_free()
	floor_body.queue_free()
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
