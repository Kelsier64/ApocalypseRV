extends Node
## Controls of the bunker playground's indoor alarm scenario. B1 starts with power.

const Placement := preload("res://world/instances/interior_content_placement.gd")
const RAKER := preload("res://enemies/raker.tscn")

var stage: Node3D
var beam_visit := -1
var raker: Raker


func setup(playground: Node3D, controls: PlaygroundControls) -> void:
	stage = playground
	controls.section("Indoor alarm")
	controls.buttons([
		["Next beam", visit_beam],
		["Alarm box", visit_box],
		["Sleeping Raker", spawn_raker.bind(false)],
		["Raker behind the beam", spawn_raker.bind(true)],
		["Hold large battery", stage._hold_supply.bind(preload("res://props/battery_large.tscn"))],
	])
	controls.readout("Alarm", _alarm_readout)
	controls.readout("Raker", _raker_readout)
	controls.note("B1 starts with power. Crouch under a beam or wait until it looks up. Buttons act on the floor you stand on.")


func begin() -> void:
	if not stage.inside.generators[0].running: power(0)
	visit_beam()


func power(level: int) -> void:
	stage.inside.generators[level].running = true
	stage.inside._start_floor_power(level)


func floor_alarm() -> BunkerAlarm:
	var here: BunkerAlarm = stage.inside.alarm_on(stage.inside.floor_at(stage.player.global_position))
	return here if here != null or stage.inside.alarms.is_empty() else stage.inside.alarms[0]


## Two and a half metres along the corridor from the next beam of this floor.
func visit_beam() -> bool:
	var alarm := floor_alarm()
	if alarm == null: return false
	beam_visit = (beam_visit + 1) % alarm.sensors.size()
	var sensor := alarm.sensors[beam_visit]
	return _stand(sensor, _beside(sensor, 2.5), sensor.floor_point() + Vector3.UP * 1.2)


func visit_box() -> bool:
	var alarm := floor_alarm()
	if alarm == null: return false
	var box := alarm.box
	return _stand(box, box.to_global(Vector3(0, -float(box.get_meta(&"mount_height")), 1.1)), box.to_global(Vector3(0, 0.2, 0)))


## Asleep in the farthest room that takes one, or awake and due to walk through the last beam visited.
func spawn_raker(behind: bool) -> bool:
	var alarm := floor_alarm()
	if alarm == null: return false
	if is_instance_valid(raker): raker.free()
	raker = RAKER.instantiate() as Raker
	var inside: PoiInterior = stage.inside
	var shape := raker.get_node("CollisionShape") as CollisionShape3D
	var bounds := shape.transform * shape.shape.get_debug_mesh().get_aabb()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(inside.layout.seed)
	var placement := Placement.new(inside, rng)
	var sensor := alarm.sensors[maxi(beam_visit, 0)]
	var home := -1
	var pose := Transform3D.IDENTITY
	if behind:
		home = inside.rooms.find(sensor.get_parent().get_parent())
		pose = Transform3D(Basis.IDENTITY, _beside(sensor, -1.8))
	else:
		var best := 0.0
		for index in range(1, inside.rooms.size()):
			var room := inside.rooms[index]
			var away := room.global_position.distance_to(stage.player.global_position)
			if inside.floor_at(room.global_position) != alarm.level or away <= best or alarm.watches(index): continue
			var found: Variant = placement.floor_pose(index, bounds, Vector3.ZERO, true)
			if found == null: continue
			best = away
			home = index
			pose = found
	if home < 0:
		raker.free()
		return false
	raker.position = inside.entities.to_local(pose.origin)
	raker.set_meta("bunker_actor_id", "playground:alarm")
	BunkerContent.configure_monster(raker)
	inside.entities.add_child(raker)
	raker.configure_bunker_behavior(inside, home, -1, not behind)
	if behind: raker.bunker_behavior.summon(raker, _beside(sensor, 1.0), 10.0)
	stage.player.close_settings()
	return true


## A point on the floor in the middle of the corridor, this far from the beam along it.
func _beside(sensor: BunkerAlarmSensor, distance: float) -> Vector3:
	return sensor.floor_point() + sensor.global_basis.x.normalized() * distance


func _stand(fixture: Node3D, spot: Vector3, aim: Vector3) -> bool:
	var player: CharacterBody3D = stage.player
	var landing := NavigationServer3D.map_get_closest_point(stage.inside.navigation.get_navigation_map(), spot)
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	stage.inspection_light.hide()
	player.complete_world_transition(Transform3D(fixture.global_basis, landing + Vector3.UP * 0.08))
	player.look_at(Vector3(aim.x, player.global_position.y, aim.z))
	player.camera.look_at(aim)
	return true


func _alarm_readout() -> String:
	if stage.player == null: return ""
	var alarm: BunkerAlarm = stage.inside.alarm_on(stage.inside.floor_at(stage.player.global_position))
	if alarm == null: return "None on this floor"
	if alarm.disabled: return "Switched off"
	if not alarm.powered: return "No power"
	if alarm.remaining > 0.0: return "Sounding, %d s left" % ceili(alarm.remaining)
	return "Watching, %d beams" % alarm.sensors.size() if alarm.watching() else "Resetting"


func _raker_readout() -> String:
	if not is_instance_valid(raker) or raker.is_dead: return "None"
	var away := raker.global_position.distance_to(stage.player.global_position)
	return "%s, %d m away" % ["Asleep" if raker.bunker_behavior.dormant else "Awake", roundi(away)]
