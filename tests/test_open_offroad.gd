extends SceneTree
## Compare the real Open suspension and transmission on matched grades.
## The terrain test checks triangle interiors, including newly split edges.
const Preview := preload("res://tests/playgrounds/grid_streaming_playground.gd")
const Handling := preload("res://rv/open_handling.tres")
const Highway := preload("res://rv/handling_profile.tres")
const Fixture := preload("res://tests/support/rv_handling_fixture.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures: failures.append(message)

func run() -> void:
	var world := OpenWorldField.new(42)
	_tracks(world)
	_gully(world)
	await _drive_surface()
	var climb := await _grade(Handling, 1, 0.13)
	var high := await _grade(Handling, 2, 0.13)
	var descent := await _grade(Handling, 1, -0.10)
	var coast := await _grade(Highway, 1, -0.10)
	print("OPEN_GRADE climb_m=", climb.x, " second_m=", high.x, " downhill_mps=", descent.y, " highway_mps=", coast.y)
	check(climb.x > 2.0 and climb.x > high.x, "First gear climbs from rest more effectively than second")
	check(descent.y > 0 and descent.y < coast.y and descent.y < 5.0, "First gear controls a descent off throttle")
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: Open wheel tracks, seams, crossing protection, gully and first gear")
	quit(int(not failures.is_empty()))

func _tracks(world: OpenWorldField) -> void:
	var p: Vector2 = Preview.BOOKMARKS.Dirt
	var key := world.tiles.at(Vector3(p.x, 0, p.y), world.profile)
	var plan := OpenWorldChunk.plan(world, key)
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
	var next := OpenWorldChunk.plan(OpenWorldField.new(42), key + Vector2i.RIGHT)
	var edge := world.tiles.rect(key, world.profile).end
	for i in range(1, grid.refined.rows - 3):
		var z := edge.y - i * grid.refined.step_z
		check(grid.probe(edge.x, z) and next.grid.probe(edge.x, z)
			and absf(grid.height - next.grid.height) < 0.001, "Matching track elevations across the seam")
	var rebuilt := OpenWorldChunk.plan(OpenWorldField.new(42), key)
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

func _gully(world: OpenWorldField) -> void:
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
		check(stage.rv.handling_profile == Handling, "Open RV uses the preview profile")
		var world: OpenWorldField = stage.stream.field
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
	stage.queue_free()
	await process_frame

func _grade(profile: RVHandlingProfile, gear: int, grade: float) -> Vector2:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var ground := Fixture.ground(stage)
	ground.rotation.x = atan(grade)
	var rv := PlaygroundStage.parked_rv(stage, Vector3.UP * 1.7, profile)
	rv.rotation.x = ground.rotation.x
	rv._terrain_field = OpenWorldField.new()
	rv.allow_test_controls = true
	for i in Engine.physics_ticks_per_second * 2: await physics_frame
	check(rv.set_engine_running(true), "Engine starts on grade")
	rv.handbrake = false
	rv.set_gear(gear)
	var forward := -ground.global_basis.z
	var start := rv.global_position
	rv.control_override = {"throttle": 1.0 if grade > 0 else 0.0}
	if grade < 0:
		rv.linear_velocity = forward * 5.0
		for i in 4: rv.drivetrain.spin[i] = 5.0 / rv.installed_wheels[i].wheel_radius
	for i in Engine.physics_ticks_per_second * 5: await physics_frame
	var result := Vector2((rv.global_position - start).dot(forward), rv.linear_velocity.dot(forward))
	stage.queue_free()
	await process_frame
	return result
