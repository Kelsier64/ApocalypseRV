extends SceneTree
## Roads are planned without loading any resident chunks.
var failures: Array[String] = []

func check(ok: bool, message: String) -> void:
	if not ok and message not in failures: failures.append(message)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var world := WorldField.new(42)
	var snapshot := {}
	var count := Vector3i.ZERO
	var uses := {}
	for y in range(-4, 5):
		for x in range(-4, 5):
			var key := Vector2i(x, y)
			var roads := world.locations.roads(key)
			snapshot[key] = _snapshot(roads)
			_region(world, key, roads)
			for road in roads:
				count[road.kind] += 1
				uses[road.use] = true
	check(uses.size() == OpenRoad.Use.size(), "Access roads, shortcuts, loops and abandoned trails")
	check(count[count.min_axis_index()] > 0, "All three surface types appear")
	var reverse := snapshot.keys()
	reverse.reverse()
	var rebuilt := WorldField.new(42)
	for key: Vector2i in reverse:
		check(snapshot[key] == _snapshot(rebuilt.locations.roads(key)), "Reverse planning order")
		check(snapshot[key] == _snapshot(world.locations.roads(key)), "Rebuild after eviction")
	_contacts(world)
	_curves(world)
	_walks()
	_connections(world)
	_fallback()
	_valley()
	_roadside(world)
	if "--handling" in OS.get_cmdline_user_args(): await _handling(world)
	print("OPEN_ROADS regions=", snapshot.size(), " links including border arms=", count)
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: open roads, profiles, relay links, isolated networks, road contacts and repeatability")
	quit(int(not failures.is_empty()))

func _snapshot(roads: Array[OpenRoad]) -> Dictionary:
	var result := {}
	for road in roads: result[road.id] = [road.kind, road.use, road.points, road.levels, road.crossings]
	return result

## Roads bend between their centreline points, and the surface on top keeps its own
## metres where another road joins it.
func _curves(world: WorldField) -> void:
	var bends := 0
	var joins := 0
	for road in world.locations.roads_in(Rect2(-1500, -1500, 3000, 3000)):
		for i in range(2, road.points.size() - 2):
			var at := road.points[i]
			var before := road.points[i-1].direction_to(at)
			var kink := absf(before.angle_to(at.direction_to(road.points[i+1])))
			if kink > deg_to_rad(4.0):
				var a := world.locations.nearest(at - before * 0.05)
				var b := world.locations.nearest(at + before * 0.05)
				if a.id == road.id and b.id == road.id:
					bends += 1
					check(absf(a.direction.angle_to(b.direction)) < 0.15 * kink, "A bend turns gradually instead of at each centreline point")
					check(a.distance < 0.1 and b.distance < 0.1, "The curve still passes through every centreline point")
			if road.kind != OpenRoad.Kind.TRUNK: continue
			for side: float in [-4.0, 4.0]:
				var near := world.locations.nearest(at + before.orthogonal() * side)
				if near.edges.r > 0.0 or near.other_distance > 12.0: continue
				joins += 1
				check(near.paint.kind == OpenRoad.Kind.TRUNK, "Asphalt keeps its own markings at a junction")
	check(bends > 20 and joins > 0, "Bends and junctions sampled")

func _walks() -> void:
	const SEEDS := 1024
	var lengths: Array[float] = []
	var shortened := 0
	for value in SEEDS:
		var world := WorldField.new(value)
		var key := world.regions.relay_key(Vector2i.ZERO)
		var region := world.regions.plan(key)
		var site := world.locations.relay(region)
		var again := world.scanner_field()
		var copy := again.locations.relay(again.regions.plan(key))
		check(copy.connection == site.connection and copy.parking == site.parking and copy.walk == site.walk, "Independent workers agree on the approach")
		var rng := site.rng("relay_walk", SitePlanner.VERSIONS.relay_walk)
		var direct := rng.randf() < SitePlanner.NO_WALK_SHARE
		check(direct == (site.walk == 0.0), "Every relay uses its own walk roll")
		if direct:
			check(absf(site.distance_to(site.connection)) < 0.01, "Direct roads still reach the lot")
			continue
		var drawn := rng.randf_range(SitePlanner.MIN_WALK, SitePlanner.MAX_WALK)
		lengths.append(site.walk)
		var link := site.connection.distance_to(world.locations._outpost(region).connection)
		check(link >= RegionalRoads.MIN_LINK - 0.01 and site.walk <= drawn + 0.01, "Keep room for an interior junction")
		if site.walk < drawn - 0.01:
			shortened += 1
			check(absf(link - RegionalRoads.MIN_LINK) < 0.01, "Only a close outpost shortens the walk")
		if value < 32:
			var roads := world.locations.roads(key)
			_region(world, key, roads)
			check(_snapshot(roads) == _snapshot(again.locations.roads(key)), "Walk roads repeat on a fresh field")
	var direct_count := SEEDS - lengths.size()
	var share := float(direct_count) / SEEDS
	var span := SitePlanner.MAX_WALK - SitePlanner.MIN_WALK
	check(absf(share - SitePlanner.NO_WALK_SHARE) < 0.05, "Direct share follows the planner")
	check(lengths.min() >= SitePlanner.MIN_WALK - 0.01 and lengths.min() < SitePlanner.MIN_WALK + span * 0.05
		and lengths.max() > SitePlanner.MAX_WALK - span * 0.05 and lengths.max() <= SitePlanner.MAX_WALK + 0.01, "Short and long walks in range")
	check(shortened > 0 and shortened < lengths.size(), "Sample includes close and distant outposts")
	lengths.sort()
	var mid := lengths.size() >> 1
	var median := (lengths[mid] + lengths[(lengths.size() - 1) >> 1]) * 0.5
	print("RELAY_WALKS total=", SEEDS, " direct=", direct_count, " shortened=", shortened,
		" min/median/max=", [lengths.front(), median, lengths.back()])

func _region(world: WorldField, key: Vector2i, roads: Array[OpenRoad]) -> void:
	var region := world.regions.plan(key)
	var net := world.locations.network(key)
	var ends := []
	if region.relay:
		check(not net.local.is_empty() and net.local[0].points[0] == net.sites[0].connection
			and net.local[0].points[-1] == net.sites[1].connection, "Priority link from relay road end to outpost")
		var site := net.sites[0]
		if site.walk > 0.0:
			var first := net.local[0]
			check(first.points.size() > 2 * RegionalRoads.JOIN_STEP, "Shortened link has an interior join")
			var end := world.road_query(site.connection.x, site.connection.y)
			check(end.trace < 1.0 and world.road_query(site.parking.x, site.parking.y).trace == 1.0, "Broken road end beyond firm parking")
			for other in roads:
				if other == first: continue
				for point in other.points:
					check(site.walk_distance(point) >= RegionalRoads.CLEAR, "Branches leave the walk intact")
	if region.access == RegionPlanner.Access.WILDERNESS: check(roads.is_empty(), "No borrowing wilderness")
	for road in roads:
		check(road.kind != OpenRoad.Kind.TRUNK or region.access == RegionPlanner.Access.TRUNK, "Regional grade permissions")
		if road.use != OpenRoad.Use.ACCESS: _forest(world, roads, road)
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
			if road.use == OpenRoad.Use.TRAIL and ground.road.trace < OpenRoad.BROKEN_TRACE:
				check(OpenRoad.contact(ground.road, ground.height) == OpenRoad.Contact.NONE, "Broken end is off road")
				continue
			check(ground.reserved and ground.road.distance < 0.01, "Reserved centreline")
			var crossing: int = ground.road.crossing
			check(absf(ground.road.height - road.levels[i]) < 0.75, "Road profile at junctions")
			if crossing >= OpenRoad.Crossing.CULVERT:
				check(ground.height <= ground.road.height + 0.01, "Clear deck")
				continue
			if crossing == OpenRoad.Crossing.FORD:
				check(ground.height >= WorldField.RIVER_LEVEL - WorldField.FORD_DEPTH, "Shallow ford")
			else:
				check(not is_finite(ground.water_height), "Dry approaches")
			check(absf(ground.height - road.levels[i]) < 0.75, "Ground follows the road")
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

func _forest(world: WorldField, roads: Array[OpenRoad], road: OpenRoad) -> void:
	var starts := false
	var finishes := false
	for base in roads:
		if base.use != OpenRoad.Use.ACCESS: continue
		starts = starts or road.points[0] in base.points
		finishes = finishes or road.points[-1] in base.points
	check(road.kind == OpenRoad.Kind.DIRT and starts, "Dirt branch leaves an existing road")
	if road.use != OpenRoad.Use.TRAIL:
		check(finishes and road.points[0] != road.points[-1], "Through route rejoins the network")
		return
	check(not finishes and road.crossings.is_empty(), "Abandoned branch ends on land")
	var mid := road.pose_at(road.along[-1] * 0.7).origin
	var end := road.points[-1]
	var trace: float = world.road_query(mid.x, mid.z).trace
	var tail := world.surface(end.x, end.y)
	check(trace > 0.0 and trace < 1.0 and is_zero_approx(tail.track) and is_zero_approx(tail.road.wear),
		"Abandoned tracks and ruts fade together")

func _roadside(world: WorldField) -> void:
	var cells := {}
	for x in range(-2, 3):
		for y in range(-2, 3):
			for road in world.locations.roads(Vector2i(x,y)):
				for i in range(0, road.points.size(), 4):
					cells[world.tiles.at(road.frame(i).origin, world.profile)] = true
	var counts := {"wrecks": 0, "barrels": 0, "strips": 0, "monsters": 0}
	var poles := {}
	var cables := {}
	var ids := {}
	var markers := 0
	var lamps := 0
	var fakes := {}
	var on_road := 0
	for cell: Vector2i in cells:
		var rect := world.tiles.rect(cell, world.profile)
		var terrain := ChunkGenerator._sample_ground(world, rect, [])
		var plan := OpenRoadside.plan(world, cell, terrain.grid)
		check(plan == OpenRoadside.plan(world, cell, terrain.grid), "Repeatable road events")
		var places: Array[Vector3] = []
		for level: int in Difficulty.Level.values():
			Difficulty.current = level
			var leveled: Dictionary = OpenRoadside.plan(world, cell, terrain.grid).events
			fakes[level] = fakes.get(level, 0) + leveled.monsters.size()
			var found := _barrel_places(leveled)
			if level == Difficulty.Level.EASY: places = found
			else: check(found == places, "Difficulty only changes which barrels are Barrel Men")
		Difficulty.current = Difficulty.Level.NORMAL
		for at in places:
			var q := world.road_query(at.x, at.z)
			if q.distance <= q.width * 0.5: on_road += 1
		for slot in counts:
			for event in plan.events[slot]:
				var at: Vector3 = event if slot == "monsters" else event.transform.origin
				var q := world.road_query(at.x, at.z)
				# Blockade wrecks also stand on the shoulders, see test_open_blockades.
				var reach := 0.0
				if slot == "wrecks" and event.has("footprint"): reach = OpenRoad.SHOULDER + 1.5
				elif slot in ["barrels", "monsters"]: reach = OpenRoad.SHOULDER
				check(q.distance <= q.width * 0.5 + reach and q.crossing == OpenRoad.Crossing.NONE, "On-road encounter")
				check(Vector2(at.x, at.z).length() >= RoadSpawns.SAFE_DISTANCE, "Opening stays safe")
				check(world.tiles.at(at, world.profile) == cell, "Event has a single tile owner")
				if slot == "barrels":
					check(not ids.has(event.id), "Unique barrel identity")
					ids[event.id] = true
				counts[slot] += 1
		for pair in plan.poles:
			var point: Vector3 = pair[0].origin
			check(not poles.has(point) and world.tiles.at(point, world.profile) == cell, "One pole owner")
			poles[point] = true
			if pair[1] != Transform3D.IDENTITY and world.tiles.at(pair[1].origin, world.profile) != cell:
				cables[pair[1].origin] = true
		for lamp: Transform3D in plan.lamps:
			var q := world.road_query(lamp.origin.x, lamp.origin.z)
			check(q.other_distance >= OpenRoadside.JUNCTION_CLEARANCE, "Clear lamp setback for RV turns")
		markers += plan.markers.size()
		lamps += plan.lamps.size()
	for slot in counts: check(counts[slot] > 0, "Encounter coverage " + slot)
	var barrels: int = counts.barrels + counts.monsters
	check(on_road < barrels - on_road, "Most barrels stand on the shoulder")
	# Few barrels fall in this area, so neighbouring levels may tie.
	check(fakes[Difficulty.Level.EASY] <= fakes[Difficulty.Level.NORMAL] and fakes[Difficulty.Level.NORMAL] <= fakes[Difficulty.Level.HARD] and fakes[Difficulty.Level.EASY] < fakes[Difficulty.Level.HARD],
		"Harder levels disguise more of the barrels: %s" % fakes)
	check(markers > 0 and lamps > 0 and not cables.is_empty(), "Roadside furniture and cross-tile wires")
	for tip: Vector3 in cables:
		if cells.has(world.tiles.at(tip, world.profile)): check(poles.has(tip), "Cable meets neighbouring pole")
	print("ROADSIDE ", counts, " on_road=", on_road, " barrel_men=", fakes, " tiles=", cells.size(), " markers=", markers, " lamps=", lamps, " cables=", cables.size())

## Ground points of every barrel in the events, real or not, in a fixed order.
func _barrel_places(events: Dictionary) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for barrel: Dictionary in events.barrels:
		found.append((barrel.transform.origin - barrel.transform.basis.y * 0.5).snappedf(0.01))
	for at: Vector3 in events.monsters: found.append((at - Vector3.UP * 0.5).snappedf(0.01))
	found.sort()
	return found

func _contacts(world: WorldField) -> void:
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

func _connections(world: WorldField) -> void:
	var origin := Vector2i(10, -6)
	var next := Vector2i(9, -6)
	var other := Vector2i(9, -7)
	check(world.regions.plan(origin).relay and world.regions.plan(other).relay
		and world.locations.network(origin).arms.has(next) and world.locations.network(next).arms.has(origin)
		and world.locations.network(next).arms.has(other) and world.locations.network(other).arms.has(next),
		"Two relays joined via the same local network")
	var isolated := Vector2i(-2, 0)
	check(world.regions.plan(isolated).relay and world.locations.links(isolated).is_empty(),
		"No way out of the western relay network by road")
	var east := Vector2i(51, -1)
	check(world.regions.plan(Vector2i(50, -1)).relay and world.regions.plan(east).relay
		and world.locations.links(east).is_empty(),
		"The overland drive connects two stations with no road between their networks")

class Valley extends WorldField:
	var wet_half_width := 123.0

	func terrain(p: Vector2) -> Dictionary:
		var wet := absf(p.x) < 52 and absf(p.y) < wet_half_width
		return {"height": RIVER_LEVEL - 2.5 if wet else 0.0, "clearance": 9999.0, "valley": absf(p.x)}

func _valley() -> void:
	var valley := Valley.new()
	var plan := RegionalRoads.new()
	plan._world = valley
	plan._area = Rect2(-600, -600, 1200, 1200)
	var a := Vector2(-500,0)
	var b := Vector2(500,0)
	var direct := OpenRoad.new("direct", OpenRoad.Kind.COUNTY)
	direct.line(a, b)
	check(not direct.grade(valley, 0, 0), "Reject a long flooded reach")
	var detour := plan._route("first", OpenRoad.Kind.COUNTY, a, Vector2.RIGHT, 0, b, Vector2.LEFT, 0)
	check(detour != null and detour.bounds.size.y > valley.wet_half_width, "Use the wider search to find a pass")
	if detour == null: return
	plan.local.append(detour)
	var offset := Vector2.DOWN * 20
	var rival := plan._route("second", OpenRoad.Kind.COUNTY, a+offset, Vector2.RIGHT, 0, b+offset, Vector2.LEFT, 0)
	check(rival == null and plan.local == [detour], "No competing route through a reserved pass")
	plan.local.clear()
	valley.wet_half_width = plan._area.size.y
	check(plan._route("blocked", OpenRoad.Kind.COUNTY, a, Vector2.RIGHT, 0, b, Vector2.LEFT, 0) == null
		and plan.local.is_empty(), "No orphan after both attempts fail")

func _fallback() -> void:
	var profile := WorldProfile.new()
	profile.connected_density = 0
	profile.wild_density = 0
	var world := WorldField.new(137, profile)
	check(world.locations.roads(Vector2i.ZERO).is_empty(), "No orphan road from a lone shelter")
	var region := world.regions.relay_key(Vector2i.ZERO)
	check(world.locations.network(region).local.size() == 1, "Keep a station link even without optional sites")
	var blocked := OpenRoad.new("blocked", OpenRoad.Kind.TRUNK)
	blocked.line(Vector2.ZERO, Vector2.ONE * 60)
	check(not blocked.grade(world, 0, 60), "Reject infeasible grade between endpoints")

## Optional comparison on the same flat test pad with a constant material
## copied from a real road bookmark. This isolates handling from route grade.
class FlatRoad extends WorldField:
	var strip: Dictionary

	func road_query(_x: float, _z: float) -> Dictionary:
		return strip

	func softness(_p: Vector2, _height: float, _road: Dictionary, _contact: OpenRoad.Contact) -> float:
		return 0.0

func _handling(world: WorldField) -> void:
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
	check(distances[0] < distances[1] and distances[1] < distances[2] and distances[2] < distances[3], "Longer stops on looser surfaces")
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
	rv.wheel_wear_per_meter = 0
	var tires := rv.wheel_health.duplicate()
	rv.control_override = {"steering": 0.9} if turn else {"brake": 1.0}
	var slip := 0.0
	for i in Engine.physics_ticks_per_second * (2 if turn else 10):
		await physics_frame
		slip = maxf(slip, rv.drivetrain.slip_speed)
		if not turn and rv.linear_velocity.length() < 0.1: break
	check(turn or rv.linear_velocity.length() < 0.1, "Braking trial came to rest")
	check(tires == rv.wheel_health, "Level braking and turning do not cause tyre impacts")
	var result := {"distance": rv.global_position.distance_to(start),
		"slip": slip, "yaw": rad_to_deg(rv.global_rotation.y)}
	scene.queue_free()
	await process_frame
	return result
