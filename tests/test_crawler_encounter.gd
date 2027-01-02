extends SceneTree
## The real encounter owner, camera, models and sound events on a repeatable lot.

const STAGE := preload("res://tests/playgrounds/crawler_encounter_playground.tscn")
const STEP: SoundEvent = preload("res://assets/audio/events/raker/step.tres")

class SeedSource extends Node:
	var field: WorldField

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
	_replay_button(clear)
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

	await _check_pass("Night", true)
	await _check_pass("Woodland", true)
	await _check_pass("Fog", false)
	await _check_missed_reveal()
	await _check_teammate()
	await _check_night_schedule()
	await _check_seeded_crossings()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	if failures.is_empty(): print("PASS: Reverse Crawler calendar, visible crossings, pursuit and lethal contact")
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


func _replay_button(stage: Node3D) -> void:
	var page := VBoxContainer.new()
	stage.add_child(page)
	stage.controls.build(page)
	for button in page.find_children("*", "Button", true, false):
		if button.text == "Replay Reverse Crawler":
			button.pressed.emit()
			return
	check(false, "Playground offers Replay Reverse Crawler")


func _check_pass(scenario: String, try_pursuit: bool) -> void:
	var stage := _stage(scenario)
	var encounter: CrawlerEncounter = stage.encounter
	var player: CharacterBody3D = stage.player
	var camera: Camera3D = player.camera
	var hp: float = player.current_player_health
	var night: bool = stage.night
	_replay_button(stage)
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
	check(crawler.scene_file_path == "res://enemies/reverse_crawler.tscn", scenario + " spawns the Reverse Crawler")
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
		if encounter._witnessed and heard_step: break
	var crossed := is_instance_valid(encounter.crawler) and encounter._witnessed and heard_step
	check(crossed and not crawler.pursuing and not _heard(crawler, CrawlerEncounter.GROWL),
		scenario + " crosses into view with footsteps while the player keeps their distance")
	if crossed and try_pursuit:
		Input.action_release("move_forward")
		await _check_pursuit(stage, crawler, hp)
	elif crossed:
		for frame in range(Engine.physics_ticks_per_second * 12):
			await physics_frame
			if encounter.crawler == null: break
		check(encounter.crawler == null and not encounter._preview_queued
			and player.current_player_health == hp, "Walking past at a distance ends the crossing without damage")
	Input.action_release("move_forward")
	stage.free()


func _heard(crawler: Crawler, event: SoundEvent) -> bool:
	var sfx := root.get_node("Sfx")
	for voice in sfx._sources:
		if sfx._sources[voice] == crawler and voice.stream in event.samples: return true
	return false


func _check_pursuit(stage: Node3D, crawler: Crawler, hp: float) -> void:
	var player: CharacterBody3D = stage.player
	var encounter: CrawlerEncounter = stage.encounter
	var radius := CrawlerEncounter.PURSUIT_DISTANCE
	player.global_position = crawler.global_position + Vector3.BACK * (radius + 1.0)
	for frame in range(4): await physics_frame
	check(encounter.crawler == crawler and not crawler.pursuing, "Outside the radius, the crawler keeps crossing")
	player.global_position = crawler.global_position + Vector3.BACK * (radius - 1.0)
	var center := (crawler.global_position + player.global_position) * 0.5
	center.y = 2.5
	var cover := _wall(stage, center)
	for frame in range(4): await physics_frame
	check(encounter.crawler == crawler and not crawler.pursuing, "A wall blocks proximity detection")
	cover.free()
	for frame in range(3):
		await physics_frame
		if not is_instance_valid(encounter.crawler) or crawler.pursuing: break
	var pursuing := is_instance_valid(encounter.crawler) and crawler.pursuing
	check(pursuing and player.current_player_health == hp and _heard(crawler, CrawlerEncounter.GROWL),
		"A nearby visible player immediately triggers pursuit and a growl, even while standing still")
	if not pursuing: return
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
	check(encounter.crawler != null and encounter._cue_in > 0.0,
		"The camera-turn check starts with a staged hidden lead-in")
	player.camera.rotation.y = PI
	for frame in range(Engine.physics_ticks_per_second): await physics_frame
	check(encounter.crawler == null and not encounter._witnessed
		and encounter._delay <= CrawlerEncounter.MISSED_DELAY.y,
		"Turning away for the reveal retires the unseen crawler and schedules a short retry")
	player.camera.rotation.y = 0.0
	for frame in range(Engine.physics_ticks_per_second * 7):
		await physics_frame
		if encounter._witnessed: break
	check(encounter._witnessed,
		"Walking in view again replays a missed crossing")
	Input.action_release("move_forward")
	stage.free()


## The local player stands by without a light. The crossing is staged for the teammate who walks with one.
func _check_teammate() -> void:
	var stage := _stage("Night")
	var encounter: CrawlerEncounter = stage.encounter
	var local: CharacterBody3D = stage.player
	var mate: CharacterBody3D = load("res://player/player.tscn").instantiate()
	var keys := RemoteControls.new()
	mate.controls = keys
	mate.position = local.position + Vector3.RIGHT * 4.0
	stage.add_child(mate)
	mate.add_item(ItemNames.FLASHLIGHT, false, "res://props/flashlight.tscn")
	mate._toggle_flashlight()
	local.camera.rotation.y = PI
	for frame in range(20): await physics_frame
	keys.hold({&"move_forward": 1.0})
	for frame in range(Engine.physics_ticks_per_second * 3):
		await physics_frame
		if encounter.crawler != null: break
	keys.hold({})
	var crawler := encounter.crawler
	check(crawler != null and encounter._player == mate, "A teammate's walk with a flashlight stages a crossing for them")
	if crawler == null:
		stage.free()
		return
	var sfx := root.get_node("Sfx")
	sfx._chase_wait = 0.0
	sfx._music.stop()
	mate.global_position = crawler.global_position + Vector3.BACK * (CrawlerEncounter.PURSUIT_DISTANCE - 1.0)
	for frame in range(5):
		await physics_frame
		if crawler.pursuing: break
	check(crawler.pursuing and encounter._player == mate and sfx._chase_wait == 0.0, "It turns on the teammate near it, without the local sting")
	for frame in range(Engine.physics_ticks_per_second * 6):
		await physics_frame
		if mate.is_player_dead: break
	check(mate.is_player_dead and not local.is_player_dead and encounter.crawler == null, "It kills the teammate and leaves")
	stage.free()


func _check_night_schedule() -> void:
	var nights_per_encounter := CrawlerEncounter.NIGHTS_PER_ENCOUNTER
	var count := nights_per_encounter * 40
	for seed_value in [42, 218, 9726301]:
		var windows := _scheduled_nights(seed_value, count)
		check(absi(windows.size() - 40) <= 1, "The schedule averages one opportunity every three nights")
		for window in range(1, windows.size()):
			var gap := windows[window] - windows[window - 1]
			check(absi(gap - nights_per_encounter) <= 1, "Scheduled nights are neither consecutive nor too far apart")

	var stage := _stage("Night")
	var clock: WorldClock = stage.clock
	var player: CharacterBody3D = stage.player
	stage.encounter.free()
	var encounter := CrawlerEncounter.new()
	stage.encounter = encounter
	stage.add_child(encounter)

	var windows := _scheduled_nights(42, count)
	var skipped_night := windows[0] + 1
	clock.set_time(skipped_night + 1, 23.0)
	player._toggle_flashlight()
	Input.action_press("move_forward")
	for frame in range(30): await physics_frame
	check(encounter.crawler == null and not encounter._night_open, "Walking with a flashlight on an unscheduled night stays quiet")
	clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY)
	clock.set_time(skipped_night + 2, 12.0)
	for frame in range(8): await physics_frame
	check(encounter.crawler == null and not encounter._night_open, "Fog after an unscheduled night stays quiet")

	var first_night := windows[1]
	clock.weather.sample_override = Vector3.ZERO
	clock.set_time(first_night + 1, 23.0)
	for frame in range(8): await physics_frame
	check(encounter._night_open and encounter._delay > 0.0, "A scheduled night starts the normal on-foot wait")
	encounter._delay = 0.0
	await _wait_for_calendar_reveal(encounter)
	check(encounter._witnessed and not encounter._night_open, "Seeing a crossing spends the scheduled night")
	encounter._clear()
	clock.set_time(first_night + 2, 1.0)
	for frame in range(8): await physics_frame
	check(encounter.crawler == null and encounter._night == first_night and not encounter._night_open,
		"Midnight does not open a second opportunity on the same night")
	clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY)
	clock.set_time(first_night + 2, 12.0)
	for frame in range(8): await physics_frame
	check(encounter.crawler == null and not encounter._night_open, "Daytime fog shares the already spent chance")

	var next_night := windows[2]
	clock.set_time(next_night + 2, 12.0)
	for frame in range(8): await physics_frame
	check(encounter._night_open and encounter._delay > 0.0, "Fog can use the chance left by a skipped scheduled night")
	encounter._delay = 0.0
	await _wait_for_calendar_reveal(encounter)
	check(encounter._witnessed and not encounter._night_open, "The daytime fallback spends that chance")
	Input.action_release("move_forward")
	stage.free()


func _check_seeded_crossings() -> void:
	var nights := _scheduled_nights(42, 30)
	var shared_nights := nights.filter(func(night: int) -> bool: return CrawlerEncounter.scheduled_night(45, night))
	check(not shared_nights.is_empty(), "Both seeds schedule a crossing on the same test night")
	if shared_nights.is_empty(): return
	var night: int = shared_nights[0]
	var first := await _seeded_crossing(42, night)
	var replay := await _seeded_crossing(42, night)
	var other_seed := await _seeded_crossing(45, night)
	var other_night := await _seeded_crossing(42, nights[-1])
	check(not first.route.is_empty() and not other_seed.route.is_empty() and not other_night.route.is_empty(),
		"Seeded samples contain real crossing routes")
	check(first == replay, "The same world and scheduled night reproduce the waits and crossing route")
	check(first.delay != other_seed.delay and first.route != other_seed.route, "Changing the world seed varies the wait and route")
	check(first.delay != other_night.delay and first.route != other_night.route, "A new scheduled night has its own wait and route")


func _seeded_crossing(world_seed: int, night: int) -> Dictionary:
	var stage := _stage("Fog")
	stage.encounter.free()
	var generator := SeedSource.new()
	generator.name = "WorldGenerator"
	generator.field = WorldField.new(world_seed)
	stage.add_child(generator)
	var encounter := CrawlerEncounter.new()
	stage.add_child(encounter)
	encounter.set_physics_process(false)
	stage.clock.set_time(night + 2, 12.0)
	await physics_frame
	await physics_frame
	check(encounter._night_available(), "Production initialization opens the seeded night")
	var delay := encounter._delay
	encounter._try_crossing(stage.player.camera, stage.player, Vector3.FORWARD * 2.0, null)
	var route := encounter._route
	encounter._retry_missed()
	var sample := {"delay": delay, "route": route, "retry": encounter._delay}
	stage.free()
	return sample


func _scheduled_nights(seed_value: int, count: int) -> Array[int]:
	var result: Array[int] = []
	for night in range(count):
		if CrawlerEncounter.scheduled_night(seed_value, night): result.append(night)
	return result


func _wait_for_calendar_reveal(encounter: CrawlerEncounter) -> void:
	for frame in range(Engine.physics_ticks_per_second * 7):
		await physics_frame
		if is_instance_valid(encounter.crawler) and encounter._witnessed: return
