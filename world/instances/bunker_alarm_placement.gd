extends RefCounted
## Seeded corridor sensors and the box that switches them off, one set per floor that can
## have power. Runs after everything else is mounted, so nothing older moves.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const Fixtures := preload("res://world/instances/bunker_facility_placement.gd")
const Services := preload("res://world/instances/bunker_services.gd")
const StairAccess := preload("res://world/instances/bunker_stair_access.gd")
const SENSOR := preload("res://world/poi_kit/furniture/bunker/alarm_sensor.tscn")
const BOX := preload("res://world/poi_kit/furniture/bunker/alarm_box.tscn")
const SETTINGS = BunkerAlarm.SETTINGS
const CORRIDORS: Array[StringName] = [&"passage", &"corridor"]
## The box hangs in one of these when it can.
const GUARD_ROOMS: Array[StringName] = [&"small_01", &"hall_01"]


## share overrides the chance that a floor has sensors.
static func furnish(inside: Node3D, share := SETTINGS.floor_chance) -> void:
	for level: int in inside.generators.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = ("bunker-alarm:%d:%d" % [inside.layout.seed, level]).sha256_text().substr(0, 15).hex_to_int()
		if rng.randf() < share: _furnish_floor(inside, level, rng)


static func _furnish_floor(inside: Node3D, level: int, rng: RandomNumberGenerator) -> void:
	var wanted := rng.randi_range(SETTINGS.sensors.x, SETTINGS.sensors.y)
	var entrance := entrance_corridor(inside)
	var rooms: Array[int] = []
	for index in range(1, inside.rooms.size()):
		if is_corridor(inside, index) and _level(inside, index) == level and not index in entrance: rooms.append(index)
	var alarm := BunkerAlarm.new()
	var watched: Array[int] = []
	for index: int in _shuffled(rooms, rng):
		if watched.size() == wanted: break
		var sensor := _mount_sensor(inside, index, rng)
		if sensor == null: continue
		sensor.start_at(rng.randf() * BunkerAlarmSensor.cycle_seconds())
		alarm.sensors.append(sensor)
		watched.append(index)
	# The box never lies behind a beam of its own floor. Give sensors up until one fits.
	while not watched.is_empty():
		alarm.box = _mount_box(inside, level, watched, rng)
		if alarm.box != null: break
		watched.pop_back()
		alarm.sensors.pop_back().free()
	if watched.is_empty():
		alarm.free()
		return
	alarm.setup(inside, level)
	inside.add_child(alarm)
	inside.alarms.append(alarm)


static func is_corridor(inside: Node3D, index: int) -> bool:
	return InteriorLayout.definition(inside.layout, index, inside.profile).selection_group in CORRIDORS


## Every corridor on the way in, up to the first real room.
static func entrance_corridor(inside: Node3D) -> Array[int]:
	return _spread(inside, func(index: int) -> bool: return is_corridor(inside, index) and _level(inside, index) == 0)


## Rooms the player can get to from the entrance without passing a beam in these rooms.
static func open_rooms(inside: Node3D, watched: Array[int]) -> Array[int]:
	return _spread(inside, func(index: int) -> bool: return not index in watched)


static func _spread(inside: Node3D, passes: Callable) -> Array[int]:
	var found: Array[int] = [0]
	var next := 0
	while next < found.size():
		var from := found[next]
		next += 1
		for edge: Vector2i in inside.layout.edges:
			var other := edge.y if edge.x == from else edge.x if edge.y == from else -1
			if other >= 0 and not other in found and passes.call(other): found.append(other)
	return found


static func _level(inside: Node3D, index: int) -> int:
	return inside.floor_at(inside.rooms[index].global_position)


static func _shuffled(items: Array[int], rng: RandomNumberGenerator) -> Array[int]:
	var left := items.duplicate()
	var order: Array[int] = []
	while not left.is_empty(): order.append(left.pop_at(rng.randi_range(0, left.size() - 1)))
	return order


static func _geometry(inside: Node3D, index: int) -> Rules.RoomGeometry:
	var room: PoiRoom = inside.rooms[index]
	var geometry := Rules.room_geometry(room)
	var into := room.transform.affine_inverse()
	for hazard: BunkerHazard in inside.hazards:
		geometry.obstacles.append(into * inside.navigation.transform * _pose(inside, hazard) * hazard.exposure.merge(Rules.data_for(hazard).bounds))
		# The way round a hazard stays free of solid fixtures.
		if hazard.get_parent() == room: geometry.obstacles.append(hazard.bypass_box(hazard.transform))
	if int(inside.layout.get("stair_access", {}).get("room", -1)) == index:
		var socket := room.get_socket(StringName(inside.layout.stair_access.socket))
		geometry.obstacles.append(StairAccess._door_pose(room, socket) * AABB(Vector3(-0.8, 0, -0.1), Vector3(1.6, 2.4, 2.2)))
	return geometry


## A hazard hangs from its room or, as rubble, from the geometry root.
static func _pose(inside: Node3D, hazard: Node3D) -> Transform3D:
	var pose := hazard.transform
	var parent := hazard.get_parent_node_3d()
	while parent != inside.navigation:
		pose = parent.transform * pose
		parent = parent.get_parent_node_3d()
	return pose


static func _candidates(geometry: Rules.RoomGeometry, node: Node3D, rng: RandomNumberGenerator) -> Array[Transform3D]:
	var data := Rules.data_for(node)
	var poses := Fixtures.wall_poses(geometry, data, node.get_meta(&"mount_height"))
	var fitting: Array[Transform3D] = []
	while not poses.is_empty():
		# The painted wainscot projects 13 mm from the structural wall.
		var pose: Transform3D = poses.pop_at(rng.randi_range(0, poses.size() - 1)).translated_local(Vector3.BACK * 0.013)
		if Rules.placement_issues(data, pose, geometry, Fixtures.CONTACT, Fixtures.PENETRATION, Fixtures.FACING_TOLERANCE).is_empty():
			fitting.append(pose)
	return fitting


static func _mount_sensor(inside: Node3D, index: int, rng: RandomNumberGenerator) -> BunkerAlarmSensor:
	var room: PoiRoom = inside.rooms[index]
	var geometry := _geometry(inside, index)
	var sensor := SENSOR.instantiate() as BunkerAlarmSensor
	var lens: Vector3 = sensor.get_node("Head").position
	for pose in _candidates(geometry, sensor, rng):
		var from := pose * lens
		var reach := _reach(geometry, from, pose.basis.z)
		if reach <= 0.0 or not _passable(geometry, pose, reach + lens.z): continue
		sensor.reach = reach
		sensor.headroom = room.clear_height - from.y
		_hang(room, sensor, pose)
		return sensor
	sensor.free()
	return null


## Distance to the wall across, or zero when the beam would leave the corridor or
## run along it.
static func _reach(geometry: Rules.RoomGeometry, from: Vector3, way: Vector3) -> float:
	var across := minf(geometry.footprint.x, geometry.footprint.y)
	var nearest := INF
	for wall in geometry.walls:
		var hit: Variant = wall.intersects_segment(from, from + way * across)
		if hit != null: nearest = minf(nearest, from.distance_to(hit))
	return nearest if is_finite(nearest) else 0.0


## The beam crosses free air, and the floor stays clear through the middle of the corridor
## on both sides: room to wait, to walk through when it looks up and to crouch under it.
static func _passable(geometry: Rules.RoomGeometry, pose: Transform3D, width: float) -> bool:
	var top: float = geometry.ceiling_y - 0.9
	var run: float = SETTINGS.clear_run
	var middle := width * 0.5
	var lane := pose * AABB(Vector3(-run, 0, middle - SETTINGS.lane), Vector3(run * 2.0, 1.0, SETTINGS.lane * 2.0))
	lane.position.y = 0.03
	lane.size.y = top
	var beam := pose * AABB(Vector3(-0.05, 0, 0.2), Vector3(0.1, 0.1, width - 0.25))
	beam.position.y = SETTINGS.beam_height - 0.1
	beam.size.y = top - beam.position.y
	var half := geometry.footprint * 0.5
	if lane.position.x < -half.x or lane.end.x > half.x or lane.position.z < -half.y or lane.end.z > half.y: return false
	return not geometry.obstacles.any(func(box: AABB) -> bool: return box.intersects(lane) or box.intersects(beam))


static func _mount_box(inside: Node3D, level: int, watched: Array[int], rng: RandomNumberGenerator) -> BunkerAlarmBox:
	var guarded: Array[int] = []
	var others: Array[int] = []
	for index in open_rooms(inside, watched):
		if _level(inside, index) != level or InteriorLayout.definition(inside.layout, index, inside.profile).role != &"ordinary": continue
		(guarded if inside.rooms[index].room_id in GUARD_ROOMS else others).append(index)
	for index: int in _shuffled(guarded, rng) + _shuffled(others, rng):
		var box := BOX.instantiate() as BunkerAlarmBox
		for pose in _candidates(_geometry(inside, index), box, rng):
			if not _within_reach(inside, inside.rooms[index].global_transform * pose, box): continue
			_hang(inside.rooms[index], box, pose)
			return box
		box.free()
	return null


## Whether the player can stand right in front of the box, rather than behind a table.
static func _within_reach(inside: Node3D, pose: Transform3D, box: Node3D) -> bool:
	var stand := pose * Vector3(0, -float(box.get_meta(&"mount_height")), 1.0)
	var near := NavigationServer3D.map_get_closest_point(inside.navigation.get_navigation_map(), stand)
	# The bake snaps the mesh to a coarse height step above the floor.
	return absf(near.y - stand.y) < 1.0 and (near - stand).slide(Vector3.UP).length() < 0.5


static func _hang(room: PoiRoom, fixture: Node3D, pose: Transform3D) -> void:
	var furnishings := room.get_node("Furnishings") as Node3D
	fixture.transform = furnishings.transform.affine_inverse() * pose
	fixture.set_meta(&"room_floor_offset", -float(fixture.get_meta(&"mount_height")))
	furnishings.add_child(fixture)
	Services.connect_late(room, fixture)
