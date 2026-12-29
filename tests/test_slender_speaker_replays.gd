extends SceneTree
## Smashing and cabin encounters through the production giant, RV and survivor.
const PLAYGROUND := preload("res://tests/playgrounds/slender_speaker_playground.tscn")
const TestWait := preload("res://tests/support/test_wait.gd")
const PARKED_SMASH := 4
const MOVING_SMASH := 5
const PARKED_DRIVER := 8
const ENCOUNTER_SECONDS := 60.0

var failures: Array[String] = []

func _init() -> void: run.call_deferred()

func run() -> void:
	var stage := PLAYGROUND.instantiate()
	stage.mode = PARKED_SMASH
	root.add_child(stage)
	current_scene = stage
	await finish_replay(stage, PARKED_SMASH)
	if failures.is_empty():
		stage.select_mode(MOVING_SMASH)
		await finish_replay(stage, MOVING_SMASH)
	await slow_driver(stage)
	await running_occupant(stage)
	await moving_panel_contact(stage)
	stage.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: Slender Speaker physical smashes and cabin encounters")
	for failure in failures: push_error("FAIL: " + failure)
	quit(0 if failures.is_empty() else 1)

func finish_replay(stage: Node, mode: int) -> void:
	var label: String = stage.MODE_NAMES[mode]
	if not await TestWait.playground_ready(self, stage, func() -> bool: return stage.mode == mode):
		failures.append("%s replay did not start %s" % [label, stage.setup_error])
	elif not await TestWait.until(self, func() -> bool: return stage.completed, 60000, true):
		failures.append("%s replay did not finish" % label)
	elif not stage.last_valid:
		failures.append("%s replay is invalid: %d swings, hits %s" % [label, stage.smash_swings, stage.shell_hits])

func start_manual_replay(stage: Node, mode: int) -> bool:
	stage.select_mode(mode)
	if not await TestWait.playground_ready(self, stage, func() -> bool: return stage.mode == mode):
		failures.append("Manual replay did not start in mode %d: %s" % [mode, stage.setup_error])
		return false
	stage.running = false # Keep the actors live and supply wheel or survivor control here.
	return true

func drive(rv: Chassis, speed: float) -> void:
	var error := speed - rv.road_speed()
	rv.control_override = {"throttle": clampf(error * .8, 0.0, 1.0), "steering": 0.0} if error > -.15 else {"brake": .3}

func slow_driver(stage: Node) -> void:
	if not await start_manual_replay(stage, MOVING_SMASH): return
	var giant: SlenderSpeaker = stage.giant
	var rv: Chassis = stage.rv
	var step := 1.0 / Engine.physics_ticks_per_second
	var moving_grab := false
	var body_contact := false
	var paused := 0.0
	var longest_pause := 0.0
	for tick in ceili(ENCOUNTER_SECONDS / step):
		drive(rv, lerpf(giant.settings.cabin_enter_speed, giant.settings.pursuit_enter_speed, .5))
		await physics_frame
		if giant._encounter.is_ignoring():
			failures.append("Giant disengaged from a reachable slow RV")
			break
		for contact in giant.get_slide_collision_count():
			body_contact = body_contact or RVConnection.resolve(giant.get_slide_collision(contact).get_collider()) == rv
		if giant._action_context.has("cabin_stance"):
			moving_grab = moving_grab or (giant.phase == SlenderSpeaker.Phase.GRAB and rv.road_speed() > giant.settings.cabin_pace_min_speed)
			var is_paused := giant.velocity.slide(Vector3.UP).length() < rv.road_speed() * .5
			paused = paused + step if is_paused else 0.0
			longest_pause = maxf(longest_pause, paused)
		else:
			paused = 0.0
		if stage.player.is_player_dead: break
	if not moving_grab or not stage.player.is_player_dead or stage._broken_panels() <= stage.broken_before:
		failures.append("A slow RV should lose a roof and its driver to a moving grab")
	if body_contact or longest_pause >= giant.settings.liveness_stall_seconds * .5:
		failures.append("Cabin attacks should keep pace without stopping or touching the RV with the body (pause %.2fs, contact %s)" % [longest_pause, body_contact])

func running_occupant(stage: Node) -> void:
	if not await start_manual_replay(stage, PARKED_DRIVER): return
	var giant: SlenderSpeaker = stage.giant
	var rv: Chassis = stage.rv
	var player: CharacterBody3D = stage.player
	rv.get_node("DriverSeat").exit_seat(true)
	for frame in 5: await physics_frame
	var step := 1.0 / Engine.physics_ticks_per_second
	var roof_id := 0
	var grabs := 0
	var missed := false
	var previous_phase := giant.phase
	for tick in ceili(ENCOUNTER_SECONDS / step):
		if player.is_executing() or player.is_player_dead: break
		# This starting phase of the shuttle crosses an opening during a
		# committed reach, then gives the giant another chance to grab.
		var distance := 1.5 + (tick + 1) * step * giant.settings.patrol_speed
		var position := Vector3(0.0, .6, -3.0 + pingpong(distance, 6.0))
		player.global_position = rv.to_global(position)
		player.velocity = Vector3.ZERO
		await physics_frame
		var selected_id := giant._parked_attack._roof_id
		if selected_id != roof_id:
			var previous := instance_from_id(roof_id) as RVStructurePanel
			if is_instance_valid(previous) and not previous.is_destroyed:
				failures.append("The giant abandoned an intact roof while its occupant ran through the cabin")
				break
			roof_id = selected_id
		if giant.phase == SlenderSpeaker.Phase.GRAB and previous_phase != SlenderSpeaker.Phase.GRAB: grabs += 1
		missed = missed or (giant.phase == SlenderSpeaker.Phase.RECOVER and previous_phase == SlenderSpeaker.Phase.GRAB)
		previous_phase = giant.phase
		if giant._encounter.is_ignoring():
			failures.append("Giant disengaged from the cabin runner")
			break
	if grabs < 2 or not missed or giant._parked_attack._plan_generation >= 12:
		failures.append("Giant should grab again after the runner evades a reach (%d grabs, miss %s, %d stance plans)"
			% [grabs, missed, giant._parked_attack._plan_generation])

func moving_panel_contact(stage: Node) -> void:
	if not await start_manual_replay(stage, MOVING_SMASH): return
	var giant: SlenderSpeaker = stage.giant
	var rv: Chassis = stage.rv
	var step := 1.0 / Engine.physics_ticks_per_second
	var recorded_hits := 0
	var previous_phase := giant.phase
	for tick in ceili(ENCOUNTER_SECONDS / step):
		drive(rv, giant.settings.pursuit_enter_speed * 2.5)
		await physics_frame
		if giant.phase == SlenderSpeaker.Phase.RECOVER and previous_phase == SlenderSpeaker.Phase.SMASH:
			var hit_count: int = stage.shell_hits.size() - recorded_hits
			var first := giant._strike_contact_collider as RVStructurePanel
			if hit_count > 1 or (is_instance_valid(first) and (hit_count != 1 or stage.shell_hits.back().panel != first)):
				failures.append("A moving swing should damage its first contacted panel exactly once")
				break
			recorded_hits = stage.shell_hits.size()
			if stage._broken_panels() - stage.broken_before >= 2: return
		previous_phase = giant.phase
	failures.append("A moving chase should break more than the first panel")
