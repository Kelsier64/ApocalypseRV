extends Node3D
## Replay the production crossing with a fixed clock and real terrain fog.

const SCENARIOS := ["Night", "Woodland", "Fog", "Clear daylight"]
const Perception := preload("res://core/apparition_perception.gd")
const FLASHLIGHT := "res://props/flashlight.tscn"
const Gallery := preload("support/gallery_capture.gd")

var player: CharacterBody3D
var clock := WorldClock.new()
var encounter := CrawlerEncounter.new()
var controls := PlaygroundControls.new()
var scenario: String
var night: bool


func _ready() -> void:
	if Gallery.active(): Gallery.prepare(get_window())
	get_window().title = "ApocalypseRV - Crawler Encounters"
	scenario = PlaygroundControls.scenario(SCENARIOS[0])
	night = scenario in ["Night", "Woodland"]
	print("PLAYGROUND scenario=%s" % scenario)
	PlaygroundStage.flat_lot(self, Vector2(150, 150))
	for child in get_children():
		if child is WorldEnvironment or child is DirectionalLight3D:
			child.name = child.get_class()
	var spawn := Vector3(40.0 if scenario == "Woodland" else 0.0, 0.08, 14.0)
	if scenario == "Woodland": _plant_woodland(spawn.x)
	player = PlaygroundStage.player(self, spawn)
	player.name = "Player"
	player.add_item(ItemNames.FLASHLIGHT, false, FLASHLIGHT)
	clock.name = "WorldClock"
	clock.running = false
	clock.weather_running = false
	clock.elapsed_seconds = 0.0 if night else WorldClock.DAY_SECONDS * 0.5
	clock.weather.sample_override = Vector3(0, 0, WorldWeather.FOG_HEAVY) if scenario == "Fog" else Vector3.ZERO
	add_child(clock)
	add_child(NightVisionEffect.new())
	add_child(encounter)
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.button("Replay Reverse Crawler", _replay)
	controls.note("RMB turns on the flashlight. Walk forward with W. Move toward the crawler after it crosses to test pursuit.")
	controls.readout("Encounter", func() -> String:
		if not is_instance_valid(encounter.crawler): return "Waiting"
		if encounter.crawler.pursuing: return "%s pursuing" % encounter.crawler.monster_name
		return encounter.crawler.monster_name)
	_replay()
	if Gallery.active() or "--capture" in OS.get_cmdline_user_args():
		if night: player._toggle_flashlight()
		Input.action_press("move_forward")
		_capture()


func _plant_woodland(center_x: float) -> void:
	var trunks := ForestTrunks.new()
	add_child(trunks)
	var trees := [
		Vector2(-5.2, 8.0), Vector2(4.8, 5.0), Vector2(-8.9, 0.0), Vector2(7.4, -2.7),
		Vector2(-6.8, -5.6), Vector2(5.5, -7.5), Vector2(-3.9, -14.3), Vector2(8.0, -15.7),
		Vector2(-7.2, -22.5), Vector2(-1.8, -24.0), Vector2(3.1, -20.4), Vector2(9.2, -20.9),
	]
	for index in range(trees.size()):
		var tree: Vector2 = trees[index]
		var at := Vector3(center_x + tree.x, 0.0, tree.y)
		var height := 10.0 + index % 4
		trunks.add_trunk(ForestStands.simple(at, height, ForestMeshes.sample_kind(index)))
		var mesh := MeshInstance3D.new()
		mesh.mesh = ForestMeshes.tree(ForestMeshes.sample_kind(index))
		mesh.position = at
		mesh.rotation.y = index * 0.7
		mesh.scale = Vector3(3.6, height, 3.6)
		add_child(mesh)


func _replay() -> void:
	encounter.rng.seed = 218
	encounter.queue_pass()


func _capture() -> void:
	for frame in range(Engine.physics_ticks_per_second * 20):
		await get_tree().physics_frame
		if not is_instance_valid(encounter.crawler): continue
		if encounter._segment < encounter._midpoint: continue
		var silhouette := encounter.crawler.global_position + Vector3.UP * 0.8
		if not Perception.point_in_frame(player.camera, silhouette, Rect2(0.43, 0.15, 0.14, 0.8)): continue
		if night:
			var beam := encounter._active_flashlight_beam(player)
			if beam == null or not ApparitionLightExposure.is_exposed(encounter, [silhouette], [beam]): continue
		Input.action_release("move_forward")
		if Gallery.active():
			encounter.set_physics_process(false)
			var away := (player.global_position - silhouette).slide(Vector3.UP).normalized()
			var from := silhouette + away * 5.0
			from.y = player.global_position.y
			await Gallery.stand(player, from, silhouette - Vector3.UP * 0.2, 62.0)
			if await Gallery.save_frame(get_window()):
				# Retire the crossing before the hidden renderer shuts down.
				encounter._clear()
				$DarkAdaptation.enabled = false
				for rendered in 2: await RenderingServer.frame_post_draw
				get_tree().quit()
			return
		for rendered in range(2): await RenderingServer.frame_post_draw
		var dir := "res://.godot/crawler-encounter"
		DirAccess.make_dir_recursive_absolute(dir)
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, scenario.to_snake_case()])
		get_tree().quit()
		return
	Input.action_release("move_forward")
	push_error("Crawler did not cross the capture frame")
	get_tree().quit(1)
