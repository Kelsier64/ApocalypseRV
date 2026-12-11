extends SceneTree
const Path = preload("res://equipment/fabricator_path.gd")
const Axis = preload("res://equipment/fabricator_axis_audio.gd")
const STATION = preload("res://equipment/crafting_station.tscn")
var failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message): failures.append(message)

func _run() -> void:
	var station: CraftingStation = STATION.instantiate()
	station.freeze = true
	root.add_child(station)
	_shape_and_speed(station.get_node("Details"))
	_catalog(station)
	_parking(station.get_node("Details"))
	var ghost: CraftingStation = STATION.instantiate()
	ghost.presentation_only = true
	root.add_child(ghost)
	ghost.print_visual.sync_job({"id": "ghost", "recipe": "bandage", "remaining": 1.0}, ghost.spawn_marker.transform)
	check(ghost.print_visual.preview == null and ghost.print_visual._path == null, "Placement copies skip preview slicing")
	check(ghost.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "Placement copies are silent")
	ghost.free()
	station.free()
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: fabricator slices, timing, restore, rail speeds and axis sound")
	quit(0 if failures.is_empty() else 1)

func _shape_and_speed(rig) -> void:
	var fixture := Node3D.new()
	var bounds := AABB()
	var parts: Array[AABB] = []
	for x: float in [-.30, .30]:
		var block := MeshInstance3D.new()
		block.mesh = BoxMesh.new()
		block.mesh.size = Vector3(.25, Path.LAYER_HEIGHT * 3, .55)
		block.position = Vector3(x, rig.parked_tip() + block.mesh.size.y * .5, 0)
		fixture.add_child(block)
		var box: AABB = block.transform * block.mesh.get_aabb()
		bounds = box if parts.is_empty() else bounds.merge(box)
		parts.append(box)
	var duration := RecipeCatalog.find("engine_upgraded").duration
	var path := Path.new(fixture, bounds, duration, rig.parked_tip())
	path.finish_build()
	var travel_over_gap := false
	var directions: Array[Vector2] = []
	var measured := {}
	var dt := 1.0 / Engine.physics_ticks_per_second
	for k in path.layers.size():
		var layer := path.layers[k]
		var perimeter := false
		var infill := false
		for m in layer.moves:
			if m.kind == Path.Kind.TRAVEL and m.start.x * m.end.x < 0: travel_over_gap = true
			if m.kind in [Path.Kind.PERIMETER, Path.Kind.INFILL]:
				perimeter = perimeter or m.kind == Path.Kind.PERIMETER
				infill = infill or m.kind == Path.Kind.INFILL
				for j in 11:
					var point := m.start.lerp(m.end, j / 10.0)
					check(parts.any(func(b: AABB): return b.grow(Path.Slice.CELL * .51).has_point(point)), "Extruding segment stays in a solid lobe")
				if m.kind == Path.Kind.INFILL:
					var v := m.end - m.start
					var d := Vector2(v.x, v.z).abs().normalized()
					if not directions.any(func(other: Vector2): return other.is_equal_approx(d)): directions.append(d)
			if m.duration - 2 * m.ramp > dt:
				var t := k * path.layer_seconds + m.time + m.ramp
				rig.set_print_pose(path.sample(t), true)
				var before: Vector3 = rig.get_node("AxisAudio").joint_position()
				rig.set_print_pose(path.sample(t + dt), false)
				_tick(rig, dt)
				var velocity: Vector3 = (rig.get_node("AxisAudio").joint_position() - before) / dt
				var speed: float = [Path.LIFT_SPEED, Path.TRAVEL_SPEED, Path.PERIMETER_SPEED, Path.INFILL_SPEED][m.kind]
				check(velocity.distance_to(m.start.direction_to(m.end) * speed) < .001, "Measured node velocities match each commanded cruise axis")
				measured[m.kind] = true
		check(perimeter and infill, "Each solid layer finishes its outlines and infill")
	check(travel_over_gap and directions.size() == 3, "Travel bridges the lobes and infill rotates across three layers")
	check(measured.has(Path.Kind.PERIMETER) and measured.has(Path.Kind.INFILL), "Production rig exercised sustained print speeds")
	var time := duration * .73
	var saved := path.sample(time)
	path.sample(duration * .1)
	var restored := Path.new(fixture, bounds, duration, rig.parked_tip())
	check(saved.is_equal_approx(path.sample(time)) and saved.is_equal_approx(restored.sample(time)), "Restoring at the same elapsed time reproduces the nozzle pose")
	restored.finish_build()
	# A vertical void between the two parts must produce only lift or dwell.
	fixture.get_child(0).position.y -= bounds.size.y
	fixture.get_child(1).position.y += bounds.size.y
	var slice := Path.Slice.new(fixture, bounds.grow(bounds.size.y))
	slice.prepare()
	check(slice.contours(bounds.get_center().y).is_empty(), "A vertical gap has no depositing contour")
	fixture.free()

func _catalog(station: CraftingStation) -> void:
	var visual := station.print_visual
	var rig := station.get_node("Details")
	for recipe in RecipeCatalog.all():
		for pose: int in ([0, 1] if recipe.recipe_id in ["printed_player", "wheel"] else [0]):
			var job := {"id": recipe.recipe_id + str(pose), "recipe": recipe.recipe_id, "remaining": recipe.duration * .58,
				"crouching": pose == 1, "print_orientation": pose}
			visual.sync_job(job, station.spawn_marker.transform)
			var path := visual._path
			path.finish_build()
			var coverage := 0.0
			for layer in path.layers:
				check(layer.time <= path.layer_seconds + .00001, "%s pose %d fits every layer in its time slot (%.3fs / %.3fs)" % [recipe.recipe_id, pose, layer.time, path.layer_seconds])
				coverage += layer.traced
			check(path.sample(recipe.duration).is_equal_approx(path.layers.back().cursor), recipe.recipe_id + " completes its last move before delivery")
			# The reveal never passes the nozzle, and stays within one layer of linear progress.
			var bounds: AABB = visual._bounds
			var band := bounds.size.y / path.layers.size()
			for j in 61:
				var t := recipe.duration * j / 60.0
				var progress := t / recipe.duration
				var tip_y := path.sample(t).y
				var reveal := CraftingPrintVisual.reveal_height(bounds, progress, tip_y)
				var linear := CraftingPrintVisual.reveal_height(bounds, progress, INF)
				check(progress >= 1.0 or reveal <= maxf(tip_y, bounds.position.y) + .00001, "%s pose %d keeps the reveal under the nozzle (t %.2f)" % [recipe.recipe_id, pose, t])
				check(reveal >= linear - band - .002, "%s pose %d keeps the reveal within a layer of progress (t %.2f)" % [recipe.recipe_id, pose, t])
			if recipe.recipe_id == "printed_player":
				check(coverage >= 1.0, "The body's outline is traced all the way round over its layers (%.2f laps)" % coverage)
			if recipe.recipe_id == "printed_player":
				var saved: Vector3 = rig.get_node("AxisAudio").joint_position()
				visual.clear()
				visual.sync_job(job, station.spawn_marker.transform)
				check(saved.is_equal_approx(rig.get_node("AxisAudio").joint_position()), "Restoring a body rebuilds the same real node pose")
			visual.clear()

func _parking(rig) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	var tip := Vector3(0, rig.parked_tip() + .2, 0)
	rig.set_print_pose(tip, true)
	rig.park()
	_tick(rig, dt)
	check(rig.get_node("AxisAudio").axes[0].motor.playing and rig.get_node("AxisAudio").axes[2].motor.playing and not rig.get_node("AxisAudio").axes[1].motor.playing, "Parking sounds the horizontal axes first")
	var parking_time: float = Vector2.ZERO.distance_to(Path.PARK) / rig.HORIZONTAL_RETURN_SPEED
	for j in ceili(parking_time / dt) + 2: _tick(rig, dt)
	check(rig.get_node("AxisAudio").axes[1].motor.playing, "Mast sounds during lowering")
	for j in ceili((tip.y - rig.parked_tip()) / rig.RETURN_SPEED / dt) + ceili(10 * Axis.SMOOTH_SECONDS / dt): _tick(rig, dt)
	for axis: Axis in rig.get_node("AxisAudio").axes: check(not axis.motor.playing and not axis.roll.playing, "Docked axes are silent")

func _tick(rig, dt: float) -> void:
	rig._physics_process(dt)
	rig.get_node("AxisAudio")._physics_process(dt)
