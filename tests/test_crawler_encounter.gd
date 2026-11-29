extends SceneTree
## The real encounter owner, camera, models and sound events on a repeatable lot.

const STAGE := preload("res://tests/playgrounds/crawler_encounter_playground.tscn")
const STEP: SoundEvent = preload("res://assets/audio/events/raker/step.tres")
var failures: Array[String] = []


func _init() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error("FAIL: " + message)


func run() -> void:
	var clear := _stage("Clear daylight")
	clear.player._toggle_flashlight()
	_replay_button(clear, "Replay Crawler")
	Input.action_press("move_forward")
	for frame in range(30): await physics_frame
	check(clear.encounter.crawler == null, "A flashlight and ordinary daytime haze do not trigger a crossing")
	clear.clock.weather.sample_override = Vector3(0, 2, 0)
	clear.clock.apply_time()
	for frame in range(8): await physics_frame
	check(clear.encounter.crawler == null, "Daytime rain alone is ineligible")
	_wall(clear, Vector3(0, 2.5, clear.player.position.z - 5.0))
	clear.clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY)
	clear.clock.apply_time()
	for frame in range(8): await physics_frame
	check(clear.encounter.crawler == null and clear.encounter._delay > 0.0, "A fully obstructed crossing backs off")
	Input.action_release("move_forward")
	clear.free()

	await _check_pass("Night", 0, "stop")
	await _check_pass("Woodland", 1, "forward")
	await _check_pass("Fog", 1, "back")
	await _check_missed_reveal()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	if failures.is_empty(): print("PASS: crawlers warn after a visible crossing; stopping or backing off avoids lethal pursuit")
	quit(0 if failures.is_empty() else 1)


func _stage(scenario: String) -> Node3D:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, scenario)
	var stage := STAGE.instantiate()
	root.add_child(stage)
	current_scene = stage
	return stage


func _wall(stage: Node3D, at: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(70, 5, 0.6)
	collision.shape = shape
	wall.add_child(collision)
	wall.position = at
	stage.add_child(wall)
	return wall


func _replay_button(stage: Node3D, title: String) -> void:
	var page := VBoxContainer.new()
	stage.add_child(page)
	stage.controls.build(page)
	for button in page.find_children("*", "Button", true, false):
		if button.text == title:
			button.pressed.emit()
			return
	check(false, "Playground offers " + title)


func _check_pass(scenario: String, variant: int, response: String) -> void:
	var stage := _stage(scenario)
	var encounter: CrawlerEncounter = stage.encounter
	var player: CharacterBody3D = stage.player
	var camera: Camera3D = player.camera
	var hp: float = player.current_player_health
	var night: bool = stage.night
	_replay_button(stage, "Replay Crawler" if variant == 0 else "Replay Reverse Crawler")
	if scenario == "Night":
		Input.action_press("move_forward")
		for frame in range(25): await physics_frame
		check(encounter.crawler == null and encounter._delay == 0.0, "Night waits for the held flashlight")
		stage.clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY)
		stage.clock.apply_time()
		for frame in range(8): await physics_frame
		check(encounter.crawler == null and encounter._delay == 0.0, "Night fog still waits for the held flashlight")
		stage.clock.weather.sample_override = Vector3.ZERO
		stage.clock.apply_time()
		Input.action_release("move_forward")
	if night: player._toggle_flashlight()
	for frame in range(8): await physics_frame
	check(encounter.crawler == null and encounter._delay == 0.0, "Standing still cannot stage a crossing")
	Input.action_press("move_forward")
	for frame in range(60):
		await physics_frame
		if encounter.crawler != null: break
	var crawler := encounter.crawler
	check(is_instance_valid(crawler), scenario + " admits a crawler")
	if not is_instance_valid(crawler):
		Input.action_release("move_forward")
		stage.free()
		return
	check(crawler.scene_file_path == CrawlerEncounter.VARIANTS[variant].resource_path, scenario + " selects the requested variant")
	check(not crawler.is_in_group(Groups.MONSTERS) and not crawler.is_physics_processing() \
		and crawler.collision_layer == 0 and crawler.collision_mask == 0 and crawler.get_node_or_null("HitBox") == null,
		"The crossing does not yet participate in combat or physical contact")
	var beam := encounter._active_flashlight_beam(player)
	var entrance := encounter._route[0]
	var entry_heading := (encounter._route[1] - entrance).slide(Vector3.UP).normalized()
	check(encounter._concealed(camera, player, entrance, entry_heading, encounter._fog_end(), beam),
		"The crawler starts hidden even when the flashlight is on")
	var heard_step := false
	var heard_click := _heard(crawler, CrawlerEncounter.CLICK)
	check(heard_click and not encounter._witnessed, "The Raker click comes before the player sees the crawler")
	for frame in range(Engine.physics_ticks_per_second * 10):
		await physics_frame
		if not is_instance_valid(encounter.crawler): break
		heard_step = heard_step or _heard(crawler, STEP)
		if encounter._phase == CrawlerEncounter.Phase.WARNING: break
	var warned := is_instance_valid(encounter.crawler) and encounter._phase == CrawlerEncounter.Phase.WARNING
	check(warned and encounter._witnessed and heard_step and _heard(crawler, CrawlerEncounter.GROWL),
		scenario + " has a visible crossing with footsteps before the warning growl")
	if not warned:
		Input.action_release("move_forward")
		stage.free()
		return
	if response != "forward": Input.action_release("move_forward")
	if response == "back": Input.action_press("move_back")
	var grace_ticks := floori(CrawlerEncounter.WARNING_SECONDS * Engine.physics_ticks_per_second * 0.8)
	for frame in range(grace_ticks): await physics_frame
	check(encounter.crawler == crawler and not crawler.pursuing and player.current_player_health == hp,
		"Every response gets time to react before pursuit")
	if response == "forward":
		await _check_pursuit(stage, crawler, hp)
	else:
		if response == "stop": Input.action_press("move_forward")
		for frame in range(Engine.physics_ticks_per_second * 12):
			await physics_frame
			if encounter.crawler == null: break
		check(encounter.crawler == null and encounter._delay > CrawlerEncounter.MISSED_DELAY.y
			and player.current_player_health == hp, response + " safely ends the crossing, even if the player walks on again")
	Input.action_release("move_forward")
	Input.action_release("move_back")
	stage.free()


func _heard(crawler: Crawler, event: SoundEvent) -> bool:
	var sfx := root.get_node("Sfx")
	for voice in sfx._sources:
		if sfx._sources[voice] == crawler and voice.stream in event.samples: return true
	return false


func _check_pursuit(stage: Node3D, crawler: Crawler, hp: float) -> void:
	var player: CharacterBody3D = stage.player
	var encounter: CrawlerEncounter = stage.encounter
	for frame in range(Engine.physics_ticks_per_second):
		await physics_frame
		if not is_instance_valid(encounter.crawler) or crawler.pursuing: break
	Input.action_release("move_forward")
	var pursuing := is_instance_valid(encounter.crawler) and crawler.pursuing
	check(pursuing and player.current_player_health == hp,
		"Walking closer during the warning starts pursuit without automatic damage")
	if not pursuing: return
	var center := (crawler.global_position + player.global_position) * 0.5
	center.y = 2.5
	var wall := _wall(stage, center)
	for frame in range(Engine.physics_ticks_per_second * 2): await physics_frame
	check(encounter.crawler == crawler and player.current_player_health == hp, "A solid wall blocks lethal contact")
	wall.queue_free()
	player.damage_cooldown = 5.0
	for frame in range(Engine.physics_ticks_per_second * 6):
		await physics_frame
		if player.is_player_dead: break
	check(player.is_player_dead and player.current_player_health == 0.0 and encounter.crawler == null,
		"Physical contact kills immediately, even during normal damage cooldown")


func _check_missed_reveal() -> void:
	var stage := _stage("Night")
	var player: CharacterBody3D = stage.player
	var encounter: CrawlerEncounter = stage.encounter
	player._toggle_flashlight()
	Input.action_press("move_forward")
	for frame in range(60):
		await physics_frame
		if encounter.crawler != null: break
	check(encounter.crawler != null and encounter._phase == CrawlerEncounter.Phase.LEAD_IN,
		"The camera-turn check starts with a staged hidden lead-in")
	player.camera.rotation.y = PI
	for frame in range(Engine.physics_ticks_per_second): await physics_frame
	check(encounter.crawler == null and not encounter._witnessed
		and encounter._delay <= CrawlerEncounter.MISSED_DELAY.y,
		"Turning away for the reveal retires the unseen crawler and schedules a short retry")
	player.camera.rotation.y = 0.0
	for frame in range(Engine.physics_ticks_per_second * 7):
		await physics_frame
		if encounter._phase == CrawlerEncounter.Phase.WARNING: break
	check(encounter._witnessed and encounter._phase == CrawlerEncounter.Phase.WARNING,
		"Walking in view again replays a missed crossing")
	Input.action_release("move_forward")
	stage.free()
