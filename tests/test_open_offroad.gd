extends SceneTree
## Compare the real Open suspension and transmission on matched grades.
## The terrain test checks triangle interiors, including newly split edges.
const Preview := preload("res://tests/playgrounds/grid_streaming_playground.gd")
const Handling := preload("res://rv/handling_profile.tres")
## The script defaults are the former highway handling, kept for comparison.
var highway := RVHandlingProfile.new()
const Fixture := preload("res://tests/support/rv_handling_fixture.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures: failures.append(message)

func run() -> void:
	var world := WorldField.new(42)
	_tracks(world)
	_gully(world)
	_ground(world)
	await _tractions()
	await _ruts()
	_ground_budget()
	await _drop(Handling.tire_strike_speed + 0.5)
	await _drop(Handling.hard_landing_speed + 1.0)
	await _drop(Handling.tire_strike_speed + 0.5, true)
	await _drive_surface()
	var climb := await _grade(Handling, 1, 0.13)
	var high := await _grade(Handling, 2, 0.13)
	var descent := await _grade(Handling, 1, -0.10)
	var coast := await _grade(highway, 1, -0.10)
	print("OPEN_GRADE climb_m=", climb.x, " second_m=", high.x, " downhill_mps=", descent.y, " highway_mps=", coast.y)
	check(climb.x > 2.0 and climb.x > high.x, "First gear climbs from rest more effectively than second")
	check(descent.y > 0 and descent.y < coast.y and descent.y < 5.0, "First gear controls a descent off throttle")
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: Open wheel tracks, seams, crossing protection, gully, first gear, traction, ruts, mud recovery and impact damage")
	quit(int(not failures.is_empty()))

func _tracks(world: WorldField) -> void:
	var p: Vector2 = Preview.BOOKMARKS.Dirt
	var key := world.tiles.at(Vector3(p.x, 0, p.y), world.profile)
	var plan := ChunkGenerator.plan(world, key)
	var grid: TerrainGrid = plan.grid
	check(grid.refined != null, "Dirt tile has a finer height map")
	if not grid.refined: return
	var mesh: Array = plan.arrays
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var peak := 0.0
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		var center := (a + b + c) / 3.0
		check(grid.probe(center.x, center.z), "Triangle within grid")
		peak = maxf(peak, absf(center.y - grid.height))
	check(peak < 0.001, "Rendered triangle interiors match wheel surface")
	var next := ChunkGenerator.plan(WorldField.new(42), key + Vector2i.RIGHT)
	var edge := world.tiles.rect(key, world.profile).end
	for i in range(1, grid.refined.rows - 3):
		var z := edge.y - i * grid.refined.step_z
		check(grid.probe(edge.x, z) and next.grid.probe(edge.x, z)
			and absf(grid.height - next.grid.height) < 0.001, "Matching track elevations across the seam")
	var rebuilt := ChunkGenerator.plan(WorldField.new(42), key)
	check(grid.refined.heights == rebuilt.grid.refined.heights, "Track shape survives rebuild")
	var q := world.road_query(p.x, p.y)
	var lateral: Vector2 = q.direction.orthogonal()
	var across := PackedFloat32Array()
	for offset in [-1.55, 0.0, 1.55]:
		var at: Vector2 = p + lateral * offset
		across.append(world.rut_height(at, world.road_query(at.x, at.y)))
	print("OPEN_TRACKS cross_section=", across, " mesh_error_m=", peak)
	check(across[1] > maxf(across[0], across[2]), "Both ruts sit below the crown")
	for road in world.locations.roads(Vector2i(-3, 1)):
		for span in road.crossings:
			for i in range(span.first-1, span.last+2):
				var at := road.points[i]
				check(is_zero_approx(world.rut_height(at, world.road_query(at.x, at.y))), "Clear crossing and approaches")
	for tag in ["Trunk", "County"]:
		var at: Vector2 = Preview.BOOKMARKS[tag]
		check(is_zero_approx(world.rut_height(at, world.road_query(at.x, at.y))), tag + " clear of rutting")

func _gully(world: WorldField) -> void:
	var deep: Vector2 = Preview.BOOKMARKS.Gully
	var shallow: Vector2 = Preview.BOOKMARKS["Shallow line"]
	var depths := PackedFloat32Array()
	for start: Vector2 in [deep, shallow]:
		var at := start + Vector2.UP * 30
		if start == shallow: at.x += 6
		var lip := minf(world.height_at(at.x, at.y - 9), world.height_at(at.x, at.y + 9))
		depths.append(lip - world.height_at(at.x, at.y))
	check(depths[0] > 1.0 and depths[1] < depths[0] * 0.5, "A shallower line beside the deep crossing")

func _drive_surface() -> void:
	var stage := preload("res://tests/playgrounds/grid_streaming_playground.tscn").instantiate()
	stage.destination = Preview.BOOKMARKS.Dirt
	root.add_child(stage)
	current_scene = stage
	var ready := await preload("res://tests/support/test_wait.gd").until(self,
		func(): return stage.driving and stage.window_ready(), 90000, true)
	check(ready, "Both navigation layers ready for dirt road")
	if ready:
		await physics_frame
		check(stage.rv.handling_profile == Handling, "Open RV uses the production profile")
		print("OPEN_PARK health=", stage.rv.wheel_health)
		check(stage.rv.wheel_health.min() > stage.rv.WHEEL_MAX_HEALTH - 0.1, "No impact on initial placement")
		var world: WorldField = stage.stream.field
		var p: Vector2 = stage.destination
		var q := world.road_query(p.x, p.y)
		var space: PhysicsDirectSpaceState3D = stage.get_world_3d().direct_space_state
		for road in world.locations.roads(world.regions.at(p)):
			if road.id != q.id: continue
			var nearest := 0
			for i in road.points.size():
				if p.distance_to(road.points[i]) < p.distance_to(road.points[nearest]): nearest = i
			var start := road.along[nearest]
			var a := road.pose_at(start - 9).origin
			var b := road.pose_at(start + 43).origin
			check(world.tiles.at(a, world.profile) != world.tiles.at(b, world.profile), "Drive across a tile seam")
			for map: RID in [stage.get_world_3d().navigation_map, stage.stream.giant_navigation_map]:
				var path := NavigationServer3D.map_get_path(map, a, b, true)
				check(not path.is_empty() and path[0].distance_to(a) < 1.5 and path[-1].distance_to(b) < 1.5,
					"Navigation crosses the rutted seam")
			var peak := 0.0
			var hits := 0
			for station in range(9, 44):
				for lateral in [-1.55, 0.0, 1.55]:
					var at := road.pose_at(start + station) * Vector3(lateral, 0, 0)
					var cell := world.tiles.at(at, world.profile)
					for entry in stage.stream.active_chunks:
						if entry.key != cell: continue
						var grid: TerrainGrid = entry.node.grid
						check(grid.probe(at.x, at.z), "Road sample in streamed tile")
						var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at - Vector3.UP, 1)
						var hit := space.intersect_ray(ray)
						check(not hit.is_empty(), "No wheel-ray hole at a rut")
						if hit.is_empty() or hit.collider.get_parent().name != "Ground": continue
						peak = maxf(peak, absf(hit.position.y - grid.height))
						hits += 1
			print("OPEN_DIRT_RAYS hits=", hits, " max_error_m=", peak)
			check(hits > 90 and peak < 0.01, "Wheel rays follow the rendered ruts")
			await _pits(stage.rv, world, road.points, p, 4.5)
			await _pits(stage.rv, world, road.points, p, 14.0)
	stage.queue_free()
	await process_frame

func _ground_budget() -> void:
	var events := VehicleImpact.new()
	var peak := Handling.hard_landing_speed
	var tire := events.record_ground_peak(peak * 0.6)
	events.advance(VehicleImpact.EPISODE_SECONDS * 0.5)
	var frame := events.record_ground_peak(peak)
	check(is_equal_approx(tire.damage + frame.damage, VehicleImpact.damage(peak, "ground")), "Hull pays only the difference after a tyre strike")
	check(events.record_ground_peak(peak * 0.8).is_empty(), "Rebound cannot add damage")
	events.advance(VehicleImpact.SEPARATION_SECONDS * 1.1)
	check(not events.record_ground_peak(peak).is_empty(), "Next landing can charge again")

## Roll into the same generated pits at two speeds. Remove distance wear
## so a single extra point of impact damage is observable.
func _pits(rv: Chassis, world: WorldField, points: PackedVector2Array, p: Vector2, speed: float) -> void:
	var route := Curve2D.new()
	for vertex in points: route.add_point(vertex)
	var start := route.get_closest_offset(p)
	var at := route.sample_baked(start)
	var forward := at.direction_to(route.sample_baked(start + 4))
	var heading := Vector3(forward.x, 0, forward.y)
	# Repositioning within the same tile can fall inside the teleport
	# tolerance. Freeze across a physics step to restart the settling grace.
	rv.freeze = true
	await physics_frame
	rv.global_transform = Transform3D(Basis.looking_at(heading), Vector3(at.x, world.height_at(at.x, at.y) + 1.72, at.y))
	rv.linear_velocity = Vector3.ZERO
	rv.angular_velocity = Vector3.ZERO
	rv.drivetrain.spin.fill(0.0)
	rv.control_override = {}
	rv.handbrake = true
	rv.freeze = false
	rv.wheel_wear_per_meter = 0
	rv.allow_test_controls = true
	for i in Engine.physics_ticks_per_second * 2: await physics_frame
	var tires := rv.wheel_health.duplicate()
	check(tires.min() > rv.WHEEL_MAX_HEALTH - 0.1, "Each run starts with intact tyres")
	var engine := rv.get_engine().health
	var fast := speed > 10
	rv.handbrake = false
	rv.set_gear(3 if fast else 1)
	rv.linear_velocity = -rv.global_basis.z * speed
	for j in 4: rv.drivetrain.spin[j] = speed / rv.installed_wheels[j].wheel_radius
	var along := start
	for i in 20 * Engine.physics_ticks_per_second:
		var here := Vector2(rv.global_position.x, rv.global_position.z)
		along = route.get_closest_offset(here)
		if along - start >= 59: break
		var v := rv.linear_velocity.length()
		var aim := route.sample_baked(along + 10.0 + v * 0.55, true) - here
		var front := Vector2(-rv.global_basis.z.x, -rv.global_basis.z.z)
		var turn := -atan(15.8 * front.cross(aim) / maxf(1.0, aim.length_squared())) / rv.steering_limit(v)
		rv.control_override = {"steering": turn, "throttle": clampf((speed-v) * 0.72, 0, 1)}
		await physics_frame
	print("OPEN_PITS entry_mps=", speed, " distance=", along-start, " health=", rv.wheel_health)
	check(along - start >= 59, "Both drives clear the damaged section")
	check(is_equal_approx(rv.get_engine().health, engine), "Rut strikes leave the engine alone")
	if fast:
		check(rv.wheel_health[0] < tires[0] and rv.wheel_health[2] < tires[2], "Both right wheels strike the pit at speed")
		check(rv.wheel_health[1] == tires[1] and rv.wheel_health[3] == tires[3], "Tyres on the other track stay intact")
	else:
		check(rv.wheel_health == tires, "No extra damage over the same pits in first")

func _drop(speed: float, frame_only := false) -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var ground := Fixture.ground(stage)
	var height := 1.65
	if frame_only:
		# A ridge between the tyres catches both frame rails.
		var shape := ground.get_child(0) as CollisionShape3D
		shape.shape.size.x = 2.2
		height = 0.54
	var rv := PlaygroundStage.parked_rv(stage, Vector3.UP * height, Handling)
	rv.wheel_wear_per_meter = 0
	rv.gravity_scale = 0
	rv.can_sleep = false
	for i in Engine.physics_ticks_per_second * 2: await physics_frame
	var engine := rv.get_engine().health
	var tires := rv.wheel_health.duplicate()
	var hits: Array[Vector2] = []
	rv.vehicle_impact.connect(func(kind, loss, amount):
		check(kind == "ground", "Only ground impacts in a vertical drop")
		hits.append(Vector2(loss, amount)))
	rv.gravity_scale = 1
	rv.linear_velocity = Vector3.DOWN * speed
	for i in Engine.physics_ticks_per_second: await physics_frame
	var paid := 0.0
	var peak := 0.0
	for hit in hits:
		peak = maxf(peak, hit.x)
		paid += hit.y
	print("OPEN_DROP speed=", speed, " frame=", frame_only, " hits=", hits, " engine_loss=", engine-rv.get_engine().health, " tires=", rv.wheel_health)
	check(peak > 0 and is_equal_approx(paid, VehicleImpact.damage(peak, "ground")), "One shared budget for impact and rebound")
	if frame_only or speed > Handling.hard_landing_speed:
		check(rv.get_engine().health < engine and rv.wheel_health == tires, "Frame strike or heavy landing reaches the body once")
	else:
		check(rv.get_engine().health == engine and rv.wheel_health != tires, "Moderate landing stays on the tyres")
	stage.queue_free()
	await process_frame

func _ground(world: WorldField) -> void:
	var p: Vector2 = Preview.BOOKMARKS.Mud
	var rebuilt := WorldField.new(42)
	var extremes := Vector2(1, 0)
	for i in range(0, 65, 2):
		var at := p + Vector2.UP * i
		var a := world.surface(at.x, at.y)
		var point := Vector3(at.x, a.height, at.y)
		var strength := world.track_data(at, a).g
		extremes = Vector2(minf(extremes.x, strength), maxf(extremes.y, strength))
		check(is_equal_approx(strength, rebuilt.track_data(at, rebuilt.surface(at.x, at.y)).g), "Rebuild wet ground")
		var expected := Handling.grass_response.lerp(Handling.soil_response, strength * 2.0)
		if strength > 0.5: expected = Handling.soil_response.lerp(Handling.mud_response, strength * 2.0 - 1.0)
		check(RVTireModel.response(Handling, world, point).is_equal_approx(expected), "Mud shading agrees with contact")
	check(extremes.x < 0.3 and extremes.y > 0.9, "Entry from firm ground to deep mud")
	# A county road through a wet hollow: the mud starts at nothing beside the
	# shoulder and reaches full depth, so no mesh cell shows a cut edge.
	var hollow := world.road_query(168.0, 788.0)
	for side: float in [-1.0, 1.0]:
		var depths: Array[float] = []
		for out: float in [0.05, WorldField.VERGE + 0.5]:
			var at: Vector2 = Vector2(168, 788) + hollow.direction.orthogonal() * side * (hollow.width * 0.5 + OpenRoad.SHOULDER + out)
			depths.append(world.track_data(at, world.surface(at.x, at.y)).g)
		check(depths[1] > 0.3 and depths[0] < depths[1] * 0.1, "Mud deepens away from the shoulder")
	for tag in ["Trunk", "County", "Bridge", "Ford", "Culvert"]:
		var at: Vector2 = Preview.BOOKMARKS[tag]
		var road := world.road_query(at.x, at.y)
		var contact := OpenRoad.contact(road, road.height)
		check(is_zero_approx(world.softness(at, road.height, road, contact)), tag + " stays firm")

func _grade(profile: RVHandlingProfile, gear: int, grade: float, strip: Strip = null) -> Vector3:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var ground := Fixture.ground(stage)
	ground.rotation.x = atan(grade)
	var rv := PlaygroundStage.parked_rv(stage, Vector3.UP * 1.7, profile)
	rv.rotation.x = ground.rotation.x
	rv._terrain_field = strip if strip != null else WorldField.new()
	rv.allow_test_controls = true
	for i in Engine.physics_ticks_per_second * 2: await physics_frame
	check(rv.set_engine_running(true), "Engine starts on grade")
	rv.handbrake = false
	check(rv.set_gear(gear), "Engage selected gear")
	var forward := ground.global_basis.z * (1.0 if gear < 0 else -1.0)
	var start := rv.global_position
	var coast := gear == 0 or (grade < 0 and gear > 0)
	rv.control_override = {"throttle": 0.0 if coast else 1.0}
	if coast:
		rv.linear_velocity = forward * 5.0
		for i in 4: rv.drivetrain.spin[i] = 5.0 / rv.installed_wheels[i].wheel_radius
	var peak := 0.0
	for i in Engine.physics_ticks_per_second * (16 if gear < 0 else 5):
		await physics_frame
		peak = maxf(peak, rv.drivetrain.slip_speed)
	var result := Vector3((rv.global_position - start).dot(forward), rv.linear_velocity.dot(forward), peak)
	stage.queue_free()
	await process_frame
	return result

## Isolate tyre behaviour from bumps, changing slopes and mixed wheel contacts.
class Strip extends WorldField:
	var depth := 0.0
	var packed := false
	var escape := false

	func road_query(_x: float, z: float) -> Dictionary:
		if packed or (escape and z >= 6.0):
			return {"height": 0.0, "edges": Color(12, 12, -1, 0)}
		return NO_ROAD

	func softness(_p: Vector2, _height: float, _road: Dictionary, contact: OpenRoad.Contact) -> float:
		return 0.0 if contact == OpenRoad.Contact.DIRT else depth

func _tractions() -> void:
	var previous := INF
	var dry_slip := 0.0
	var previous_coast := INF
	for label in ["Dirt", "Grass", "Soil", "Mud", "Reverse"]:
		var strip := Strip.new()
		strip.packed = label == "Dirt"
		strip.escape = label == "Reverse"
		strip.depth = {"Dirt": 0.0, "Grass": 0.0, "Soil": 0.5, "Mud": 1.0, "Reverse": 1.0}[label]
		var result := await _grade(Handling, -1 if strip.escape else 1, -0.03 if strip.escape else 0.03, strip)
		print("OPEN_PULL ", label, " distance_m=", result.x, " slip_mps=", result.z)
		if strip.escape:
			check(result.x > 10.0, "All four wheels can reverse uphill from deep mud to firm dirt")
			continue
		check(result.x > 0 and result.x < previous, "Less progress on softer ground: " + label)
		previous = result.x
		var coast := await _grade(Handling, 0, 0.0, strip)
		print("OPEN_COAST ", label, " distance_m=", coast.x)
		check(coast.x > 0 and coast.x < previous_coast, "More rolling resistance on softer ground: " + label)
		previous_coast = coast.x
		if strip.packed: dry_slip = result.z
		if label == "Mud": check(result.z > dry_slip, "More drive slip in deep mud than packed dirt")

## Spin up a muddy slope until the RV digs in, then back out without a winch.
func _ruts() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var ground := Fixture.ground(stage)
	ground.rotation.x = atan(0.05)
	var rv := PlaygroundStage.parked_rv(stage, Vector3.UP * 1.7, Handling)
	rv.rotation.x = ground.rotation.x
	var strip := Strip.new()
	strip.depth = 1.0
	rv._terrain_field = strip
	rv.allow_test_controls = true
	await _seconds(2.0)
	rv.set_engine_running(true)
	rv.handbrake = false
	rv.set_gear(1)
	rv.control_override = {"throttle": 1.0}
	var radius: float = rv.installed_wheels[2].wheel_radius
	await _seconds(6.0)
	var sink := maxf(rv.drivetrain.sink[2], rv.drivetrain.sink[3])
	var stuck := rv.global_position
	await _seconds(1.0)
	print("OPEN_RUT sink=", rv.drivetrain.sink, " creep_m=", stuck.distance_to(rv.global_position))
	check(sink > 0.8 and stuck.distance_to(rv.global_position) < 0.1, "Sustained wheelspin in deep mud digs the driven wheels in until the RV stops")
	check(is_zero_approx(rv.drivetrain.sink[0]) and is_zero_approx(rv.drivetrain.sink[1]), "Undriven wheels do not dig")
	check(minf(rv.installed_wheels[2].wheel_radius, rv.installed_wheels[3].wheel_radius) < radius, "The hub rides lower in a rut")
	rv.set_gear(-1)
	await _seconds(6.0)
	print("OPEN_RUT reverse_m=", stuck.distance_to(rv.global_position), " sink=", rv.drivetrain.sink)
	check(stuck.distance_to(rv.global_position) > Handling.rut_length * 3.0, "Backing down the slope leaves the ruts without a winch")
	check(maxf(rv.drivetrain.sink[2], rv.drivetrain.sink[3]) < sink * 0.5, "Fresh ground resets the ruts")
	strip.depth = 0.0
	await _seconds(0.2)
	check(is_zero_approx(maxf(rv.drivetrain.sink[2], rv.drivetrain.sink[3])), "Firm ground holds no rut")
	stage.queue_free()
	await process_frame

func _seconds(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second): await physics_frame
