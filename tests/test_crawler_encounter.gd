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
	for frame in range(8): await physics_frame
	check(clear.encounter.crawler == null, "A flashlight and ordinary daytime haze do not trigger a crossing")
	clear.clock.weather.sample_override = Vector3(0, 2, 0)
	clear.clock.apply_time()
	for frame in range(8): await physics_frame
	check(clear.encounter.crawler == null, "Daytime rain alone is ineligible")
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(70, 5, 1)
	collision.shape = shape
	wall.add_child(collision)
	wall.position = Vector3(0, 2.5, 7)
	clear.add_child(wall)
	clear.clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY)
	clear.clock.apply_time()
	for frame in range(8): await physics_frame
	check(clear.encounter.crawler == null and clear.encounter._delay > 0.0, "A fully obstructed crossing backs off")
	clear.free()

	await _check_pass("Night", 0)
	await _check_pass("Night", 1)
	await _check_pass("Fog", 1)
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	if failures.is_empty(): print("PASS: both crawler crossings use the night flashlight or daytime fog and stay harmless")
	quit(0 if failures.is_empty() else 1)


func _stage(scenario: String) -> Node3D:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, scenario)
	var stage := STAGE.instantiate()
	root.add_child(stage)
	current_scene = stage
	return stage


func _replay_button(stage: Node3D, title: String) -> void:
	var page := VBoxContainer.new()
	stage.add_child(page)
	stage.controls.build(page)
	for button in page.find_children("*", "Button", true, false):
		if button.text == title:
			button.pressed.emit()
			return
	check(false, "Playground offers " + title)


func _check_pass(scenario: String, variant: int) -> void:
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
		for frame in range(8): await physics_frame
		check(encounter.crawler == null and encounter._delay == 0.0, "Night waits for the held flashlight")
		stage.clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY)
		stage.clock.apply_time()
		for frame in range(8): await physics_frame
		check(encounter.crawler == null and encounter._delay == 0.0, "Night fog still waits for the held flashlight")
		stage.clock.weather.sample_override = Vector3.ZERO
		stage.clock.apply_time()
		player._toggle_flashlight()
	for frame in range(10):
		await physics_frame
		if encounter.crawler != null: break
	var crawler := encounter.crawler
	check(is_instance_valid(crawler), scenario + " admits a crawler")
	if not is_instance_valid(crawler):
		stage.free()
		return
	check(crawler.scene_file_path == CrawlerEncounter.VARIANTS[variant].resource_path, scenario + " selects the requested variant")
	check(not crawler.is_in_group(Groups.MONSTERS) and not crawler.is_physics_processing() \
		and crawler.collision_layer == 0 and crawler.collision_mask == 0 and crawler.get_node_or_null("HitBox") == null,
		"A crossing cannot participate in combat, vehicle collisions or the normal monster loop")
	var route := encounter._route
	var beam := encounter._active_flashlight_beam(player)
	check((beam != null) == night, "Only the night run needs a lit flashlight")
	for endpoint in [route[0], route[-1]]:
		var point: Vector3 = endpoint + CrawlerEncounter.SIGHT_HEIGHT
		check(not camera.is_position_in_frustum(point) or camera.global_position.distance_to(point) > stage.clock.environment.fog_depth_end,
			"On open ground the crossing starts and ends out of frame or past the fog horizon")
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
	if variant == 0:
		player._toggle_flashlight()
		await physics_frame
		check(encounter.crawler == crawler and not beam.is_visible_in_tree(),
			"Switching off the flashlight during a crossing leaves the crawler on its route")
		# Catching up makes it leave, and cannot cause an attack.
		if is_instance_valid(encounter.crawler):
			player.global_position = crawler.global_position + Vector3.UP
		for frame in range(8): await physics_frame
		check(encounter.crawler == null and player.current_player_health == hp, "Close approach ends the pass without player damage")
	else:
		for frame in range(Engine.physics_ticks_per_second * 32):
			await physics_frame
			if encounter.crawler == null: break
		check(encounter.crawler == null and encounter._delay > 0.0, "Crossing ends and enters its cooldown")
		var elapsed := (hunger - float(player.survival.hunger)) / PlayerSurvival.DRAIN_PER_SECOND
		var passive_san := san - elapsed * PlayerSurvival.SAN_DRAIN_PER_SECOND
		check(player.current_player_health == hp and is_equal_approx(player.survival.san, passive_san),
			"Crossing leaves health and passive SAN drain alone")
	stage.free()
