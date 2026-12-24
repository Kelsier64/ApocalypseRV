extends SceneTree
## Real streamed height maps, structural collision and both navigation maps.
const Preview = preload("res://tests/playgrounds/grid_streaming_playground.tscn")
const Wait = preload("res://tests/support/test_wait.gd")
const Seams = preload("res://tests/support/navigation_seams_probe.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and message not in failures: failures.append(message)

func run() -> void:
	for tag in ["Bridge", "Culvert", "Ford", "Cut"]:
		var stage := Preview.instantiate()
		stage.destination = stage.BOOKMARKS[tag]
		root.add_child(stage)
		current_scene = stage
		var ready := await Wait.until(self, func(): return stage.driving and stage.window_ready(), 90000, true)
		check(ready, tag + " ready")
		if ready:
			await physics_frame
			await _inspect(stage, tag)
			# Only an obstacle on one side of a border may still part its edges.
			var seams := Seams.measure(stage.stream, stage.get_world_3d().navigation_map)
			check(seams.crossings > 0 and seams.cut <= seams.crossings * 0.005, "%s navigation connects along tile borders %s" % [tag, seams])
		stage.queue_free()
		for i in 5: await process_frame
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: crossing collision, water, surface sounds, walking and both navigation layers")
	quit(int(not failures.is_empty()))

func _inspect(stage: Node3D, tag: String) -> void:
	var field: WorldField = stage.stream.field
	var p: Vector2 = stage.destination
	var q := field.road_query(p.x, p.y)
	var space := stage.get_world_3d().direct_space_state
	for road in field.locations.roads(field.regions.at(p)):
		if road.id != q.get("id"): continue
		for span in road.crossings:
			if OpenRoad.Crossing.keys()[span.kind].capitalize() != tag: continue
			if road.points[span.first].distance_to(p) > 50: continue
			var a := road.frame(span.first-1).origin
			var b := road.frame(span.last+1).origin
			for map: RID in [stage.get_world_3d().navigation_map, stage.stream.giant_navigation_map]:
				for ends in [[a,b], [b,a]]:
					var path := NavigationServer3D.map_get_path(map, ends[0], ends[1], true)
					check(not path.is_empty() and path[-1].distance_to(ends[1]) < 1.5 and path[0].distance_to(ends[0]) < 1.5,
						"%s navigation giant=%s %s" % [tag, map == stage.stream.giant_navigation_map, path])
					for pt in path:
						var near := field.road_query(pt.x, pt.z)
						check(near.distance < near.width and absf(near.height - pt.y) < 1.0, tag + " stays on road %s lateral=%.2f height=%.2f" % [pt,near.distance,near.get("height",0)])
			var peak := 0.0
			var depth := -INF
			for i in range(span.first-1, span.last+1):
				for j in 8:
					# Include both exact deck joints in the wheel-ray sweep.
					var at := road.frame(i).origin.lerp(road.frame(i+1).origin, j / 8.0)
					var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.7, at - Vector3.UP * 12.0, 1)
					var hit := space.intersect_ray(ray)
					if hit.is_empty():
						check(false, tag + " missing collision " + str(at))
						continue
					peak = maxf(peak, absf(hit.position.y - at.y))
					depth = maxf(depth, WorldField.RIVER_LEVEL - hit.position.y)
					var query := field.road_query(at.x, at.z)
					var expected := [FootstepSurface.Kind.ASPHALT, FootstepSurface.Kind.GRAVEL, FootstepSurface.Kind.DIRT]
					check(OpenRoad.contact(query, hit.position.y) != OpenRoad.Contact.NONE, tag + " material")
					check(FootstepSurface.classify(hit.collider, hit.position) == expected[road.kind], tag + " footstep")
			print("CROSS ",tag," peak=",peak," depth=",depth)
			check(peak < 0.25, tag + " profile")
			if tag == "Ford": check(depth > 0 and depth <= WorldField.FORD_DEPTH, "Shallow wet ford")
			if span.kind >= OpenRoad.Crossing.CULVERT:
				var center := road.frame((span.first + span.last) >> 1).origin
				var ground := field.surface(center.x, center.z)
				check(ground.height < WorldField.RIVER_LEVEL and OpenRoad.contact(field.road_query(center.x, center.z), ground.height) == OpenRoad.Contact.NONE, "River below " + tag)
			await _walk(stage, road, span, tag)
			return
	check(false, tag + " missing at bookmark")

func _walk(stage: Node3D, road: OpenRoad, span: Dictionary, tag: String) -> void:
	var player: CharacterBody3D = stage.driver
	player.exit_seat_mode(road.frame(span.first).origin + Vector3.UP * 0.5)
	# Parking may put the RV across one of the two endpoints.
	stage.rv.freeze = true
	stage.rv.global_position += Vector3.UP * 30.0
	for reverse in [false, true]:
		var first: int = span.last+1 if reverse else span.first-1
		var last: int = span.first-1 if reverse else span.last+1
		var step := -1 if reverse else 1
		player.global_position = road.frame(first).origin + Vector3.UP * 0.45
		player.velocity = Vector3.ZERO
		for tick in 30: await physics_frame
		Input.action_press("move_forward")
		var target := first + step
		for tick in 45 * Engine.physics_ticks_per_second:
			var delta := road.frame(target).origin - player.global_position
			delta.y = 0
			if delta.length() < 0.6:
				target += step
				if target == last + step: break
				continue
			player.global_rotation.y = atan2(-delta.x, -delta.z)
			await physics_frame
		Input.action_release("move_forward")
		check(target == last + step, "%s walk reverse=%s stopped at %s" % [tag, reverse, player.global_position])
