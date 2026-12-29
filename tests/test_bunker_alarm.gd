extends SceneTree
## Indoor alarm: seeded placement, passing, tripping, switching off, power and monsters.

const WAIT := preload("res://tests/support/test_wait.gd")
const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const PLACEMENT := preload("res://world/instances/bunker_alarm_placement.gd")
const SETTINGS = BunkerAlarm.SETTINGS
const SWEPT_SEEDS: Array[int] = [3, 9, 14, 37]
var failed := false
var stage: Node3D
var inside: PoiInterior
var player: CharacterBody3D
var alarm: BunkerAlarm
var heard: Array[Vector3] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _placement()
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Indoor alarm")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	if await WAIT.until(self, func(): return stage.inspection_light != null, 60000):
		inside = stage.inside
		player = stage.player
		alarm = inside.alarm_on(0)
		_check(alarm != null and alarm.powered and inside.alarm_on(1) != null, "The playground seed has sensors on both floors and power on B1")
		if alarm != null:
			_unpowered()
			await _passing()
			await _tripping()
			await _monsters()
			await _switching_off()
	else: _check(false, "Alarm playground built")
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.free()
	await process_frame
	if not failed: print("PASS: bunker alarm placement, passing, tripping, monsters, power and switch")
	quit(int(failed))


func _placement() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var sensors := 0
	for seed_value in SWEPT_SEEDS:
		var bunker := PoiInterior.new()
		bunker.populate_content = false
		viewport.add_child(bunker)
		if not await bunker.build(seed_value):
			_check(false, "Bunker %d builds" % seed_value)
			bunker.free()
			continue
		var signature := _signature(bunker)
		var saved := bunker.snapshot()
		var entrance := PLACEMENT.entrance_corridor(bunker)
		for floor_alarm in bunker.alarms:
			_check(floor_alarm.level < bunker.generators.size(), "Only floors that can have power have an alarm")
			_check(not floor_alarm.sensors.is_empty() and floor_alarm.box != null, "Every alarm has sensors and one box")
			_check(not floor_alarm.powered and not floor_alarm.watching(), "A new bunker has no power for its alarm")
			var watched: Array[int] = []
			for sensor in floor_alarm.sensors:
				sensors += 1
				var index := bunker.rooms.find(sensor.get_parent().get_parent())
				_check(PLACEMENT.is_corridor(bunker, index) and not index in watched, "One sensor to a corridor")
				_check(bunker.floor_at(sensor.global_position) == floor_alarm.level, "Sensors stay on their floor")
				_check(not index in entrance, "The way in from the surface has no sensor")
				watched.append(index)
				_check_way(bunker, sensor)
			var home := bunker.rooms.find(floor_alarm.box.get_parent().get_parent())
			_check(bunker.floor_at(floor_alarm.box.global_position) == floor_alarm.level, "The box is on the floor it serves")
			_check(home in PLACEMENT.open_rooms(bunker, watched), "The box can be reached without crossing a beam of its floor")
			_check_box(bunker, floor_alarm.box)
		bunker.free()
		var again := PoiInterior.new()
		again.populate_content = false
		viewport.add_child(again)
		var rebuilt := await again.build(1, saved)
		_check(rebuilt and _signature(again) == signature, "Seed %d repeats its sensors and boxes on return" % seed_value)
		again.free()
	_check(sensors > 0, "The swept seeds hold sensors")
	viewport.free()


func _signature(bunker: PoiInterior) -> Array:
	var result := []
	for floor_alarm in bunker.alarms:
		result.append([floor_alarm.level, floor_alarm.box.global_transform, floor_alarm.sensors.map(func(sensor): return sensor.global_transform)])
	return result


## A crouched and a standing player fit through the middle of the corridor, with a place to wait on both sides.
func _check_way(bunker: PoiInterior, sensor: BunkerAlarmSensor) -> void:
	var along := sensor.global_basis.x.normalized()
	var probe := PhysicsShapeQueryParameters3D.new()
	var body := CapsuleShape3D.new()
	body.radius = 0.4
	body.height = 1.8
	probe.shape = body
	probe.collision_mask = 1
	var space := bunker.get_world_3d().direct_space_state
	var step: float = -SETTINGS.clear_run + body.radius
	while step <= SETTINGS.clear_run - body.radius:
		probe.transform = Transform3D(Basis.IDENTITY, sensor.floor_point() + along * step + Vector3.UP * 1.0)
		_check(space.intersect_shape(probe, 1).is_empty(), "Nothing solid stands in the lane past %s" % sensor.get_path())
		step += 0.4
	for hazard in bunker.hazards:
		var at := hazard.to_local(sensor.floor_point() + Vector3.UP * 0.5)
		_check(not hazard.exposure.grow(0.3).has_point(at), "No other hazard waits under a beam")


func _check_box(bunker: PoiInterior, box: BunkerAlarmBox) -> void:
	var stand := box.to_global(Vector3(0, -float(box.get_meta(&"mount_height")), 1.0))
	var map := bunker.navigation.get_navigation_map()
	var near := NavigationServer3D.map_get_closest_point(map, stand)
	_check((near - stand).slide(Vector3.UP).length() < 0.6, "There is floor to stand on in front of the box")
	var ray := PhysicsRayQueryParameters3D.create(near + Vector3.UP * 1.5, box.to_global(Vector3(0, 0.2, 0.0)), 1)
	_check(bunker.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") == box, "Nothing hides the box from there")


func _unpowered() -> void:
	var other := inside.alarm_on(1)
	for sensor in other.sensors:
		sensor._physics_process(0.0)
		_check(not sensor.beam.visible and not sensor.glow.visible, "Without power a sensor is dark")
	_check(not other.trip(other.sensors[0]), "Without power nothing sounds")


## Puts the player's soles on a floor point.
func _put(at: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position += at + Vector3.UP * 0.02 - player.feet_position()


## Points every head at one moment of its round and lets the beams run clear once.
func _settle(seconds: float) -> void:
	alarm.remaining = 0.0
	alarm._rearm = 0.0
	alarm._siren.set_level(0.0)
	for sensor in alarm.sensors:
		sensor.start_at(seconds)
		sensor._physics_process(0.0)


func _passing() -> void:
	var sensor := alarm.sensors[0]
	player.set_physics_process(false)
	_put(sensor.floor_point() + sensor.global_basis.x.normalized() * 2.5)
	_settle(0.0)
	_check(sensor.beam.visible and is_zero_approx(sensor.head.rotation.x), "With power the beam lies across the corridor")
	_check(absf(sensor.beam_end().y - sensor.head.global_position.y) < 0.01, "and is level")
	player.crouching = true
	player._apply_body_collision()
	_put(sensor.floor_point())
	sensor._physics_process(0.0)
	_check(alarm.remaining == 0.0, "A crouched player passes under the beam")
	var large := preload("res://props/battery_large.tscn").instantiate() as Item
	inside.entities.add_child(large)
	large.global_position = player.global_position + Vector3.UP
	large.pickup(player)
	_check(player.inventory.is_holding_large_item() and player.is_crouching(), "A large item does not stop the player from crouching")
	sensor._physics_process(0.0)
	_check(alarm.remaining == 0.0, "A crouched player with a large item passes too")
	player.crouching = false
	player._apply_body_collision()
	_put(sensor.floor_point() + sensor.global_basis.x.normalized() * 2.5)
	player.set_physics_process(true)
	Input.action_press("crouch")
	_check(await WAIT.until(self, func(): return player.is_crouching(), 5000, true), "Crouching can start with a large item in hand")
	Input.action_release("crouch")
	player.set_physics_process(false)
	player.crouching = false
	player._apply_body_collision()
	# Stands up while the head looks at the ceiling.
	_put(sensor.floor_point() + sensor.global_basis.x.normalized() * 2.5)
	_settle(SETTINGS.watch_seconds + SETTINGS.turn_seconds + 0.1)
	_check(sensor.turned_away(), "The head turns away from the corridor")
	_put(sensor.floor_point())
	sensor._physics_process(0.0)
	_check(alarm.remaining == 0.0, "A standing player walks through while it looks up")
	_check(SETTINGS.away_seconds * player.CROUCH_SPEED > 2.0 * SETTINGS.clear_run, "It looks away long enough to cross even at crouching pace")
	player.drop_item()
	await physics_frame


func _tripping() -> void:
	var sensor := alarm.sensors[0]
	heard.clear()
	inside.noise.heard.connect(_note)
	_put(sensor.floor_point() + sensor.global_basis.x.normalized() * 2.5)
	_settle(0.0)
	var sleeper := _raker(false)
	_check(sleeper.bunker_behavior.dormant, "The Raker starts asleep")
	_put(sensor.floor_point())
	sensor._physics_process(0.0)
	_check(is_equal_approx(alarm.remaining, SETTINGS.sound_seconds) and alarm.source == sensor, "Standing in the beam sounds the alarm")
	_put(sensor.floor_point() + sensor.global_basis.x.normalized() * 2.5)
	alarm._physics_process(1.0 / 60.0)
	_check(alarm._siren.playing, "The siren sounds")
	_check(heard.has(sensor.floor_point()), "Everything that listens hears it at the sensor")
	_check(not sleeper.bunker_behavior.dormant and sleeper.bunker_behavior._investigate_at.is_equal_approx(sensor.floor_point()),
		"It sends the floor's Raker to the sensor, not to the player")
	sensor._physics_process(0.0)
	_check(not sensor.beam.visible, "The beams are off while it sounds")
	var before := sleeper.global_position.distance_to(sensor.floor_point())
	for i in 180: await physics_frame
	_check(sleeper.global_position.distance_to(sensor.floor_point()) < before - 3.0, "The Raker runs towards the sensor")
	sleeper.free()
	alarm._physics_process(alarm.remaining)
	_check(alarm.remaining <= 0.0 and not alarm._siren.playing and not alarm.watching(), "It stops by itself and rests")
	alarm._physics_process(SETTINGS.rearm_seconds)
	_check(alarm.watching(), "and then watches again")
	# Whoever stands in the beam as it comes back is let out first.
	_put(sensor.floor_point())
	sensor.start_at(0.0)
	sensor._armed = false
	sensor._physics_process(0.0)
	_check(alarm.remaining == 0.0, "A beam that comes back onto somebody does not trip")
	inside.noise.heard.disconnect(_note)


func _note(at: Vector3, loudness: float) -> void:
	if loudness == SETTINGS.loudness: heard.append(at)


func _raker(behind: bool) -> Raker:
	stage.alarm_stage.beam_visit = 0
	_check(stage.alarm_stage.spawn_raker(behind), "A Raker fits on the floor")
	return stage.alarm_stage.raker


func _monsters() -> void:
	var sensor := alarm.sensors[0]
	_put(inside.navigation_anchor(0))
	_settle(0.0)
	var walker := _raker(true)
	var tripped := await WAIT.until(self, func(): return alarm.remaining > 0.0, 20000, true)
	_check(tripped and alarm.source == sensor, "A Raker that walks through the beam trips it")
	_settle(0.0)
	walker.bunker_behavior.leave_idle()
	walker.ai_state = Monster.State.WANDER
	walker.global_position = sensor.floor_point()
	sensor._physics_process(0.0)
	_check(walker.bunker_behavior.heading_home(walker) and alarm.remaining == 0.0, "On its way home it passes the beam unnoticed")
	walker.free()
	_settle(0.0)
	var mass := preload("res://enemies/overprint/overprint.tscn").instantiate()
	mass.process_mode = Node.PROCESS_MODE_DISABLED
	inside.entities.add_child(mass)
	mass.global_position = sensor.floor_point()
	sensor._physics_process(0.0)
	_check(alarm.remaining > 0.0, "The Overprint breaks a beam as well")
	mass.free()


func _switching_off() -> void:
	var box := alarm.box
	_check(stage.alarm_stage.visit_box(), "The playground visits the box")
	await physics_frame
	player.interaction.force_raycast_update()
	_check(player.interaction.get_collider() == box, "The box lies under the interaction ray")
	_check(alarm.remaining > 0.0, "The alarm still sounds")
	var hint := box.interaction_hint(player)
	box.interact_hold(player)
	_check(alarm.disabled and alarm.remaining == 0.0 and not alarm._siren.playing, "Holding E silences the floor")
	_check(box.interaction_hint(player) != hint, "The prompt says so")
	_check(not alarm.trip(alarm.sensors[0]) and not inside.alarm_on(1).disabled, "It never sounds again, and the other floor keeps its own")
	var saved := inside.snapshot()
	_check(CheckpointSchema.poi_error({"bunker": saved}).is_empty(), "The switched-off floor passes the checkpoint schema")
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var revisit := PoiInterior.new()
	viewport.add_child(revisit)
	_check(await revisit.build(1, saved) and revisit.alarm_on(0).disabled and revisit.alarm_on(0).powered
		and not revisit.alarm_on(1).disabled, "It stays off on the next visit")
	viewport.free()


func _check(ok: bool, detail: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + detail)
