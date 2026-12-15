extends RefCounted
## Real-time horizontal probe. Sample the terrain collider independently of props.
const Wait := preload("res://tests/support/test_wait.gd")
var stream: Node3D
var probe: Node3D
var worst_error := 0.0
var distance := 0.0
var sample_count := 0
var minimum := INF
var peak := 0
var gaps := 0
var misses := 0
var samples := {}
var records := []

func idle() -> bool:
	return not stream.building and stream.queued.is_empty() and stream.active_chunks.all(func(entry): return entry.node.navigation_ready)

func measure() -> void:
	var point := probe.global_position
	var clearance: float = stream.completed_scenery_clearance(point)
	minimum = minf(minimum, clearance)
	if clearance < stream.visibility: gaps += 1
	peak = maxi(peak, stream.queued.size())
	var key: Vector2i = stream.layout.at(point, stream.profile)
	var supported := false
	for entry in stream.active_chunks:
		if entry.key == key:
			var grid: TerrainGrid = entry.node.grid
			if grid.probe(point.x, point.z):
				point.y = grid.height
				var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.3, point - Vector3.UP * 0.3, 1)
				var space := probe.get_world_3d().direct_space_state
				var hit := space.intersect_ray(ray)
				while not hit.is_empty() and hit.collider.get_parent().name != "Ground":
					var exclude := ray.exclude
					exclude.append(hit.rid)
					ray.exclude = exclude
					hit = space.intersect_ray(ray)
				if not hit.is_empty():
					supported = true
					worst_error = maxf(worst_error, absf(hit.position.y - point.y))
		var chunk: ChunkGenerator = entry.node
		if not chunk.navigation_ready or samples.has(chunk.get_instance_id()): continue
		samples[chunk.get_instance_id()] = true
		var timing := chunk.timing
		var row := {"x": chunk.key.x, "row": chunk.key.y}
		for phase in ["start", "collision", "scenery", "ordinary", "giant"]:
			row[phase] = (timing[phase] - timing.queued) / 1000.0
		records.append(row)

	sample_count += 1
	if not supported:
		if misses < 10: print("GRID_RAY_MISS point=", point, " clearance=", clearance)
		misses += 1

func replay(generator: Node3D, anchor: Node3D, survey: bool) -> void:
	Engine.max_fps = Engine.physics_ticks_per_second
	stream = generator
	probe = anchor
	var start := probe.position
	var tree := probe.get_tree()
	# Straight, reverse, diagonal through a corner, two sharp turns, return.
	var route := [Vector3(240, 0, 0), Vector3.ZERO, Vector3(-165, 0, 165),
		Vector3(-165, 0, -165), Vector3(165, 0, -165), Vector3.ZERO]
	if survey:
		route = [Vector3(2400, 0, 0), Vector3(0, 0, -2400), Vector3(-2400, 0, 0),
			Vector3(0, 0, 2400), Vector3.ZERO]
	var peaks := []
	var drained := true
	for lap in (1 if survey else 2):
		peak = 0
		for offset: Vector3 in route:
			var goal: Vector3 = start + offset
			var previous := Time.get_ticks_usec()
			while probe.position != goal:
				await tree.physics_frame
				var now := Time.get_ticks_usec()
				var next := probe.position.move_toward(goal, 20.0 * (now - previous) / 1000000.0)
				distance += probe.position.distance_to(next)
				probe.position = next
				previous = now
				measure()
			print("GRID_LEG goal=", goal, " distance=", distance, " gaps=", gaps, " misses=", misses)
		peaks.append(peak)
		drained = await Wait.until(tree, idle, 30000, true)
		if not drained: break
		measure()
	var path := "res://.godot/grid-survey.json" if survey else "res://.godot/grid-times.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(records, "\t"))
	file.close()
	var ok: bool = drained and worst_error < 0.01 and misses == 0 and gaps == 0 and peaks.back() <= peaks.front()
	print("GRID_ROUTE cells=%d min_clearance=%.2f gaps=%d misses=%d queue_peaks=%s drained=%s" % [records.size(), minimum, gaps, misses, peaks, drained])
	print("GRID_GROUND distance_m=%.1f samples=%d max_error_m=%.6f" % [distance, sample_count, worst_error])
	tree.quit(0 if ok else 1)
