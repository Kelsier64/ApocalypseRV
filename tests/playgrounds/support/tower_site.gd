class_name TowerSite
extends Node3D
## A production shelter with the relay tower on its roof, under the game's own sky, fog and clock.

const TIMES := {"Day": 14.0, "Dusk": 17.5, "Night": 23.0}
const WEATHERS := {"Clear": Vector3(1, 0, 0), "Overcast": Vector3.ZERO, "Fog": Vector3(0, 0, 0.5)}
const START := 170.0 ## Metres from the front wall, near the limit of a clear day.

var player: CharacterBody3D
var tower: AntennaTower
var plan: Dictionary
var online := true
var elapsed := 0.0
var _building: Node3D
var _world: WorldClock
var _seed := 42


func setup(controls: PlaygroundControls) -> void:
	set_meta("entity_domain", true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): _seed = arg.trim_prefix("--seed=").to_int()
	var holder := WorldEnvironment.new()
	holder.name = "WorldEnvironment"
	holder.environment = Environment.new()
	add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.name = "DirectionalLight3D"
	add_child(sun)
	_world = WorldClock.new()
	_world.name = "WorldClock"
	_world.running = false
	_world.weather_running = false
	add_child(_world)
	add_child.call_deferred(OutdoorPresentation.new())
	var adaptation := NightVisionEffect.new()
	adaptation.name = "DarkAdaptation"
	add_child.call_deferred(adaptation)
	_ground()
	_rebuild()
	_set_sky("Day", "Clear")
	var front := float(plan.depth) * 0.5
	PlaygroundStage.parked_rv(self, Vector3(plan.access_point.x, 1.6, front + START))
	player = PlaygroundStage.player(self, Vector3(plan.access_point.x - 4.0, 0.1, front + START))
	for i in 10: await get_tree().physics_frame
	var sky := ["Day", "Clear"]
	controls.section("Roof tower")
	controls.toggle("Station online", true, func(on: bool): online = on)
	controls.choice("Time", PackedStringArray(TIMES.keys()), 0, func(index: int):
		sky[0] = TIMES.keys()[index]
		_set_sky(sky[0], sky[1]))
	controls.choice("Weather", PackedStringArray(WEATHERS.keys()), 0, func(index: int):
		sky[1] = WEATHERS.keys()[index]
		_set_sky(sky[0], sky[1]))
	controls.button("Next building", func():
		_seed += 1
		_rebuild())
	controls.buttons([["To the entrance", func(): _stand(14.0)], ["80 m", func(): _stand(80.0)], ["170 m", func(): _stand(170.0)],
		["280 m", func(): _stand(280.0)]])


func advance(delta: float) -> void:
	elapsed += delta
	tower.advance(elapsed, online)


func _stand(distance: float) -> void:
	player.global_position = Vector3(plan.access_point.x - 4.0, 0.1, float(plan.depth) * 0.5 + distance)
	player.velocity = Vector3.ZERO


func _set_sky(time: String, weather: String) -> void:
	_world.set_time(1, TIMES[time])
	_world.weather.set_weather(WEATHERS[weather], true)


func _rebuild() -> void:
	if _building: _building.free()
	plan = MegashelterPlan.generate(_seed)
	_building = POIConfig.instantiate_site({"definition_id": "modular_megashelter", "seed": _seed, "exterior_plan": plan})
	add_child(_building)
	tower = AntennaTower.new()
	tower.transform = AntennaTower.spot(plan)
	_building.add_child(tower)


func _ground() -> void:
	var body := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(900, 1, 900)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	ground.mesh = plane
	ground.material_override = IndustrialArt.material("concrete", Color("585e52"))
	add_child(ground)


func capture(camera: Camera3D, save: Callable) -> void:
	camera.far = 900.0
	var front := float(plan.depth) * 0.5
	var at := tower.position
	var eye := 1.55
	var x: float = plan.access_point.x
	# name, eye position, target, time, weather, online, clock
	for shot: Array in [
		["tower_day", Vector3(x + 22, eye, front + 95), at + Vector3(0, -8, 0), "Day", "Clear", true, 2.0],
		["tower_close", at + Vector3(15, 6, 25), at + Vector3(0, 15.0, 0), "Day", "Overcast", true, 2.0],
		["tower_base", at + Vector3(5.5, 1.6, 6.5), at + Vector3(0, 6.0, 0), "Day", "Overcast", true, 2.0],
		["tower_arrival", Vector3(x + 9, eye, front + 24), at + Vector3(0, 6, 0), "Day", "Overcast", true, 2.0],
		["tower_mist", Vector3(x, eye, front + 150), Vector3(at.x, at.y * 0.62, 0), "Day", "Fog", true, 2.0],
		["tower_far", Vector3(x, eye, front + 280), Vector3(at.x, at.y * 0.7, 0), "Day", "Clear", true, 2.0],
		["tower_dusk", Vector3(x + 22, eye, front + 95), at + Vector3(0, -8, 0), "Dusk", "Overcast", true, 2.0],
		["tower_night", Vector3(x + 22, eye, front + 95), at + Vector3(0, -8, 0), "Night", "Clear", true, 2.0],
		["tower_night_dim", Vector3(x + 22, eye, front + 95), at + Vector3(0, -8, 0), "Night", "Clear", true, 0.0],
		["tower_night_far", Vector3(x, eye, front + 280), Vector3(at.x, at.y * 0.7, 0), "Night", "Clear", true, 2.0],
		["tower_night_close", at + Vector3(15, 6, 25), at + Vector3(0, 15.0, 0), "Night", "Clear", true, 2.0],
		["tower_dead", Vector3(x + 22, eye, front + 95), at + Vector3(0, -8, 0), "Dusk", "Overcast", false, 0.0],
	]:
		_set_sky(shot[3], shot[4])
		online = shot[5]
		elapsed = shot[6]
		advance(0.0)
		camera.position = shot[1]
		camera.look_at(shot[2])
		for i in 40: await get_tree().process_frame
		await save.call(shot[0])
	# Driving up through the mist until the building shows behind the lamps.
	_set_sky("Dusk", "Fog")
	online = true
	elapsed = 0.0
	for frame in 96:
		camera.position = Vector3(x + 16.0, 2.3, front + lerpf(290.0, 45.0, frame / 95.0))
		camera.look_at(Vector3(at.x, at.y * 0.72 + 4.0, 0))
		await save.call("approach_%03d" % frame)
		advance(0.125)
