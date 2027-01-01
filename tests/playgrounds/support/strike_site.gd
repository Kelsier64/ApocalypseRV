class_name StrikeSite
extends Node3D
## The supervisor's strike on a stretch of the generated trunk road, beside the production RV.

const WAIT := preload("res://tests/support/test_wait.gd")
const WORLD := preload("res://world/test_world.tscn")
const TIMES := {"Day": 14.0, "Dusk": 17.5, "Night": 23.0}
const WEATHERS := {"Clear": Vector3(1, 0, 0), "Overcast": Vector3.ZERO, "Fog": Vector3(0, 0, 0.5)}
## Metres to the right of and ahead of the RV.
const PLACES := {"Road ahead": Vector2(0.6, 20.0), "Verge": Vector2(9.5, 9.0), "Beside the RV": Vector2(-5.2, 1.0)}

var player: CharacterBody3D
var rounds: Array[StrikeImpact] = []
var _world: Node3D
var _generator: WorldGenerator
var _clock: WorldClock
var _frame: Transform3D
var _road: OpenRoad
var _seed := 1
var _place := "Road ahead"
var _dud := false
var _salvage_round: StrikeImpact


func setup(controls: PlaygroundControls) -> void:
	_world = WORLD.instantiate()
	_world.set_script(null)
	for prop in ["OilBarrel", "Scrap", "Scrap2", "Scrap3", "GasolineCan", "SpareBattery", "Flashlight"]: _world.get_node(prop).free()
	_generator = _world.get_node("WorldGenerator")
	_generator.world_seed = 42
	_generator.profile = WorldProfile.new()
	_generator.restoring_entities = true # No random actors.
	var field := WorldField.new(42, _generator.profile)
	_frame = _straight(field)
	var layout := ChunkLayout.new()
	_generator.restore_keys.assign(layout.window(layout.at(_frame.origin, _generator.profile), _generator.profile))
	var shell: Node3D = _world.get_node("NewRv")
	shell.transform = _frame.translated_local(Vector3(0, 1.6, 0))
	var rv: Chassis = shell.get_node("Chassis")
	rv.freeze = true
	player = _world.get_node("Player")
	player.transform = _frame.translated_local(Vector3(2.9, 0.4, 0.5))
	player.process_mode = Node.PROCESS_MODE_DISABLED
	_clock = _world.get_node("WorldClock")
	_clock.running = false
	_clock.weather_running = false
	add_child(_world)
	var ready := await WAIT.until(get_tree(), func() -> bool:
		return _generator.restore_keys.all(func(key: Vector2i): return _generator.active_chunks.any(func(entry): return entry.key == key)))
	if not ready: push_error("The road under the strike did not load")
	rv.handbrake = true
	rv.freeze = false
	player.process_mode = Node.PROCESS_MODE_INHERIT
	var sky := ["Day", "Overcast"]
	_set_sky(sky[0], sky[1])
	_plant_salvage_dud()
	controls.section("Strike")
	controls.note("A planted dud stands a few steps ahead. Hold E to pull it, then try G or hold E at the powered recycler.")
	controls.button("Plant a dud beside the RV", _plant_salvage_dud)
	controls.button("Give a loaded pistol", func() -> void:
		player.add_item("Pistol", false, "res://props/pistol.tscn", {"pistol": {"loaded_rounds": PistolRules.MAGAZINE_CAPACITY}}))
	controls.button("Drop one now", drop)
	controls.toggle("Next one is a dud", false, func(on: bool): _dud = on)
	controls.choice("Where", PackedStringArray(PLACES.keys()), 0, func(index: int): _place = PLACES.keys()[index])
	controls.button("Clear the ground", clear)
	controls.choice("Time", PackedStringArray(TIMES.keys()), 0, func(index: int):
		sky[0] = TIMES.keys()[index]
		_set_sky(sky[0], sky[1]))
	controls.choice("Weather", PackedStringArray(WEATHERS.keys()), 1, func(index: int):
		sky[1] = WEATHERS.keys()[index]
		_set_sky(sky[0], sky[1]))


func advance(delta: float) -> void:
	for item in rounds: item.advance(delta)


## A new round on its way to the chosen place.
func drop() -> StrikeImpact:
	var offset: Vector2 = PLACES[_place]
	var spread := RandomNumberGenerator.new()
	spread.seed = _seed
	var at := _frame * Vector3(offset.x + spread.randf_range(-0.8, 0.8), 0, -offset.y - spread.randf_range(-1.5, 1.5))
	var item := _spawn_round(at, _place != "Verge", _dud)
	_seed += 1
	return item


func _plant_salvage_dud() -> void:
	if is_instance_valid(_salvage_round):
		rounds.erase(_salvage_round)
		_salvage_round.queue_free()
	_salvage_round = _spawn_round(_frame * Vector3(3.0, 0, -3.8), true, true)
	_salvage_round.finish()


func _spawn_round(at: Vector3, paved: bool, dud: bool) -> StrikeImpact:
	var item := StrikeImpact.new()
	add_child(item)
	item.setup(_seed, Vector2(at.x, at.z), paved, dud, ground)
	rounds.append(item)
	return item


func clear() -> void:
	for item in rounds: item.queue_free()
	rounds.clear()


## [height, normal] of the generated ground.
func ground(x: float, z: float) -> Array:
	for entry in _generator.active_chunks:
		var grid: TerrainGrid = entry.node.grid
		if grid and grid.probe(x, z): return [grid.height, grid.normal]
	return [_generator.field.height_at(x, z), Vector3.UP]


## The straightest and flattest hundred metres of the longest trunk road nearby.
func _straight(field: WorldField) -> Transform3D:
	var roads := field.locations.roads_in(Rect2(-2400, -2400, 4800, 4800)).filter(func(link: OpenRoad) -> bool: return link.kind == OpenRoad.Kind.TRUNK)
	roads.sort_custom(func(a: OpenRoad, b: OpenRoad) -> bool: return a.along[-1] > b.along[-1])
	_road = roads[0]
	var best := 100.0
	var least := INF
	var s := 100.0
	while s < _road.along[-1] - 120.0:
		if _road.clear_of_crossings(s, 60.0):
			var here := _road.pose_at(s)
			var bend := 0.0
			for step: float in [-30.0, 30.0, 60.0]:
				var there := _road.pose_at(s + step)
				bend += here.basis.z.angle_to(there.basis.z) * 8.0 + absf(there.origin.y - here.origin.y) * 0.2
			if bend < least:
				least = bend
				best = s
		s += 20.0
	return _road.pose_at(best)


func _set_sky(time: String, weather: String) -> void:
	_clock.set_time(1, TIMES[time])
	_clock.weather.set_weather(WEATHERS[weather], true)


## Zero stands for the driver's eyes.
func _look(camera: Camera3D, from: Vector3, to: Vector3) -> void:
	var seat: Node3D = _world.get_node("NewRv/Chassis/DriverSeat")
	camera.position = _over(from) if from else seat.seat_camera.global_position
	camera.look_at(_over(to))


## A point given as metres right of the RV, above the ground and behind it.
func _over(point: Vector3) -> Vector3:
	var at := _frame * Vector3(point.x, 0, point.z)
	return Vector3(at.x, ground(at.x, at.z)[0] + point.y, at.z)


func capture(camera: Camera3D, save: Callable) -> void:
	camera.far = 1500.0
	for i in 60: await get_tree().physics_frame
	var eye := 1.55
	# name, seed, place, dud, eye, target, time, weather
	for shot: Array in [
		["strike_crater", 1, "Road ahead", false, Vector3(3.2, eye, -13.5), Vector3(0.4, 0.0, -20.5), "Day", "Overcast"],
		["strike_crater_edge", 1, "Road ahead", false, Vector3(0.2, eye, -16.6), Vector3(0.4, -0.3, -20.0), "Day", "Clear"],
		["strike_crater_driver", 1, "Road ahead", false, Vector3.ZERO, Vector3(0.4, 0.4, -22.0), "Day", "Overcast"],
		["strike_crater_above", 1, "Road ahead", false, Vector3(7, 9, -10.0), Vector3(0.4, 0.0, -20.0), "Day", "Clear"],
		["strike_crater_seed", 4, "Road ahead", false, Vector3(3.2, eye, -13.5), Vector3(0.4, 0.0, -20.5), "Day", "Clear"],
		["strike_verge", 2, "Verge", false, Vector3(4.6, eye, -3.2), Vector3(9.5, 0.0, -9.5), "Day", "Overcast"],
		["strike_dud", 3, "Road ahead", true, Vector3(-2.6, eye, -24.0), Vector3(0.6, 0.75, -20.0), "Day", "Overcast"],
		["strike_dud_close", 3, "Road ahead", true, Vector3(-1.1, eye, -22.3), Vector3(0.6, 0.85, -20.4), "Day", "Clear"],
		["strike_dud_driver", 3, "Road ahead", true, Vector3.ZERO, Vector3(0.4, 0.8, -22.0), "Day", "Overcast"],
		["strike_dud_dusk", 3, "Road ahead", true, Vector3(3.6, eye, -15.0), Vector3(0.6, 0.75, -20.0), "Dusk", "Overcast"],
	]:
		clear()
		_seed = shot[1]
		_place = shot[2]
		_dud = shot[3]
		_set_sky(shot[6], shot[7])
		var item := drop()
		item.finish()
		_look(camera, shot[4], shot[5])
		for i in 40: await get_tree().process_frame
		await save.call(shot[0])
	# The fall and the hit, a frame every 0.05 s when run with --fixed-fps 60.
	_set_sky("Day", "Overcast")
	for dud: bool in [false, true]:
		clear()
		_seed = 3 if dud else 1
		_place = "Road ahead"
		_dud = dud
		_look(camera, Vector3(6.8, 1.7, -2.0) if not dud else Vector3(-3.4, eye, -25.5), Vector3(0.2, 3.4 if not dud else 1.3, -20.4))
		for i in 20: await get_tree().process_frame
		var item := drop()
		for frame in 70 if not dud else 90:
			await save.call("%s_%03d" % ["dud" if dud else "blast", frame])
			item.advance(0.05)
	# The trail of a round by day and by night: from the cab, on foot beside it and from down the road.
	_dud = false
	for time: String in ["Day", "Night"]:
		_set_sky(time, "Overcast")
		for view: Array in [
			["cab", Vector3.ZERO, Vector3(0.4, 4.0, -22.0)],
			["foot", Vector3(3.2, eye, -4.0), Vector3(0.4, 9.0, -20.5)],
			["far", Vector3(4.0, eye, 60.0), Vector3(0.4, 22.0, -20.5)],
		]:
			clear()
			_seed = 1
			_look(camera, view[1], view[2])
			for i in 40: await get_tree().process_frame
			var item := drop()
			for frame in 40:
				await save.call("fall_%s_%s_%03d" % [time.to_lower(), view[0], frame])
				item.advance(0.05)
	clear()
