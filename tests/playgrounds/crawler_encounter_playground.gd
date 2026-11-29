extends Node3D
## Replay the production crossing with a fixed clock and real terrain fog.

const SCENARIOS := ["Night", "Fog", "Clear daylight"]
const Perception := preload("res://core/apparition_perception.gd")

var player: CharacterBody3D
var clock := WorldClock.new()
var encounter := CrawlerEncounter.new()
var controls := PlaygroundControls.new()
var scenario: String


func _ready() -> void:
	get_window().title = "ApocalypseRV - Crawler Encounters"
	scenario = PlaygroundControls.scenario(SCENARIOS[0])
	print("PLAYGROUND scenario=%s" % scenario)
	PlaygroundStage.flat_lot(self, Vector2(150, 150))
	for child in get_children():
		if child is WorldEnvironment or child is DirectionalLight3D:
			child.name = child.get_class()
	player = PlaygroundStage.player(self, Vector3(0, 0.08, 14))
	player.name = "Player"
	clock.name = "WorldClock"
	clock.running = false
	clock.weather_running = false
	clock.elapsed_seconds = 0.0 if scenario == "Night" else WorldClock.DAY_SECONDS * 0.5
	clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY) if scenario == "Fog" else Vector3.ZERO
	add_child(clock)
	add_child(NightVisionEffect.new())
	add_child(encounter)
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.buttons([["Replay Crawler", _replay.bind(0)], ["Replay Reverse Crawler", _replay.bind(1)]])
	controls.note("Close the menu to start. Listen for movement to either side, then look for the silhouette.")
	controls.readout("Encounter", func() -> String:
		return encounter.crawler.monster_name if is_instance_valid(encounter.crawler) else "Waiting")
	await get_tree().create_timer(2.0, false).timeout
	if not is_instance_valid(encounter.crawler): _replay(1 if scenario == "Fog" else 0)
	if "--capture" in OS.get_cmdline_user_args(): _capture()


func _replay(variant: int) -> void:
	encounter.rng.seed = 218
	encounter.queue_pass(variant)


func _capture() -> void:
	for frame in range(Engine.physics_ticks_per_second * 20):
		await get_tree().physics_frame
		if not is_instance_valid(encounter.crawler): continue
		var silhouette := encounter.crawler.global_position + Vector3.UP * 0.8
		if not Perception.point_in_frame(player.camera, silhouette, Rect2(0.43, 0.15, 0.14, 0.8)): continue
		for rendered in range(2): await RenderingServer.frame_post_draw
		var dir := "res://.godot/crawler-encounter"
		DirAccess.make_dir_recursive_absolute(dir)
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, scenario.to_snake_case()])
		get_tree().quit()
		return
	push_error("Crawler did not cross the capture frame")
	get_tree().quit(1)
