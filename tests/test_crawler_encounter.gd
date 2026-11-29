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

	await _check_pass("Night", 0, true)
	await _check_pass("Night", 1)
	await _check_pass("Fog", 1, true)
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	if failures.is_empty(): print("PASS: crawlers cross ahead of walking players and proximity only becomes lethal on contact")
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


func _check_pass(scenario: String, variant: int, try_pursuit := false) -> void:
	var stage := _stage(scenario)
	var encounter: CrawlerEncounter = stage.encounter
	var player: CharacterBody3D = stage.player
	var camera: Camera3D = player.camera
	var hp: float = player.current_player_health
	var san: float = player.survival.san
	var hunger: float = player.survival.hunger
	var night := scenario == "Night"
	_replay_button(stage, "Replay Crawler" if variant == 0 else "Replay Reverse Crawler")
	if night:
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
		player._toggle_flashlight()
	for frame in range(8): await physics_frame
	check(encounter.crawler == null and encounter._delay == 0.0, "Standing still cannot stage a crossing")
	Input.action_press("move_forward")
	for frame in range(30):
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
	var route := encounter._route
	var beam := encounter._active_flashlight_beam(player)
	check((beam != null) == night, "Only the night run needs a lit flashlight")
	var motion := player.get_real_velocity().slide(Vector3.UP)
	var midpoint := route[CrawlerEncounter.SIDE_STEPS]
	var player_start := player.global_position
	var advance := motion * (CrawlerEncounter.SIDE_STEPS * CrawlerEncounter.SAMPLE_STEP / CrawlerEncounter.SPEED)
	var first_silhouette := route[0] + CrawlerEncounter.SIGHT_HEIGHT
	var visibility: float = beam.spot_range if beam != null else stage.clock.environment.fog_depth_end
	check((midpoint - player_start).dot(motion.normalized()) > visibility,
		"The midpoint starts ahead of the real movement and outside the initial reveal range")
	check(not camera.is_position_in_frustum(first_silhouette) or camera.global_position.distance_to(first_silhouette) > visibility,
		"The crawler enters outside the initial visibility range")
	check(player_start.distance_to(midpoint) > (player_start + advance).distance_to(midpoint),
		"Continuing to walk brings the foreground route into reveal range")
	var visible := false
	var illuminated := false
	var heard_step := false
	var heard_call := false
	var sfx := root.get_node("Sfx")
	for frame in range(Engine.physics_ticks_per_second * 32):
		await physics_frame
		if not is_instance_valid(encounter.crawler): break
		var silhouette := crawler.global_position + Vector3.UP * 0.8
		if camera.is_position_in_frustum(silhouette):
			visible = true
			if beam != null and not illuminated:
				illuminated = ApparitionLightExposure.is_exposed(encounter, [silhouette], [beam])
		for voice in sfx._sources:
			if sfx._sources[voice] != crawler: continue
			heard_step = heard_step or voice.stream in STEP.samples
			heard_call = heard_call or voice.stream in CrawlerEncounter.GROWL.samples \
				or voice.stream in CrawlerEncounter.CLICK.samples
		if visible and heard_step and heard_call and (not night or illuminated): break
	check(visible and heard_step and heard_call, scenario + " crosses the player's view with Raker steps and a vocal")
	if night:
		check(illuminated, "The night crossing passes through the actual flashlight beam")
	if try_pursuit:
		Input.action_release("move_forward")
		if night:
			player._toggle_flashlight()
			await physics_frame
			check(encounter.crawler == crawler and not beam.is_visible_in_tree(),
				"Switching off the flashlight during a crossing leaves the crawler on its route")
		await _check_pursuit(stage, crawler, hp)
	else:
		for frame in range(Engine.physics_ticks_per_second * 32):
			await physics_frame
			if encounter.crawler == null: break
		check(encounter.crawler == null and encounter._delay > 0.0, "Crossing ends and enters its cooldown")
		var elapsed := (hunger - float(player.survival.hunger)) / PlayerSurvival.DRAIN_PER_SECOND
		var passive_san := san - elapsed * PlayerSurvival.SAN_DRAIN_PER_SECOND
		check(player.current_player_health == hp and is_equal_approx(player.survival.san, passive_san),
			"Walking straight past the crossing leaves health and passive SAN drain alone")
	Input.action_release("move_forward")
	stage.free()


func _check_pursuit(stage: Node3D, crawler: Crawler, hp: float) -> void:
	check(is_instance_valid(crawler), "The crawler remains present for a close approach")
	if not is_instance_valid(crawler): return
	var player: CharacterBody3D = stage.player
	var encounter: CrawlerEncounter = stage.encounter
	player.global_position = crawler.global_position + Vector3.BACK * (CrawlerEncounter.PURSUIT_DISTANCE - 1.0)
	var center := (crawler.global_position + player.global_position) * 0.5
	center.y = 2.5
	var cover := _wall(stage, center)
	for frame in range(10): await physics_frame
	check(encounter.crawler == crawler and not crawler.pursuing, "Close approach behind a solid wall does not start pursuit")
	cover.queue_free()
	for frame in range(10):
		await physics_frame
		if crawler.pursuing: break
	check(encounter.crawler == crawler and crawler.pursuing and player.current_player_health == hp,
		"Approaching a crawler triggers pursuit without dealing damage at the trigger distance")
	var wall := _wall(stage, center)
	for frame in range(Engine.physics_ticks_per_second * 2): await physics_frame
	check(encounter.crawler == crawler and player.current_player_health == hp, "A solid wall blocks lethal contact")
	wall.queue_free()
	player.damage_cooldown = 5.0
	for frame in range(Engine.physics_ticks_per_second * 3):
		await physics_frame
		if player.is_player_dead: break
	check(player.is_player_dead and player.current_player_health == 0.0 and encounter.crawler == null,
		"Physical contact kills immediately, even during normal damage cooldown")
