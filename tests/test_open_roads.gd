extends SceneTree
## Roads are planned without loading any resident chunks.
var failures: Array[String] = []

func check(ok: bool, message: String) -> void:
	if not ok and message not in failures: failures.append(message)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var world := OpenWorldField.new(42)
	var snapshot := {}
	var count := Vector3i.ZERO
	for y in range(-4, 5):
		for x in range(-4, 5):
			var key := Vector2i(x, y)
			var roads := world.locations.roads(key)
			snapshot[key] = _snapshot(roads)
			_region(world, key, roads)
			for road in roads: count[road.kind] += 1
	check(count[count.min_axis_index()] > 0, "All three surface types appear")
	var reverse := snapshot.keys()
	reverse.reverse()
	var rebuilt := OpenWorldField.new(42)
	for key: Vector2i in reverse:
		check(snapshot[key] == _snapshot(rebuilt.locations.roads(key)), "Reverse planning order")
		check(snapshot[key] == _snapshot(world.locations.roads(key)), "Rebuild after eviction")
	_contacts(world)
	_connections(world)
	_fallback()
	if "--handling" in OS.get_cmdline_user_args(): await _handling(world)
	print("OPEN_ROADS regions=", snapshot.size(), " links including border arms=", count)
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: open roads, profiles, relay links, isolated networks, road contacts and repeatability")
	quit(int(not failures.is_empty()))

func _snapshot(roads: Array[OpenRoad]) -> Dictionary:
	var result := {}
	for road in roads: result[road.id] = [road.kind, road.points, road.levels]
	return result

func _region(world: OpenWorldField, key: Vector2i, roads: Array[OpenRoad]) -> void:
	var region := world.regions.plan(key)
	var net := world.locations.network(key)
	var ends := []
	if region.relay:
		check(not net.local.is_empty() and net.local[0].points[0] == net.sites[0].connection
			and net.local[0].points[-1] == net.sites[1].connection, "Priority link between actual aprons")
	if region.access == RegionPlanner.Access.WILDERNESS: check(roads.is_empty(), "No borrowing wilderness")
	for road in roads:
		check(road.kind != OpenRoad.Kind.TRUNK or region.access == RegionPlanner.Access.TRUNK, "Regional grade permissions")
		ends.append_array([road.points[0], road.points[-1]])
		for i in range(1, road.points.size()):
			var p := road.points[i]
			var length := road.along[i] - road.along[i-1]
			if i > 1:
				var a := road.points[i-1] - road.points[i-2]
				var b := p - road.points[i-1]
				check(absf(a.angle_to(b)) * OpenRoad.RADIUS[road.kind] <= (a.length() + b.length()) * 0.5,
					"Horizontal curvature limit")
			var slope := absf(road.levels[i] - road.levels[i-1]) / length
			check(slope < OpenRoad.GRADE[road.kind] + 0.0001, "Maximum grade")
			check(world.regions.at(p) == key, "Route stays inside its region")
			if i % 3 != 0: continue
			var ground := world.surface(p.x, p.y)
			check(ground.reserved and not is_finite(ground.water_height) and ground.road.distance < 0.01,
				"Graded centreline is dry and reserved")
			check(absf(ground.height - road.levels[i]) < 0.75, "Terrain follows the profile at junctions")
	for site in net.sites:
		if site.access == PoiDefinition.Access.WILD:
			check(site.connection not in ends, "Wild sites have no connection")
		elif site.access != PoiDefinition.Access.FIXED:
			check(site.connection in ends, "Every roadside or spur site is served")
	for other in net.arms:
		var arm := net.arms[other]
		var opposite := world.locations.network(other)
		check((arm in roads) == opposite.arms.has(key), "Publish both halves together")
		if arm not in roads: continue
		var mate := opposite.arms[key]
		check(arm.points[0] == mate.points[0] and arm.levels[0] == mate.levels[0] and arm.kind == mate.kind,
			"Shared border position, elevation and tier")
		check(arm.points[0].direction_to(arm.points[1]).dot(mate.points[0].direction_to(mate.points[1])) < -0.999,
			"Shared border tangent")

func _contacts(world: OpenWorldField) -> void:
	var grips := []
	var profile := RVHandlingProfile.new()
	var steps := [FootstepSurface.Kind.ASPHALT, FootstepSurface.Kind.GRAVEL, FootstepSurface.Kind.DIRT]
	var marks := preload("res://tests/playgrounds/grid_streaming_playground.gd").BOOKMARKS
	for tag in ["Trunk", "County", "Dirt"]:
		var p: Vector2 = marks[tag]
		var q := world.road_query(p.x, p.y)
		check(q.distance < 1.0, "Road bookmark " + tag)
		if q.distance >= 1.0: continue
		var point := Vector3(p.x, q.height, p.y)
		check(FootstepSurface.ground(world, point) == steps[grips.size()], "Footstep agrees with visible road")
		grips.append(RVTireModel.surface_grip(profile, world, point))
		var shoulder: Vector2 = p + q.direction.orthogonal() * (q.width * 0.5 + OpenRoad.SHOULDER * 0.5)
		var edge := world.road_query(shoulder.x, shoulder.y)
		check(OpenRoad.contact(edge, edge.height) == OpenRoad.Contact.GRAVEL, "Shared shoulder")
		check(OpenRoad.contact(q, q.height - 4) == OpenRoad.Contact.NONE, "No elevated surface below the road")
	check(grips.size() == 3 and grips[0] > grips[1] and grips[1] > grips[2], "Grip decreases across road tiers")

func _connections(world: OpenWorldField) -> void:
	var origin := Vector2i(0, 2)
	var next := Vector2i(0, 3)
	var other := Vector2i(-1, 3)
	check(world.regions.plan(origin).relay and world.regions.plan(other).relay
		and world.locations.network(origin).arms.has(next) and world.locations.network(next).arms.has(origin)
		and world.locations.network(next).arms.has(other) and world.locations.network(other).arms.has(next),
		"Two northern relays joined via the same local network")
	var isolated := Vector2i(-2, 0)
	var net := world.locations.network(isolated)
	check(world.regions.plan(isolated).relay and net.local.size() == world.locations.roads(isolated).size(),
		"No way out of the western relay network by road")

func _fallback() -> void:
	var profile := OpenWorldProfile.new()
	profile.connected_density = 0
	profile.wild_density = 0
	var world := OpenWorldField.new(137, profile)
	check(world.locations.roads(Vector2i.ZERO).is_empty(), "No orphan road from a lone shelter")
	var region := world.regions.relay_key(Vector2i.ZERO)
	check(world.locations.network(region).local.size() == 1, "Keep a station link even without optional sites")
	var blocked := OpenRoad.new("blocked", OpenRoad.Kind.TRUNK)
	blocked.line(Vector2.ZERO, Vector2.ONE * 60)
	check(not blocked.grade(world, 0, 60), "Reject infeasible grade between endpoints")

## Optional comparison on the same flat test pad with a constant material
## copied from a real road bookmark. This isolates handling from route grade.
class FlatRoad extends OpenWorldField:
	var strip: Dictionary

	func road_query(_x: float, _z: float) -> Dictionary:
		return strip

func _handling(world: OpenWorldField) -> void:
	var marks := preload("res://tests/playgrounds/grid_streaming_playground.gd").BOOKMARKS
	var distances: Array[float] = []
	var slips: Array[float] = []
	for tag in ["Trunk", "County", "Dirt", "Offroad"]:
		var field := FlatRoad.new()
		var p: Vector2 = marks.get(tag, Vector2.ZERO)
		field.strip = world.road_query(p.x, p.y).duplicate()
		field.strip.height = 0.0
		var stop := await _trial(field, false)
		var turn := await _trial(field, true)
		distances.append(stop.distance)
		slips.append(turn.slip)
		print("HANDLING ", tag, " stop_m=", stop.distance, " yaw_deg=", turn.yaw, " slip_mps=", turn.slip)
	check(distances[0] < distances[1] and distances[1] < distances[2], "Longer stops on looser surfaces")
	check(slips[2] > slips[0], "More tyre slip in the dirt turn")

func _trial(field: FlatRoad, turn: bool) -> Dictionary:
	var scene := Node3D.new()
	root.add_child(scene)
	current_scene = scene
	var ground := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200, 0.2, 200)
	collision.shape = shape
	collision.position.y = -0.1
	ground.add_child(collision)
	scene.add_child(ground)
	var rv := PlaygroundStage.parked_rv(scene, Vector3.UP * 1.8)
	rv._terrain_field = field
	rv.allow_test_controls = true
	for i in 2 * Engine.physics_ticks_per_second: await physics_frame
	rv.handbrake = false
	rv.control_override = {"brake": 0.0}
	for i in Engine.physics_ticks_per_second >> 1: await physics_frame
	var speed := 15.0
	rv.linear_velocity = -rv.global_basis.z * speed
	for i in rv.installed_wheels.size():
		rv.drivetrain.spin[i] = speed / rv.installed_wheels[i].wheel_radius
	var start := rv.global_position
	rv.control_override = {"steering": 0.9} if turn else {"brake": 1.0}
	var slip := 0.0
	for i in Engine.physics_ticks_per_second * (2 if turn else 10):
		await physics_frame
		slip = maxf(slip, rv.drivetrain.slip_speed)
		if not turn and rv.linear_velocity.length() < 0.1: break
	check(turn or rv.linear_velocity.length() < 0.1, "Braking trial came to rest")
	var result := {"distance": rv.global_position.distance_to(start),
		"slip": slip, "yaw": rad_to_deg(rv.global_rotation.y)}
	scene.queue_free()
	await process_frame
	return result
